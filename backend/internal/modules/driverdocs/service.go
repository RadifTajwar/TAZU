package driverdocs

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"sort"
	"time"

	"gorm.io/gorm"
	"gorm.io/gorm/clause"

	"tazu/backend/internal/modules/notifications"
	"tazu/backend/internal/platform/httpx"
	"tazu/backend/internal/platform/realtime"
)

// MaxFileBytes is the largest picture or PDF a driver may upload.
const MaxFileBytes = 8 << 20

// Document is one uploaded paper (driver_documents).
type Document struct {
	ID           uint64     `gorm:"primaryKey"`
	UserID       uint64     `gorm:"column:user_id"`
	DocType      string     `gorm:"column:doc_type"`
	Number       string     `gorm:"column:number"`
	ExpiresOn    *time.Time `gorm:"column:expires_on;type:date"`
	Status       string     `gorm:"column:status"`
	RejectReason string     `gorm:"column:reject_reason"`
	CreatedAt    time.Time
	UpdatedAt    time.Time
	ReviewedAt   *time.Time `gorm:"column:reviewed_at"`
	Files        []File     `gorm:"foreignKey:DocumentID"`
}

func (Document) TableName() string { return "driver_documents" }

// File is one picture of a document (driver_document_files).
type File struct {
	ID          uint64 `gorm:"primaryKey"`
	DocumentID  uint64 `gorm:"column:document_id"`
	Side        string `gorm:"column:side"`
	StorageKey  string `gorm:"column:storage_key"`
	ContentType string `gorm:"column:content_type"`
	SizeBytes   int64  `gorm:"column:size_bytes"`
	CreatedAt   time.Time
}

func (File) TableName() string { return "driver_document_files" }

// profile is the verification part of driver_profiles.
type profile struct {
	UserID             uint64     `gorm:"column:user_id;primaryKey"`
	VehicleType        string     `gorm:"column:vehicle_type"`
	VehicleModel       string     `gorm:"column:vehicle_model"`
	VehiclePlate       string     `gorm:"column:vehicle_plate"`
	VerificationStatus string     `gorm:"column:verification_status"`
	ReviewNote         string     `gorm:"column:review_note"`
	SubmittedAt        *time.Time `gorm:"column:submitted_at"`
	VerifiedAt         *time.Time `gorm:"column:verified_at"`
}

func (profile) TableName() string { return "driver_profiles" }

// Upload is one picture in an upload request.
type Upload struct {
	Side   string
	Size   int64
	Reader io.Reader
}

type Service struct {
	db     *gorm.DB
	files  FileStore
	hub    *realtime.Hub
	notify *notifications.Service
	now    func() time.Time
	loc    *time.Location
	// required: drivers need approved papers to drive. When false, documents are optional.
	required bool
}

// SetRequired turns the document requirement on or off (REQUIRE_DRIVER_DOCUMENTS).
func (s *Service) SetRequired(on bool) { s.required = on }

// Required reports whether drivers need approved documents to drive.
func (s *Service) Required() bool { return s.required }

func NewService(db *gorm.DB, files FileStore, hub *realtime.Hub, notify *notifications.Service) *Service {
	loc, err := time.LoadLocation("Asia/Dhaka")
	if err != nil {
		loc = time.FixedZone("BST", 6*3600)
	}
	return &Service{db: db, files: files, hub: hub, notify: notify, now: time.Now, loc: loc}
}

// today is the date in Bangladesh, at midnight UTC (how DATE columns come back).
func (s *Service) today() time.Time {
	y, m, d := s.now().In(s.loc).Date()
	return time.Date(y, m, d, 0, 0, 0, 0, time.UTC)
}

// ---------------------------------------------------------------- views

// DocumentView is a document as the driver (and admin) sees it.
type DocumentView struct {
	Status       string     `json:"status"`
	Number       string     `json:"number,omitempty"`
	ExpiresOn    string     `json:"expires_on,omitempty"`
	Expired      bool       `json:"expired"`
	RejectReason string     `json:"reject_reason,omitempty"`
	Files        []FileView `json:"files"`
	UpdatedAt    time.Time  `json:"updated_at"`
}

type FileView struct {
	ID          uint64 `json:"id"`
	Side        string `json:"side"`
	ContentType string `json:"content_type"`
}

// Item is one row of the checklist: what is asked, and what was uploaded.
type Item struct {
	DocType
	IsRequired bool          `json:"required"`
	Document   *DocumentView `json:"document"`
}

// Overview is the driver's documents page.
type Overview struct {
	Status      string `json:"status"`
	ReviewNote  string `json:"review_note,omitempty"`
	VehicleType string `json:"vehicle_type"`
	// Required is false while documents are optional (REQUIRE_DRIVER_DOCUMENTS off).
	Required bool `json:"required"`
	// CanDrive is false until approved, and again once a required paper expires
	// (always true while documents are not required).
	CanDrive bool `json:"can_drive"`
	// Blocked says why the driver can't drive ("" when they can).
	Blocked string `json:"blocked,omitempty"`
	// Missing lists the titles of required documents not uploaded yet.
	Missing     []string   `json:"missing"`
	Items       []Item     `json:"documents"`
	SubmittedAt *time.Time `json:"submitted_at,omitempty"`
	VerifiedAt  *time.Time `json:"verified_at,omitempty"`
}

func (s *Service) view(d *Document) *DocumentView {
	v := &DocumentView{Status: d.Status, Number: d.Number, RejectReason: d.RejectReason, UpdatedAt: d.UpdatedAt,
		Files: []FileView{}}
	if d.ExpiresOn != nil {
		v.ExpiresOn = d.ExpiresOn.Format(time.DateOnly)
		v.Expired = d.ExpiresOn.Before(s.today())
	}
	for _, f := range d.Files {
		v.Files = append(v.Files, FileView{ID: f.ID, Side: f.Side, ContentType: f.ContentType})
	}
	sort.Slice(v.Files, func(i, j int) bool { return sideOrder(v.Files[i].Side) < sideOrder(v.Files[j].Side) })
	return v
}

func sideOrder(side string) int {
	switch side {
	case SideFront, SidePhoto:
		return 0
	}
	return 1
}

func (s *Service) loadProfile(ctx context.Context, db *gorm.DB, userID uint64) (*profile, error) {
	var p profile
	err := db.WithContext(ctx).First(&p, "user_id = ?", userID).Error
	if errors.Is(err, gorm.ErrRecordNotFound) {
		return nil, httpx.NewError(http.StatusNotFound, "driver not found")
	}
	return &p, err
}

func (s *Service) loadDocs(ctx context.Context, db *gorm.DB, userID uint64) (map[string]*Document, error) {
	var docs []Document
	if err := db.WithContext(ctx).Preload("Files").Where("user_id = ?", userID).Find(&docs).Error; err != nil {
		return nil, err
	}
	out := make(map[string]*Document, len(docs))
	for i := range docs {
		out[docs[i].DocType] = &docs[i]
	}
	return out, nil
}

// Overview returns the driver's status and the checklist of documents.
func (s *Service) Overview(ctx context.Context, userID uint64) (*Overview, error) {
	p, err := s.loadProfile(ctx, s.db, userID)
	if err != nil {
		return nil, err
	}
	docs, err := s.loadDocs(ctx, s.db, userID)
	if err != nil {
		return nil, err
	}
	o := &Overview{Status: p.VerificationStatus, ReviewNote: p.ReviewNote, VehicleType: p.VehicleType,
		SubmittedAt: p.SubmittedAt, VerifiedAt: p.VerifiedAt, Missing: []string{}}
	for _, t := range Catalog {
		if !t.Applies(p.VehicleType) && docs[t.Key] == nil {
			continue
		}
		it := Item{DocType: t, IsRequired: t.Required(p.VehicleType)}
		if d := docs[t.Key]; d != nil {
			it.Document = s.view(d)
		} else if it.IsRequired {
			o.Missing = append(o.Missing, t.Title)
		}
		o.Items = append(o.Items, it)
	}
	o.Required = s.required
	if s.required {
		o.Blocked = s.blocked(p, docs)
	}
	o.CanDrive = o.Blocked == ""
	return o, nil
}

// blocked says why the driver may not drive, or "" if they may.
func (s *Service) blocked(p *profile, docs map[string]*Document) string {
	switch p.VerificationStatus {
	case StatusNew:
		return "Upload your documents and submit them for review before you can drive."
	case StatusInReview:
		return "Your documents are being reviewed. You can drive once they are approved."
	case StatusRejected:
		if p.ReviewNote != "" {
			return "Your documents were not approved: " + p.ReviewNote
		}
		return "Some of your documents were not approved. Fix them and submit again."
	}
	today := s.today()
	for _, t := range Catalog {
		d := docs[t.Key]
		if t.Required(p.VehicleType) && d != nil && d.ExpiresOn != nil && d.ExpiresOn.Before(today) {
			return fmt.Sprintf("Your %s expired on %s. Upload the new one in Documents.",
				lowerFirst(t.Title), d.ExpiresOn.Format("2 Jan 2006"))
		}
	}
	return ""
}

func lowerFirst(s string) string {
	if s == "" || (len(s) > 1 && s[1] >= 'A' && s[1] <= 'Z') { // keep "NID", "BRTA"
		return s
	}
	return string(s[0]|0x20) + s[1:]
}

// CanDrive returns a 403 saying why when the driver may not post or start trips.
func (s *Service) CanDrive(ctx context.Context, userID uint64) error {
	if !s.required {
		return nil
	}
	p, err := s.loadProfile(ctx, s.db, userID)
	if err != nil {
		return err
	}
	var docs map[string]*Document
	if p.VerificationStatus == StatusApproved {
		if docs, err = s.loadDocs(ctx, s.db, userID); err != nil {
			return err
		}
	}
	if msg := s.blocked(p, docs); msg != "" {
		return httpx.NewError(http.StatusForbidden, msg)
	}
	return nil
}

// ---------------------------------------------------------------- driver: upload and submit

var allowedTypes = map[string]string{
	"image/jpeg": "jpg", "image/png": "png", "image/webp": "webp", "application/pdf": "pdf",
}

// UploadInput is a document the driver sends: its pictures, number and expiry date.
type UploadInput struct {
	Type      string
	Number    string
	ExpiresOn string // YYYY-MM-DD
	Files     []Upload
}

func bad(msg string, args ...any) error {
	return httpx.NewError(http.StatusBadRequest, fmt.Sprintf(msg, args...))
}

// Upload saves (or replaces) one document. It goes back to pending review.
func (s *Service) Upload(ctx context.Context, userID uint64, in UploadInput) (*DocumentView, error) {
	t, ok := Lookup(in.Type)
	if !ok {
		return nil, httpx.NewError(http.StatusNotFound, "unknown document type "+in.Type)
	}
	number := t.Normalize(in.Number)
	if t.NumberLabel != "" && number == "" {
		return nil, bad("%s is required", t.NumberLabel)
	}
	if !t.NumberValid(number) {
		if t.NumberLabel == "" {
			return nil, bad("%s has no number", t.Title)
		}
		return nil, bad("%s doesn't look right (%s)", t.NumberLabel, t.NumberHint)
	}
	var expires *time.Time
	switch {
	case t.HasExpiry && in.ExpiresOn == "":
		return nil, bad("give the expiry date of your %s", lowerFirst(t.Title))
	case t.HasExpiry:
		e, err := time.Parse(time.DateOnly, in.ExpiresOn)
		if err != nil {
			return nil, bad("expiry date must look like 2027-06-30")
		}
		if e.Before(s.today()) {
			return nil, bad("this %s expired on %s; upload a valid one", lowerFirst(t.Title), e.Format("2 Jan 2006"))
		}
		if e.After(s.today().AddDate(25, 0, 0)) {
			return nil, bad("expiry date is too far ahead")
		}
		expires = &e
	case in.ExpiresOn != "":
		return nil, bad("%s has no expiry date", t.Title)
	}

	// Exactly the sides this document has, each once.
	bySide := map[string]Upload{}
	for _, f := range in.Files {
		if _, dup := bySide[f.Side]; dup {
			return nil, bad("%s picture sent twice", f.Side)
		}
		bySide[f.Side] = f
	}
	for _, side := range t.Sides {
		if _, ok := bySide[side]; !ok {
			if side == SidePhoto {
				return nil, bad("add a picture of your %s", lowerFirst(t.Title))
			}
			return nil, bad("add the %s side of your %s", side, lowerFirst(t.Title))
		}
	}
	if len(bySide) != len(t.Sides) {
		return nil, bad("%s takes these pictures: %v", t.Title, t.Sides)
	}

	if _, err := s.loadProfile(ctx, s.db, userID); err != nil {
		return nil, err
	}

	// Check and store every picture before touching the database.
	var stored []File
	cleanup := func() {
		for _, f := range stored {
			_ = s.files.Delete(f.StorageKey)
		}
	}
	for _, side := range t.Sides {
		f := bySide[side]
		if f.Size > MaxFileBytes {
			cleanup()
			return nil, bad("the %s picture is too big (max %d MB)", side, MaxFileBytes>>20)
		}
		head := make([]byte, 512)
		n, _ := io.ReadFull(f.Reader, head)
		head = head[:n]
		ctype := http.DetectContentType(head)
		ext, ok := allowedTypes[ctype]
		if !ok || n == 0 {
			cleanup()
			return nil, bad("the %s picture must be a JPEG, PNG, WebP or PDF", side)
		}
		counter := &countingReader{r: io.LimitReader(io.MultiReader(bytes.NewReader(head), f.Reader), MaxFileBytes+1)}
		key, err := s.files.Put(counter, ext)
		if err != nil {
			cleanup()
			return nil, err
		}
		stored = append(stored, File{Side: side, StorageKey: key, ContentType: ctype, SizeBytes: counter.n})
		if counter.n > MaxFileBytes {
			cleanup()
			return nil, bad("the %s picture is too big (max %d MB)", side, MaxFileBytes>>20)
		}
	}

	var old []File
	var doc Document
	err := s.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		res := tx.Clauses(clause.Locking{Strength: "UPDATE"}).
			Where("user_id = ? AND doc_type = ?", userID, t.Key).Limit(1).Find(&doc)
		switch {
		case res.Error != nil:
			return res.Error
		case res.RowsAffected == 0:
			doc = Document{UserID: userID, DocType: t.Key}
		default:
			if err := tx.Where("document_id = ?", doc.ID).Find(&old).Error; err != nil {
				return err
			}
			if err := tx.Where("document_id = ?", doc.ID).Delete(&File{}).Error; err != nil {
				return err
			}
		}
		doc.Number, doc.ExpiresOn, doc.Status, doc.RejectReason, doc.ReviewedAt = number, expires, DocPending, "", nil
		if err := tx.Save(&doc).Error; err != nil {
			return err
		}
		for i := range stored {
			stored[i].DocumentID = doc.ID
		}
		return tx.Create(&stored).Error
	})
	if err != nil {
		cleanup()
		return nil, err
	}
	for _, f := range old {
		if err := s.files.Delete(f.StorageKey); err != nil {
			slog.Warn("could not delete old document file", "key", f.StorageKey, "err", err)
		}
	}
	doc.Files = stored
	return s.view(&doc), nil
}

type countingReader struct {
	r io.Reader
	n int64
}

func (c *countingReader) Read(p []byte) (int, error) {
	n, err := c.r.Read(p)
	c.n += int64(n)
	return n, err
}

// Submit sends the documents for review once every required one is there.
func (s *Service) Submit(ctx context.Context, userID uint64) (*Overview, error) {
	err := s.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		var p profile
		if err := tx.Clauses(clause.Locking{Strength: "UPDATE"}).First(&p, "user_id = ?", userID).Error; err != nil {
			return err
		}
		switch p.VerificationStatus {
		case StatusInReview:
			return httpx.NewError(http.StatusConflict, "your documents are already being reviewed")
		case StatusApproved:
			return httpx.NewError(http.StatusConflict, "you are already approved")
		}
		docs, err := s.loadDocs(ctx, tx, userID)
		if err != nil {
			return err
		}
		today := s.today()
		for _, t := range Catalog {
			d := docs[t.Key]
			switch {
			case d == nil && t.Required(p.VehicleType):
				return httpx.NewError(http.StatusUnprocessableEntity, "add your "+lowerFirst(t.Title)+" first")
			case d == nil:
			case d.Status == DocRejected:
				return httpx.NewError(http.StatusUnprocessableEntity,
					"upload your "+lowerFirst(t.Title)+" again: "+d.RejectReason)
			case d.ExpiresOn != nil && d.ExpiresOn.Before(today):
				return httpx.NewError(http.StatusUnprocessableEntity, "your "+lowerFirst(t.Title)+" has expired")
			}
		}
		now := s.now()
		return tx.Model(&p).Updates(map[string]any{
			"verification_status": StatusInReview, "review_note": "", "submitted_at": now,
		}).Error
	})
	if err != nil {
		return nil, err
	}
	return s.Overview(ctx, userID)
}

// VehicleChanged drops the old vehicle's papers: the new vehicle has to be checked again.
func (s *Service) VehicleChanged(ctx context.Context, userID uint64) error {
	var keys []string
	var dropped []File
	for _, t := range Catalog {
		if t.Vehicle {
			keys = append(keys, t.Key)
		}
	}
	err := s.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		var ids []uint64
		if err := tx.Model(&Document{}).Where("user_id = ? AND doc_type IN ?", userID, keys).Pluck("id", &ids).Error; err != nil {
			return err
		}
		if len(ids) > 0 {
			if err := tx.Where("document_id IN ?", ids).Find(&dropped).Error; err != nil {
				return err
			}
			if err := tx.Where("id IN ?", ids).Delete(&Document{}).Error; err != nil { // files cascade
				return err
			}
		}
		return tx.Model(&profile{}).Where("user_id = ?", userID).Updates(map[string]any{
			"verification_status": StatusNew, "review_note": "", "verified_at": nil,
		}).Error
	})
	if err != nil {
		return err
	}
	for _, f := range dropped {
		_ = s.files.Delete(f.StorageKey)
	}
	s.announce(ctx, userID, StatusNew, "")
	return nil
}

// OpenFile returns a document picture. ownerID limits it to one driver's files; 0 allows any (admin).
func (s *Service) OpenFile(ctx context.Context, ownerID, fileID uint64) (io.ReadCloser, *File, error) {
	var f File
	q := s.db.WithContext(ctx).Model(&File{}).
		Joins("JOIN driver_documents d ON d.id = driver_document_files.document_id").
		Where("driver_document_files.id = ?", fileID)
	if ownerID != 0 {
		q = q.Where("d.user_id = ?", ownerID)
	}
	if err := q.Select("driver_document_files.*").First(&f).Error; err != nil {
		if errors.Is(err, gorm.ErrRecordNotFound) {
			return nil, nil, httpx.NewError(http.StatusNotFound, "file not found")
		}
		return nil, nil, err
	}
	rc, err := s.files.Open(f.StorageKey)
	if err != nil {
		return nil, nil, httpx.NewError(http.StatusNotFound, "file not found")
	}
	return rc, &f, nil
}

// announce tells the driver's app (live and by push) that their status changed.
func (s *Service) announce(ctx context.Context, userID uint64, status, note string) {
	if s.hub != nil {
		s.hub.SendToUser(userID, realtime.NewEvent("driver.verification",
			map[string]string{"status": status, "review_note": note}))
	}
	if s.notify == nil {
		return
	}
	msg := notifications.Message{Data: map[string]string{"type": "driver.verification", "status": status}}
	switch status {
	case StatusApproved:
		msg.Title, msg.Body = "You're approved", "Your documents are approved. You can post trips now."
	case StatusRejected:
		msg.Title, msg.Body = "Documents need attention", "Some of your documents were not approved. Open the app to fix them."
	default:
		return
	}
	s.notify.Notify(ctx, userID, msg)
}

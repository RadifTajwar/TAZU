package driverdocs

import (
	"context"
	"net/http"
	"strings"
	"time"

	"gorm.io/gorm"
	"gorm.io/gorm/clause"

	"tazu/backend/internal/platform/httpx"
)

// DriverSummary is one row of the admin's list of drivers.
type DriverSummary struct {
	UserID       uint64     `json:"user_id"`
	Name         string     `json:"name"`
	Phone        string     `json:"phone"`
	VehicleType  string     `json:"vehicle_type"`
	VehicleModel string     `json:"vehicle_model"`
	VehiclePlate string     `json:"vehicle_plate"`
	Status       string     `json:"status"`
	SubmittedAt  *time.Time `json:"submitted_at,omitempty"`
	CreatedAt    time.Time  `json:"created_at"`
}

// Drivers lists drivers, those waiting for review first. status filters ("" for all).
func (s *Service) Drivers(ctx context.Context, status string, limit int) ([]DriverSummary, error) {
	if limit <= 0 || limit > 500 {
		limit = 200
	}
	var out []DriverSummary
	q := s.db.WithContext(ctx).Table("driver_profiles p").
		Select(`p.user_id, u.name, u.phone, p.vehicle_type, p.vehicle_model, p.vehicle_plate,
			p.verification_status AS status, p.submitted_at, p.created_at`).
		Joins("JOIN users u ON u.id = p.user_id")
	if status != "" {
		q = q.Where("p.verification_status = ?", status)
	}
	err := q.Order("p.verification_status = 'in_review' DESC, p.submitted_at, p.created_at DESC").
		Limit(limit).Scan(&out).Error
	return out, err
}

// DriverDetail is what the admin reviews: the driver and their documents.
type DriverDetail struct {
	DriverSummary
	Overview *Overview `json:"overview"`
}

func (s *Service) Driver(ctx context.Context, userID uint64) (*DriverDetail, error) {
	var sum DriverSummary
	err := s.db.WithContext(ctx).Table("driver_profiles p").
		Select(`p.user_id, u.name, u.phone, p.vehicle_type, p.vehicle_model, p.vehicle_plate,
			p.verification_status AS status, p.submitted_at, p.created_at`).
		Joins("JOIN users u ON u.id = p.user_id").Where("p.user_id = ?", userID).Scan(&sum).Error
	if err != nil {
		return nil, err
	}
	if sum.UserID == 0 {
		return nil, httpx.NewError(http.StatusNotFound, "driver not found")
	}
	o, err := s.Overview(ctx, userID)
	if err != nil {
		return nil, err
	}
	return &DriverDetail{DriverSummary: sum, Overview: o}, nil
}

// ReviewDocument approves or rejects one document. Rejecting needs a reason the
// driver will read, and sends the driver back to fix it (an approved driver too).
func (s *Service) ReviewDocument(ctx context.Context, userID uint64, docType string, approve bool, reason string) error {
	t, ok := Lookup(docType)
	if !ok {
		return httpx.NewError(http.StatusNotFound, "unknown document type "+docType)
	}
	reason = strings.TrimSpace(reason)
	if !approve && (len(reason) < 3 || len(reason) > 255) {
		return httpx.NewError(http.StatusBadRequest, "say why it is rejected, so the driver can fix it")
	}
	var newStatus string
	err := s.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		var p profile
		if err := tx.Clauses(clause.Locking{Strength: "UPDATE"}).First(&p, "user_id = ?", userID).Error; err != nil {
			return httpx.NewError(http.StatusNotFound, "driver not found")
		}
		var d Document
		if err := tx.Where("user_id = ? AND doc_type = ?", userID, t.Key).First(&d).Error; err != nil {
			return httpx.NewError(http.StatusNotFound, "the driver has not uploaded "+lowerFirst(t.Title))
		}
		now := s.now()
		if approve {
			return tx.Model(&d).Updates(map[string]any{"status": DocApproved, "reject_reason": "", "reviewed_at": now}).Error
		}
		if err := tx.Model(&d).Updates(map[string]any{"status": DocRejected, "reject_reason": reason, "reviewed_at": now}).Error; err != nil {
			return err
		}
		if p.VerificationStatus == StatusNew {
			return nil // not submitted yet: they'll see it on the document
		}
		newStatus = StatusRejected
		return tx.Model(&p).Updates(map[string]any{
			"verification_status": StatusRejected, "review_note": t.Title + ": " + reason, "verified_at": nil,
		}).Error
	})
	if err == nil && newStatus != "" {
		s.announce(ctx, userID, newStatus, t.Title+": "+reason)
	}
	return err
}

// Approve lets the driver drive. Every required document must be there, valid
// and not rejected; documents still pending are approved with them.
func (s *Service) Approve(ctx context.Context, userID uint64) error {
	err := s.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		var p profile
		if err := tx.Clauses(clause.Locking{Strength: "UPDATE"}).First(&p, "user_id = ?", userID).Error; err != nil {
			return httpx.NewError(http.StatusNotFound, "driver not found")
		}
		if p.VerificationStatus != StatusInReview && p.VerificationStatus != StatusApproved {
			return httpx.NewError(http.StatusConflict, "the driver has not submitted documents for review")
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
				return httpx.NewError(http.StatusConflict, t.Title+" is missing")
			case d == nil:
			case d.Status == DocRejected:
				return httpx.NewError(http.StatusConflict, t.Title+" is rejected")
			case d.ExpiresOn != nil && d.ExpiresOn.Before(today):
				return httpx.NewError(http.StatusConflict, t.Title+" has expired")
			}
		}
		now := s.now()
		if err := tx.Model(&Document{}).Where("user_id = ? AND status = ?", userID, DocPending).
			Updates(map[string]any{"status": DocApproved, "reviewed_at": now}).Error; err != nil {
			return err
		}
		return tx.Model(&p).Updates(map[string]any{
			"verification_status": StatusApproved, "review_note": "", "verified_at": now,
		}).Error
	})
	if err == nil {
		s.announce(ctx, userID, StatusApproved, "")
	}
	return err
}

// Reject stops the driver from driving (or from being approved) with a note they will read.
func (s *Service) Reject(ctx context.Context, userID uint64, note string) error {
	note = strings.TrimSpace(note)
	if len(note) < 3 || len(note) > 255 {
		return httpx.NewError(http.StatusBadRequest, "say why, so the driver knows what to do")
	}
	res := s.db.WithContext(ctx).Model(&profile{}).Where("user_id = ?", userID).Updates(map[string]any{
		"verification_status": StatusRejected, "review_note": note, "verified_at": nil,
	})
	if res.Error != nil {
		return res.Error
	}
	if res.RowsAffected == 0 {
		var n int64
		s.db.WithContext(ctx).Model(&profile{}).Where("user_id = ?", userID).Count(&n)
		if n == 0 {
			return httpx.NewError(http.StatusNotFound, "driver not found")
		}
	}
	s.announce(ctx, userID, StatusRejected, note)
	return nil
}

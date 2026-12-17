package driverdocs

import (
	"errors"
	"io"
	"mime/multipart"
	"net/http"
	"strconv"

	"github.com/go-chi/chi/v5"

	"tazu/backend/internal/modules/auth"
	"tazu/backend/internal/platform/httpx"
)

type Handler struct{ svc *Service }

func NewHandler(svc *Service) *Handler { return &Handler{svc: svc} }

// DriverRoutes mounts under /drivers/me/documents (drivers only).
//
//	GET  /             status and checklist
//	POST /{type}       multipart: front/back or photo files, number, expires_on (YYYY-MM-DD)
//	POST /submit       send for review
//	GET  /files/{id}   one of the driver's own pictures
func (h *Handler) DriverRoutes(r chi.Router) {
	r.Get("/", h.overview)
	r.Post("/submit", h.submit)
	r.Get("/files/{id}", h.file)
	r.Post("/{type}", h.upload)
}

func (h *Handler) overview(w http.ResponseWriter, r *http.Request) {
	o, err := h.svc.Overview(r.Context(), auth.FromContext(r.Context()).UserID)
	if err != nil {
		httpx.Fail(w, err)
		return
	}
	httpx.JSON(w, http.StatusOK, o)
}

func (h *Handler) submit(w http.ResponseWriter, r *http.Request) {
	o, err := h.svc.Submit(r.Context(), auth.FromContext(r.Context()).UserID)
	if err != nil {
		httpx.Fail(w, err)
		return
	}
	httpx.JSON(w, http.StatusOK, o)
}

func (h *Handler) upload(w http.ResponseWriter, r *http.Request) {
	r.Body = http.MaxBytesReader(w, r.Body, 3*MaxFileBytes+(1<<20))
	if err := r.ParseMultipartForm(4 << 20); err != nil {
		var tooBig *http.MaxBytesError
		if errors.As(err, &tooBig) {
			httpx.Error(w, http.StatusRequestEntityTooLarge, "the pictures are too big (8 MB each at most)")
			return
		}
		httpx.Error(w, http.StatusBadRequest, "send the document as multipart/form-data")
		return
	}
	defer r.MultipartForm.RemoveAll()
	in := UploadInput{
		Type:      chi.URLParam(r, "type"),
		Number:    r.FormValue("number"),
		ExpiresOn: r.FormValue("expires_on"),
	}
	var opened []multipart.File
	defer func() {
		for _, f := range opened {
			f.Close()
		}
	}()
	for side, headers := range r.MultipartForm.File {
		if side != SideFront && side != SideBack && side != SidePhoto {
			httpx.Error(w, http.StatusBadRequest, "unknown picture "+side+" (use front, back or photo)")
			return
		}
		if len(headers) != 1 {
			httpx.Error(w, http.StatusBadRequest, "send one "+side+" picture")
			return
		}
		f, err := headers[0].Open()
		if err != nil {
			httpx.Fail(w, err)
			return
		}
		opened = append(opened, f)
		in.Files = append(in.Files, Upload{Side: side, Size: headers[0].Size, Reader: f})
	}
	doc, err := h.svc.Upload(r.Context(), auth.FromContext(r.Context()).UserID, in)
	if err != nil {
		httpx.Fail(w, err)
		return
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"document": doc})
}

func (h *Handler) file(w http.ResponseWriter, r *http.Request) {
	serveFile(w, r, h.svc, auth.FromContext(r.Context()).UserID)
}

// serveFile streams a document picture. ownerID 0 is the admin (any driver's file).
func serveFile(w http.ResponseWriter, r *http.Request, svc *Service, ownerID uint64) {
	id, err := strconv.ParseUint(chi.URLParam(r, "id"), 10, 64)
	if err != nil {
		httpx.Error(w, http.StatusBadRequest, "bad file id")
		return
	}
	rc, f, err := svc.OpenFile(r.Context(), ownerID, id)
	if err != nil {
		httpx.Fail(w, err)
		return
	}
	defer rc.Close()
	w.Header().Set("Content-Type", f.ContentType)
	w.Header().Set("Content-Length", strconv.FormatInt(f.SizeBytes, 10))
	w.Header().Set("Cache-Control", "private, max-age=300")
	w.Header().Set("X-Content-Type-Options", "nosniff")
	w.Header().Set("Content-Disposition", "inline")
	_, _ = io.Copy(w, rc)
}

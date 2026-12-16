package location

import (
	"context"
	"encoding/json"
	"log/slog"
	"net/http"

	"github.com/go-chi/chi/v5"

	"tazu/backend/internal/modules/auth"
	"tazu/backend/internal/platform/geo"
	"tazu/backend/internal/platform/httpx"
	"tazu/backend/internal/platform/realtime"
)

// VehicleLookup returns the driver's registered vehicle type.
type VehicleLookup func(ctx context.Context, driverID uint64) (string, error)

type Handler struct {
	svc     *Service
	vehicle VehicleLookup
}

func NewHandler(svc *Service, vehicle VehicleLookup) *Handler {
	return &Handler{svc: svc, vehicle: vehicle}
}

// Routes mounts under /drivers/me (driver role).
func (h *Handler) Routes(r chi.Router) {
	r.Post("/online", h.online)
	r.Post("/offline", h.offline)
	r.Post("/location", h.update)
}

type positionBody struct {
	Lat     float64 `json:"lat"`
	Lng     float64 `json:"lng"`
	Heading float64 `json:"heading"`
}

func (h *Handler) online(w http.ResponseWriter, r *http.Request) {
	var b positionBody
	if err := httpx.Decode(r, &b); err != nil || !(geo.Point{Lat: b.Lat, Lng: b.Lng}).Valid() {
		httpx.Error(w, http.StatusBadRequest, "valid lat and lng are required")
		return
	}
	c := auth.FromContext(r.Context())
	vehicle, err := h.vehicle(r.Context(), c.UserID)
	if err != nil {
		httpx.Fail(w, err)
		return
	}
	if err := h.svc.GoOnline(r.Context(), c.UserID, vehicle, geo.Point{Lat: b.Lat, Lng: b.Lng}); err != nil {
		httpx.Fail(w, err)
		return
	}
	httpx.JSON(w, http.StatusOK, map[string]string{"status": StatusOnline, "vehicle": vehicle})
}

func (h *Handler) offline(w http.ResponseWriter, r *http.Request) {
	if err := h.svc.GoOffline(r.Context(), auth.FromContext(r.Context()).UserID); err != nil {
		httpx.Fail(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// update is the HTTP fallback; the driver app normally streams over WebSocket.
func (h *Handler) update(w http.ResponseWriter, r *http.Request) {
	var b positionBody
	if err := httpx.Decode(r, &b); err != nil || !(geo.Point{Lat: b.Lat, Lng: b.Lng}).Valid() {
		httpx.Error(w, http.StatusBadRequest, "valid lat and lng are required")
		return
	}
	if err := h.svc.Update(r.Context(), auth.FromContext(r.Context()).UserID, geo.Point{Lat: b.Lat, Lng: b.Lng}, b.Heading); err != nil {
		httpx.Fail(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// HandleWS is registered on the hub for "driver.location" events.
func (h *Handler) HandleWS(ctx context.Context, userID uint64, role string, ev realtime.Event) {
	if role != "driver" {
		return
	}
	var b positionBody
	if err := json.Unmarshal(ev.Data, &b); err != nil {
		return
	}
	p := geo.Point{Lat: b.Lat, Lng: b.Lng}
	if !p.Valid() {
		return
	}
	if err := h.svc.Update(ctx, userID, p, b.Heading); err != nil && err != ErrOffline {
		slog.Warn("ws location update failed", "driver", userID, "err", err)
	}
}

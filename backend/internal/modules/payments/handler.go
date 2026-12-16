package payments

import (
	"net/http"

	"github.com/go-chi/chi/v5"

	"tazu/backend/internal/platform/httpx"
)

// RideAccess reports whether the caller may see a ride (owned by the rides module).
type RideAccess func(r *http.Request, rideID uint64) error

type Handler struct {
	svc    *Service
	access RideAccess
}

func NewHandler(svc *Service, access RideAccess) *Handler { return &Handler{svc: svc, access: access} }

// Routes mounts under /payments (authenticated).
func (h *Handler) Routes(r chi.Router) {
	r.Get("/rides/{rideID}", h.forRide)
	// TODO: POST /rides/{rideID}/checkout and a gateway webhook for card and wallet payments.
}

func (h *Handler) forRide(w http.ResponseWriter, r *http.Request) {
	id, err := httpx.IDParam(r, "rideID")
	if err != nil {
		httpx.Error(w, http.StatusBadRequest, "invalid ride id")
		return
	}
	if err := h.access(r, id); err != nil {
		httpx.Fail(w, err)
		return
	}
	p, err := h.svc.ForRide(r.Context(), id)
	if err != nil {
		httpx.Fail(w, err)
		return
	}
	httpx.JSON(w, http.StatusOK, p)
}

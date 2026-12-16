package payments

import (
	"net/http"

	"github.com/go-chi/chi/v5"

	"tazu/backend/internal/platform/httpx"
)

// JoinAccess reports whether the caller may see a join request (owned by the trips module).
type JoinAccess func(r *http.Request, joinID uint64) error

type Handler struct {
	svc    *Service
	access JoinAccess
}

func NewHandler(svc *Service, access JoinAccess) *Handler { return &Handler{svc: svc, access: access} }

// Routes mounts under /payments (authenticated).
func (h *Handler) Routes(r chi.Router) {
	r.Get("/joins/{joinID}", h.forJoin)
	// TODO: card and wallet payments (bKash, Nagad) with a gateway webhook.
}

func (h *Handler) forJoin(w http.ResponseWriter, r *http.Request) {
	id, err := httpx.IDParam(r, "joinID")
	if err != nil {
		httpx.Error(w, http.StatusBadRequest, "invalid join request id")
		return
	}
	if err := h.access(r, id); err != nil {
		httpx.Fail(w, err)
		return
	}
	p, err := h.svc.ForJoin(r.Context(), id)
	if err != nil {
		httpx.Fail(w, err)
		return
	}
	httpx.JSON(w, http.StatusOK, p)
}

package rides

import (
	"net/http"
	"strconv"

	"github.com/go-chi/chi/v5"

	"tazu/backend/internal/modules/auth"
	"tazu/backend/internal/platform/httpx"
)

type Handler struct{ svc *Service }

func NewHandler(svc *Service) *Handler { return &Handler{svc: svc} }

// Routes mounts under /rides (authenticated).
func (h *Handler) Routes(r chi.Router) {
	rider := auth.RequireRole("rider")
	driver := auth.RequireRole("driver")

	r.With(rider).Post("/estimate", h.estimate)
	r.With(rider).Post("/", h.request)
	r.Get("/active", h.active)
	r.Get("/", h.history)
	r.Get("/{id}", h.get)
	r.Post("/{id}/cancel", h.cancel)
	r.With(driver).Post("/{id}/accept", h.accept)
	r.With(driver).Post("/{id}/start", h.start)
	r.With(driver).Post("/{id}/complete", h.complete)
}

func (h *Handler) estimate(w http.ResponseWriter, r *http.Request) {
	var in RequestInput
	if err := httpx.Decode(r, &in); err != nil {
		httpx.Error(w, http.StatusBadRequest, err.Error())
		return
	}
	est, err := h.svc.Estimate(in)
	if err != nil {
		httpx.Fail(w, err)
		return
	}
	httpx.JSON(w, http.StatusOK, est)
}

func (h *Handler) request(w http.ResponseWriter, r *http.Request) {
	var in RequestInput
	if err := httpx.Decode(r, &in); err != nil {
		httpx.Error(w, http.StatusBadRequest, err.Error())
		return
	}
	ride, notified, err := h.svc.Request(r.Context(), auth.FromContext(r.Context()).UserID, in)
	if err != nil {
		httpx.Fail(w, err)
		return
	}
	httpx.JSON(w, http.StatusCreated, map[string]any{"ride": ride, "drivers_notified": notified})
}

func (h *Handler) active(w http.ResponseWriter, r *http.Request) {
	c := auth.FromContext(r.Context())
	ride, err := h.svc.Active(r.Context(), c.UserID, c.Role)
	if err != nil {
		httpx.Fail(w, err)
		return
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"ride": ride})
}

func (h *Handler) history(w http.ResponseWriter, r *http.Request) {
	c := auth.FromContext(r.Context())
	limit, _ := strconv.Atoi(r.URL.Query().Get("limit"))
	if limit <= 0 || limit > 100 {
		limit = 20
	}
	out, err := h.svc.History(r.Context(), c.UserID, c.Role, limit)
	if err != nil {
		httpx.Fail(w, err)
		return
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"rides": out})
}

func (h *Handler) get(w http.ResponseWriter, r *http.Request) {
	h.withID(w, r, func(c auth.Claims, id uint64) (*Ride, error) {
		return h.svc.Get(r.Context(), c.UserID, c.Role, id)
	})
}

func (h *Handler) accept(w http.ResponseWriter, r *http.Request) {
	h.withID(w, r, func(c auth.Claims, id uint64) (*Ride, error) { return h.svc.Accept(r.Context(), c.UserID, id) })
}

func (h *Handler) start(w http.ResponseWriter, r *http.Request) {
	h.withID(w, r, func(c auth.Claims, id uint64) (*Ride, error) { return h.svc.Start(r.Context(), c.UserID, id) })
}

func (h *Handler) complete(w http.ResponseWriter, r *http.Request) {
	h.withID(w, r, func(c auth.Claims, id uint64) (*Ride, error) { return h.svc.Complete(r.Context(), c.UserID, id) })
}

func (h *Handler) cancel(w http.ResponseWriter, r *http.Request) {
	var body struct {
		Reason string `json:"reason"`
	}
	_ = httpx.Decode(r, &body) // body is optional
	h.withID(w, r, func(c auth.Claims, id uint64) (*Ride, error) {
		return h.svc.Cancel(r.Context(), c.UserID, c.Role, id, body.Reason)
	})
}

func (h *Handler) withID(w http.ResponseWriter, r *http.Request, fn func(auth.Claims, uint64) (*Ride, error)) {
	id, err := httpx.IDParam(r, "id")
	if err != nil {
		httpx.Error(w, http.StatusBadRequest, "invalid ride id")
		return
	}
	ride, err := fn(auth.FromContext(r.Context()), id)
	if err != nil {
		httpx.Fail(w, err)
		return
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"ride": ride})
}

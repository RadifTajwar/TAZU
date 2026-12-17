package users

import (
	"context"
	"net/http"

	"github.com/go-chi/chi/v5"

	"tazu/backend/internal/modules/auth"
	"tazu/backend/internal/platform/httpx"
)

type Handler struct {
	repo *Repository
	// OnVehicleChanged runs when a driver switches to another vehicle (its papers must be checked again).
	OnVehicleChanged func(ctx context.Context, userID uint64) error
}

func NewHandler(repo *Repository) *Handler { return &Handler{repo: repo} }

// Routes mounts under /users (authenticated).
func (h *Handler) Routes(r chi.Router) {
	r.Get("/me", h.me)
	r.Patch("/me", h.updateMe)
	r.Put("/me/fcm-token", h.setFCMToken)
	r.With(auth.RequireRole(RoleDriver)).Put("/me/vehicle", h.updateVehicle)
}

type meResponse struct {
	User   *User          `json:"user"`
	Driver *DriverProfile `json:"driver,omitempty"`
}

func (h *Handler) me(w http.ResponseWriter, r *http.Request) {
	c := auth.FromContext(r.Context())
	u, err := h.repo.ByID(r.Context(), c.UserID)
	if err != nil {
		httpx.Error(w, http.StatusNotFound, err.Error())
		return
	}
	resp := meResponse{User: u}
	if u.Role == RoleDriver {
		resp.Driver, _ = h.repo.DriverProfile(r.Context(), u.ID)
	}
	httpx.JSON(w, http.StatusOK, resp)
}

func (h *Handler) updateMe(w http.ResponseWriter, r *http.Request) {
	var body struct {
		Name string `json:"name"`
	}
	if err := httpx.Decode(r, &body); err != nil || body.Name == "" {
		httpx.Error(w, http.StatusBadRequest, "name is required")
		return
	}
	c := auth.FromContext(r.Context())
	if err := h.repo.UpdateProfile(r.Context(), c.UserID, body.Name); err != nil {
		httpx.Fail(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func (h *Handler) setFCMToken(w http.ResponseWriter, r *http.Request) {
	var body struct {
		Token string `json:"token"`
	}
	if err := httpx.Decode(r, &body); err != nil || body.Token == "" {
		httpx.Error(w, http.StatusBadRequest, "token is required")
		return
	}
	c := auth.FromContext(r.Context())
	if err := h.repo.SetFCMToken(r.Context(), c.UserID, body.Token); err != nil {
		httpx.Fail(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func (h *Handler) updateVehicle(w http.ResponseWriter, r *http.Request) {
	var body struct {
		VehicleType  string `json:"vehicle_type"`
		VehicleModel string `json:"vehicle_model"`
		VehiclePlate string `json:"vehicle_plate"`
	}
	if err := httpx.Decode(r, &body); err != nil {
		httpx.Error(w, http.StatusBadRequest, err.Error())
		return
	}
	if msg := auth.ValidateVehicle(body.VehicleType, body.VehicleModel, body.VehiclePlate); msg != "" {
		httpx.Error(w, http.StatusBadRequest, msg)
		return
	}
	c := auth.FromContext(r.Context())
	changed, err := h.repo.UpdateVehicle(r.Context(), c.UserID, body.VehicleType, body.VehicleModel, body.VehiclePlate)
	if err != nil {
		httpx.Fail(w, err)
		return
	}
	if changed && h.OnVehicleChanged != nil {
		if err := h.OnVehicleChanged(r.Context(), c.UserID); err != nil {
			httpx.Fail(w, err)
			return
		}
	}
	w.WriteHeader(http.StatusNoContent)
}

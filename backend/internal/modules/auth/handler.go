package auth

import (
	"net/http"
	"regexp"

	"github.com/go-chi/chi/v5"

	"tazu/backend/internal/platform/httpx"
)

var phoneRe = regexp.MustCompile(`^\+?[0-9]{8,15}$`)

type Handler struct{ svc *Service }

func NewHandler(svc *Service) *Handler { return &Handler{svc: svc} }

// Routes mounts under /auth (public).
func (h *Handler) Routes(r chi.Router) {
	r.Post("/otp/request", h.requestOTP)
	r.Post("/otp/verify", h.verifyOTP)
}

type otpRequest struct {
	Phone string `json:"phone"`
	Role  string `json:"role"` // "rider" or "driver": each app logs in with its own role
}

func (b otpRequest) valid() bool {
	return phoneRe.MatchString(b.Phone) && (b.Role == "rider" || b.Role == "driver")
}

func (h *Handler) requestOTP(w http.ResponseWriter, r *http.Request) {
	var body otpRequest
	if err := httpx.Decode(r, &body); err != nil || !body.valid() {
		httpx.Error(w, http.StatusBadRequest, "phone and role (rider|driver) are required")
		return
	}
	if err := h.svc.RequestOTP(r.Context(), body.Phone, body.Role); err != nil {
		httpx.Fail(w, err)
		return
	}
	w.WriteHeader(http.StatusAccepted)
}

func (h *Handler) verifyOTP(w http.ResponseWriter, r *http.Request) {
	var body struct {
		otpRequest
		Code string `json:"code"`
	}
	if err := httpx.Decode(r, &body); err != nil || !body.valid() || body.Code == "" {
		httpx.Error(w, http.StatusBadRequest, "phone, role and code are required")
		return
	}
	tok, id, err := h.svc.VerifyOTP(r.Context(), body.Phone, body.Role, body.Code)
	if err != nil {
		httpx.Fail(w, err)
		return
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"token": tok, "user_id": id, "role": body.Role})
}

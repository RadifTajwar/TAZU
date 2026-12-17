package auth

import (
	"net/http"
	"regexp"
	"strings"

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
	r.Post("/register", h.register)
}

type otpRequest struct {
	Phone string `json:"phone"`
	Role  string `json:"role"` // "rider" or "driver": each app signs in with its own role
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
	res, err := h.svc.VerifyOTP(r.Context(), body.Phone, body.Role, body.Code)
	if err != nil {
		httpx.Fail(w, err)
		return
	}
	httpx.JSON(w, http.StatusOK, res)
}

func (h *Handler) register(w http.ResponseWriter, r *http.Request) {
	var body struct {
		RegistrationToken string `json:"registration_token"`
		Name              string `json:"name"`
		VehicleType       string `json:"vehicle_type"`
		VehicleModel      string `json:"vehicle_model"`
		VehiclePlate      string `json:"vehicle_plate"`
	}
	if err := httpx.Decode(r, &body); err != nil {
		httpx.Error(w, http.StatusBadRequest, err.Error())
		return
	}
	in := Registration{
		Name:         strings.TrimSpace(body.Name),
		VehicleType:  body.VehicleType,
		VehicleModel: strings.TrimSpace(body.VehicleModel),
		VehiclePlate: strings.TrimSpace(body.VehiclePlate),
	}
	if body.RegistrationToken == "" || len(in.Name) < 2 || len(in.Name) > 100 {
		httpx.Error(w, http.StatusBadRequest, "registration_token and your full name are required")
		return
	}
	// The role is inside the token; vehicle fields are checked there for drivers.
	res, err := h.svc.Register(r.Context(), body.RegistrationToken, in)
	if err != nil {
		httpx.Fail(w, err)
		return
	}
	httpx.JSON(w, http.StatusCreated, res)
}

// ValidateVehicle returns a message describing what is wrong, or "" when the vehicle is valid.
func ValidateVehicle(vehicleType, model, plate string) string {
	switch {
	case vehicleType != "bike" && vehicleType != "car":
		return "vehicle_type must be bike or car"
	case strings.TrimSpace(model) == "" || len(model) > 60:
		return "vehicle_model is required (e.g. Honda CB Hornet)"
	case strings.TrimSpace(plate) == "" || len(plate) > 30:
		return "vehicle_plate is required (e.g. DHAKA METRO-HA 12-3456)"
	}
	return ""
}

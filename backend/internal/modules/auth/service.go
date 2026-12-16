// Package auth handles phone + OTP sign-in, registration, JWT issuing and request authentication.
//
// Flow: request a code, verify it. A registered user gets an access token. A new
// user gets a short-lived registration token instead and must call Register
// with their name (and, for drivers, their vehicle) before they can use the app.
package auth

import (
	"context"
	"crypto/rand"
	"errors"
	"fmt"
	"log/slog"
	"math/big"
	"net/http"
	"strconv"
	"time"

	"github.com/golang-jwt/jwt/v5"
	"github.com/redis/go-redis/v9"

	"tazu/backend/internal/platform/httpx"
)

// RegistrationTTL is how long a new user has to finish sign-up after verifying their phone.
const RegistrationTTL = 30 * time.Minute

const purposeRegister = "register"

var ErrAlreadyRegistered = httpx.NewError(http.StatusConflict, "this phone number is already registered, sign in instead")

// Registration is what a new user submits to create their account.
type Registration struct {
	Phone        string
	Role         string
	Name         string
	VehicleType  string // drivers only: bike or car
	VehicleModel string // drivers only, e.g. "Honda CB Hornet"
	VehiclePlate string // drivers only
}

// UserStore is the slice of the users module that auth needs.
type UserStore interface {
	// FindRegistered returns the id of the registered account for phone+role, or 0 if there is none.
	FindRegistered(ctx context.Context, phone, role string) (uint64, error)
	Register(ctx context.Context, in Registration) (uint64, error)
}

// SMSSender delivers OTP codes. Swap the log sender for a real SMS gateway.
type SMSSender interface {
	Send(ctx context.Context, phone, message string) error
}

type LogSMSSender struct{}

func (LogSMSSender) Send(_ context.Context, phone, msg string) error {
	slog.Info("sms (dev, not sent)", "phone", phone, "message", msg)
	return nil
}

type Service struct {
	rdb     *redis.Client
	users   UserStore
	sms     SMSSender
	secret  []byte
	ttl     time.Duration
	otpTTL  time.Duration
	devCode string
}

func NewService(rdb *redis.Client, users UserStore, sms SMSSender, secret string, ttl, otpTTL time.Duration, devCode string) *Service {
	return &Service{rdb: rdb, users: users, sms: sms, secret: []byte(secret), ttl: ttl, otpTTL: otpTTL, devCode: devCode}
}

func otpKey(phone, role string) string { return "otp:" + role + ":" + phone }

// RequestOTP generates a 6-digit code, stores it in Redis and sends it by SMS.
func (s *Service) RequestOTP(ctx context.Context, phone, role string) error {
	code := s.devCode
	if code == "" {
		n, err := rand.Int(rand.Reader, big.NewInt(1_000_000))
		if err != nil {
			return err
		}
		code = fmt.Sprintf("%06d", n.Int64())
	}
	if err := s.rdb.Set(ctx, otpKey(phone, role), code, s.otpTTL).Err(); err != nil {
		return err
	}
	return s.sms.Send(ctx, phone, "Your TAZU code is "+code)
}

// VerifyResult is either a signed-in user (Token) or a new user who must register (RegistrationToken).
type VerifyResult struct {
	Registered        bool   `json:"registered"`
	Token             string `json:"token,omitempty"`
	UserID            uint64 `json:"user_id,omitempty"`
	RegistrationToken string `json:"registration_token,omitempty"`
	Role              string `json:"role"`
}

// VerifyOTP checks the code. Registered users get an access token; new users a registration token.
func (s *Service) VerifyOTP(ctx context.Context, phone, role, code string) (*VerifyResult, error) {
	stored, err := s.rdb.Get(ctx, otpKey(phone, role)).Result()
	if errors.Is(err, redis.Nil) || (err == nil && stored != code) {
		return nil, httpx.NewError(http.StatusUnauthorized, "invalid or expired code")
	}
	if err != nil {
		return nil, err
	}
	s.rdb.Del(ctx, otpKey(phone, role))

	id, err := s.users.FindRegistered(ctx, phone, role)
	if err != nil {
		return nil, err
	}
	if id == 0 {
		reg, err := s.sign(jwt.MapClaims{"purpose": purposeRegister, "phone": phone, "role": role}, RegistrationTTL)
		return &VerifyResult{RegistrationToken: reg, Role: role}, err
	}
	tok, err := s.IssueToken(id, role)
	return &VerifyResult{Registered: true, Token: tok, UserID: id, Role: role}, err
}

// Register creates the account for a phone number verified by VerifyOTP and signs the user in.
func (s *Service) Register(ctx context.Context, registrationToken string, in Registration) (*VerifyResult, error) {
	mc, err := s.parse(registrationToken)
	if err != nil || mc["purpose"] != purposeRegister {
		return nil, httpx.NewError(http.StatusUnauthorized, "registration expired, verify your phone again")
	}
	in.Phone, _ = mc["phone"].(string)
	in.Role, _ = mc["role"].(string)
	if in.Role == "driver" {
		if msg := ValidateVehicle(in.VehicleType, in.VehicleModel, in.VehiclePlate); msg != "" {
			return nil, httpx.NewError(http.StatusBadRequest, msg)
		}
	} else {
		in.VehicleType, in.VehicleModel, in.VehiclePlate = "", "", ""
	}
	id, err := s.users.Register(ctx, in)
	if err != nil {
		return nil, err
	}
	tok, err := s.IssueToken(id, in.Role)
	return &VerifyResult{Registered: true, Token: tok, UserID: id, Role: in.Role}, err
}

func (s *Service) IssueToken(userID uint64, role string) (string, error) {
	return s.sign(jwt.MapClaims{"sub": strconv.FormatUint(userID, 10), "role": role}, s.ttl)
}

func (s *Service) sign(claims jwt.MapClaims, ttl time.Duration) (string, error) {
	now := time.Now()
	claims["iat"] = now.Unix()
	claims["exp"] = now.Add(ttl).Unix()
	return jwt.NewWithClaims(jwt.SigningMethodHS256, claims).SignedString(s.secret)
}

func (s *Service) parse(raw string) (jwt.MapClaims, error) {
	t, err := jwt.Parse(raw, func(*jwt.Token) (any, error) { return s.secret, nil },
		jwt.WithValidMethods([]string{jwt.SigningMethodHS256.Alg()}))
	if err != nil {
		return nil, err
	}
	mc, ok := t.Claims.(jwt.MapClaims)
	if !ok {
		return nil, errors.New("bad claims")
	}
	return mc, nil
}

// ParseToken validates an access token. Registration tokens are rejected.
func (s *Service) ParseToken(raw string) (Claims, error) {
	mc, err := s.parse(raw)
	if err != nil {
		return Claims{}, err
	}
	if _, ok := mc["purpose"]; ok {
		return Claims{}, errors.New("not an access token")
	}
	sub, _ := mc["sub"].(string)
	id, err := strconv.ParseUint(sub, 10, 64)
	if err != nil {
		return Claims{}, errors.New("bad subject")
	}
	role, _ := mc["role"].(string)
	return Claims{UserID: id, Role: role}, nil
}

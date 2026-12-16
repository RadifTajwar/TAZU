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

// UserStore is the slice of the users module that auth needs.
type UserStore interface {
	FindOrCreateID(ctx context.Context, phone, role string) (uint64, error)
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

// VerifyOTP checks the code and returns a JWT for the (possibly new) user.
func (s *Service) VerifyOTP(ctx context.Context, phone, role, code string) (string, uint64, error) {
	stored, err := s.rdb.Get(ctx, otpKey(phone, role)).Result()
	if errors.Is(err, redis.Nil) || (err == nil && stored != code) {
		return "", 0, httpx.NewError(http.StatusUnauthorized, "invalid or expired code")
	}
	if err != nil {
		return "", 0, err
	}
	s.rdb.Del(ctx, otpKey(phone, role))

	id, err := s.users.FindOrCreateID(ctx, phone, role)
	if err != nil {
		return "", 0, err
	}
	tok, err := s.IssueToken(id, role)
	return tok, id, err
}

func (s *Service) IssueToken(userID uint64, role string) (string, error) {
	now := time.Now()
	t := jwt.NewWithClaims(jwt.SigningMethodHS256, jwt.MapClaims{
		"sub":  strconv.FormatUint(userID, 10),
		"role": role,
		"iat":  now.Unix(),
		"exp":  now.Add(s.ttl).Unix(),
	})
	return t.SignedString(s.secret)
}

func (s *Service) ParseToken(raw string) (Claims, error) {
	t, err := jwt.Parse(raw, func(*jwt.Token) (any, error) { return s.secret, nil },
		jwt.WithValidMethods([]string{jwt.SigningMethodHS256.Alg()}))
	if err != nil {
		return Claims{}, err
	}
	mc, ok := t.Claims.(jwt.MapClaims)
	if !ok {
		return Claims{}, errors.New("bad claims")
	}
	sub, _ := mc["sub"].(string)
	id, err := strconv.ParseUint(sub, 10, 64)
	if err != nil {
		return Claims{}, errors.New("bad subject")
	}
	role, _ := mc["role"].(string)
	return Claims{UserID: id, Role: role}, nil
}

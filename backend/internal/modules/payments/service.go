package payments

import (
	"context"
	"errors"
	"math"
	"net/http"

	"gorm.io/gorm"

	"tazu/backend/internal/platform/httpx"
)

type Service struct {
	db        *gorm.DB
	currency  string
	perKmUnit int64 // whole currency units per km, e.g. 22 BDT
}

// NewService prices rides at farePerKm whole currency units per km.
func NewService(db *gorm.DB, currency string, farePerKm int64) *Service {
	return &Service{db: db, currency: currency, perKmUnit: farePerKm}
}

func (s *Service) Currency() string { return s.currency }

// FarePerKm is the rate in minor units (2200 = 22.00 BDT per km).
func (s *Service) FarePerKm() int64 { return s.perKmUnit * 100 }

// Estimate is the suggested bid for distanceMeters: the per-km rate times the
// distance, rounded up to a whole currency unit (minor units, never below one unit).
func (s *Service) Estimate(distanceMeters float64) int64 {
	minor := math.Ceil(float64(s.FarePerKm()) * distanceMeters / 1000)
	units := int64(math.Ceil(minor / 100))
	if units < 1 {
		units = 1
	}
	return units * 100
}

// RecordCash stores a paid cash payment once a rider is dropped off. Card and
// wallet methods would create a pending payment and confirm it from a gateway webhook.
func (s *Service) RecordCash(ctx context.Context, joinRequestID uint64, amount int64) (*Payment, error) {
	p := Payment{JoinRequestID: joinRequestID, Amount: amount, Currency: s.currency, Method: "cash", Status: "paid"}
	return &p, s.db.WithContext(ctx).Create(&p).Error
}

func (s *Service) ForJoin(ctx context.Context, joinRequestID uint64) (*Payment, error) {
	var p Payment
	err := s.db.WithContext(ctx).First(&p, "join_request_id = ?", joinRequestID).Error
	if errors.Is(err, gorm.ErrRecordNotFound) {
		return nil, httpx.NewError(http.StatusNotFound, "no payment yet")
	}
	return &p, err
}

package payments

import (
	"context"
	"errors"
	"net/http"

	"gorm.io/gorm"

	"tazu/backend/internal/platform/httpx"
)

type Service struct {
	db       *gorm.DB
	currency string
}

func NewService(db *gorm.DB, currency string) *Service {
	return &Service{db: db, currency: currency}
}

func (s *Service) Currency() string { return s.currency }

// Estimate returns a fare in minor units, rounded up to a whole currency unit.
func (s *Service) Estimate(vehicle string, distanceMeters float64) (int64, error) {
	t, ok := Tariffs[vehicle]
	if !ok {
		return 0, httpx.NewError(http.StatusBadRequest, "unknown vehicle type "+vehicle)
	}
	fare := t.Base + int64(float64(t.PerKm)*distanceMeters/1000)
	if fare < t.Minimum {
		fare = t.Minimum
	}
	return (fare + 99) / 100 * 100, nil
}

// RecordCash stores a paid cash payment for a completed ride. Card and wallet
// methods would create a pending payment here and confirm it from a gateway webhook.
func (s *Service) RecordCash(ctx context.Context, rideID uint64, amount int64) (*Payment, error) {
	p := Payment{RideID: rideID, Amount: amount, Currency: s.currency, Method: "cash", Status: "paid"}
	return &p, s.db.WithContext(ctx).Create(&p).Error
}

func (s *Service) ForRide(ctx context.Context, rideID uint64) (*Payment, error) {
	var p Payment
	err := s.db.WithContext(ctx).First(&p, "ride_id = ?", rideID).Error
	if errors.Is(err, gorm.ErrRecordNotFound) {
		return nil, httpx.NewError(http.StatusNotFound, "no payment for this ride")
	}
	return &p, err
}

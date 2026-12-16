package rides

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"strconv"
	"time"

	"github.com/redis/go-redis/v9"
	"gorm.io/gorm"

	"tazu/backend/internal/modules/location"
	"tazu/backend/internal/modules/matching"
	"tazu/backend/internal/modules/notifications"
	"tazu/backend/internal/modules/payments"
	"tazu/backend/internal/platform/geo"
	"tazu/backend/internal/platform/httpx"
	"tazu/backend/internal/platform/realtime"
)

var (
	errNotFound    = httpx.NewError(http.StatusNotFound, "ride not found")
	errStateChange = httpx.NewError(http.StatusConflict, "ride is not in a state that allows this")
)

type Service struct {
	db       *gorm.DB
	rdb      *redis.Client
	loc      *location.Service
	matcher  *matching.Service
	payments *payments.Service
	notify   *notifications.Service
	hub      *realtime.Hub
}

func NewService(db *gorm.DB, rdb *redis.Client, loc *location.Service, m *matching.Service,
	p *payments.Service, n *notifications.Service, hub *realtime.Hub) *Service {
	return &Service{db: db, rdb: rdb, loc: loc, matcher: m, payments: p, notify: n, hub: hub}
}

type RequestInput struct {
	VehicleType    string    `json:"vehicle_type"`
	Pickup         geo.Point `json:"pickup"`
	PickupAddress  string    `json:"pickup_address"`
	Dropoff        geo.Point `json:"dropoff"`
	DropoffAddress string    `json:"dropoff_address"`
}

type Estimate struct {
	VehicleType    string `json:"vehicle_type"`
	DistanceMeters uint32 `json:"distance_meters"`
	Fare           int64  `json:"fare"`
	Currency       string `json:"currency"`
}

func (s *Service) Estimate(in RequestInput) (*Estimate, error) {
	if !in.Pickup.Valid() || !in.Dropoff.Valid() {
		return nil, httpx.NewError(http.StatusBadRequest, "valid pickup and dropoff are required")
	}
	d := geo.DistanceMeters(in.Pickup, in.Dropoff)
	fare, err := s.payments.Estimate(in.VehicleType, d)
	if err != nil {
		return nil, err
	}
	return &Estimate{VehicleType: in.VehicleType, DistanceMeters: uint32(d), Fare: fare, Currency: s.payments.Currency()}, nil
}

// Request creates a ride and offers it to the nearest free drivers.
func (s *Service) Request(ctx context.Context, riderID uint64, in RequestInput) (*Ride, int, error) {
	est, err := s.Estimate(in)
	if err != nil {
		return nil, 0, err
	}
	if r, _ := s.Active(ctx, riderID, "rider"); r != nil {
		return nil, 0, httpx.NewError(http.StatusConflict, fmt.Sprintf("ride %d is still active", r.ID))
	}
	ride := &Ride{
		RiderID: riderID, Status: StatusRequested, VehicleType: in.VehicleType,
		PickupLat: in.Pickup.Lat, PickupLng: in.Pickup.Lng, PickupAddress: in.PickupAddress,
		DropoffLat: in.Dropoff.Lat, DropoffLng: in.Dropoff.Lng, DropoffAddress: in.DropoffAddress,
		DistanceMeters: est.DistanceMeters, EstimatedFare: est.Fare, Currency: est.Currency,
	}
	if err := s.db.WithContext(ctx).Create(ride).Error; err != nil {
		return nil, 0, err
	}

	candidates, err := s.matcher.Nearby(ctx, in.VehicleType, in.Pickup)
	if err != nil {
		slog.Error("matching failed", "ride", ride.ID, "err", err)
	}
	offerKey := offersKey(ride.ID)
	for _, c := range candidates {
		s.rdb.SAdd(ctx, offerKey, c.DriverID)
		s.hub.SendToUser(c.DriverID, realtime.NewEvent("ride.offer", map[string]any{
			"ride": ride, "distance_to_pickup_km": c.DistanceKm,
		}))
		s.notify.Notify(ctx, c.DriverID, notifications.Message{
			Title: "New ride request",
			Body:  fmt.Sprintf("Pickup %.1f km away: %s", c.DistanceKm, in.PickupAddress),
			Data:  map[string]string{"type": "ride.offer", "ride_id": strconv.FormatUint(ride.ID, 10)},
		})
	}
	s.rdb.Expire(ctx, offerKey, 30*time.Minute)
	// TODO: expire unaccepted requests (e.g. a delayed job that cancels after N minutes)
	// and widen the search radius when nobody accepts.
	return ride, len(candidates), nil
}

func offersKey(rideID uint64) string { return "ride:" + strconv.FormatUint(rideID, 10) + ":offers" }

// Accept assigns the ride to the first driver who claims it.
func (s *Service) Accept(ctx context.Context, driverID, rideID uint64) (*Ride, error) {
	ride, err := s.byID(ctx, rideID)
	if err != nil {
		return nil, err
	}
	now := time.Now()
	err = s.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		res := tx.Model(&Ride{}).Where("id = ? AND status = ?", rideID, StatusRequested).
			Updates(map[string]any{"driver_id": driverID, "status": StatusAccepted, "accepted_at": now})
		if res.Error != nil {
			return res.Error
		}
		if res.RowsAffected == 0 {
			return httpx.NewError(http.StatusConflict, "ride is no longer available")
		}
		// Claim the driver in Redis inside the transaction so a failure rolls the ride back.
		return s.loc.SetBusy(ctx, driverID, rideID, ride.RiderID)
	})
	if err != nil {
		return nil, err
	}
	ride, err = s.byID(ctx, rideID)
	if err != nil {
		return nil, err
	}

	// Withdraw the offer from every other driver who received it.
	if ids, err := s.rdb.SMembers(ctx, offersKey(rideID)).Result(); err == nil {
		for _, raw := range ids {
			if id, _ := strconv.ParseUint(raw, 10, 64); id != 0 && id != driverID {
				s.hub.SendToUser(id, realtime.NewEvent("ride.offer_closed", map[string]uint64{"ride_id": rideID}))
			}
		}
	}
	s.rdb.Del(ctx, offersKey(rideID))

	s.publish(ctx, ride, "Driver on the way", "Your driver accepted the ride.")
	return ride, nil
}

func (s *Service) Start(ctx context.Context, driverID, rideID uint64) (*Ride, error) {
	return s.driverTransition(ctx, driverID, rideID, StatusAccepted, StatusInProgress,
		map[string]any{"started_at": time.Now()}, "Ride started", "Enjoy your trip.")
}

// Complete ends the trip, records a cash payment and frees the driver.
func (s *Service) Complete(ctx context.Context, driverID, rideID uint64) (*Ride, error) {
	ride, err := s.byID(ctx, rideID)
	if err != nil {
		return nil, err
	}
	// TODO: recompute from the actual GPS trace / route instead of the estimate.
	fare := ride.EstimatedFare
	ride, err = s.driverTransition(ctx, driverID, rideID, StatusInProgress, StatusCompleted,
		map[string]any{"completed_at": time.Now(), "final_fare": fare},
		"Ride completed", fmt.Sprintf("Please pay %d.%02d %s in cash.", fare/100, fare%100, ride.Currency))
	if err != nil {
		return nil, err
	}
	if _, err := s.payments.RecordCash(ctx, rideID, fare); err != nil {
		slog.Error("record payment failed", "ride", rideID, "err", err)
	}
	if err := s.loc.SetAvailable(ctx, driverID); err != nil {
		slog.Error("free driver failed", "driver", driverID, "err", err)
	}
	return ride, nil
}

// Cancel is allowed for the rider before the trip starts, and for the driver after accepting.
func (s *Service) Cancel(ctx context.Context, userID uint64, role string, rideID uint64, reason string) (*Ride, error) {
	ride, err := s.byIDFor(ctx, userID, role, rideID)
	if err != nil {
		return nil, err
	}
	allowed := []string{StatusRequested, StatusAccepted}
	if role == "driver" {
		allowed = []string{StatusAccepted}
	}
	res := s.db.WithContext(ctx).Model(&Ride{}).Where("id = ? AND status IN ?", rideID, allowed).
		Updates(map[string]any{"status": StatusCancelled, "cancelled_at": time.Now(), "cancel_reason": reason})
	if res.Error != nil {
		return nil, res.Error
	}
	if res.RowsAffected == 0 {
		return nil, errStateChange
	}
	if ride.DriverID != nil {
		if err := s.loc.SetAvailable(ctx, *ride.DriverID); err != nil {
			slog.Error("free driver failed", "driver", *ride.DriverID, "err", err)
		}
	}
	s.rdb.Del(ctx, offersKey(rideID))
	ride, err = s.byID(ctx, rideID)
	if err != nil {
		return nil, err
	}
	s.publish(ctx, ride, "Ride cancelled", "The ride was cancelled.")
	return ride, nil
}

func (s *Service) Get(ctx context.Context, userID uint64, role string, rideID uint64) (*Ride, error) {
	return s.byIDFor(ctx, userID, role, rideID)
}

// Active returns the caller's ride that is not yet completed or cancelled, or nil.
func (s *Service) Active(ctx context.Context, userID uint64, role string) (*Ride, error) {
	var r Ride
	err := s.db.WithContext(ctx).Where(ownerColumn(role)+" = ? AND status IN ?", userID, ActiveStatuses).
		Order("id DESC").First(&r).Error
	if errors.Is(err, gorm.ErrRecordNotFound) {
		return nil, nil
	}
	return &r, err
}

func (s *Service) History(ctx context.Context, userID uint64, role string, limit int) ([]Ride, error) {
	var out []Ride
	err := s.db.WithContext(ctx).Where(ownerColumn(role)+" = ?", userID).
		Order("id DESC").Limit(limit).Find(&out).Error
	return out, err
}

func (s *Service) driverTransition(ctx context.Context, driverID, rideID uint64, from, to string,
	extra map[string]any, title, body string) (*Ride, error) {
	extra["status"] = to
	res := s.db.WithContext(ctx).Model(&Ride{}).
		Where("id = ? AND driver_id = ? AND status = ?", rideID, driverID, from).Updates(extra)
	if res.Error != nil {
		return nil, res.Error
	}
	if res.RowsAffected == 0 {
		return nil, errStateChange
	}
	ride, err := s.byID(ctx, rideID)
	if err != nil {
		return nil, err
	}
	s.publish(ctx, ride, title, body)
	return ride, nil
}

// publish sends ride.updated to both parties over WebSocket and a push to the rider.
func (s *Service) publish(ctx context.Context, ride *Ride, title, body string) {
	ev := realtime.NewEvent("ride.updated", ride)
	s.hub.SendToUser(ride.RiderID, ev)
	if ride.DriverID != nil {
		s.hub.SendToUser(*ride.DriverID, ev)
	}
	s.notify.Notify(ctx, ride.RiderID, notifications.Message{
		Title: title, Body: body,
		Data: map[string]string{"type": "ride.updated", "ride_id": strconv.FormatUint(ride.ID, 10), "status": ride.Status},
	})
}

func (s *Service) byID(ctx context.Context, id uint64) (*Ride, error) {
	var r Ride
	err := s.db.WithContext(ctx).First(&r, id).Error
	if errors.Is(err, gorm.ErrRecordNotFound) {
		return nil, errNotFound
	}
	return &r, err
}

// byIDFor loads a ride the caller takes part in. Drivers may also view a ride offered to them.
func (s *Service) byIDFor(ctx context.Context, userID uint64, role string, id uint64) (*Ride, error) {
	r, err := s.byID(ctx, id)
	if err != nil {
		return nil, err
	}
	switch {
	case role == "rider" && r.RiderID == userID:
	case role == "driver" && r.DriverID != nil && *r.DriverID == userID:
	case role == "driver" && r.Status == StatusRequested:
		if ok, _ := s.rdb.SIsMember(ctx, offersKey(id), userID).Result(); !ok {
			return nil, errNotFound
		}
	default:
		return nil, errNotFound
	}
	return r, nil
}

func ownerColumn(role string) string {
	if role == "driver" {
		return "driver_id"
	}
	return "rider_id"
}

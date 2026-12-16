// Package location tracks live driver positions and availability in Redis.
//
// Redis layout:
//
//	drivers:geo:<vehicle>   GEO set of drivers who are online, by vehicle type
//	driver:<id>             hash: vehicle, status (online|busy), lat, lng, heading,
//	                        ride_id, rider_id. Expires after StaleAfter without updates.
package location

import (
	"context"
	"errors"
	"net/http"
	"strconv"
	"time"

	"github.com/redis/go-redis/v9"

	"tazu/backend/internal/platform/geo"
	"tazu/backend/internal/platform/httpx"
	"tazu/backend/internal/platform/realtime"
)

const StaleAfter = 2 * time.Minute

const (
	StatusOnline = "online"
	StatusBusy   = "busy"
)

var ErrOffline = httpx.NewError(http.StatusConflict, "driver is offline")

func GeoKey(vehicle string) string    { return "drivers:geo:" + vehicle }
func StateKey(driverID uint64) string { return "driver:" + strconv.FormatUint(driverID, 10) }

type State struct {
	DriverID uint64
	Vehicle  string
	Status   string
	Position geo.Point
	Heading  float64
	RideID   uint64
	RiderID  uint64
}

type Service struct {
	rdb *redis.Client
	hub *realtime.Hub
}

func NewService(rdb *redis.Client, hub *realtime.Hub) *Service {
	return &Service{rdb: rdb, hub: hub}
}

func (s *Service) GoOnline(ctx context.Context, driverID uint64, vehicle string, p geo.Point) error {
	key := StateKey(driverID)
	_, err := s.rdb.TxPipelined(ctx, func(pipe redis.Pipeliner) error {
		pipe.HSet(ctx, key, "vehicle", vehicle, "status", StatusOnline, "lat", p.Lat, "lng", p.Lng)
		pipe.Expire(ctx, key, StaleAfter)
		pipe.GeoAdd(ctx, GeoKey(vehicle), &redis.GeoLocation{Name: strconv.FormatUint(driverID, 10), Latitude: p.Lat, Longitude: p.Lng})
		return nil
	})
	return err
}

func (s *Service) GoOffline(ctx context.Context, driverID uint64) error {
	st, err := s.State(ctx, driverID)
	if errors.Is(err, ErrOffline) {
		return nil
	}
	if err != nil {
		return err
	}
	if st.Status == StatusBusy {
		return httpx.NewError(http.StatusConflict, "finish the current ride before going offline")
	}
	_, err = s.rdb.TxPipelined(ctx, func(pipe redis.Pipeliner) error {
		pipe.ZRem(ctx, GeoKey(st.Vehicle), strconv.FormatUint(driverID, 10))
		pipe.Del(ctx, StateKey(driverID))
		return nil
	})
	return err
}

// Update records a new position and forwards it to the rider of the active ride, if any.
func (s *Service) Update(ctx context.Context, driverID uint64, p geo.Point, heading float64) error {
	st, err := s.State(ctx, driverID)
	if err != nil {
		return err
	}
	key := StateKey(driverID)
	_, err = s.rdb.TxPipelined(ctx, func(pipe redis.Pipeliner) error {
		pipe.HSet(ctx, key, "lat", p.Lat, "lng", p.Lng, "heading", heading)
		pipe.Expire(ctx, key, StaleAfter)
		pipe.GeoAdd(ctx, GeoKey(st.Vehicle), &redis.GeoLocation{Name: strconv.FormatUint(driverID, 10), Latitude: p.Lat, Longitude: p.Lng})
		return nil
	})
	if err != nil {
		return err
	}
	if st.RiderID != 0 {
		s.hub.SendToUser(st.RiderID, realtime.NewEvent("driver.location", map[string]any{
			"ride_id": st.RideID, "driver_id": driverID, "lat": p.Lat, "lng": p.Lng, "heading": heading,
		}))
	}
	return nil
}

// SetBusy marks the driver as on a ride, so matching skips them and their
// position updates are forwarded to riderID. Fails if the driver isn't free.
func (s *Service) SetBusy(ctx context.Context, driverID, rideID, riderID uint64) error {
	st, err := s.State(ctx, driverID)
	if err != nil {
		return err
	}
	if st.Status != StatusOnline {
		return httpx.NewError(http.StatusConflict, "driver already has a ride")
	}
	return s.rdb.HSet(ctx, StateKey(driverID), "status", StatusBusy, "ride_id", rideID, "rider_id", riderID).Err()
}

// SetAvailable returns the driver to the matching pool after a ride ends.
func (s *Service) SetAvailable(ctx context.Context, driverID uint64) error {
	key := StateKey(driverID)
	if n, _ := s.rdb.Exists(ctx, key).Result(); n == 0 {
		return nil // went stale meanwhile; they'll go online again from the app
	}
	pipe := s.rdb.TxPipeline()
	pipe.HSet(ctx, key, "status", StatusOnline)
	pipe.HDel(ctx, key, "ride_id", "rider_id")
	_, err := pipe.Exec(ctx)
	return err
}

func (s *Service) State(ctx context.Context, driverID uint64) (*State, error) {
	m, err := s.rdb.HGetAll(ctx, StateKey(driverID)).Result()
	if err != nil {
		return nil, err
	}
	if len(m) == 0 {
		return nil, ErrOffline
	}
	st := &State{DriverID: driverID, Vehicle: m["vehicle"], Status: m["status"]}
	st.Position.Lat, _ = strconv.ParseFloat(m["lat"], 64)
	st.Position.Lng, _ = strconv.ParseFloat(m["lng"], 64)
	st.Heading, _ = strconv.ParseFloat(m["heading"], 64)
	st.RideID, _ = strconv.ParseUint(m["ride_id"], 10, 64)
	st.RiderID, _ = strconv.ParseUint(m["rider_id"], 10, 64)
	return st, nil
}

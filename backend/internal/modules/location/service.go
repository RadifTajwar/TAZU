// Package location tracks drivers' live positions in Redis and forwards them
// to the riders sharing the driver's trip.
//
// Redis layout:
//
//	driver:<id>   hash: lat, lng, heading, at (unix seconds). Expires after StaleAfter.
package location

import (
	"context"
	"net/http"
	"strconv"
	"time"

	"github.com/redis/go-redis/v9"

	"tazu/backend/internal/platform/geo"
	"tazu/backend/internal/platform/httpx"
	"tazu/backend/internal/platform/realtime"
)

const StaleAfter = 2 * time.Minute

var ErrUnknown = httpx.NewError(http.StatusNotFound, "driver location not known yet")

func StateKey(driverID uint64) string { return "driver:" + strconv.FormatUint(driverID, 10) }

// Audience returns the driver's running trip and the riders who should see the
// driver move (accepted or on board). tripID is 0 when the driver has no running trip.
type Audience func(ctx context.Context, driverID uint64) (tripID uint64, riderIDs []uint64, err error)

type Position struct {
	DriverID uint64    `json:"driver_id"`
	Lat      float64   `json:"lat"`
	Lng      float64   `json:"lng"`
	Heading  float64   `json:"heading"`
	At       time.Time `json:"at"`
}

type Service struct {
	rdb      *redis.Client
	hub      *realtime.Hub
	audience Audience
}

func NewService(rdb *redis.Client, hub *realtime.Hub) *Service {
	return &Service{rdb: rdb, hub: hub}
}

// SetAudience wires in the trips module (set once at startup, before serving).
func (s *Service) SetAudience(a Audience) { s.audience = a }

// Update records a new position and forwards it to the riders on the driver's running trip.
func (s *Service) Update(ctx context.Context, driverID uint64, p geo.Point, heading float64) error {
	key := StateKey(driverID)
	now := time.Now()
	_, err := s.rdb.TxPipelined(ctx, func(pipe redis.Pipeliner) error {
		pipe.HSet(ctx, key, "lat", p.Lat, "lng", p.Lng, "heading", heading, "at", now.Unix())
		pipe.Expire(ctx, key, StaleAfter)
		return nil
	})
	if err != nil || s.audience == nil {
		return err
	}
	// TODO: cache the audience in Redis when trips get busy; this reads MySQL on every fix.
	tripID, riders, err := s.audience(ctx, driverID)
	if err != nil || tripID == 0 {
		return err
	}
	ev := realtime.NewEvent("driver.location", map[string]any{
		"trip_id": tripID, "driver_id": driverID, "lat": p.Lat, "lng": p.Lng, "heading": heading,
	})
	for _, id := range riders {
		s.hub.SendToUser(id, ev)
	}
	return nil
}

// Last returns the driver's last known position.
func (s *Service) Last(ctx context.Context, driverID uint64) (*Position, error) {
	m, err := s.rdb.HGetAll(ctx, StateKey(driverID)).Result()
	if err != nil {
		return nil, err
	}
	if len(m) == 0 {
		return nil, ErrUnknown
	}
	pos := &Position{DriverID: driverID}
	pos.Lat, _ = strconv.ParseFloat(m["lat"], 64)
	pos.Lng, _ = strconv.ParseFloat(m["lng"], 64)
	pos.Heading, _ = strconv.ParseFloat(m["heading"], 64)
	at, _ := strconv.ParseInt(m["at"], 10, 64)
	pos.At = time.Unix(at, 0)
	return pos, nil
}

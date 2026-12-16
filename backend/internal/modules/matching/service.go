// Package matching finds the nearest available drivers for a ride request.
package matching

import (
	"context"
	"errors"
	"strconv"

	"github.com/redis/go-redis/v9"

	"tazu/backend/internal/modules/location"
	"tazu/backend/internal/platform/geo"
)

type Candidate struct {
	DriverID   uint64  `json:"driver_id"`
	DistanceKm float64 `json:"distance_km"`
}

type Service struct {
	rdb        *redis.Client
	loc        *location.Service
	radiusKm   float64
	maxDrivers int
}

func NewService(rdb *redis.Client, loc *location.Service, radiusKm float64, maxDrivers int) *Service {
	return &Service{rdb: rdb, loc: loc, radiusKm: radiusKm, maxDrivers: maxDrivers}
}

// Nearby returns up to maxDrivers free drivers of the vehicle type, closest first.
// Stale entries (driver hash expired) are pruned from the geo set as they are found.
//
// This is a broadcast-offer strategy: every candidate gets the offer and the
// first to accept wins. Replace with sequential offers, scoring by rating or
// ETA, surge zones, etc. as the product needs.
func (s *Service) Nearby(ctx context.Context, vehicle string, p geo.Point) ([]Candidate, error) {
	key := location.GeoKey(vehicle)
	res, err := s.rdb.GeoSearchLocation(ctx, key, &redis.GeoSearchLocationQuery{
		GeoSearchQuery: redis.GeoSearchQuery{
			Longitude:  p.Lng,
			Latitude:   p.Lat,
			Radius:     s.radiusKm,
			RadiusUnit: "km",
			Sort:       "ASC",
			Count:      s.maxDrivers * 3, // headroom for busy/stale drivers
		},
		WithDist: true,
	}).Result()
	if err != nil {
		return nil, err
	}

	out := make([]Candidate, 0, s.maxDrivers)
	for _, loc := range res {
		id, err := strconv.ParseUint(loc.Name, 10, 64)
		if err != nil {
			continue
		}
		st, err := s.loc.State(ctx, id)
		if errors.Is(err, location.ErrOffline) {
			s.rdb.ZRem(ctx, key, loc.Name)
			continue
		}
		if err != nil || st.Status != location.StatusOnline {
			continue
		}
		out = append(out, Candidate{DriverID: id, DistanceKm: loc.Dist})
		if len(out) == s.maxDrivers {
			break
		}
	}
	return out, nil
}

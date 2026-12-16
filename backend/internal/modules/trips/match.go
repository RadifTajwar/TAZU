package trips

import (
	"fmt"
	"math"
	"net/http"
	"time"

	"tazu/backend/internal/platform/geo"
	"tazu/backend/internal/platform/httpx"
)

// Pricing turns a distance into a suggested fare (minor units).
type Pricing interface {
	Estimate(distanceMeters float64) int64
	FarePerKm() int64
	Currency() string
}

// Matcher checks whether a rider's pickup and dropoff fit a trip's route.
type Matcher struct {
	MaxDetourMeters float64
	AvgSpeedKmh     float64
	Pricing         Pricing
}

// Match fits pickup->dropoff onto the trip. Both must be within MaxDetourMeters
// of the route, with the pickup before the dropoff in the driver's direction.
//
// The rider's distance is the stretch of route between the two points plus the
// detours to reach them, which is what the driver actually rides for them.
func (m Matcher) Match(t *Trip, pickup, dropoff geo.Point) (*Match, error) {
	if !pickup.Valid() || !dropoff.Valid() {
		return nil, httpx.NewError(http.StatusBadRequest, "valid pickup and dropoff are required")
	}
	route := t.Waypoints.Route()
	p, d := route.Project(pickup), route.Project(dropoff)
	switch {
	case p.OffRouteMeters > m.MaxDetourMeters:
		return nil, httpx.NewError(http.StatusUnprocessableEntity, fmt.Sprintf(
			"your pickup is %.1f km from the driver's route (max %.1f km)", p.OffRouteMeters/1000, m.MaxDetourMeters/1000))
	case d.OffRouteMeters > m.MaxDetourMeters:
		return nil, httpx.NewError(http.StatusUnprocessableEntity, fmt.Sprintf(
			"your dropoff is %.1f km from the driver's route (max %.1f km)", d.OffRouteMeters/1000, m.MaxDetourMeters/1000))
	case d.AlongMeters <= p.AlongMeters:
		return nil, httpx.NewError(http.StatusUnprocessableEntity,
			"the driver passes your dropoff before your pickup; this trip goes the other way")
	}
	dist := d.AlongMeters - p.AlongMeters + p.OffRouteMeters + d.OffRouteMeters
	// Ignore tiny hops: a few hundred meters is not worth a ride.
	if dist < 300 {
		return nil, httpx.NewError(http.StatusUnprocessableEntity, "pickup and dropoff are too close together")
	}
	speed := m.AvgSpeedKmh
	if speed <= 0 {
		speed = 20
	}
	eta := t.DepartureAt.Add(time.Duration(p.AlongMeters / (speed * 1000 / 3600) * float64(time.Second)))
	return &Match{
		DistanceMeters:      uint32(math.Round(dist)),
		PickupDetourMeters:  uint32(math.Round(p.OffRouteMeters)),
		DropoffDetourMeters: uint32(math.Round(d.OffRouteMeters)),
		PickupETA:           eta.Truncate(time.Minute),
		EstimatedFare:       m.Pricing.Estimate(dist),
		FarePerKm:           m.Pricing.FarePerKm(),
		Currency:            m.Pricing.Currency(),
	}, nil
}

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
// The rider's distance here is the stretch of the driver's road path between the
// two points plus the (straight) detours to reach them. Service.roadQuote then
// replaces it with the road distance from pickup to dropoff when a provider is set.
func (m Matcher) Match(t *Trip, pickup, dropoff geo.Point) (*Match, error) {
	if !pickup.Valid() || !dropoff.Valid() {
		return nil, httpx.NewError(http.StatusBadRequest, "valid pickup and dropoff are required")
	}
	route := t.Path()
	p, d := route.Project(pickup), route.Project(dropoff)
	switch {
	case p.OffRouteMeters > m.MaxDetourMeters:
		return nil, httpx.NewError(http.StatusUnprocessableEntity, fmt.Sprintf(
			"your pickup is %s from the driver's route; pick a point within %s of it", meters(p.OffRouteMeters), meters(m.MaxDetourMeters)))
	case d.OffRouteMeters > m.MaxDetourMeters:
		return nil, httpx.NewError(http.StatusUnprocessableEntity, fmt.Sprintf(
			"your dropoff is %s from the driver's route; pick a point within %s of it", meters(d.OffRouteMeters), meters(m.MaxDetourMeters)))
	case d.AlongMeters <= p.AlongMeters:
		return nil, httpx.NewError(http.StatusUnprocessableEntity,
			"the driver passes your dropoff before your pickup; this trip goes the other way")
	}
	dist := d.AlongMeters - p.AlongMeters + p.OffRouteMeters + d.OffRouteMeters
	// Ignore tiny hops: a few hundred meters is not worth a ride.
	if dist < 300 {
		return nil, httpx.NewError(http.StatusUnprocessableEntity, "pickup and dropoff are too close together")
	}
	// Time to the pickup: the trip's own road travel time when known, else the average speed.
	mps := m.AvgSpeedKmh / 3.6
	if t.DurationSeconds > 0 && t.DistanceMeters > 0 {
		mps = float64(t.DistanceMeters) / float64(t.DurationSeconds)
	}
	if mps <= 0 {
		mps = 20 / 3.6
	}
	eta := t.DepartureAt.Add(time.Duration(p.AlongMeters / mps * float64(time.Second)))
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

// meters formats a distance for messages: "450 m", "1.2 km".
func meters(m float64) string {
	if m < 1000 {
		return fmt.Sprintf("%.0f m", math.Round(m/10)*10)
	}
	return fmt.Sprintf("%.1f km", m/1000)
}

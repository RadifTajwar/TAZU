// Package trips is the heart of TAZU's shared rides.
//
// A driver posts a Trip: a route (origin, optional via stops, destination) and a
// departure time. Riders browse trips, pick the part of the route they want to
// ride (pickup and dropoff near the route, in order) and send a JoinRequest with
// a bid. The suggested bid is the fare estimate (FARE_PER_KM per km of their part).
// The driver accepts or rejects each bid.
//
//	Trip:        scheduled -> started -> completed      (or cancelled)
//	JoinRequest: pending -> accepted -> picked_up -> dropped_off
//	             pending -> rejected | withdrawn | cancelled
//	             accepted -> withdrawn (rider) | cancelled (driver or trip)
package trips

import (
	"database/sql/driver"
	"encoding/json"
	"errors"
	"time"

	"tazu/backend/internal/modules/users"
	"tazu/backend/internal/platform/geo"
	"tazu/backend/internal/platform/routing"
)

const (
	TripScheduled = "scheduled"
	TripStarted   = "started"
	TripCompleted = "completed"
	TripCancelled = "cancelled"

	JoinPending    = "pending"
	JoinAccepted   = "accepted"
	JoinRejected   = "rejected"
	JoinWithdrawn  = "withdrawn"
	JoinCancelled  = "cancelled"
	JoinPickedUp   = "picked_up"
	JoinDroppedOff = "dropped_off"
)

// OpenTripStatuses are trips riders can still ask to join.
var OpenTripStatuses = []string{TripScheduled, TripStarted}

// LiveJoinStatuses tie a rider to a trip.
var LiveJoinStatuses = []string{JoinPending, JoinAccepted, JoinPickedUp}

// RidingJoinStatuses are riders the driver has agreed to take.
var RidingJoinStatuses = []string{JoinAccepted, JoinPickedUp}

// Stop is a point on a route with its human-readable address.
type Stop struct {
	Lat     float64 `json:"lat"`
	Lng     float64 `json:"lng"`
	Address string  `json:"address"`
}

func (s Stop) Point() geo.Point { return geo.Point{Lat: s.Lat, Lng: s.Lng} }

// Stops is stored as a JSON column.
type Stops []Stop

func (s Stops) Value() (driver.Value, error) { return json.Marshal(s) }

func (s *Stops) Scan(src any) error {
	switch v := src.(type) {
	case []byte:
		return json.Unmarshal(v, s)
	case string:
		return json.Unmarshal([]byte(v), s)
	case nil:
		*s = nil
		return nil
	}
	return errors.New("trips: unsupported type for Stops")
}

func (s Stops) Route() geo.Route {
	r := make(geo.Route, len(s))
	for i, st := range s {
		r[i] = st.Point()
	}
	return r
}

type Trip struct {
	ID                 uint64     `json:"id" gorm:"primaryKey"`
	DriverID           uint64     `json:"driver_id"`
	Status             string     `json:"status"`
	VehicleType        string     `json:"vehicle_type"`
	OriginLat          float64    `json:"-"`
	OriginLng          float64    `json:"-"`
	OriginAddress      string     `json:"origin_address"`
	DestinationLat     float64    `json:"-"`
	DestinationLng     float64    `json:"-"`
	DestinationAddress string     `json:"destination_address"`
	Waypoints          Stops      `json:"waypoints" gorm:"type:json"` // origin, via..., destination
	RoutePolyline      string     `json:"route_polyline"`             // road path (encoded polyline), straight lines without a road provider
	DistanceMeters     uint32     `json:"distance_meters"`            // road distance when RoadRoute
	DurationSeconds    uint32     `json:"duration_seconds"`
	RoadRoute          bool       `json:"road_route"`
	DepartureAt        time.Time  `json:"departure_at"`
	SeatsTotal         uint8      `json:"seats_total"`
	SeatsTaken         uint8      `json:"seats_taken"`
	Note               string     `json:"note"`
	CreatedAt          time.Time  `json:"created_at"`
	StartedAt          *time.Time `json:"started_at"`
	CompletedAt        *time.Time `json:"completed_at"`
	CancelledAt        *time.Time `json:"cancelled_at"`
}

// Path is the road path the driver takes, or straight lines between the stops.
func (t *Trip) Path() geo.Route {
	if p := routing.Decode(t.RoutePolyline); len(p) >= 2 {
		return p
	}
	return t.Waypoints.Route()
}

func (t *Trip) SeatsLeft() int { return int(t.SeatsTotal) - int(t.SeatsTaken) }

func (t *Trip) Open() bool { return t.Status == TripScheduled || t.Status == TripStarted }

type JoinRequest struct {
	ID             uint64     `json:"id" gorm:"primaryKey"`
	TripID         uint64     `json:"trip_id"`
	RiderID        uint64     `json:"rider_id"`
	Status         string     `json:"status"`
	PickupLat      float64    `json:"pickup_lat"`
	PickupLng      float64    `json:"pickup_lng"`
	PickupAddress  string     `json:"pickup_address"`
	DropoffLat     float64    `json:"dropoff_lat"`
	DropoffLng     float64    `json:"dropoff_lng"`
	DropoffAddress string     `json:"dropoff_address"`
	PickupAt       time.Time  `json:"pickup_at"`
	DistanceMeters uint32     `json:"distance_meters"`
	RoadDistance   bool       `json:"road_distance"`  // DistanceMeters is a road distance
	EstimatedFare  int64      `json:"estimated_fare"` // minor units
	BidAmount      int64      `json:"bid_amount"`     // minor units
	Currency       string     `json:"currency"`
	Message        string     `json:"message"`
	CreatedAt      time.Time  `json:"created_at"`
	UpdatedAt      time.Time  `json:"updated_at"`
	DecidedAt      *time.Time `json:"decided_at"`
	PickedUpAt     *time.Time `json:"picked_up_at"`
	DroppedOffAt   *time.Time `json:"dropped_off_at"`
}

// Riding reports whether the driver has agreed to take this rider and the ride isn't over.
func (j *JoinRequest) Riding() bool { return j.Status == JoinAccepted || j.Status == JoinPickedUp }

// Match describes how a rider's pickup and dropoff fit a trip, and what it should cost.
type Match struct {
	DistanceMeters      uint32    `json:"distance_meters"`          // the rider's part of the trip
	RoadDistance        bool      `json:"road_distance"`            // false: an estimate from the driver's path, refined by a quote
	RoutePolyline       string    `json:"route_polyline,omitempty"` // the rider's road path, with a quote
	PickupDetourMeters  uint32    `json:"pickup_detour_meters"`     // pickup's distance from the route
	DropoffDetourMeters uint32    `json:"dropoff_detour_meters"`    // dropoff's distance from the route
	PickupETA           time.Time `json:"pickup_eta"`               // when the driver should reach the pickup
	EstimatedFare       int64     `json:"estimated_fare"`           // minor units: the suggested bid
	FarePerKm           int64     `json:"fare_per_km"`              // minor units
	Currency            string    `json:"currency"`
}

// TripView is a trip with its driver, and for searches how the rider's segment fits.
type TripView struct {
	*Trip
	Driver       *users.Person `json:"driver,omitempty"`
	Match        *Match        `json:"match,omitempty"`
	PendingCount int           `json:"pending_count,omitempty"` // driver's own trips only
	// Riders dropped off on this trip (driver's own trips only). Seats free up at
	// drop-off, so seats_taken alone reads 0 on a finished trip.
	RidersCarried int `json:"riders_carried,omitempty"`
	// CorridorMeters is how far from the route riders may put their pickup and
	// dropoff (each side), so the app can draw the corridor and refuse taps outside it.
	CorridorMeters int `json:"corridor_meters,omitempty"`
}

// JoinView is a join request with the other party: the rider for drivers, the trip and driver for riders.
type JoinView struct {
	*JoinRequest
	Rider *users.Person `json:"rider,omitempty"`
	Trip  *TripView     `json:"trip,omitempty"`
}

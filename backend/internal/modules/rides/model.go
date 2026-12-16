// Package rides owns the ride lifecycle: request -> accepted -> in_progress -> completed (or cancelled).
package rides

import "time"

const (
	StatusRequested  = "requested"
	StatusAccepted   = "accepted"
	StatusInProgress = "in_progress"
	StatusCompleted  = "completed"
	StatusCancelled  = "cancelled"
)

// ActiveStatuses are rides that still tie up a rider or driver.
var ActiveStatuses = []string{StatusRequested, StatusAccepted, StatusInProgress}

type Ride struct {
	ID             uint64     `json:"id" gorm:"primaryKey"`
	RiderID        uint64     `json:"rider_id"`
	DriverID       *uint64    `json:"driver_id"`
	Status         string     `json:"status"`
	VehicleType    string     `json:"vehicle_type"`
	PickupLat      float64    `json:"pickup_lat"`
	PickupLng      float64    `json:"pickup_lng"`
	PickupAddress  string     `json:"pickup_address"`
	DropoffLat     float64    `json:"dropoff_lat"`
	DropoffLng     float64    `json:"dropoff_lng"`
	DropoffAddress string     `json:"dropoff_address"`
	DistanceMeters uint32     `json:"distance_meters"`
	EstimatedFare  int64      `json:"estimated_fare"`
	FinalFare      *int64     `json:"final_fare"`
	Currency       string     `json:"currency"`
	CancelReason   *string    `json:"cancel_reason"`
	RequestedAt    time.Time  `json:"requested_at" gorm:"autoCreateTime"`
	AcceptedAt     *time.Time `json:"accepted_at"`
	StartedAt      *time.Time `json:"started_at"`
	CompletedAt    *time.Time `json:"completed_at"`
	CancelledAt    *time.Time `json:"cancelled_at"`
}

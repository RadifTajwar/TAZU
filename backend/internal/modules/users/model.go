// Package users owns rider and driver accounts and driver profiles.
package users

import "time"

const (
	RoleRider  = "rider"
	RoleDriver = "driver"
	RoleAdmin  = "admin"
)

type User struct {
	ID        uint64    `json:"id" gorm:"primaryKey"`
	Phone     string    `json:"phone"`
	Name      string    `json:"name"`
	Role      string    `json:"role"`
	FCMToken  *string   `json:"-" gorm:"column:fcm_token"`
	CreatedAt time.Time `json:"created_at"`
	UpdatedAt time.Time `json:"updated_at"`
}

type DriverProfile struct {
	UserID       uint64  `json:"user_id" gorm:"primaryKey"`
	VehicleType  string  `json:"vehicle_type"`
	VehicleModel string  `json:"vehicle_model"`
	VehiclePlate string  `json:"vehicle_plate"`
	Rating       float64 `json:"rating"`
	// VerificationStatus is new, in_review, approved or rejected (see the driverdocs module).
	VerificationStatus string    `json:"verification_status"`
	ReviewNote         string    `json:"review_note,omitempty"`
	CreatedAt          time.Time `json:"created_at"`
	UpdatedAt          time.Time `json:"updated_at"`
}

// Registered reports whether the account finished sign-up. Accounts created by
// the old auto-sign-up flow have no name yet and must register first.
func (u *User) Registered() bool { return u.Name != "" }

// Person is the public view of a user shown to the other side of a trip.
// Phone is filled in only once the two are riding together.
type Person struct {
	ID           uint64  `json:"id"`
	Name         string  `json:"name"`
	Phone        string  `json:"phone,omitempty"`
	VehicleType  string  `json:"vehicle_type,omitempty"`
	VehicleModel string  `json:"vehicle_model,omitempty"`
	VehiclePlate string  `json:"vehicle_plate,omitempty"`
	Rating       float64 `json:"rating,omitempty"`
}

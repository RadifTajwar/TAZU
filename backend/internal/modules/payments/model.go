// Package payments estimates fares and records ride payments.
package payments

import "time"

type Payment struct {
	ID        uint64    `json:"id" gorm:"primaryKey"`
	RideID    uint64    `json:"ride_id"`
	Amount    int64     `json:"amount"` // minor units (e.g. paisa)
	Currency  string    `json:"currency"`
	Method    string    `json:"method"`
	Status    string    `json:"status"`
	CreatedAt time.Time `json:"created_at"`
	UpdatedAt time.Time `json:"updated_at"`
}

// Tariff prices are in minor units.
type Tariff struct {
	Base    int64
	PerKm   int64
	Minimum int64
}

// Tariffs are placeholder numbers. Move them to the database or config before launch.
var Tariffs = map[string]Tariff{
	"bike": {Base: 2000, PerKm: 1200, Minimum: 4000},
	"car":  {Base: 5000, PerKm: 3000, Minimum: 10000},
}

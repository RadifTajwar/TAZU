// Package payments prices shared rides and records what riders pay.
package payments

import "time"

type Payment struct {
	ID            uint64    `json:"id" gorm:"primaryKey"`
	JoinRequestID uint64    `json:"join_request_id"`
	Amount        int64     `json:"amount"` // minor units (paisa)
	Currency      string    `json:"currency"`
	Method        string    `json:"method"`
	Status        string    `json:"status"`
	CreatedAt     time.Time `json:"created_at"`
	UpdatedAt     time.Time `json:"updated_at"`
}

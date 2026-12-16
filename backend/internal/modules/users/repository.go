package users

import (
	"context"
	"errors"

	"gorm.io/gorm"
	"gorm.io/gorm/clause"
)

var ErrNotFound = errors.New("user not found")

type Repository struct{ db *gorm.DB }

func NewRepository(db *gorm.DB) *Repository { return &Repository{db: db} }

func (r *Repository) ByID(ctx context.Context, id uint64) (*User, error) {
	var u User
	err := r.db.WithContext(ctx).First(&u, id).Error
	if errors.Is(err, gorm.ErrRecordNotFound) {
		return nil, ErrNotFound
	}
	return &u, err
}

// FindOrCreate returns the account for phone+role, creating it on first login.
func (r *Repository) FindOrCreate(ctx context.Context, phone, role string) (*User, error) {
	u := User{Phone: phone, Role: role}
	err := r.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		if err := tx.Where(User{Phone: phone, Role: role}).FirstOrCreate(&u).Error; err != nil {
			return err
		}
		if role == RoleDriver {
			p := DriverProfile{UserID: u.ID, VehicleType: "bike", Rating: 5}
			return tx.Clauses(clause.OnConflict{DoNothing: true}).Create(&p).Error
		}
		return nil
	})
	return &u, err
}

func (r *Repository) UpdateProfile(ctx context.Context, id uint64, name string) error {
	return r.db.WithContext(ctx).Model(&User{}).Where("id = ?", id).Update("name", name).Error
}

func (r *Repository) SetFCMToken(ctx context.Context, id uint64, token string) error {
	return r.db.WithContext(ctx).Model(&User{}).Where("id = ?", id).Update("fcm_token", token).Error
}

func (r *Repository) DriverProfile(ctx context.Context, userID uint64) (*DriverProfile, error) {
	var p DriverProfile
	err := r.db.WithContext(ctx).First(&p, "user_id = ?", userID).Error
	if errors.Is(err, gorm.ErrRecordNotFound) {
		return nil, ErrNotFound
	}
	return &p, err
}

func (r *Repository) UpdateVehicle(ctx context.Context, userID uint64, vehicleType, plate string) error {
	return r.db.WithContext(ctx).Model(&DriverProfile{}).Where("user_id = ?", userID).
		Updates(map[string]any{"vehicle_type": vehicleType, "vehicle_plate": plate}).Error
}

// FindOrCreateID satisfies auth.UserStore.
func (r *Repository) FindOrCreateID(ctx context.Context, phone, role string) (uint64, error) {
	u, err := r.FindOrCreate(ctx, phone, role)
	if err != nil {
		return 0, err
	}
	return u.ID, nil
}

// FCMToken returns the user's push token, or "" if none is registered.
func (r *Repository) FCMToken(ctx context.Context, id uint64) (string, error) {
	u, err := r.ByID(ctx, id)
	if err != nil || u.FCMToken == nil {
		return "", err
	}
	return *u.FCMToken, nil
}

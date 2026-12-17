package users

import (
	"context"
	"errors"
	"strings"

	"gorm.io/gorm"

	"tazu/backend/internal/modules/auth"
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

// FindRegistered satisfies auth.UserStore: the id of a registered account, or 0.
func (r *Repository) FindRegistered(ctx context.Context, phone, role string) (uint64, error) {
	var u User
	err := r.db.WithContext(ctx).Where("phone = ? AND role = ?", phone, role).First(&u).Error
	if errors.Is(err, gorm.ErrRecordNotFound) {
		return 0, nil
	}
	if err != nil || !u.Registered() {
		return 0, err
	}
	return u.ID, nil
}

// Register satisfies auth.UserStore: it creates the account (or completes one
// left half-made by the old auto-sign-up) and, for drivers, the vehicle profile.
func (r *Repository) Register(ctx context.Context, in auth.Registration) (uint64, error) {
	var id uint64
	err := r.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		u := User{Phone: in.Phone, Role: in.Role}
		if err := tx.Where(User{Phone: in.Phone, Role: in.Role}).FirstOrCreate(&u).Error; err != nil {
			return err
		}
		if u.Registered() {
			return auth.ErrAlreadyRegistered
		}
		if err := tx.Model(&u).Update("name", in.Name).Error; err != nil {
			return err
		}
		id = u.ID
		if in.Role != RoleDriver {
			return nil
		}
		p := DriverProfile{UserID: u.ID, VehicleType: in.VehicleType, VehicleModel: in.VehicleModel,
			VehiclePlate: in.VehiclePlate, Rating: 5, VerificationStatus: "new"}
		return tx.Save(&p).Error
	})
	return id, err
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

// UpdateVehicle saves the driver's vehicle and reports whether it is a different
// vehicle (type or plate changed), whose papers must then be checked again.
func (r *Repository) UpdateVehicle(ctx context.Context, userID uint64, vehicleType, model, plate string) (bool, error) {
	old, err := r.DriverProfile(ctx, userID)
	if err != nil {
		return false, err
	}
	err = r.db.WithContext(ctx).Model(&DriverProfile{}).Where("user_id = ?", userID).
		Updates(map[string]any{"vehicle_type": vehicleType, "vehicle_model": model, "vehicle_plate": plate}).Error
	changed := old.VehicleType != vehicleType || normalizePlate(old.VehiclePlate) != normalizePlate(plate)
	return changed, err
}

func normalizePlate(p string) string {
	return strings.Join(strings.Fields(strings.ToUpper(p)), " ")
}

// People returns the public view of each user in ids, with vehicle details for drivers.
// Phones are left out; callers add them when the two sides are riding together.
func (r *Repository) People(ctx context.Context, ids []uint64) (map[uint64]*Person, error) {
	out := make(map[uint64]*Person, len(ids))
	if len(ids) == 0 {
		return out, nil
	}
	var us []User
	if err := r.db.WithContext(ctx).Where("id IN ?", ids).Find(&us).Error; err != nil {
		return nil, err
	}
	for _, u := range us {
		out[u.ID] = &Person{ID: u.ID, Name: u.Name}
	}
	var ps []DriverProfile
	if err := r.db.WithContext(ctx).Where("user_id IN ?", ids).Find(&ps).Error; err != nil {
		return nil, err
	}
	for _, p := range ps {
		if person := out[p.UserID]; person != nil {
			person.VehicleType, person.VehicleModel, person.VehiclePlate, person.Rating =
				p.VehicleType, p.VehicleModel, p.VehiclePlate, p.Rating
		}
	}
	return out, nil
}

// Phone returns a user's phone number.
func (r *Repository) Phone(ctx context.Context, id uint64) (string, error) {
	u, err := r.ByID(ctx, id)
	if err != nil {
		return "", err
	}
	return u.Phone, nil
}

// FCMToken returns the user's push token, or "" if none is registered.
func (r *Repository) FCMToken(ctx context.Context, id uint64) (string, error) {
	u, err := r.ByID(ctx, id)
	if err != nil || u.FCMToken == nil {
		return "", err
	}
	return *u.FCMToken, nil
}

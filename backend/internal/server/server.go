// Package server wires every module into one HTTP router (the modular monolith).
package server

import (
	"context"
	"net/http"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/go-chi/chi/v5/middleware"
	"github.com/redis/go-redis/v9"
	"gorm.io/gorm"

	"tazu/backend/internal/config"
	"tazu/backend/internal/modules/auth"
	"tazu/backend/internal/modules/location"
	"tazu/backend/internal/modules/matching"
	"tazu/backend/internal/modules/notifications"
	"tazu/backend/internal/modules/payments"
	"tazu/backend/internal/modules/rides"
	"tazu/backend/internal/modules/users"
	"tazu/backend/internal/platform/httpx"
	"tazu/backend/internal/platform/realtime"
)

func New(cfg config.Config, db *gorm.DB, rdb *redis.Client) http.Handler {
	hub := realtime.NewHub()

	// Modules. Dependencies only point "down": rides -> matching -> location, never back.
	userRepo := users.NewRepository(db)
	authSvc := auth.NewService(rdb, userRepo, auth.LogSMSSender{}, cfg.JWTSecret, cfg.JWTTTL, cfg.OTPTTL, cfg.DevOTPCode)

	var sender notifications.Sender = notifications.LogSender{}
	if cfg.FCMCredentialsFile != "" {
		sender = notifications.NewFCMSender(cfg.FCMCredentialsFile, cfg.FCMProjectID)
	}
	notifySvc := notifications.NewService(userRepo, sender)

	locSvc := location.NewService(rdb, hub)
	matchSvc := matching.NewService(rdb, locSvc, cfg.MatchRadiusKm, cfg.MatchMaxDrivers)
	paySvc := payments.NewService(db, cfg.Currency)
	rideSvc := rides.NewService(db, rdb, locSvc, matchSvc, paySvc, notifySvc, hub)

	locHandler := location.NewHandler(locSvc, func(ctx context.Context, driverID uint64) (string, error) {
		p, err := userRepo.DriverProfile(ctx, driverID)
		if err != nil {
			return "", err
		}
		return p.VehicleType, nil
	})
	hub.On("driver.location", locHandler.HandleWS)

	payHandler := payments.NewHandler(paySvc, func(r *http.Request, rideID uint64) error {
		c := auth.FromContext(r.Context())
		_, err := rideSvc.Get(r.Context(), c.UserID, c.Role, rideID)
		return err
	})

	r := chi.NewRouter()
	r.Use(middleware.RequestID, middleware.RealIP, middleware.Logger, middleware.Recoverer)

	r.Get("/healthz", func(w http.ResponseWriter, r *http.Request) {
		ctx, cancel := context.WithTimeout(r.Context(), 2*time.Second)
		defer cancel()
		status := map[string]string{"status": "ok", "mysql": "ok", "redis": "ok"}
		code := http.StatusOK
		if sqlDB, err := db.DB(); err != nil || sqlDB.PingContext(ctx) != nil {
			status["mysql"], status["status"], code = "down", "degraded", http.StatusServiceUnavailable
		}
		if rdb.Ping(ctx).Err() != nil {
			status["redis"], status["status"], code = "down", "degraded", http.StatusServiceUnavailable
		}
		httpx.JSON(w, code, status)
	})

	r.Route("/api/v1", func(r chi.Router) {
		r.Route("/auth", auth.NewHandler(authSvc).Routes)

		r.Group(func(r chi.Router) {
			r.Use(authSvc.Middleware)
			r.Route("/users", users.NewHandler(userRepo).Routes)
			r.Route("/drivers/me", func(r chi.Router) {
				r.Use(auth.RequireRole(users.RoleDriver))
				locHandler.Routes(r)
			})
			r.Route("/rides", rides.NewHandler(rideSvc).Routes)
			r.Route("/payments", payHandler.Routes)
		})
	})

	// WebSocket: wss://host/ws?token=<jwt>
	r.With(authSvc.Middleware).Get("/ws", func(w http.ResponseWriter, r *http.Request) {
		c := auth.FromContext(r.Context())
		hub.Serve(w, r, c.UserID, c.Role)
	})

	return r
}

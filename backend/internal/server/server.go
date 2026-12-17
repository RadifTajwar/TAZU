// Package server wires every module into one HTTP router (the modular monolith).
package server

import (
	"log/slog"
	"strconv"

	"context"
	"net/http"
	"tazu/backend/internal/platform/geocode"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/go-chi/chi/v5/middleware"
	"github.com/redis/go-redis/v9"
	"gorm.io/gorm"

	"tazu/backend/internal/config"
	"tazu/backend/internal/modules/auth"
	"tazu/backend/internal/modules/driverdocs"
	"tazu/backend/internal/modules/location"
	"tazu/backend/internal/modules/notifications"
	"tazu/backend/internal/modules/payments"
	"tazu/backend/internal/modules/trips"
	"tazu/backend/internal/modules/users"
	"tazu/backend/internal/platform/httpx"
	"tazu/backend/internal/platform/realtime"
	"tazu/backend/internal/platform/routing"
)

func New(cfg config.Config, db *gorm.DB, rdb *redis.Client) http.Handler {
	hub := realtime.NewHub()

	// Modules. Dependencies only point "down": trips -> payments, notifications, users; location gets
	// the trips module only through a callback.
	userRepo := users.NewRepository(db)
	authSvc := auth.NewService(rdb, userRepo, auth.LogSMSSender{}, cfg.JWTSecret, cfg.JWTTTL, cfg.OTPTTL, cfg.DevOTPCode)

	var sender notifications.Sender = notifications.LogSender{}
	if cfg.FCMCredentialsFile != "" {
		sender = notifications.NewFCMSender(cfg.FCMCredentialsFile, cfg.FCMProjectID)
	}
	notifySvc := notifications.NewService(userRepo, sender)

	paySvc := payments.NewService(db, cfg.Currency, cfg.FarePerKm)
	router := routing.New(routing.Config{
		Provider: cfg.RoutingProvider, GoogleAPIKey: cfg.GoogleRoutesAPIKey, OSRMURL: cfg.OSRMURL, AvgSpeedKmh: cfg.AvgSpeedKmh,
	}, rdb)
	docSvc := driverdocs.NewService(db, driverdocs.DiskStore{Dir: cfg.UploadDir}, hub, notifySvc)
	docHandler := driverdocs.NewHandler(docSvc)
	tripSvc := trips.NewService(db, userRepo, paySvc, notifySvc, hub, router, cfg.RouteMaxDetourKm, cfg.AvgSpeedKmh)
	// With REQUIRE_DRIVER_DOCUMENTS on, only drivers whose documents are approved
	// (and not expired) may post or start trips; off (the default), documents are optional.
	docSvc.SetRequired(cfg.RequireDriverDocuments)
	tripSvc.SetDriverGate(docSvc.CanDrive)
	userHandler := users.NewHandler(userRepo)
	userHandler.OnVehicleChanged = docSvc.VehicleChanged

	nominatim := cfg.NominatimURL
	if nominatim == "off" {
		nominatim = ""
	}
	places := geocode.New(nominatim, cfg.GeocodeLanguage, rdb)

	locSvc := location.NewService(rdb, hub)
	locSvc.SetAudience(tripSvc.Audience)
	locHandler := location.NewHandler(locSvc)
	hub.On("driver.location", locHandler.HandleWS)

	tripHandler := trips.NewHandler(tripSvc, func(ctx context.Context, driverID uint64) (any, error) {
		return locSvc.Last(ctx, driverID)
	})
	payHandler := payments.NewHandler(paySvc, func(r *http.Request, joinID uint64) error {
		c := auth.FromContext(r.Context())
		_, err := tripSvc.JoinForUser(r.Context(), c.UserID, c.Role, joinID)
		return err
	})

	r := chi.NewRouter()
	r.Use(middleware.RequestID, middleware.RealIP, logRequests, middleware.Recoverer)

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
		r.With(driverdocs.AdminAuth(cfg.AdminUser, cfg.AdminPassword)).Route("/admin", docHandler.AdminRoutes)

		r.Group(func(r chi.Router) {
			r.Use(authSvc.Middleware)
			r.Route("/users", userHandler.Routes)
			r.Route("/drivers/me", func(r chi.Router) {
				r.Use(auth.RequireRole(users.RoleDriver))
				locHandler.Routes(r)
				r.Route("/documents", docHandler.DriverRoutes)
			})
			r.Route("/trips", tripHandler.TripRoutes)
			r.Route("/joins", tripHandler.JoinRoutes)
			r.Route("/payments", payHandler.Routes)
			// GET /places/reverse?lat=..&lng=.. -> {"name": "Chankharpul, Bangshal"} ("" when unknown)
			r.Get("/places/reverse", func(w http.ResponseWriter, r *http.Request) {
				lat, err1 := strconv.ParseFloat(r.URL.Query().Get("lat"), 64)
				lng, err2 := strconv.ParseFloat(r.URL.Query().Get("lng"), 64)
				if err1 != nil || err2 != nil || lat < -90 || lat > 90 || lng < -180 || lng > 180 {
					httpx.Error(w, http.StatusBadRequest, "lat and lng are required")
					return
				}
				name, err := places.Name(r.Context(), lat, lng)
				if err != nil {
					// A missing name is not worth failing over: the person can type one.
					slog.Warn("reverse geocoding failed", "err", err)
				}
				httpx.JSON(w, http.StatusOK, map[string]string{"name": name})
			})
		})
	})

	// Driver document review pages for admins: http://host/admin/
	r.With(driverdocs.AdminAuth(cfg.AdminUser, cfg.AdminPassword)).Route("/admin", docHandler.AdminPages)

	// WebSocket: wss://host/ws?token=<jwt>
	r.With(authSvc.Middleware).Get("/ws", func(w http.ResponseWriter, r *http.Request) {
		c := auth.FromContext(r.Context())
		hub.Serve(w, r, c.UserID, c.Role)
	})

	return r
}

// logRequests is chi's request logger, except that the WebSocket's ?token= (a
// sign-in token) is logged as REDACTED. Handlers still get the real request.
func logRequests(next http.Handler) http.Handler {
	type originalKey struct{}
	logged := middleware.Logger(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if orig, ok := r.Context().Value(originalKey{}).(*http.Request); ok {
			r = orig.WithContext(r.Context())
		}
		next.ServeHTTP(w, r)
	}))
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		q := r.URL.Query()
		if !q.Has("token") {
			logged.ServeHTTP(w, r)
			return
		}
		q.Set("token", "REDACTED")
		u := *r.URL
		u.RawQuery = q.Encode()
		shown := r.WithContext(context.WithValue(r.Context(), originalKey{}, r))
		shown.URL = &u
		shown.RequestURI = u.RequestURI()
		logged.ServeHTTP(w, shown)
	})
}

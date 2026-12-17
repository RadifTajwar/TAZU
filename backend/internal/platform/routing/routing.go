// Package routing turns a list of stops into a road route: the path along the
// roads, its length and how long it takes. Providers: Google Routes API, a
// self-hosted OSRM server, or straight lines when neither is configured.
package routing

import (
	"context"
	"log/slog"
	"math"
	"time"

	"github.com/redis/go-redis/v9"

	"tazu/backend/internal/platform/geo"
)

// Route is the way between stops.
type Route struct {
	// Polyline is the path, encoded with Google's polyline algorithm (precision 5).
	Polyline        string
	DistanceMeters  float64
	DurationSeconds float64
	// Road is false when the route is straight lines between the stops (no provider, or it failed).
	Road bool
}

// Path decodes the polyline.
func (r *Route) Path() []geo.Point { return Decode(r.Polyline) }

// Vehicle picks the travel mode: "bike" or "car".
type Router interface {
	Route(ctx context.Context, stops []geo.Point, vehicle string) (*Route, error)
	Name() string
}

// Straight joins the stops with straight lines and times them at SpeedKmh.
type Straight struct{ SpeedKmh float64 }

func (Straight) Name() string { return "straight" }

func (s Straight) Route(_ context.Context, stops []geo.Point, _ string) (*Route, error) {
	d := geo.Route(stops).LengthMeters()
	speed := s.SpeedKmh
	if speed <= 0 {
		speed = 20
	}
	return &Route{Polyline: Encode(stops), DistanceMeters: d, DurationSeconds: d / (speed / 3.6)}, nil
}

// WithFallback uses primary and falls back to straight lines when it fails,
// so a routing outage never blocks posting or joining a trip.
type WithFallback struct {
	Primary  Router
	Fallback Router
}

func (w WithFallback) Name() string { return w.Primary.Name() }

func (w WithFallback) Route(ctx context.Context, stops []geo.Point, vehicle string) (*Route, error) {
	r, err := w.Primary.Route(ctx, stops, vehicle)
	if err == nil {
		return r, nil
	}
	slog.Warn("routing failed, using straight lines", "provider", w.Primary.Name(), "err", err)
	return w.Fallback.Route(ctx, stops, vehicle)
}

// round keeps 5 decimals (about 1 m), for cache keys.
func round(v float64) float64 { return math.Round(v*1e5) / 1e5 }

// Config picks a provider. Provider is "google", "osrm", "straight", or "" to
// choose from what is configured (Google key first, then OSRM URL, else straight).
type Config struct {
	Provider     string
	GoogleAPIKey string
	OSRMURL      string
	AvgSpeedKmh  float64
}

// New builds the router, with straight-line fallback and Redis caching for road providers.
func New(cfg Config, rdb *redis.Client) Router {
	straight := Straight{SpeedKmh: cfg.AvgSpeedKmh}
	provider := cfg.Provider
	if provider == "" {
		switch {
		case cfg.GoogleAPIKey != "":
			provider = "google"
		case cfg.OSRMURL != "":
			provider = "osrm"
		default:
			provider = "straight"
		}
	}
	var primary Router
	switch provider {
	case "google":
		primary = Google{APIKey: cfg.GoogleAPIKey}
	case "osrm":
		primary = OSRM{BaseURL: cfg.OSRMURL}
	default:
		slog.Warn("routing: no road provider configured, using straight lines (set GOOGLE_ROUTES_API_KEY or OSRM_URL)")
		return straight
	}
	slog.Info("routing: road routes enabled", "provider", provider)
	return WithFallback{Primary: Cached{Router: primary, RDB: rdb, TTL: 7 * 24 * time.Hour}, Fallback: straight}
}

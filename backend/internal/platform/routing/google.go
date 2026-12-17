package routing

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"strconv"
	"strings"
	"time"

	"tazu/backend/internal/platform/geo"
)

// Google calls the Routes API (computeRoutes). Bikes use TWO_WHEELER routing,
// which covers Bangladesh; cars use DRIVE. Needs a server key with the Routes
// API enabled (restrict it to your server's IP, not the app key).
type Google struct {
	APIKey  string
	BaseURL string // default https://routes.googleapis.com
	Client  *http.Client
}

func (Google) Name() string { return "google" }

type gLatLng struct {
	Latitude  float64 `json:"latitude"`
	Longitude float64 `json:"longitude"`
}

type gWaypoint struct {
	Location struct {
		LatLng gLatLng `json:"latLng"`
	} `json:"location"`
	Via bool `json:"via,omitempty"`
}

func waypoint(p geo.Point, via bool) gWaypoint {
	var w gWaypoint
	w.Location.LatLng = gLatLng{Latitude: p.Lat, Longitude: p.Lng}
	w.Via = via
	return w
}

func (g Google) Route(ctx context.Context, stops []geo.Point, vehicle string) (*Route, error) {
	if len(stops) < 2 {
		return nil, errors.New("routing: need at least two stops")
	}
	mode := "DRIVE"
	if vehicle == "bike" {
		mode = "TWO_WHEELER"
	}
	r, err := g.compute(ctx, stops, mode)
	if err != nil && mode == "TWO_WHEELER" {
		r, err = g.compute(ctx, stops, "DRIVE")
	}
	return r, err
}

func (g Google) compute(ctx context.Context, stops []geo.Point, mode string) (*Route, error) {
	body := map[string]any{
		"origin":                   waypoint(stops[0], false),
		"destination":              waypoint(stops[len(stops)-1], false),
		"travelMode":               mode,
		"polylineEncoding":         "ENCODED_POLYLINE",
		"computeAlternativeRoutes": false,
	}
	if mode == "DRIVE" || mode == "TWO_WHEELER" {
		body["routingPreference"] = "TRAFFIC_UNAWARE"
	}
	if len(stops) > 2 {
		// Via stops: the driver passes through them without stopping.
		mids := make([]gWaypoint, 0, len(stops)-2)
		for _, p := range stops[1 : len(stops)-1] {
			mids = append(mids, waypoint(p, true))
		}
		body["intermediates"] = mids
	}
	raw, _ := json.Marshal(body)
	base := g.BaseURL
	if base == "" {
		base = "https://routes.googleapis.com"
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, base+"/directions/v2:computeRoutes", bytes.NewReader(raw))
	if err != nil {
		return nil, err
	}
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("X-Goog-Api-Key", g.APIKey)
	req.Header.Set("X-Goog-FieldMask", "routes.distanceMeters,routes.duration,routes.polyline.encodedPolyline")
	res, err := client(g.Client).Do(req)
	if err != nil {
		return nil, err
	}
	defer res.Body.Close()
	data, _ := io.ReadAll(io.LimitReader(res.Body, 4<<20))
	if res.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("google routes: %d %s", res.StatusCode, strings.TrimSpace(string(data)))
	}
	var out struct {
		Routes []struct {
			DistanceMeters float64 `json:"distanceMeters"`
			Duration       string  `json:"duration"` // e.g. "1234s"
			Polyline       struct {
				EncodedPolyline string `json:"encodedPolyline"`
			} `json:"polyline"`
		} `json:"routes"`
	}
	if err := json.Unmarshal(data, &out); err != nil {
		return nil, err
	}
	if len(out.Routes) == 0 || out.Routes[0].Polyline.EncodedPolyline == "" {
		return nil, fmt.Errorf("google routes: no %s route", mode)
	}
	r := out.Routes[0]
	secs, _ := strconv.ParseFloat(strings.TrimSuffix(r.Duration, "s"), 64)
	return &Route{Polyline: r.Polyline.EncodedPolyline, DistanceMeters: r.DistanceMeters, DurationSeconds: secs, Road: true}, nil
}

func client(c *http.Client) *http.Client {
	if c != nil {
		return c
	}
	return &http.Client{Timeout: 8 * time.Second}
}

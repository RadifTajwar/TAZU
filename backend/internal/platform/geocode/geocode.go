// Package geocode turns a map point into a short place name ("Chankharpul",
// "Bir Uttam Rafiqul Islam Avenue, Moghbazar") with OpenStreetMap's Nominatim.
//
// The public Nominatim server is free but allows at most one request per
// second and asks clients to cache answers
// (https://operations.osmfoundation.org/policies/nominatim/). So answers are
// cached in Redis for 30 days, and requests are spaced at least a second apart.
// For real traffic run your own Nominatim, or use a paid geocoder, and set NOMINATIM_URL.
package geocode

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"log/slog"
	"math"
	"net/http"
	"net/url"
	"strings"
	"sync"
	"time"

	"github.com/redis/go-redis/v9"
)

// PublicNominatim is the free OpenStreetMap server (development only: one request a second).
const PublicNominatim = "https://nominatim.openstreetmap.org"

type Reverser struct {
	BaseURL  string // empty turns place names off
	Language string // e.g. "en" or "bn"
	RDB      *redis.Client
	Client   *http.Client

	mu   sync.Mutex
	last time.Time
	gap  time.Duration // minimum time between requests to the server
}

func New(baseURL, language string, rdb *redis.Client) *Reverser {
	if language == "" {
		language = "en"
	}
	return &Reverser{
		BaseURL: strings.TrimRight(baseURL, "/"), Language: language, RDB: rdb,
		Client: &http.Client{Timeout: 5 * time.Second}, gap: 1100 * time.Millisecond,
	}
}

// Name returns a short name for the place at lat,lng, or "" when none is known.
func (g *Reverser) Name(ctx context.Context, lat, lng float64) (string, error) {
	if g == nil || g.BaseURL == "" {
		return "", nil
	}
	// About 11 m: taps that close share one answer.
	key := fmt.Sprintf("geo:rev:%s:%.4f,%.4f", g.Language, round4(lat), round4(lng))
	if g.RDB != nil {
		if v, err := g.RDB.Get(ctx, key).Result(); err == nil {
			return v, nil
		}
	}
	if err := g.wait(ctx); err != nil {
		return "", err
	}
	q := url.Values{
		"format": {"jsonv2"}, "lat": {fmt.Sprintf("%.6f", lat)}, "lon": {fmt.Sprintf("%.6f", lng)},
		"zoom": {"17"}, "addressdetails": {"1"}, "accept-language": {g.Language},
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, g.BaseURL+"/reverse?"+q.Encode(), nil)
	if err != nil {
		return "", err
	}
	req.Header.Set("User-Agent", "tazu-backend/0.1") // Nominatim requires an identifying User-Agent
	res, err := g.Client.Do(req)
	if err != nil {
		return "", err
	}
	defer res.Body.Close()
	data, _ := io.ReadAll(io.LimitReader(res.Body, 1<<20))
	if res.StatusCode != http.StatusOK {
		return "", fmt.Errorf("nominatim: %d %s", res.StatusCode, strings.TrimSpace(string(data)))
	}
	var out struct {
		Name    string            `json:"name"`
		Address map[string]string `json:"address"`
	}
	if err := json.Unmarshal(data, &out); err != nil {
		return "", fmt.Errorf("nominatim: %w", err)
	}
	name := ShortName(out.Name, out.Address)
	if g.RDB != nil {
		if err := g.RDB.Set(ctx, key, name, 30*24*time.Hour).Err(); err != nil {
			slog.Warn("geocode: cache", "err", err)
		}
	}
	return name, nil
}

// wait spaces requests at least g.gap apart.
func (g *Reverser) wait(ctx context.Context) error {
	g.mu.Lock()
	next := g.last.Add(g.gap)
	now := time.Now()
	if next.Before(now) {
		next = now
	}
	g.last = next
	g.mu.Unlock()
	select {
	case <-time.After(time.Until(next)):
		return nil
	case <-ctx.Done():
		return ctx.Err()
	}
}

// ShortName picks what a rider would call the place: the place's own name or
// its road, plus the neighbourhood, e.g. "Mirpur Road, Dhanmondi".
func ShortName(name string, addr map[string]string) string {
	first := strings.TrimSpace(name)
	if first == "" {
		first = pick(addr, "road", "pedestrian", "footway", "neighbourhood", "quarter", "suburb")
	}
	area := pick(addr, "neighbourhood", "quarter", "suburb", "city_district", "city")
	switch {
	case first == "":
		return area
	case area == "" || strings.EqualFold(area, first):
		return first
	default:
		return first + ", " + area
	}
}

func pick(addr map[string]string, keys ...string) string {
	for _, k := range keys {
		if v := strings.TrimSpace(addr[k]); v != "" {
			return v
		}
	}
	return ""
}

func round4(v float64) float64 { return math.Round(v*1e4) / 1e4 }

package routing

import (
	"context"
	"encoding/json"
	"fmt"
	"strings"
	"time"

	"github.com/redis/go-redis/v9"

	"tazu/backend/internal/platform/geo"
)

// Cached remembers road routes in Redis, so repeated quotes for the same
// points don't pay for another Routes API call. Straight-line answers are not cached.
type Cached struct {
	Router
	RDB *redis.Client
	TTL time.Duration
}

func cacheKey(provider string, stops []geo.Point, vehicle string) string {
	parts := make([]string, len(stops))
	for i, p := range stops {
		parts[i] = fmt.Sprintf("%.5f,%.5f", round(p.Lat), round(p.Lng))
	}
	return "route:" + provider + ":" + vehicle + ":" + strings.Join(parts, ";")
}

func (c Cached) Route(ctx context.Context, stops []geo.Point, vehicle string) (*Route, error) {
	key := cacheKey(c.Router.Name(), stops, vehicle)
	if raw, err := c.RDB.Get(ctx, key).Bytes(); err == nil {
		var r Route
		if json.Unmarshal(raw, &r) == nil {
			return &r, nil
		}
	}
	r, err := c.Router.Route(ctx, stops, vehicle)
	if err != nil || !r.Road {
		return r, err
	}
	if raw, err := json.Marshal(r); err == nil {
		c.RDB.Set(ctx, key, raw, c.TTL)
	}
	return r, nil
}

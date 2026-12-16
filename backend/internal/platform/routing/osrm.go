package routing

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"strings"

	"tazu/backend/internal/platform/geo"
)

// OSRM calls an OSRM server: free road routing on OpenStreetMap data. In
// development this is the public demo server (router.project-osrm.org, light
// use only); for real traffic run your own from the Bangladesh extract
// (scripts/osrm-bangladesh.sh).
type OSRM struct {
	BaseURL string // e.g. http://osrm:5000
	Client  *http.Client
}

func (OSRM) Name() string { return "osrm" }

func (o OSRM) Route(ctx context.Context, stops []geo.Point, _ string) (*Route, error) {
	if len(stops) < 2 {
		return nil, errors.New("routing: need at least two stops")
	}
	coords := make([]string, len(stops))
	for i, p := range stops {
		coords[i] = fmt.Sprintf("%.6f,%.6f", p.Lng, p.Lat)
	}
	// OSRM servers are built for one profile; the same graph serves bikes and cars.
	url := strings.TrimRight(o.BaseURL, "/") + "/route/v1/driving/" + strings.Join(coords, ";") +
		"?overview=full&geometries=polyline&steps=false"
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, url, nil)
	if err != nil {
		return nil, err
	}
	// The public server asks clients to identify themselves.
	req.Header.Set("User-Agent", "tazu-backend/0.1")
	res, err := client(o.Client).Do(req)
	if err != nil {
		return nil, err
	}
	defer res.Body.Close()
	data, _ := io.ReadAll(io.LimitReader(res.Body, 4<<20))
	var out struct {
		Code   string `json:"code"`
		Routes []struct {
			Distance float64 `json:"distance"`
			Duration float64 `json:"duration"`
			Geometry string  `json:"geometry"`
		} `json:"routes"`
	}
	if err := json.Unmarshal(data, &out); err != nil {
		return nil, fmt.Errorf("osrm: %d %s", res.StatusCode, strings.TrimSpace(string(data)))
	}
	if out.Code != "Ok" || len(out.Routes) == 0 {
		return nil, fmt.Errorf("osrm: %s", out.Code)
	}
	r := out.Routes[0]
	return &Route{Polyline: r.Geometry, DistanceMeters: r.Distance, DurationSeconds: r.Duration, Road: true}, nil
}

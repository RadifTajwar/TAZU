package routing

import (
	"context"
	"encoding/json"
	"errors"
	"math"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"tazu/backend/internal/platform/geo"
)

var dhaka = []geo.Point{{Lat: 23.7104, Lng: 90.4348}, {Lat: 23.7236, Lng: 90.3985}, {Lat: 23.7806, Lng: 90.4163}}

func TestPolyline(t *testing.T) {
	// Google's documented example.
	pts := []geo.Point{{Lat: 38.5, Lng: -120.2}, {Lat: 40.7, Lng: -120.95}, {Lat: 43.252, Lng: -126.453}}
	const want = "_p~iF~ps|U_ulLnnqC_mqNvxq`@"
	if got := Encode(pts); got != want {
		t.Fatalf("Encode = %q, want %q", got, want)
	}
	back := Decode(want)
	if len(back) != 3 {
		t.Fatalf("Decode returned %d points", len(back))
	}
	for i := range pts {
		if math.Abs(back[i].Lat-pts[i].Lat) > 1e-6 || math.Abs(back[i].Lng-pts[i].Lng) > 1e-6 {
			t.Fatalf("point %d: %+v != %+v", i, back[i], pts[i])
		}
	}
	if got := Decode(Encode(dhaka)); len(got) != 3 || math.Abs(got[1].Lng-90.3985) > 1e-6 {
		t.Fatalf("round trip: %+v", got)
	}
	if got := Decode("_p~iF~ps|U_ulL"); len(got) != 1 {
		t.Fatalf("truncated input should keep whole points, got %+v", got)
	}
}

func TestGoogle(t *testing.T) {
	var modes []string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/directions/v2:computeRoutes" || r.Header.Get("X-Goog-Api-Key") != "k" ||
			!strings.Contains(r.Header.Get("X-Goog-FieldMask"), "routes.polyline.encodedPolyline") {
			http.Error(w, "bad request", http.StatusBadRequest)
			return
		}
		var body struct {
			TravelMode    string `json:"travelMode"`
			Intermediates []struct {
				Via bool `json:"via"`
			} `json:"intermediates"`
		}
		_ = json.NewDecoder(r.Body).Decode(&body)
		modes = append(modes, body.TravelMode)
		if body.TravelMode == "TWO_WHEELER" {
			_, _ = w.Write([]byte(`{}`)) // no two-wheeler route: client falls back to DRIVE
			return
		}
		if len(body.Intermediates) != 1 || !body.Intermediates[0].Via {
			http.Error(w, "want one via stop", http.StatusBadRequest)
			return
		}
		_ = json.NewEncoder(w).Encode(map[string]any{"routes": []any{map[string]any{
			"distanceMeters": 12400, "duration": "1860s",
			"polyline": map[string]string{"encodedPolyline": Encode(dhaka)},
		}}})
	}))
	defer srv.Close()

	r, err := Google{APIKey: "k", BaseURL: srv.URL}.Route(context.Background(), dhaka, "bike")
	if err != nil {
		t.Fatal(err)
	}
	if !r.Road || r.DistanceMeters != 12400 || r.DurationSeconds != 1860 || len(r.Path()) != 3 {
		t.Fatalf("unexpected route %+v", r)
	}
	if strings.Join(modes, ",") != "TWO_WHEELER,DRIVE" {
		t.Fatalf("modes tried: %v", modes)
	}
}

func TestOSRM(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if !strings.HasPrefix(r.URL.Path, "/route/v1/driving/90.434800,23.710400;") {
			http.Error(w, r.URL.Path, http.StatusBadRequest)
			return
		}
		if !strings.HasPrefix(r.UserAgent(), "tazu-backend/") {
			http.Error(w, "missing User-Agent", http.StatusForbidden)
			return
		}
		_ = json.NewEncoder(w).Encode(map[string]any{"code": "Ok", "routes": []any{map[string]any{
			"distance": 11800.5, "duration": 1500, "geometry": Encode(dhaka),
		}}})
	}))
	defer srv.Close()
	r, err := OSRM{BaseURL: srv.URL}.Route(context.Background(), dhaka, "car")
	if err != nil || !r.Road || r.DistanceMeters != 11800.5 || len(r.Path()) != 3 {
		t.Fatalf("route %+v, err %v", r, err)
	}
}

type failing struct{}

func (failing) Name() string { return "failing" }
func (failing) Route(context.Context, []geo.Point, string) (*Route, error) {
	return nil, errors.New("down")
}

func TestFallbackToStraightLines(t *testing.T) {
	r, err := WithFallback{Primary: failing{}, Fallback: Straight{SpeedKmh: 20}}.Route(context.Background(), dhaka, "bike")
	if err != nil {
		t.Fatal(err)
	}
	if r.Road || math.Abs(r.DistanceMeters-geo.Route(dhaka).LengthMeters()) > 1 || len(r.Path()) != 3 {
		t.Fatalf("unexpected fallback %+v", r)
	}
	// 20 km/h is 5.56 m/s.
	if math.Abs(r.DurationSeconds-r.DistanceMeters/(20/3.6)) > 1 {
		t.Fatalf("duration %.0f", r.DurationSeconds)
	}
}

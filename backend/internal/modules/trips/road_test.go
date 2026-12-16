package trips

import (
	"context"
	"testing"
	"time"

	"tazu/backend/internal/modules/payments"
	"tazu/backend/internal/platform/geo"
	"tazu/backend/internal/platform/routing"
)

// A road path that bends east through Motijheel (23.7330, 90.4172) between
// Chankharpul and Gulshan, instead of the straight line.
var motijheel = geo.Point{Lat: 23.7330, Lng: 90.4172}

func roadTrip() *Trip {
	t := testTrip()
	t.RoutePolyline = routing.Encode([]geo.Point{jatrabari.Point(), chankharpul.Point(), motijheel, gulshan.Point()})
	t.RoadRoute = true
	t.DistanceMeters = 15000
	t.DurationSeconds = 1800 // 30 km/h
	return t
}

func TestMatchFollowsTheRoadPath(t *testing.T) {
	m, err := testMatcher().Match(roadTrip(), chankharpul.Point(), motijheel)
	if err != nil {
		t.Fatal(err)
	}
	if m.DropoffDetourMeters > 5 {
		t.Fatalf("Motijheel is on the road path, detour %d m", m.DropoffDetourMeters)
	}
	if m.RoadDistance {
		t.Fatal("a search match is an estimate until quoted")
	}
	// ETA uses the trip's own road speed (30 km/h here), not the 20 km/h default.
	alongKm := geo.DistanceMeters(jatrabari.Point(), chankharpul.Point()) / 1000
	want := nineP.Add(time.Duration(alongKm / 30 * float64(time.Hour))).Truncate(time.Minute)
	if d := m.PickupETA.Sub(want); d < -time.Minute || d > time.Minute {
		t.Fatalf("pickup ETA %v, want about %v", m.PickupETA, want)
	}
}

type fakeRouter struct{ meters float64 }

func (fakeRouter) Name() string { return "fake" }
func (f fakeRouter) Route(_ context.Context, stops []geo.Point, _ string) (*routing.Route, error) {
	return &routing.Route{Polyline: routing.Encode(stops), DistanceMeters: f.meters, DurationSeconds: 600, Road: true}, nil
}

func TestRoadQuoteUsesRoadDistance(t *testing.T) {
	pay := payments.NewService(nil, "BDT", 22)
	s := &Service{payments: pay, router: fakeRouter{meters: 7300}, matcher: testMatcher()}
	if s.corridor() != 500 {
		t.Fatalf("corridor %d", s.corridor())
	}
	m, err := s.matcher.Match(testTrip(), chankharpul.Point(), moghbazar.Point())
	if err != nil {
		t.Fatal(err)
	}
	q := s.roadQuote(context.Background(), testTrip(), chankharpul.Point(), moghbazar.Point(), m)
	// 7.3 road km x 22 BDT = 160.6 -> 161 BDT.
	if !q.RoadDistance || q.DistanceMeters != 7300 || q.EstimatedFare != 16100 || q.RoutePolyline == "" {
		t.Fatalf("quote %+v", q)
	}

	// Without a road provider the estimate stays as matched.
	s.router = routing.Straight{SpeedKmh: 20}
	m2, _ := s.matcher.Match(testTrip(), chankharpul.Point(), moghbazar.Point())
	before := *m2
	if q2 := s.roadQuote(context.Background(), testTrip(), chankharpul.Point(), moghbazar.Point(), m2); q2.RoadDistance || q2.EstimatedFare != before.EstimatedFare {
		t.Fatalf("straight-line quote changed: %+v", q2)
	}
}

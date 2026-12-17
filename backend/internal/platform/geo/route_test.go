package geo

import (
	"math"
	"testing"
)

// Jatrabari -> Chankharpul -> Gulshan 1, roughly.
var (
	jatrabari   = Point{Lat: 23.7104, Lng: 90.4348}
	chankharpul = Point{Lat: 23.7236, Lng: 90.3985}
	gulshan     = Point{Lat: 23.7806, Lng: 90.4163}
	tejgaon     = Point{Lat: 23.7639, Lng: 90.3995}
	mirpur      = Point{Lat: 23.8223, Lng: 90.3654}
)

func TestRouteProject(t *testing.T) {
	route := Route{jatrabari, chankharpul, gulshan}

	start := route.Project(jatrabari)
	if start.OffRouteMeters > 1 || start.AlongMeters > 1 {
		t.Fatalf("origin should project onto the start, got %+v", start)
	}
	end := route.Project(gulshan)
	if math.Abs(end.AlongMeters-route.LengthMeters()) > 1 {
		t.Fatalf("destination should project onto the end, got %+v (length %.0f)", end, route.LengthMeters())
	}

	pick := route.Project(chankharpul)
	drop := route.Project(tejgaon)
	if pick.OffRouteMeters > 1 {
		t.Fatalf("via stop is on the route, got %+v", pick)
	}
	if drop.OffRouteMeters > 2000 {
		t.Fatalf("Tejgaon should be within 2 km of the route, got %.0f m", drop.OffRouteMeters)
	}
	if drop.AlongMeters <= pick.AlongMeters {
		t.Fatalf("Tejgaon comes after Chankharpul along the route: %+v vs %+v", pick, drop)
	}

	if far := route.Project(mirpur); far.OffRouteMeters < 4000 {
		t.Fatalf("Mirpur is well off the route, got %.0f m", far.OffRouteMeters)
	}
}

func TestRouteProjectDegenerate(t *testing.T) {
	if p := (Route{}).Project(gulshan); !math.IsInf(p.OffRouteMeters, 1) {
		t.Fatal("empty route should be infinitely far")
	}
	if p := (Route{gulshan, gulshan}).Project(tejgaon); p.OffRouteMeters < 1000 {
		t.Fatalf("zero-length route: got %+v", p)
	}
}

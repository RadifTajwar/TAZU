package geo

import "testing"

func TestDistanceMeters(t *testing.T) {
	// Two points in Dhaka, roughly 4.3 km apart.
	a := Point{Lat: 23.7808, Lng: 90.4067}
	b := Point{Lat: 23.7465, Lng: 90.3760}
	d := DistanceMeters(a, b)
	if d < 4000 || d > 5000 {
		t.Fatalf("unexpected distance %.0f m", d)
	}
}

package geo

import "math"

// Projection is where a point lands on a route.
type Projection struct {
	// OffRouteMeters is the distance from the point to the closest spot on the route.
	OffRouteMeters float64
	// AlongMeters is how far along the route (from its start) that closest spot is.
	AlongMeters float64
}

// Route is a path through ordered points (origin, via stops, destination),
// joined by straight segments.
//
// TODO: replace the straight segments with the road polyline from the
// Directions API, so "on the way" follows the roads the driver actually takes.
type Route []Point

// LengthMeters is the total length of the route.
func (r Route) LengthMeters() float64 {
	total := 0.0
	for i := 1; i < len(r); i++ {
		total += DistanceMeters(r[i-1], r[i])
	}
	return total
}

// Project finds the closest spot on the route to p.
func (r Route) Project(p Point) Projection {
	if len(r) == 0 {
		return Projection{OffRouteMeters: math.Inf(1)}
	}
	if len(r) == 1 {
		return Projection{OffRouteMeters: DistanceMeters(r[0], p)}
	}
	best := Projection{OffRouteMeters: math.Inf(1)}
	walked := 0.0
	for i := 1; i < len(r); i++ {
		a, b := r[i-1], r[i]
		segLen := DistanceMeters(a, b)
		t := segmentFraction(a, b, p)
		closest := Point{Lat: a.Lat + (b.Lat-a.Lat)*t, Lng: a.Lng + (b.Lng-a.Lng)*t}
		if d := DistanceMeters(closest, p); d < best.OffRouteMeters {
			best = Projection{OffRouteMeters: d, AlongMeters: walked + segLen*t}
		}
		walked += segLen
	}
	return best
}

// segmentFraction returns t in [0,1] for the point on segment a-b closest to p,
// using a local flat projection (accurate enough at city scale).
func segmentFraction(a, b, p Point) float64 {
	kx := math.Cos((a.Lat + b.Lat) / 2 * math.Pi / 180)
	ax, ay := a.Lng*kx, a.Lat
	bx, by := b.Lng*kx, b.Lat
	px, py := p.Lng*kx, p.Lat
	dx, dy := bx-ax, by-ay
	l2 := dx*dx + dy*dy
	if l2 == 0 {
		return 0
	}
	t := ((px-ax)*dx + (py-ay)*dy) / l2
	return math.Max(0, math.Min(1, t))
}

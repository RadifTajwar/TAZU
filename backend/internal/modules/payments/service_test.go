package payments

import "testing"

func TestEstimate(t *testing.T) {
	s := NewService(nil, "BDT", 22)
	cases := []struct {
		meters float64
		want   int64 // minor units
	}{
		{1000, 2200},   // 1 km = 22 BDT
		{5000, 11000},  // 5 km = 110 BDT
		{2500, 5500},   // 2.5 km = 55 BDT
		{1234, 2800},   // 27.15 BDT rounds up to 28
		{10, 100},      // never below 1 BDT
		{12400, 27300}, // 272.8 -> 273 BDT
	}
	for _, c := range cases {
		if got := s.Estimate(c.meters); got != c.want {
			t.Errorf("Estimate(%v) = %d, want %d", c.meters, got, c.want)
		}
	}
	if s.FarePerKm() != 2200 {
		t.Errorf("FarePerKm = %d", s.FarePerKm())
	}
}

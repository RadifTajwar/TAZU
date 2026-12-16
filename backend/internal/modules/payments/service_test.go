package payments

import "testing"

func TestEstimate(t *testing.T) {
	s := NewService(nil, "BDT")
	cases := []struct {
		vehicle string
		meters  float64
		want    int64
	}{
		{"bike", 500, 4000},    // below minimum
		{"bike", 5000, 8000},   // 2000 + 5*1200
		{"car", 10_000, 35000}, // 5000 + 10*3000
	}
	for _, c := range cases {
		got, err := s.Estimate(c.vehicle, c.meters)
		if err != nil || got != c.want {
			t.Errorf("Estimate(%s, %v) = %d, %v; want %d", c.vehicle, c.meters, got, err, c.want)
		}
	}
	if _, err := s.Estimate("boat", 1000); err == nil {
		t.Error("expected error for unknown vehicle")
	}
}

package trips

import (
	"errors"
	"net/http"
	"testing"
	"time"

	"tazu/backend/internal/modules/payments"
	"tazu/backend/internal/platform/httpx"
)

// The example from the product brief: a driver going Jatrabari -> Gulshan at
// 9 PM via Chankharpul, and a rider joining at Chankharpul for Tejgaon.
var (
	jatrabari   = Stop{23.7104, 90.4348, "Jatrabari"}
	chankharpul = Stop{23.7236, 90.3985, "Chankharpul"}
	gulshan     = Stop{23.7806, 90.4163, "Gulshan 1"}
	tejgaon     = Stop{23.7639, 90.3995, "Tejgaon"}   // ~1.1 km off the route
	moghbazar   = Stop{23.7521, 90.4054, "Moghbazar"} // ~200 m off the route
	mirpur      = Stop{23.8223, 90.3654, "Mirpur 10"}
	nineP       = time.Date(2026, 12, 16, 21, 0, 0, 0, time.FixedZone("BST", 6*3600))
)

func testTrip() *Trip {
	return &Trip{Status: TripScheduled, DepartureAt: nineP, Waypoints: Stops{jatrabari, chankharpul, gulshan}}
}

func testMatcher() Matcher {
	return Matcher{MaxDetourMeters: 500, AvgSpeedKmh: 20, Pricing: payments.NewService(nil, "BDT", 22)}
}

func TestMatchOnTheWay(t *testing.T) {
	m, err := testMatcher().Match(testTrip(), chankharpul.Point(), moghbazar.Point())
	if err != nil {
		t.Fatal(err)
	}
	if m.PickupDetourMeters != 0 {
		t.Errorf("pickup is a via stop, detour = %d", m.PickupDetourMeters)
	}
	if m.DropoffDetourMeters == 0 || m.DropoffDetourMeters > 500 {
		t.Errorf("Moghbazar should be inside the 500 m corridor, got %d m", m.DropoffDetourMeters)
	}
	if m.DistanceMeters < 2500 || m.DistanceMeters > 5000 {
		t.Errorf("unexpected distance %d m", m.DistanceMeters)
	}
	// 22 BDT per km, rounded up to a whole taka.
	wantFare := payments.NewService(nil, "BDT", 22).Estimate(float64(m.DistanceMeters))
	if m.EstimatedFare != wantFare || m.FarePerKm != 2200 || m.Currency != "BDT" {
		t.Errorf("fare %+v, want %d", m, wantFare)
	}
	// Chankharpul is ~4 km into the trip: at 20 km/h the driver is there ~12 minutes after 9 PM.
	if !m.PickupETA.After(nineP) || m.PickupETA.After(nineP.Add(30*time.Minute)) {
		t.Errorf("pickup ETA %v", m.PickupETA)
	}
}

func TestMatchRejects(t *testing.T) {
	cases := map[string][2]Stop{
		"wrong direction":  {tejgaon, chankharpul},
		"pickup too far":   {mirpur, gulshan},
		"dropoff too far":  {chankharpul, mirpur},
		"outside corridor": {chankharpul, tejgaon}, // 1.1 km off: outside the 1 km wide corridor
		"too short":        {chankharpul, chankharpul},
	}
	for name, c := range cases {
		_, err := testMatcher().Match(testTrip(), c[0].Point(), c[1].Point())
		var ae *httpx.AppError
		if !errors.As(err, &ae) || ae.Status != http.StatusUnprocessableEntity {
			t.Errorf("%s: want 422, got %v", name, err)
		}
	}
}

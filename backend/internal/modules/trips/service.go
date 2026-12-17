package trips

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"math"
	"net/http"
	"sort"
	"strconv"
	"strings"
	"time"

	"gorm.io/gorm"
	"gorm.io/gorm/clause"

	"tazu/backend/internal/modules/notifications"
	"tazu/backend/internal/modules/payments"
	"tazu/backend/internal/modules/users"
	"tazu/backend/internal/platform/geo"
	"tazu/backend/internal/platform/httpx"
	"tazu/backend/internal/platform/realtime"
	"tazu/backend/internal/platform/routing"
)

var (
	errTripNotFound  = httpx.NewError(http.StatusNotFound, "trip not found")
	errJoinNotFound  = httpx.NewError(http.StatusNotFound, "request not found")
	errBiddingClosed = httpx.NewError(http.StatusConflict, "the driver has started this trip, so bidding is closed")
	errState         = httpx.NewError(http.StatusConflict, "this is not possible in the current state")
)

const (
	maxStops = 10
	// A trip still "scheduled" this long after its departure time never left: riders don't see it.
	notStartedGrace = 15 * time.Minute
	searchHorizon   = 14 * 24 * time.Hour // how far ahead riders can see
	searchWindow    = 2 * time.Hour       // with a desired time, ETA must be this close
)

type Service struct {
	db       *gorm.DB
	users    *users.Repository
	payments *payments.Service
	notify   *notifications.Service
	hub      *realtime.Hub
	router   routing.Router
	matcher  Matcher
	now      func() time.Time
	// canDrive refuses drivers who may not drive (documents not approved or expired).
	canDrive func(ctx context.Context, driverID uint64) error
}

// SetDriverGate makes posting and starting trips ask gate first.
func (s *Service) SetDriverGate(gate func(ctx context.Context, driverID uint64) error) {
	s.canDrive = gate
}

func (s *Service) checkDriver(ctx context.Context, driverID uint64) error {
	if s.canDrive == nil {
		return nil
	}
	return s.canDrive(ctx, driverID)
}

func NewService(db *gorm.DB, u *users.Repository, p *payments.Service, n *notifications.Service,
	hub *realtime.Hub, router routing.Router, maxDetourKm, avgSpeedKmh float64) *Service {
	return &Service{
		db: db, users: u, payments: p, notify: n, hub: hub, router: router, now: time.Now,
		matcher: Matcher{MaxDetourMeters: maxDetourKm * 1000, AvgSpeedKmh: avgSpeedKmh, Pricing: p},
	}
}

// ---------------------------------------------------------------- driver: trips

type CreateTripInput struct {
	Stops       []Stop    `json:"stops"` // origin, via stops in order, destination
	DepartureAt time.Time `json:"departure_at"`
	Seats       int       `json:"seats"` // cars only; bikes always carry one rider
	Note        string    `json:"note"`
}

func validStops(stops []Stop) error {
	if len(stops) < 2 || len(stops) > maxStops {
		return httpx.NewError(http.StatusBadRequest, fmt.Sprintf("a trip needs a start, an end and at most %d stops", maxStops))
	}
	for i := range stops {
		stops[i].Address = strings.TrimSpace(stops[i].Address)
		if !stops[i].Point().Valid() {
			return httpx.NewError(http.StatusBadRequest, "every stop needs a valid lat and lng")
		}
		if len(stops[i].Address) > 255 {
			return httpx.NewError(http.StatusBadRequest, "addresses are limited to 255 characters")
		}
	}
	return nil
}

// RoutePreview is the road route through the stops for the driver's vehicle,
// so the driver can check it before posting.
func (s *Service) RoutePreview(ctx context.Context, driverID uint64, stops []Stop) (*routing.Route, error) {
	if err := validStops(stops); err != nil {
		return nil, err
	}
	vehicle := "bike"
	if p, err := s.users.DriverProfile(ctx, driverID); err == nil {
		vehicle = p.VehicleType
	}
	return s.router.Route(ctx, Stops(stops).Route(), vehicle)
}

// CreateTrip posts a trip for riders to find. Its path follows the roads when a
// routing provider is configured.
func (s *Service) CreateTrip(ctx context.Context, driverID uint64, in CreateTripInput) (*TripView, error) {
	if err := validStops(in.Stops); err != nil {
		return nil, err
	}
	now := s.now()
	if in.DepartureAt.Before(now.Add(-10*time.Minute)) || in.DepartureAt.After(now.Add(searchHorizon)) {
		return nil, httpx.NewError(http.StatusBadRequest, "departure must be between now and 14 days ahead")
	}
	if len(in.Note) > 255 {
		return nil, httpx.NewError(http.StatusBadRequest, "note is limited to 255 characters")
	}
	if err := s.checkDriver(ctx, driverID); err != nil {
		return nil, err
	}
	profile, err := s.users.DriverProfile(ctx, driverID)
	if err != nil {
		return nil, httpx.NewError(http.StatusConflict, "add your vehicle before posting a trip")
	}
	seats := 1
	if profile.VehicleType == "car" {
		seats = in.Seats
		if seats < 1 || seats > 4 {
			return nil, httpx.NewError(http.StatusBadRequest, "seats must be between 1 and 4")
		}
	}
	stops := Stops(in.Stops)
	road, err := s.router.Route(ctx, stops.Route(), profile.VehicleType)
	if err != nil {
		return nil, err
	}
	if road.DistanceMeters < 500 {
		return nil, httpx.NewError(http.StatusBadRequest, "the trip is too short")
	}
	first, last := stops[0], stops[len(stops)-1]
	t := &Trip{
		DriverID: driverID, Status: TripScheduled, VehicleType: profile.VehicleType,
		OriginLat: first.Lat, OriginLng: first.Lng, OriginAddress: first.Address,
		DestinationLat: last.Lat, DestinationLng: last.Lng, DestinationAddress: last.Address,
		Waypoints: stops, RoutePolyline: road.Polyline, RoadRoute: road.Road,
		DistanceMeters: uint32(math.Round(road.DistanceMeters)), DurationSeconds: uint32(math.Round(road.DurationSeconds)),
		DepartureAt: in.DepartureAt.UTC(), SeatsTotal: uint8(seats), Note: strings.TrimSpace(in.Note),
	}
	if err := s.db.WithContext(ctx).Create(t).Error; err != nil {
		return nil, err
	}
	return s.tripView(ctx, t, nil)
}

// DriverTrips lists the driver's trips: upcoming and running ones, or (past=true) finished ones.
func (s *Service) DriverTrips(ctx context.Context, driverID uint64, past bool) ([]*TripView, error) {
	q := s.db.WithContext(ctx).Where("driver_id = ?", driverID)
	if past {
		q = q.Where("status IN ?", []string{TripCompleted, TripCancelled}).Order("departure_at DESC").Limit(50)
	} else {
		q = q.Where("status IN ?", OpenTripStatuses).Order("departure_at ASC")
	}
	var ts []Trip
	if err := q.Find(&ts).Error; err != nil {
		return nil, err
	}
	pending, carried := map[uint64]int{}, map[uint64]int{}
	if len(ts) > 0 {
		ids := make([]uint64, len(ts))
		for i := range ts {
			ids[i] = ts[i].ID
		}
		var rows []struct {
			TripID  uint64
			Pending int
			Carried int
		}
		if err := s.db.WithContext(ctx).Model(&JoinRequest{}).
			Select("trip_id, SUM(status = ?) AS pending, SUM(status = ?) AS carried", JoinPending, JoinDroppedOff).
			Where("trip_id IN ?", ids).Group("trip_id").Scan(&rows).Error; err != nil {
			return nil, err
		}
		for _, r := range rows {
			pending[r.TripID] = r.Pending
			carried[r.TripID] = r.Carried
		}
	}
	out := make([]*TripView, len(ts))
	for i := range ts {
		out[i] = &TripView{Trip: &ts[i], PendingCount: pending[ts[i].ID], RidersCarried: carried[ts[i].ID]}
	}
	return out, nil
}

// TripRequests lists every join request on the driver's trip, newest first.
func (s *Service) TripRequests(ctx context.Context, driverID, tripID uint64) ([]*JoinView, error) {
	if _, err := s.ownTrip(ctx, s.db.WithContext(ctx), driverID, tripID); err != nil {
		return nil, err
	}
	var js []JoinRequest
	if err := s.db.WithContext(ctx).Where("trip_id = ?", tripID).Order("id DESC").Find(&js).Error; err != nil {
		return nil, err
	}
	ids := make([]uint64, len(js))
	for i := range js {
		ids[i] = js[i].RiderID
	}
	people, err := s.users.People(ctx, ids)
	if err != nil {
		return nil, err
	}
	out := make([]*JoinView, len(js))
	for i := range js {
		out[i] = &JoinView{JoinRequest: &js[i], Rider: s.withPhone(ctx, people[js[i].RiderID], js[i].Riding())}
	}
	return out, nil
}

func (s *Service) StartTrip(ctx context.Context, driverID, tripID uint64) (*TripView, error) {
	if err := s.checkDriver(ctx, driverID); err != nil {
		return nil, err
	}
	var running int64
	s.db.WithContext(ctx).Model(&Trip{}).Where("driver_id = ? AND status = ? AND id <> ?", driverID, TripStarted, tripID).Count(&running)
	if running > 0 {
		return nil, httpx.NewError(http.StatusConflict, "finish your other running trip first")
	}
	return s.tripTransition(ctx, driverID, tripID, []string{TripScheduled}, TripStarted, "started_at",
		"Your driver is on the way", "The trip has started.")
}

// CompleteTrip ends the trip. Riders still on board must be dropped off first;
// accepted riders who were never picked up are cancelled, open bids rejected.
func (s *Service) CompleteTrip(ctx context.Context, driverID, tripID uint64) (*TripView, error) {
	return s.tripTransition(ctx, driverID, tripID, []string{TripStarted}, TripCompleted, "completed_at",
		"Trip finished", "The driver has finished this trip.")
}

// CancelTrip cancels a trip nobody is riding yet; every open request is cancelled.
func (s *Service) CancelTrip(ctx context.Context, driverID, tripID uint64) (*TripView, error) {
	return s.tripTransition(ctx, driverID, tripID, OpenTripStatuses, TripCancelled, "cancelled_at",
		"Trip cancelled", "The driver cancelled this trip.")
}

func (s *Service) tripTransition(ctx context.Context, driverID, tripID uint64, from []string, to, stampCol, title, body string) (*TripView, error) {
	var closed []JoinRequest
	err := s.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		if to == TripStarted {
			// Bidding closes at the start: lock the trip so a new bid waits for this to finish.
			var locked Trip
			if err := tx.Clauses(clause.Locking{Strength: "UPDATE"}).Where("id = ? AND driver_id = ?", tripID, driverID).
				First(&locked).Error; err != nil {
				return errTripNotFound
			}
		}
		if to == TripCompleted || to == TripCancelled {
			// Lock the trip so no rider is picked up between this check and the update
			// (pick-up locks the trip row too).
			var locked Trip
			if err := tx.Clauses(clause.Locking{Strength: "UPDATE"}).Where("id = ? AND driver_id = ?", tripID, driverID).
				First(&locked).Error; err != nil {
				return errTripNotFound
			}
			var onBoard int64
			if err := tx.Model(&JoinRequest{}).Where("trip_id = ? AND status = ?", tripID, JoinPickedUp).
				Count(&onBoard).Error; err != nil {
				return err
			}
			if onBoard > 0 {
				return httpx.NewError(http.StatusConflict, onBoardMessage(onBoard))
			}
		}
		res := tx.Model(&Trip{}).Where("id = ? AND driver_id = ? AND status IN ?", tripID, driverID, from).
			Updates(map[string]any{"status": to, stampCol: s.now()})
		if res.Error != nil {
			return res.Error
		}
		if res.RowsAffected == 0 {
			if _, err := s.ownTrip(ctx, tx, driverID, tripID); err != nil {
				return err
			}
			return errState
		}
		// Close the requests this change ends: at the start only the open bids,
		// at the end every request still open.
		closing := []string{JoinPending, JoinAccepted}
		if to == TripStarted {
			closing = []string{JoinPending}
		}
		if err := tx.Where("trip_id = ? AND status IN ?", tripID, closing).Find(&closed).Error; err != nil {
			return err
		}
		for i := range closed {
			status := JoinCancelled
			if to != TripCancelled && closed[i].Status == JoinPending {
				status = JoinRejected
			}
			closed[i].Status = status
			if err := tx.Model(&JoinRequest{}).Where("id = ?", closed[i].ID).
				Updates(map[string]any{"status": status, "decided_at": s.now()}).Error; err != nil {
				return err
			}
		}
		return nil
	})
	if err != nil {
		return nil, err
	}
	t, err := s.trip(ctx, tripID)
	if err != nil {
		return nil, err
	}
	view, err := s.tripView(ctx, t, nil)
	if err != nil {
		return nil, err
	}
	// Tell every rider who is (or was just) part of the trip.
	riders, _ := s.riderIDs(ctx, tripID, append(RidingJoinStatuses, JoinDroppedOff))
	if to != TripStarted {
		// Bidders turned down at the start hear about it from their bid's update below.
		for i := range closed {
			riders = append(riders, closed[i].RiderID)
		}
	}
	seen := map[uint64]bool{}
	for _, id := range riders {
		if seen[id] {
			continue
		}
		seen[id] = true
		s.hub.SendToUser(id, realtime.NewEvent("trip.updated", view))
		s.push(ctx, id, title, body, "trip.updated", tripID)
	}
	for i := range closed {
		s.sendJoinToRider(ctx, &closed[i])
		if to == TripStarted {
			s.push(ctx, closed[i].RiderID, "Bid not taken", "The driver started the trip, so bidding has closed.", "join.updated", tripID)
		}
	}
	s.hub.SendToUser(driverID, realtime.NewEvent("trip.updated", view))
	return view, nil
}

// ---------------------------------------------------------------- driver: requests

// AcceptJoin takes the rider. Seats count riders who are accepted or on board, so
// a seat frees up again once a rider is dropped off. It fails if the trip is full; when the last seat
// goes, every other pending bid is rejected. The rider's other pending bids on
// other trips are withdrawn, since they now have a ride.
func (s *Service) AcceptJoin(ctx context.Context, driverID, joinID uint64) (*JoinView, error) {
	var autoRejected, autoWithdrawn []JoinRequest
	var j JoinRequest
	err := s.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		if err := tx.First(&j, joinID).Error; err != nil {
			return errJoinNotFound
		}
		var t Trip
		if err := tx.Clauses(clause.Locking{Strength: "UPDATE"}).First(&t, j.TripID).Error; err != nil || t.DriverID != driverID {
			return errJoinNotFound
		}
		if j.Status != JoinPending {
			return httpx.NewError(http.StatusConflict, "this request is no longer pending")
		}
		if !t.Open() {
			return httpx.NewError(http.StatusConflict, "the trip is over")
		}
		if t.SeatsLeft() <= 0 {
			return httpx.NewError(http.StatusConflict, "no seats left on this trip")
		}
		// Serialize with this rider's own actions (a new bid, another driver accepting them).
		if err := lockUser(tx, j.RiderID); err != nil {
			return err
		}
		lastSeat := t.SeatsLeft() == 1
		// Only a request that is still pending: the rider may have withdrawn it, or another
		// driver's accept may have withdrawn it, since it was read above.
		res := tx.Model(&JoinRequest{}).Where("id = ? AND status = ?", j.ID, JoinPending).
			Updates(map[string]any{"status": JoinAccepted, "decided_at": s.now()})
		if res.Error != nil {
			return res.Error
		}
		if res.RowsAffected == 0 {
			return httpx.NewError(http.StatusConflict, "this request is no longer pending")
		}
		if err := tx.Model(&Trip{}).Where("id = ?", t.ID).Update("seats_taken", gorm.Expr("seats_taken + 1")).Error; err != nil {
			return err
		}
		if lastSeat {
			if err := tx.Where("trip_id = ? AND status = ? AND id <> ?", t.ID, JoinPending, j.ID).Find(&autoRejected).Error; err != nil {
				return err
			}
			if err := s.bulkSet(tx, autoRejected, JoinRejected); err != nil {
				return err
			}
		}
		if err := tx.Where("rider_id = ? AND status = ? AND id <> ?", j.RiderID, JoinPending, j.ID).Find(&autoWithdrawn).Error; err != nil {
			return err
		}
		return s.bulkSet(tx, autoWithdrawn, JoinWithdrawn)
	})
	if err != nil {
		return nil, err
	}
	_, view, err := s.publishJoin(ctx, joinID, "Bid accepted", "Your driver accepted your bid. See you at the pickup!")
	for i := range autoRejected {
		_, _, _ = s.publishJoin(ctx, autoRejected[i].ID, "Trip is full", "The driver filled the last seat.")
	}
	for i := range autoWithdrawn {
		_, _, _ = s.publishJoin(ctx, autoWithdrawn[i].ID, "", "")
	}
	if len(autoRejected) > 0 || len(autoWithdrawn) > 0 {
		s.pushTripToDriver(ctx, j.TripID)
	}
	return view, err
}

func (s *Service) bulkSet(tx *gorm.DB, js []JoinRequest, status string) error {
	for i := range js {
		js[i].Status = status
		if err := tx.Model(&JoinRequest{}).Where("id = ?", js[i].ID).
			Updates(map[string]any{"status": status, "decided_at": s.now()}).Error; err != nil {
			return err
		}
	}
	return nil
}

func (s *Service) RejectJoin(ctx context.Context, driverID, joinID uint64) (*JoinView, error) {
	return s.driverJoinTransition(ctx, driverID, joinID, []string{JoinPending}, JoinRejected, "decided_at",
		"Bid not accepted", "The driver passed on your bid. Try another trip or a different bid.")
}

// DropRider cancels an accepted rider before pickup (e.g. a no-show) and frees the seat.
func (s *Service) DropRider(ctx context.Context, driverID, joinID uint64) (*JoinView, error) {
	return s.driverJoinTransition(ctx, driverID, joinID, []string{JoinAccepted}, JoinCancelled, "decided_at",
		"Ride cancelled", "The driver cancelled your ride.")
}

func (s *Service) PickUp(ctx context.Context, driverID, joinID uint64) (*JoinView, error) {
	return s.driverJoinTransition(ctx, driverID, joinID, []string{JoinAccepted}, JoinPickedUp, "picked_up_at",
		"You're on board", "Enjoy the ride.")
}

// DropOff ends the rider's part of the trip and records the cash payment at the accepted bid.
func (s *Service) DropOff(ctx context.Context, driverID, joinID uint64) (*JoinView, error) {
	view, err := s.driverJoinTransition(ctx, driverID, joinID, []string{JoinPickedUp}, JoinDroppedOff, "dropped_off_at",
		"You've arrived", "Please pay your driver in cash.")
	if err != nil {
		return nil, err
	}
	if _, err := s.payments.RecordCash(ctx, joinID, view.BidAmount); err != nil {
		slog.Error("record payment failed", "join", joinID, "err", err)
	}
	return view, nil
}

func (s *Service) driverJoinTransition(ctx context.Context, driverID, joinID uint64, from []string, to, stampCol, title, body string) (*JoinView, error) {
	err := s.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		var j JoinRequest
		if err := tx.First(&j, joinID).Error; err != nil {
			return errJoinNotFound
		}
		var t Trip
		if err := tx.Clauses(clause.Locking{Strength: "UPDATE"}).First(&t, j.TripID).Error; err != nil || t.DriverID != driverID {
			return errJoinNotFound
		}
		if to == JoinPickedUp && t.Status != TripStarted {
			return httpx.NewError(http.StatusConflict, "start the trip before picking riders up")
		}
		res := tx.Model(&JoinRequest{}).Where("id = ? AND status IN ?", joinID, from).
			Updates(map[string]any{"status": to, stampCol: s.now()})
		if res.Error != nil {
			return res.Error
		}
		if res.RowsAffected == 0 {
			return errState
		}
		// The seat frees up when an accepted rider is dropped before pickup, or gets off.
		if (j.Status == JoinAccepted && to == JoinCancelled) || to == JoinDroppedOff {
			return tx.Model(&Trip{}).Where("id = ?", t.ID).Update("seats_taken", gorm.Expr("GREATEST(seats_taken, 1) - 1")).Error
		}
		return nil
	})
	if err != nil {
		return nil, err
	}
	_, forDriver, err := s.publishJoin(ctx, joinID, title, body)
	return forDriver, err
}

// ---------------------------------------------------------------- riders

type SearchInput struct {
	Pickup  *geo.Point
	Dropoff *geo.Point
	At      *time.Time // desired pickup time; trips passing within ±2h are shown first
}

// Search lists open trips with free seats. With a pickup and dropoff, only trips
// whose route passes both (in order) are returned, each with its fare estimate.
func (s *Service) Search(ctx context.Context, riderID uint64, in SearchInput) ([]*TripView, error) {
	now := s.now()
	var ts []Trip
	err := s.db.WithContext(ctx).
		Where("seats_taken < seats_total AND departure_at <= ?", now.Add(searchHorizon)).
		// Bidding closes once the driver starts the trip, so only scheduled trips are listed.
		Where("status = ? AND departure_at >= ?", TripScheduled, now.Add(-notStartedGrace)).
		Order("departure_at ASC").Limit(300).Find(&ts).Error
	if err != nil {
		return nil, err
	}
	out := make([]*TripView, 0, len(ts))
	for i := range ts {
		v := &TripView{Trip: &ts[i]}
		if in.Pickup != nil && in.Dropoff != nil {
			m, err := s.matcher.Match(&ts[i], *in.Pickup, *in.Dropoff)
			if err != nil {
				continue
			}
			if in.At != nil && absDuration(m.PickupETA.Sub(*in.At)) > searchWindow {
				continue
			}
			v.Match = m
		} else if in.At != nil && !onTheRoadAround(&ts[i], *in.At) {
			// No points yet: keep trips that are on the road around the wanted time.
			continue
		}
		out = append(out, v)
	}
	if in.At != nil {
		sort.SliceStable(out, func(a, b int) bool {
			return absDuration(etaOf(out[a]).Sub(*in.At)) < absDuration(etaOf(out[b]).Sub(*in.At))
		})
	}
	if len(out) > 50 {
		out = out[:50]
	}
	for _, v := range out {
		v.CorridorMeters = s.corridor()
	}
	return out, s.attachDrivers(ctx, out, riderID)
}

// onTheRoadAround reports whether the trip is under way within searchWindow of
// at: from its departure to its (estimated) arrival, widened by the window.
func onTheRoadAround(t *Trip, at time.Time) bool {
	start := t.DepartureAt.Add(-searchWindow)
	end := t.DepartureAt.Add(time.Duration(t.DurationSeconds)*time.Second + searchWindow)
	return !at.Before(start) && !at.After(end)
}

func etaOf(v *TripView) time.Time {
	if v.Match != nil {
		return v.Match.PickupETA
	}
	return v.DepartureAt
}

func absDuration(d time.Duration) time.Duration {
	if d < 0 {
		return -d
	}
	return d
}

// TripForRider returns an open trip, or one the rider has a request on.
func (s *Service) TripForRider(ctx context.Context, riderID, tripID uint64) (*TripView, error) {
	t, err := s.trip(ctx, tripID)
	if err != nil {
		return nil, err
	}
	var mine int64
	s.db.WithContext(ctx).Model(&JoinRequest{}).Where("trip_id = ? AND rider_id = ?", tripID, riderID).Count(&mine)
	if !t.Open() && mine == 0 {
		return nil, errTripNotFound
	}
	views := []*TripView{{Trip: t, CorridorMeters: s.corridor()}}
	return views[0], s.attachDrivers(ctx, views, riderID)
}

func (s *Service) corridor() int { return int(math.Round(s.matcher.MaxDetourMeters)) }

// TripForDriver returns one of the driver's own trips.
func (s *Service) TripForDriver(ctx context.Context, driverID, tripID uint64) (*TripView, error) {
	t, err := s.ownTrip(ctx, s.db.WithContext(ctx), driverID, tripID)
	if err != nil {
		return nil, err
	}
	return &TripView{Trip: t, CorridorMeters: s.corridor()}, nil
}

// Quote prices a pickup/dropoff on a trip without creating a request.
func (s *Service) Quote(ctx context.Context, tripID uint64, pickup, dropoff geo.Point) (*Match, error) {
	t, err := s.trip(ctx, tripID)
	if err != nil {
		return nil, err
	}
	if !t.Open() {
		return nil, httpx.NewError(http.StatusConflict, "this trip is over")
	}
	m, err := s.matcher.Match(t, pickup, dropoff)
	if err != nil {
		return nil, err
	}
	return s.roadQuote(ctx, t, pickup, dropoff, m), nil
}

// roadQuote replaces the estimate with the road distance from pickup to dropoff
// (and its fare) when a road provider answers; otherwise m is returned as is.
func (s *Service) roadQuote(ctx context.Context, t *Trip, pickup, dropoff geo.Point, m *Match) *Match {
	r, err := s.router.Route(ctx, []geo.Point{pickup, dropoff}, t.VehicleType)
	if err != nil || !r.Road {
		return m
	}
	m.DistanceMeters = uint32(math.Round(r.DistanceMeters))
	m.EstimatedFare = s.payments.Estimate(r.DistanceMeters)
	m.RoadDistance = true
	m.RoutePolyline = r.Polyline
	return m
}

type JoinInput struct {
	Pickup         geo.Point  `json:"pickup"`
	PickupAddress  string     `json:"pickup_address"`
	Dropoff        geo.Point  `json:"dropoff"`
	DropoffAddress string     `json:"dropoff_address"`
	PickupAt       *time.Time `json:"pickup_at"`  // defaults to when the driver should reach the pickup
	BidAmount      int64      `json:"bid_amount"` // minor units; defaults to the estimate
	Message        string     `json:"message"`
}

// RequestJoin sends the driver a bid to ride part of the trip.
func (s *Service) RequestJoin(ctx context.Context, riderID, tripID uint64, in JoinInput) (*JoinView, error) {
	t, err := s.trip(ctx, tripID)
	if err != nil {
		return nil, err
	}
	if t.Status == TripStarted {
		return nil, errBiddingClosed
	}
	if !t.Open() {
		return nil, httpx.NewError(http.StatusConflict, "this trip is over")
	}
	if t.DepartureAt.Before(s.now().Add(-notStartedGrace)) {
		return nil, httpx.NewError(http.StatusConflict, "this trip was due to leave a while ago and hasn't started")
	}
	if t.SeatsLeft() <= 0 {
		return nil, httpx.NewError(http.StatusConflict, "this trip is full")
	}
	m, err := s.matcher.Match(t, in.Pickup, in.Dropoff)
	if err != nil {
		return nil, err
	}
	m = s.roadQuote(ctx, t, in.Pickup, in.Dropoff, m)
	bid := in.BidAmount
	if bid == 0 {
		bid = m.EstimatedFare
	}
	if bid < 100 || bid%100 != 0 {
		return nil, httpx.NewError(http.StatusBadRequest, "bid must be a whole amount of at least 1 "+m.Currency)
	}
	if bid*2 < m.EstimatedFare {
		return nil, httpx.NewError(http.StatusBadRequest, "bid at least half the estimate ("+money(((m.EstimatedFare+1)/2+99)/100*100, m.Currency)+")")
	}
	if bid > max(10*m.EstimatedFare, 100_000) {
		return nil, httpx.NewError(http.StatusBadRequest, "that bid looks too high; check the amount")
	}
	pickupAt := m.PickupETA
	if in.PickupAt != nil {
		pickupAt = *in.PickupAt
	}
	if pickupAt.Before(t.DepartureAt.Add(-time.Hour)) || pickupAt.After(t.DepartureAt.Add(12*time.Hour)) {
		return nil, httpx.NewError(http.StatusBadRequest, "pickup time must be close to the trip's departure")
	}
	if len(in.PickupAddress) > 255 || len(in.DropoffAddress) > 255 || len(in.Message) > 255 {
		return nil, httpx.NewError(http.StatusBadRequest, "addresses and message are limited to 255 characters")
	}

	j := &JoinRequest{
		TripID: tripID, RiderID: riderID, Status: JoinPending,
		PickupLat: in.Pickup.Lat, PickupLng: in.Pickup.Lng, PickupAddress: strings.TrimSpace(in.PickupAddress),
		DropoffLat: in.Dropoff.Lat, DropoffLng: in.Dropoff.Lng, DropoffAddress: strings.TrimSpace(in.DropoffAddress),
		PickupAt: pickupAt.UTC(), DistanceMeters: m.DistanceMeters, RoadDistance: m.RoadDistance, EstimatedFare: m.EstimatedFare,
		BidAmount: bid, Currency: m.Currency, Message: strings.TrimSpace(in.Message),
	}
	// Checks and insert in one transaction, with the rider's row locked: a double tap,
	// or two phones at once, must not create two bids.
	err = s.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		// Lock the trip first (same order as accepting a bid), so a bid can't slip in
		// while the driver starts the trip.
		var locked Trip
		if err := tx.Clauses(clause.Locking{Strength: "UPDATE"}).Where("id = ?", tripID).First(&locked).Error; err != nil {
			return errTripNotFound
		}
		if locked.Status != TripScheduled {
			return errBiddingClosed
		}
		if err := lockUser(tx, riderID); err != nil {
			return err
		}
		var riding int64
		if err := tx.Model(&JoinRequest{}).Where("rider_id = ? AND status IN ?", riderID, RidingJoinStatuses).
			Count(&riding).Error; err != nil {
			return err
		}
		if riding > 0 {
			return httpx.NewError(http.StatusConflict, "you already have a ride booked; finish or cancel it first")
		}
		var open int64
		if err := tx.Model(&JoinRequest{}).Where("rider_id = ? AND trip_id = ? AND status = ?", riderID, tripID, JoinPending).
			Count(&open).Error; err != nil {
			return err
		}
		if open > 0 {
			return httpx.NewError(http.StatusConflict, "you already have a bid on this trip; withdraw it to bid again")
		}
		return tx.Create(j).Error
	})
	if err != nil {
		return nil, err
	}

	people, _ := s.users.People(ctx, []uint64{riderID})
	forDriver := &JoinView{JoinRequest: j, Rider: people[riderID]}
	s.hub.SendToUser(t.DriverID, realtime.NewEvent("join.created", forDriver))
	s.push(ctx, t.DriverID, "New bid",
		fmt.Sprintf("%s bids %s for %s to %s", nameOf(people[riderID]), money(bid, j.Currency), orHere(j.PickupAddress), orHere(j.DropoffAddress)),
		"join.created", tripID)
	return s.riderView(ctx, j)
}

// Withdraw lets the rider take back a bid, or cancel an accepted ride before pickup.
func (s *Service) Withdraw(ctx context.Context, riderID, joinID uint64) (*JoinView, error) {
	var j JoinRequest
	err := s.db.WithContext(ctx).Transaction(func(tx *gorm.DB) error {
		if err := tx.First(&j, joinID).Error; err != nil || j.RiderID != riderID {
			return errJoinNotFound
		}
		res := tx.Model(&JoinRequest{}).Where("id = ? AND status IN ?", joinID, []string{JoinPending, JoinAccepted}).
			Updates(map[string]any{"status": JoinWithdrawn, "decided_at": s.now()})
		if res.Error != nil {
			return res.Error
		}
		if res.RowsAffected == 0 {
			return errState
		}
		if j.Status == JoinAccepted {
			return tx.Model(&Trip{}).Where("id = ?", j.TripID).Update("seats_taken", gorm.Expr("GREATEST(seats_taken, 1) - 1")).Error
		}
		return nil
	})
	if err != nil {
		return nil, err
	}
	if t, err := s.trip(ctx, j.TripID); err == nil {
		title := "Bid withdrawn"
		if j.Status == JoinAccepted {
			title = "Rider cancelled"
		}
		s.push(ctx, t.DriverID, title, "A rider withdrew from your trip.", "join.updated", t.ID)
	}
	forRider, _, err := s.publishJoin(ctx, joinID, "", "")
	return forRider, err
}

// RiderJoins lists the rider's requests with their trips and drivers, newest first.
func (s *Service) RiderJoins(ctx context.Context, riderID uint64) ([]*JoinView, error) {
	var js []JoinRequest
	if err := s.db.WithContext(ctx).Where("rider_id = ?", riderID).Order("id DESC").Limit(50).Find(&js).Error; err != nil {
		return nil, err
	}
	out := make([]*JoinView, 0, len(js))
	for i := range js {
		v, err := s.riderView(ctx, &js[i])
		if err != nil {
			return nil, err
		}
		out = append(out, v)
	}
	return out, nil
}

// JoinForUser loads a request the caller is part of (its rider, or the trip's driver).
func (s *Service) JoinForUser(ctx context.Context, userID uint64, role string, joinID uint64) (*JoinView, error) {
	var j JoinRequest
	if err := s.db.WithContext(ctx).First(&j, joinID).Error; err != nil {
		return nil, errJoinNotFound
	}
	if role == users.RoleRider {
		if j.RiderID != userID {
			return nil, errJoinNotFound
		}
		return s.riderView(ctx, &j)
	}
	t, err := s.trip(ctx, j.TripID)
	if err != nil || t.DriverID != userID {
		return nil, errJoinNotFound
	}
	return s.driverView(ctx, &j)
}

// RidingOn reports whether the rider has an accepted or on-board seat on the trip.
func (s *Service) RidingOn(ctx context.Context, riderID, tripID uint64) (*Trip, error) {
	var n int64
	s.db.WithContext(ctx).Model(&JoinRequest{}).
		Where("rider_id = ? AND trip_id = ? AND status IN ?", riderID, tripID, RidingJoinStatuses).Count(&n)
	if n == 0 {
		return nil, errTripNotFound
	}
	return s.trip(ctx, tripID)
}

// Audience is the location module's hook: the driver's running trip and the riders who should see them move.
func (s *Service) Audience(ctx context.Context, driverID uint64) (uint64, []uint64, error) {
	var t Trip
	err := s.db.WithContext(ctx).Where("driver_id = ? AND status = ?", driverID, TripStarted).First(&t).Error
	if errors.Is(err, gorm.ErrRecordNotFound) {
		return 0, nil, nil
	}
	if err != nil {
		return 0, nil, err
	}
	ids, err := s.riderIDs(ctx, t.ID, RidingJoinStatuses)
	return t.ID, ids, err
}

// ---------------------------------------------------------------- helpers

func (s *Service) trip(ctx context.Context, id uint64) (*Trip, error) {
	var t Trip
	if err := s.db.WithContext(ctx).First(&t, id).Error; err != nil {
		if errors.Is(err, gorm.ErrRecordNotFound) {
			return nil, errTripNotFound
		}
		return nil, err
	}
	return &t, nil
}

func (s *Service) ownTrip(ctx context.Context, db *gorm.DB, driverID, tripID uint64) (*Trip, error) {
	var t Trip
	if err := db.First(&t, tripID).Error; err != nil || t.DriverID != driverID {
		return nil, errTripNotFound
	}
	return &t, nil
}

func (s *Service) riderIDs(ctx context.Context, tripID uint64, statuses []string) ([]uint64, error) {
	var ids []uint64
	err := s.db.WithContext(ctx).Model(&JoinRequest{}).Distinct("rider_id").
		Where("trip_id = ? AND status IN ?", tripID, statuses).Pluck("rider_id", &ids).Error
	return ids, err
}

func (s *Service) tripView(ctx context.Context, t *Trip, m *Match) (*TripView, error) {
	views := []*TripView{{Trip: t, Match: m}}
	return views[0], s.attachDrivers(ctx, views, 0)
}

// attachDrivers fills in each trip's driver. The phone is shown only to a rider riding with them.
func (s *Service) attachDrivers(ctx context.Context, views []*TripView, riderID uint64) error {
	ids := make([]uint64, 0, len(views))
	for _, v := range views {
		ids = append(ids, v.DriverID)
	}
	people, err := s.users.People(ctx, ids)
	if err != nil {
		return err
	}
	for _, v := range views {
		if p := people[v.DriverID]; p != nil {
			cp := *p
			v.Driver = &cp
		}
	}
	if riderID == 0 {
		return nil
	}
	for _, v := range views {
		if _, err := s.RidingOn(ctx, riderID, v.ID); err == nil {
			v.Driver = s.withPhone(ctx, v.Driver, true)
		}
	}
	return nil
}

func (s *Service) withPhone(ctx context.Context, p *users.Person, show bool) *users.Person {
	if p == nil || !show {
		return p
	}
	cp := *p
	cp.Phone, _ = s.users.Phone(ctx, p.ID)
	return &cp
}

func (s *Service) riderView(ctx context.Context, j *JoinRequest) (*JoinView, error) {
	t, err := s.trip(ctx, j.TripID)
	if err != nil {
		return nil, err
	}
	tv, err := s.tripView(ctx, t, nil)
	if err != nil {
		return nil, err
	}
	tv.Driver = s.withPhone(ctx, tv.Driver, j.Riding())
	return &JoinView{JoinRequest: j, Trip: tv}, nil
}

func (s *Service) driverView(ctx context.Context, j *JoinRequest) (*JoinView, error) {
	people, err := s.users.People(ctx, []uint64{j.RiderID})
	if err != nil {
		return nil, err
	}
	return &JoinView{JoinRequest: j, Rider: s.withPhone(ctx, people[j.RiderID], j.Riding())}, nil
}

// publishJoin reloads a request and sends join.updated to both sides (and a push
// to the rider when title is set). It returns the rider's and the driver's view.
func (s *Service) publishJoin(ctx context.Context, joinID uint64, title, body string) (forRider, forDriver *JoinView, err error) {
	var j JoinRequest
	if err := s.db.WithContext(ctx).First(&j, joinID).Error; err != nil {
		return nil, nil, err
	}
	forRider = s.sendJoinToRider(ctx, &j)
	if title != "" {
		s.push(ctx, j.RiderID, title, body, "join.updated", j.TripID)
	}
	forDriver, err = s.driverView(ctx, &j)
	if err != nil {
		return forRider, nil, err
	}
	if forRider != nil && forRider.Trip != nil {
		s.hub.SendToUser(forRider.Trip.DriverID, realtime.NewEvent("join.updated", forDriver))
		s.pushTripToDriver(ctx, j.TripID)
	}
	return forRider, forDriver, nil
}

func (s *Service) sendJoinToRider(ctx context.Context, j *JoinRequest) *JoinView {
	v, err := s.riderView(ctx, j)
	if err != nil {
		slog.Warn("join view failed", "join", j.ID, "err", err)
		return nil
	}
	s.hub.SendToUser(j.RiderID, realtime.NewEvent("join.updated", v))
	return v
}

// pushTripToDriver refreshes seat counts on the driver's screen.
func (s *Service) pushTripToDriver(ctx context.Context, tripID uint64) {
	if t, err := s.trip(ctx, tripID); err == nil {
		s.hub.SendToUser(t.DriverID, realtime.NewEvent("trip.updated", &TripView{Trip: t}))
	}
}

func (s *Service) push(ctx context.Context, userID uint64, title, body, typ string, tripID uint64) {
	s.notify.Notify(ctx, userID, notifications.Message{
		Title: title, Body: body,
		Data: map[string]string{"type": typ, "trip_id": strconv.FormatUint(tripID, 10)},
	})
}

func nameOf(p *users.Person) string {
	if p == nil || p.Name == "" {
		return "A rider"
	}
	return p.Name
}

func orHere(addr string) string {
	if addr == "" {
		return "a point on your route"
	}
	return addr
}

func money(minor int64, currency string) string {
	return fmt.Sprintf("%d %s", minor/100, currency)
}

// lockUser takes a row lock on a user for the rest of the transaction, so that
// actions on the same rider (bidding, being accepted) happen one at a time.
func lockUser(tx *gorm.DB, userID uint64) error {
	var id uint64
	return tx.Raw("SELECT id FROM users WHERE id = ? FOR UPDATE", userID).Scan(&id).Error
}

// onBoardMessage is shown to a driver who tries to end a trip with riders still in it.
func onBoardMessage(n int64) string {
	if n == 1 {
		return "A rider is still on board. Drop them off before you finish the trip."
	}
	return fmt.Sprintf("%d riders are still on board. Drop them off before you finish the trip.", n)
}

// Earning is one rider a driver dropped off: what they paid (cash, minor units) and when.
type Earning struct {
	JoinID         uint64    `json:"join_id"`
	TripID         uint64    `json:"trip_id"`
	Amount         int64     `json:"amount"`
	Currency       string    `json:"currency"`
	DistanceMeters uint32    `json:"distance_meters"`
	DroppedOffAt   time.Time `json:"dropped_off_at"`
}

// Earnings lists the riders driverID dropped off in [from, to), oldest first.
// The app groups them by day in the driver's own time zone.
func (s *Service) Earnings(ctx context.Context, driverID uint64, from, to time.Time) ([]Earning, error) {
	out := []Earning{}
	err := s.db.WithContext(ctx).Table("join_requests AS j").
		Select("j.id AS join_id, j.trip_id, j.bid_amount AS amount, j.currency, j.distance_meters, j.dropped_off_at").
		Joins("JOIN trips AS t ON t.id = j.trip_id").
		Where("t.driver_id = ? AND j.status = ? AND j.dropped_off_at >= ? AND j.dropped_off_at < ?",
			driverID, JoinDroppedOff, from, to).
		Order("j.dropped_off_at").
		Scan(&out).Error
	return out, err
}

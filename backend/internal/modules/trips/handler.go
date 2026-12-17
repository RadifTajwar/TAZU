package trips

import (
	"context"
	"math"
	"net/http"
	"strconv"
	"time"

	"github.com/go-chi/chi/v5"

	"tazu/backend/internal/modules/auth"
	"tazu/backend/internal/modules/users"
	"tazu/backend/internal/platform/geo"
	"tazu/backend/internal/platform/httpx"
)

// LastPosition returns a driver's last known position (from the location module).
type LastPosition func(ctx context.Context, driverID uint64) (any, error)

type Handler struct {
	svc      *Service
	position LastPosition
}

func NewHandler(svc *Service, position LastPosition) *Handler {
	return &Handler{svc: svc, position: position}
}

var (
	riderOnly  = auth.RequireRole(users.RoleRider)
	driverOnly = auth.RequireRole(users.RoleDriver)
)

// TripRoutes mounts under /trips (authenticated).
func (h *Handler) TripRoutes(r chi.Router) {
	r.With(riderOnly).Get("/", h.search)
	r.With(driverOnly).Post("/", h.create)
	r.With(driverOnly).Post("/route-preview", h.routePreview)
	r.With(driverOnly).Get("/mine", h.mine)
	r.With(driverOnly).Get("/earnings", h.earnings)
	r.Get("/{id}", h.get)
	r.With(riderOnly).Post("/{id}/quote", h.quote)
	r.With(riderOnly).Post("/{id}/join", h.join)
	r.With(riderOnly).Get("/{id}/driver-location", h.driverLocation)
	r.With(driverOnly).Get("/{id}/requests", h.requests)
	r.With(driverOnly).Post("/{id}/start", h.tripAction(h.svc.StartTrip))
	r.With(driverOnly).Post("/{id}/complete", h.tripAction(h.svc.CompleteTrip))
	r.With(driverOnly).Post("/{id}/cancel", h.tripAction(h.svc.CancelTrip))
}

// JoinRoutes mounts under /joins (authenticated).
func (h *Handler) JoinRoutes(r chi.Router) {
	r.With(riderOnly).Get("/mine", h.myJoins)
	r.Get("/{id}", h.getJoin)
	r.With(riderOnly).Post("/{id}/withdraw", h.joinAction(h.svc.Withdraw))
	r.With(driverOnly).Post("/{id}/accept", h.joinAction(h.svc.AcceptJoin))
	r.With(driverOnly).Post("/{id}/reject", h.joinAction(h.svc.RejectJoin))
	r.With(driverOnly).Post("/{id}/drop", h.joinAction(h.svc.DropRider))
	r.With(driverOnly).Post("/{id}/pickup", h.joinAction(h.svc.PickUp))
	r.With(driverOnly).Post("/{id}/dropoff", h.joinAction(h.svc.DropOff))
}

func caller(r *http.Request) auth.Claims { return auth.FromContext(r.Context()) }

func (h *Handler) create(w http.ResponseWriter, r *http.Request) {
	var in CreateTripInput
	if err := httpx.Decode(r, &in); err != nil {
		httpx.Error(w, http.StatusBadRequest, err.Error())
		return
	}
	t, err := h.svc.CreateTrip(r.Context(), caller(r).UserID, in)
	if err != nil {
		httpx.Fail(w, err)
		return
	}
	httpx.JSON(w, http.StatusCreated, map[string]any{"trip": t})
}

func (h *Handler) routePreview(w http.ResponseWriter, r *http.Request) {
	var body struct {
		Stops []Stop `json:"stops"`
	}
	if err := httpx.Decode(r, &body); err != nil {
		httpx.Error(w, http.StatusBadRequest, err.Error())
		return
	}
	route, err := h.svc.RoutePreview(r.Context(), caller(r).UserID, body.Stops)
	if err != nil {
		httpx.Fail(w, err)
		return
	}
	httpx.JSON(w, http.StatusOK, map[string]any{
		"route_polyline": route.Polyline, "distance_meters": math.Round(route.DistanceMeters),
		"duration_seconds": math.Round(route.DurationSeconds), "road_route": route.Road,
	})
}

func (h *Handler) mine(w http.ResponseWriter, r *http.Request) {
	ts, err := h.svc.DriverTrips(r.Context(), caller(r).UserID, r.URL.Query().Get("past") == "true")
	if err != nil {
		httpx.Fail(w, err)
		return
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"trips": ts})
}

// earnings: GET /trips/earnings?from=<RFC 3339>&to=<RFC 3339> (default: the last 7 days, at most 366 days).
func (h *Handler) earnings(w http.ResponseWriter, r *http.Request) {
	q := r.URL.Query()
	to, from := time.Now(), time.Time{}
	var err error
	if raw := q.Get("to"); raw != "" {
		if to, err = time.Parse(time.RFC3339, raw); err != nil {
			httpx.Error(w, http.StatusBadRequest, "to must be an RFC 3339 time")
			return
		}
	}
	from = to.AddDate(0, 0, -7)
	if raw := q.Get("from"); raw != "" {
		if from, err = time.Parse(time.RFC3339, raw); err != nil {
			httpx.Error(w, http.StatusBadRequest, "from must be an RFC 3339 time")
			return
		}
	}
	if !from.Before(to) || to.Sub(from) > 366*24*time.Hour {
		httpx.Error(w, http.StatusBadRequest, "from must be before to, at most a year apart")
		return
	}
	rides, err := h.svc.Earnings(r.Context(), caller(r).UserID, from.UTC(), to.UTC())
	if err != nil {
		httpx.Fail(w, err)
		return
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"earnings": rides})
}

// search: GET /trips?pickup_lat=&pickup_lng=&dropoff_lat=&dropoff_lng=&at=<RFC 3339>
func (h *Handler) search(w http.ResponseWriter, r *http.Request) {
	q := r.URL.Query()
	var in SearchInput
	if q.Has("pickup_lat") || q.Has("dropoff_lat") {
		p, okP := point(q.Get("pickup_lat"), q.Get("pickup_lng"))
		d, okD := point(q.Get("dropoff_lat"), q.Get("dropoff_lng"))
		if !okP || !okD {
			httpx.Error(w, http.StatusBadRequest, "pickup_lat, pickup_lng, dropoff_lat and dropoff_lng must all be valid")
			return
		}
		in.Pickup, in.Dropoff = &p, &d
	}
	if raw := q.Get("at"); raw != "" {
		at, err := time.Parse(time.RFC3339, raw)
		if err != nil {
			httpx.Error(w, http.StatusBadRequest, "at must be an RFC 3339 time")
			return
		}
		in.At = &at
	}
	ts, err := h.svc.Search(r.Context(), caller(r).UserID, in)
	if err != nil {
		httpx.Fail(w, err)
		return
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"trips": ts})
}

func point(lat, lng string) (geo.Point, bool) {
	a, err1 := strconv.ParseFloat(lat, 64)
	b, err2 := strconv.ParseFloat(lng, 64)
	p := geo.Point{Lat: a, Lng: b}
	return p, err1 == nil && err2 == nil && p.Valid()
}

func (h *Handler) get(w http.ResponseWriter, r *http.Request) {
	id, ok := idParam(w, r)
	if !ok {
		return
	}
	c := caller(r)
	var (
		t   *TripView
		err error
	)
	if c.Role == users.RoleDriver {
		t, err = h.svc.TripForDriver(r.Context(), c.UserID, id)
	} else {
		t, err = h.svc.TripForRider(r.Context(), c.UserID, id)
	}
	if err != nil {
		httpx.Fail(w, err)
		return
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"trip": t})
}

func (h *Handler) quote(w http.ResponseWriter, r *http.Request) {
	id, ok := idParam(w, r)
	if !ok {
		return
	}
	var body struct {
		Pickup  geo.Point `json:"pickup"`
		Dropoff geo.Point `json:"dropoff"`
	}
	if err := httpx.Decode(r, &body); err != nil {
		httpx.Error(w, http.StatusBadRequest, err.Error())
		return
	}
	m, err := h.svc.Quote(r.Context(), id, body.Pickup, body.Dropoff)
	if err != nil {
		httpx.Fail(w, err)
		return
	}
	httpx.JSON(w, http.StatusOK, m)
}

func (h *Handler) join(w http.ResponseWriter, r *http.Request) {
	id, ok := idParam(w, r)
	if !ok {
		return
	}
	var in JoinInput
	if err := httpx.Decode(r, &in); err != nil {
		httpx.Error(w, http.StatusBadRequest, err.Error())
		return
	}
	j, err := h.svc.RequestJoin(r.Context(), caller(r).UserID, id, in)
	if err != nil {
		httpx.Fail(w, err)
		return
	}
	httpx.JSON(w, http.StatusCreated, map[string]any{"join": j})
}

func (h *Handler) driverLocation(w http.ResponseWriter, r *http.Request) {
	id, ok := idParam(w, r)
	if !ok {
		return
	}
	t, err := h.svc.RidingOn(r.Context(), caller(r).UserID, id)
	if err != nil {
		httpx.Fail(w, err)
		return
	}
	pos, err := h.position(r.Context(), t.DriverID)
	if err != nil {
		httpx.Fail(w, err)
		return
	}
	httpx.JSON(w, http.StatusOK, pos)
}

func (h *Handler) requests(w http.ResponseWriter, r *http.Request) {
	id, ok := idParam(w, r)
	if !ok {
		return
	}
	js, err := h.svc.TripRequests(r.Context(), caller(r).UserID, id)
	if err != nil {
		httpx.Fail(w, err)
		return
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"requests": js})
}

func (h *Handler) tripAction(fn func(ctx context.Context, driverID, tripID uint64) (*TripView, error)) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		id, ok := idParam(w, r)
		if !ok {
			return
		}
		t, err := fn(r.Context(), caller(r).UserID, id)
		if err != nil {
			httpx.Fail(w, err)
			return
		}
		httpx.JSON(w, http.StatusOK, map[string]any{"trip": t})
	}
}

func (h *Handler) myJoins(w http.ResponseWriter, r *http.Request) {
	js, err := h.svc.RiderJoins(r.Context(), caller(r).UserID)
	if err != nil {
		httpx.Fail(w, err)
		return
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"joins": js})
}

func (h *Handler) getJoin(w http.ResponseWriter, r *http.Request) {
	id, ok := idParam(w, r)
	if !ok {
		return
	}
	c := caller(r)
	j, err := h.svc.JoinForUser(r.Context(), c.UserID, c.Role, id)
	if err != nil {
		httpx.Fail(w, err)
		return
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"join": j})
}

func (h *Handler) joinAction(fn func(ctx context.Context, userID, joinID uint64) (*JoinView, error)) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		id, ok := idParam(w, r)
		if !ok {
			return
		}
		j, err := fn(r.Context(), caller(r).UserID, id)
		if err != nil {
			httpx.Fail(w, err)
			return
		}
		httpx.JSON(w, http.StatusOK, map[string]any{"join": j})
	}
}

func idParam(w http.ResponseWriter, r *http.Request) (uint64, bool) {
	id, err := httpx.IDParam(r, "id")
	if err != nil {
		httpx.Error(w, http.StatusBadRequest, "invalid id")
		return 0, false
	}
	return id, true
}

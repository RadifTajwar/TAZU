package server_test

// API tests: the whole HTTP server against a real MySQL and Redis.
//
//	TAZU_TEST_MYSQL_DSN='tazu:tazu@tcp(localhost:3306)/tazu?parseTime=true&multiStatements=true' \
//	TAZU_TEST_REDIS_ADDR=localhost:6379 go test ./internal/server/
//
// Skipped when TAZU_TEST_MYSQL_DSN is not set. Every test registers new phone
// numbers, so the database doesn't need to be empty.

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"math"
	"math/rand/v2"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"strings"
	"testing"
	"time"

	"gorm.io/gorm"

	"tazu/backend/internal/config"
	"tazu/backend/internal/platform/cache"
	"tazu/backend/internal/platform/database"
	"tazu/backend/internal/server"
	"tazu/backend/migrations"
)

var (
	jatrabari   = pt(23.7104, 90.4348)
	chankharpul = pt(23.7236, 90.3985)
	gulshan1    = pt(23.7806, 90.4163)
	moghbazar   = pt(23.7521, 90.4054) // ~200 m off the route
	tejgaon     = pt(23.7639, 90.3925) // ~1.1 km off the route
	mirpur      = pt(23.8223, 90.3654) // nowhere near it
)

func pt(lat, lng float64) map[string]any { return map[string]any{"lat": lat, "lng": lng} }

func stop(p map[string]any, name string) map[string]any {
	return map[string]any{"lat": p["lat"], "lng": p["lng"], "address": name}
}

var (
	api    *httptest.Server
	testDB *gorm.DB
	// apiNoDocs is the same server with REQUIRE_DRIVER_DOCUMENTS off (the default).
	apiNoDocs *httptest.Server
)

func TestMain(m *testing.M) {
	dsn := os.Getenv("TAZU_TEST_MYSQL_DSN")
	if dsn == "" {
		fmt.Println("skipping API tests: set TAZU_TEST_MYSQL_DSN")
		os.Exit(0)
	}
	redisAddr := os.Getenv("TAZU_TEST_REDIS_ADDR")
	if redisAddr == "" {
		redisAddr = "localhost:6379"
	}
	for k, v := range map[string]string{
		"APP_ENV": "development", "MYSQL_DSN": dsn, "REDIS_ADDR": redisAddr, "DEV_OTP_CODE": "123456",
		"JWT_SECRET": "test-secret", "FARE_PER_KM": "22", "ROUTE_MAX_DETOUR_KM": "0.5",
		"ROUTING_PROVIDER": "straight", // no network in tests
		"NOMINATIM_URL":    "off",
		"ADMIN_PASSWORD":   testAdminPassword,
		// Most tests cover the document review; TestDocumentsOptional covers the default.
		"REQUIRE_DRIVER_DOCUMENTS": "true",
	} {
		os.Setenv(k, v)
	}
	uploads, err := os.MkdirTemp("", "tazu-uploads")
	if err != nil {
		panic(err)
	}
	defer os.RemoveAll(uploads)
	os.Setenv("UPLOAD_DIR", uploads)
	cfg := config.Load()
	db, err := database.Open(cfg.MySQLDSN, false)
	if err != nil {
		panic(err)
	}
	testDB = db
	if err := database.Migrate(db, migrations.FS); err != nil {
		panic(err)
	}
	rdb, err := cache.Open(cfg.RedisAddr, "", 0)
	if err != nil {
		panic(err)
	}
	api = httptest.NewServer(server.New(cfg, db, rdb))
	noDocs := cfg
	noDocs.RequireDriverDocuments = false
	apiNoDocs = httptest.NewServer(server.New(noDocs, db, rdb))
	code := m.Run()
	api.Close()
	apiNoDocs.Close()
	os.RemoveAll(uploads)
	os.Exit(code)
}

// --- a tiny client ---

type user struct {
	t     *testing.T
	token string
	id    uint64
	phone string
}

type resp struct {
	status int
	body   map[string]any
	raw    string
}

func call(t *testing.T, token, method, path string, body any) resp {
	t.Helper()
	var buf io.Reader
	if body != nil {
		b, _ := json.Marshal(body)
		buf = bytes.NewReader(b)
	}
	req, _ := http.NewRequest(method, api.URL+"/api/v1"+path, buf)
	req.Header.Set("Content-Type", "application/json")
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	res, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	defer res.Body.Close()
	raw, _ := io.ReadAll(res.Body)
	out := resp{status: res.StatusCode, raw: string(raw)}
	_ = json.Unmarshal(raw, &out.body)
	return out
}

func (u *user) do(method, path string, body any) resp {
	u.t.Helper()
	return call(u.t, u.token, method, path, body)
}

func (u *user) ok(method, path string, body any) map[string]any {
	u.t.Helper()
	r := u.do(method, path, body)
	if r.status >= 300 {
		u.t.Fatalf("%s %s: %d %s", method, path, r.status, r.raw)
	}
	return r.body
}

// fails asserts the call is refused with [status] and an error mentioning [want].
func (u *user) fails(status int, want, method, path string, body any) {
	u.t.Helper()
	r := u.do(method, path, body)
	if r.status != status {
		u.t.Fatalf("%s %s: want %d, got %d %s", method, path, status, r.status, r.raw)
	}
	if want != "" && !strings.Contains(strings.ToLower(fmt.Sprint(r.body["error"])), strings.ToLower(want)) {
		u.t.Fatalf("%s %s: error %q doesn't mention %q", method, path, r.body["error"], want)
	}
}

func newPhone() string { return fmt.Sprintf("017%08d", rand.IntN(100000000)) }

// signUp registers a rider, or a driver (bike) whose documents are uploaded and approved.
func signUp(t *testing.T, role, name string) *user {
	t.Helper()
	return signUpWith(t, role, name, "bike", role == "driver")
}

func signUpWith(t *testing.T, role, name, vehicle string, approve bool) *user {
	t.Helper()
	phone := newPhone()
	call(t, "", "POST", "/auth/otp/request", map[string]any{"phone": phone, "role": role})
	v := call(t, "", "POST", "/auth/otp/verify", map[string]any{"phone": phone, "role": role, "code": "123456"})
	if v.status != 200 || v.body["registered"] != false {
		t.Fatalf("verify: %d %s", v.status, v.raw)
	}
	body := map[string]any{"registration_token": v.body["registration_token"], "name": name}
	if role == "driver" {
		body["vehicle_type"] = vehicle
		body["vehicle_model"] = "Honda CB Hornet"
		body["vehicle_plate"] = "DHAKA METRO-HA 12-3456"
	}
	r := call(t, "", "POST", "/auth/register", body)
	if r.status != 201 {
		t.Fatalf("register: %d %s", r.status, r.raw)
	}
	u := &user{t: t, token: r.body["token"].(string), id: uint64(r.body["user_id"].(float64)), phone: phone}
	if approve {
		u.getApproved() // only approved drivers may post trips
	}
	return u
}

func id(m map[string]any, key string) int {
	return int(m[key].(map[string]any)["id"].(float64))
}

func (u *user) postTrip(departIn time.Duration, seats int) int {
	u.t.Helper()
	return id(u.ok("POST", "/trips/", map[string]any{
		"stops":        []any{stop(jatrabari, "Jatrabari"), stop(chankharpul, "Chankharpul"), stop(gulshan1, "Gulshan 1")},
		"departure_at": time.Now().Add(departIn).Format(time.RFC3339),
		"seats":        seats,
	}), "trip")
}

func bid(pickup, dropoff map[string]any, amount int) map[string]any {
	return map[string]any{
		"pickup": pickup, "pickup_address": "A", "dropoff": dropoff, "dropoff_address": "B", "bid_amount": amount,
	}
}

// --- auth ---

func TestAuth(t *testing.T) {
	phone := newPhone()
	call(t, "", "POST", "/auth/otp/request", map[string]any{"phone": phone, "role": "rider"})
	if r := call(t, "", "POST", "/auth/otp/verify", map[string]any{"phone": phone, "role": "rider", "code": "000000"}); r.status < 400 {
		t.Fatalf("wrong code accepted: %d", r.status)
	}
	v := call(t, "", "POST", "/auth/otp/verify", map[string]any{"phone": phone, "role": "rider", "code": "123456"})
	reg, _ := v.body["registration_token"].(string)
	if reg == "" {
		t.Fatalf("no registration token: %s", v.raw)
	}
	if r := call(t, reg, "GET", "/users/me", nil); r.status != 401 {
		t.Fatalf("registration token used as access token: %d", r.status)
	}
	if r := call(t, "", "POST", "/auth/register", map[string]any{"registration_token": reg, "name": "A"}); r.status != 400 {
		t.Fatalf("one-letter name: %d", r.status)
	}
	if r := call(t, "", "POST", "/auth/register", map[string]any{"registration_token": "nonsense", "name": "Rafi"}); r.status < 400 {
		t.Fatalf("bad registration token accepted: %d", r.status)
	}
	if r := call(t, "", "GET", "/users/me", nil); r.status != 401 {
		t.Fatalf("no token: %d", r.status)
	}

	// A driver must give a vehicle.
	dphone := newPhone()
	call(t, "", "POST", "/auth/otp/request", map[string]any{"phone": dphone, "role": "driver"})
	dv := call(t, "", "POST", "/auth/otp/verify", map[string]any{"phone": dphone, "role": "driver", "code": "123456"})
	if r := call(t, "", "POST", "/auth/register", map[string]any{"registration_token": dv.body["registration_token"], "name": "Karim"}); r.status != 400 {
		t.Fatalf("driver without vehicle: %d %s", r.status, r.raw)
	}

	// Signing in again with a registered number returns an access token, no registration.
	u := signUp(t, "rider", "Rafi Rider")
	call(t, "", "POST", "/auth/otp/request", map[string]any{"phone": u.phone, "role": "rider"})
	again := call(t, "", "POST", "/auth/otp/verify", map[string]any{"phone": u.phone, "role": "rider", "code": "123456"})
	if again.body["registered"] != true || again.body["token"] == nil {
		t.Fatalf("second sign-in: %s", again.raw)
	}
	// A code works once.
	if r := call(t, "", "POST", "/auth/otp/verify", map[string]any{"phone": u.phone, "role": "rider", "code": "123456"}); r.status < 400 {
		t.Fatalf("code reused: %d", r.status)
	}
}

func TestRoles(t *testing.T) {
	rider := signUp(t, "rider", "Rafi Rider")
	driver := signUp(t, "driver", "Karim Driver")
	rider.fails(403, "", "POST", "/trips/", map[string]any{"stops": []any{stop(jatrabari, "J"), stop(gulshan1, "G")}})
	trip := driver.postTrip(time.Hour, 1)
	driver.fails(403, "", "POST", fmt.Sprintf("/trips/%d/join", trip), bid(chankharpul, moghbazar, 9000))
	join := id(rider.ok("POST", fmt.Sprintf("/trips/%d/join", trip), bid(chankharpul, moghbazar, 9000)), "join")
	rider.fails(403, "", "POST", fmt.Sprintf("/joins/%d/accept", join), nil)

	// Another driver can't act on this trip or its requests.
	other := signUp(t, "driver", "Other Driver")
	if r := other.do("POST", fmt.Sprintf("/joins/%d/accept", join), nil); r.status != 404 && r.status != 403 {
		t.Fatalf("other driver accepted: %d %s", r.status, r.raw)
	}
	if r := other.do("POST", fmt.Sprintf("/trips/%d/start", trip), nil); r.status != 404 && r.status != 403 {
		t.Fatalf("other driver started trip: %d %s", r.status, r.raw)
	}
	if r := other.do("GET", fmt.Sprintf("/trips/%d/requests", trip), nil); r.status != 404 && r.status != 403 {
		t.Fatalf("other driver read requests: %d %s", r.status, r.raw)
	}
}

// --- posting trips ---

func TestPostTripValidation(t *testing.T) {
	d := signUp(t, "driver", "Karim Driver")
	soon := time.Now().Add(time.Hour).Format(time.RFC3339)
	d.fails(400, "", "POST", "/trips/", map[string]any{"stops": []any{stop(jatrabari, "J")}, "departure_at": soon, "seats": 1})
	d.fails(400, "", "POST", "/trips/", map[string]any{
		"stops": []any{stop(jatrabari, "J"), stop(gulshan1, "G")}, "departure_at": time.Now().Add(-time.Hour).Format(time.RFC3339), "seats": 1,
	})
	// A bike carries one rider, whatever seats are asked for.
	bike := d.ok("POST", "/trips/", map[string]any{
		"stops": []any{stop(jatrabari, "J"), stop(gulshan1, "G")}, "departure_at": soon, "seats": 3,
	})["trip"].(map[string]any)
	if bike["seats_total"].(float64) != 1 {
		t.Fatalf("bike trip with %v seats", bike["seats_total"])
	}
	d.fails(400, "", "POST", "/trips/", map[string]any{ // same place twice
		"stops": []any{stop(jatrabari, "J"), stop(jatrabari, "J")}, "departure_at": soon, "seats": 1,
	})
	d.fails(400, "", "POST", "/trips/", map[string]any{ // not a real coordinate
		"stops": []any{map[string]any{"lat": 123.0, "lng": 90.4, "address": "x"}, stop(gulshan1, "G")}, "departure_at": soon, "seats": 1,
	})
	trip := d.ok("POST", "/trips/", map[string]any{
		"stops": []any{stop(jatrabari, "Jatrabari"), stop(gulshan1, "Gulshan 1")}, "departure_at": soon, "seats": 1,
	})["trip"].(map[string]any)
	if trip["status"] != "scheduled" || trip["distance_meters"].(float64) < 8000 {
		t.Fatalf("trip: %v", trip)
	}
}

// --- search, quote, corridor ---

func TestSearchQuoteAndCorridor(t *testing.T) {
	d := signUp(t, "driver", "Karim Driver")
	r := signUp(t, "rider", "Rafi Rider")
	// Leaving soon, so it is among the first 50 even when earlier test runs left trips behind.
	trip := d.postTrip(5*time.Minute, 1)

	found := func(q string) bool {
		for _, x := range r.ok("GET", "/trips/"+q, nil)["trips"].([]any) {
			if int(x.(map[string]any)["id"].(float64)) == trip {
				return true
			}
		}
		return false
	}
	q := func(a, b map[string]any) string {
		return fmt.Sprintf("?pickup_lat=%v&pickup_lng=%v&dropoff_lat=%v&dropoff_lng=%v", a["lat"], a["lng"], b["lat"], b["lng"])
	}
	if !found("") {
		t.Fatal("trip not in the list of upcoming trips")
	}
	if !found(q(chankharpul, moghbazar)) {
		t.Fatal("trip not found for a pickup and dropoff on its way")
	}
	if found(q(moghbazar, chankharpul)) {
		t.Fatal("trip found going the wrong way")
	}
	if found(q(chankharpul, mirpur)) {
		t.Fatal("trip found for a dropoff far from its route")
	}
	// Only pickup given: not a valid filter, should not crash.
	if res := r.do("GET", fmt.Sprintf("/trips/?pickup_lat=%v&pickup_lng=%v", chankharpul["lat"], chankharpul["lng"]), nil); res.status >= 500 {
		t.Fatalf("half a query: %d", res.status)
	}

	path := fmt.Sprintf("/trips/%d/quote", trip)
	m := r.ok("POST", path, map[string]any{"pickup": chankharpul, "dropoff": moghbazar})
	fare := int(m["estimated_fare"].(float64))
	dist := m["distance_meters"].(float64)
	want := int((dist/1000*22)+0.999999) * 100
	if fare < want-100 || fare > want+100 {
		t.Fatalf("fare %d for %.0f m, want ~%d (22 BDT/km rounded up)", fare, dist, want)
	}
	r.fails(422, "within 500 m", "POST", path, map[string]any{"pickup": chankharpul, "dropoff": tejgaon})
	r.fails(422, "", "POST", path, map[string]any{"pickup": moghbazar, "dropoff": chankharpul})
	r.fails(400, "", "POST", path, map[string]any{"pickup": chankharpul})
	r.fails(404, "", "POST", "/trips/999999999/quote", map[string]any{"pickup": chankharpul, "dropoff": moghbazar})
}

// --- bidding ---

func TestBidRules(t *testing.T) {
	d := signUp(t, "driver", "Karim Driver")
	r := signUp(t, "rider", "Rafi Rider")
	trip := d.postTrip(time.Hour, 1)
	path := fmt.Sprintf("/trips/%d/join", trip)

	r.fails(400, "", "POST", path, bid(chankharpul, moghbazar, -500))
	r.fails(400, "too high", "POST", path, bid(chankharpul, moghbazar, 10_000_000))
	r.fails(400, "", "POST", path, bid(chankharpul, moghbazar, 12345)) // whole taka only
	r.fails(422, "", "POST", path, bid(chankharpul, tejgaon, 9000))
	// No amount means "the estimate".
	first := r.ok("POST", path, bid(chankharpul, moghbazar, 0))["join"].(map[string]any)
	if first["bid_amount"] != first["estimated_fare"] {
		t.Fatalf("bid without amount: %v vs estimate %v", first["bid_amount"], first["estimated_fare"])
	}
	join := int(first["id"].(float64))
	r.fails(409, "", "POST", path, bid(chankharpul, moghbazar, 9500)) // one open bid per trip

	// The driver sees the bid without the rider's phone; the rider can't see the driver's phone either.
	reqs := d.ok("GET", fmt.Sprintf("/trips/%d/requests", trip), nil)["requests"].([]any)
	if len(reqs) != 1 {
		t.Fatalf("requests: %v", reqs)
	}
	if rider := reqs[0].(map[string]any)["rider"].(map[string]any); rider["phone"] != nil {
		t.Fatal("rider phone shown before accept")
	}
	if drv, _ := r.ok("GET", fmt.Sprintf("/joins/%d", join), nil)["join"].(map[string]any)["trip"].(map[string]any)["driver"].(map[string]any); drv["phone"] != nil {
		t.Fatal("driver phone shown before accept")
	}

	// Withdraw, then bid again.
	r.ok("POST", fmt.Sprintf("/joins/%d/withdraw", join), nil)
	r.fails(409, "", "POST", fmt.Sprintf("/joins/%d/withdraw", join), nil)
	d.fails(409, "", "POST", fmt.Sprintf("/joins/%d/accept", join), nil) // withdrawn
	join2 := id(r.ok("POST", path, bid(chankharpul, moghbazar, 9500)), "join")
	d.ok("POST", fmt.Sprintf("/joins/%d/reject", join2), nil)
	d.fails(409, "", "POST", fmt.Sprintf("/joins/%d/accept", join2), nil) // rejected stays rejected

	// No bids on a trip that has ended.
	d.ok("POST", fmt.Sprintf("/trips/%d/start", trip), nil)
	d.ok("POST", fmt.Sprintf("/trips/%d/complete", trip), nil)
	late := signUp(t, "rider", "Late Rider")
	late.fails(409, "over", "POST", path, bid(chankharpul, moghbazar, 9000))
}

func TestAcceptFillsSeatsAndWithdrawsOtherBids(t *testing.T) {
	d := signUp(t, "driver", "Karim Driver")
	d2 := signUp(t, "driver", "Second Driver")
	a := signUp(t, "rider", "Rider A")
	b := signUp(t, "rider", "Rider B")
	trip := d.postTrip(time.Hour, 1)
	other := d2.postTrip(time.Hour, 1)

	ja := id(a.ok("POST", fmt.Sprintf("/trips/%d/join", trip), bid(chankharpul, moghbazar, 9000)), "join")
	jaOther := id(a.ok("POST", fmt.Sprintf("/trips/%d/join", other), bid(chankharpul, moghbazar, 9000)), "join")
	jb := id(b.ok("POST", fmt.Sprintf("/trips/%d/join", trip), bid(chankharpul, moghbazar, 8000)), "join")

	accepted := d.ok("POST", fmt.Sprintf("/joins/%d/accept", ja), nil)["join"].(map[string]any)
	if accepted["status"] != "accepted" {
		t.Fatalf("accept: %v", accepted)
	}
	status := func(u *user, join int) string {
		return u.ok("GET", fmt.Sprintf("/joins/%d", join), nil)["join"].(map[string]any)["status"].(string)
	}
	if s := status(b, jb); s != "rejected" {
		t.Fatalf("the last seat was taken but B's bid is %q", s)
	}
	if s := status(a, jaOther); s != "withdrawn" {
		t.Fatalf("A was accepted but their bid on another trip is %q", s)
	}
	// A can't bid elsewhere while their ride is on.
	a.fails(409, "", "POST", fmt.Sprintf("/trips/%d/join", other), bid(chankharpul, moghbazar, 9000))

	// Phones are shared after accept.
	j := a.ok("GET", fmt.Sprintf("/joins/%d", ja), nil)["join"].(map[string]any)
	if j["trip"].(map[string]any)["driver"].(map[string]any)["phone"] != d.phone {
		t.Fatalf("driver phone not shown to accepted rider: %v", j["trip"])
	}
	reqs := d.ok("GET", fmt.Sprintf("/trips/%d/requests", trip), nil)["requests"].([]any)
	for _, x := range reqs {
		m := x.(map[string]any)
		if int(m["id"].(float64)) == ja && m["rider"].(map[string]any)["phone"] != a.phone {
			t.Fatalf("rider phone not shown to driver after accept: %v", m)
		}
	}

	// The trip is full: a new rider can't bid.
	c := signUp(t, "rider", "Rider C")
	c.fails(409, "", "POST", fmt.Sprintf("/trips/%d/join", trip), bid(chankharpul, moghbazar, 9000))
}

func TestCarSeats(t *testing.T) {
	d := signUpWith(t, "driver", "Car Driver", "car", true)
	d.fails(400, "", "POST", "/trips/", map[string]any{
		"stops": []any{stop(jatrabari, "J"), stop(gulshan1, "G")}, "departure_at": time.Now().Add(time.Hour).Format(time.RFC3339), "seats": 5,
	})
	trip := d.postTrip(time.Hour, 2)
	a, b, c := signUp(t, "rider", "A Rider"), signUp(t, "rider", "B Rider"), signUp(t, "rider", "C Rider")
	path := fmt.Sprintf("/trips/%d/join", trip)
	ja := id(a.ok("POST", path, bid(chankharpul, moghbazar, 9000)), "join")
	jb := id(b.ok("POST", path, bid(chankharpul, moghbazar, 9000)), "join")
	jc := id(c.ok("POST", path, bid(chankharpul, moghbazar, 9000)), "join")
	d.ok("POST", fmt.Sprintf("/joins/%d/accept", ja), nil)
	if s := c.ok("GET", fmt.Sprintf("/joins/%d", jc), nil)["join"].(map[string]any)["status"]; s != "pending" {
		t.Fatalf("one seat still free but C is %v", s)
	}
	d.ok("POST", fmt.Sprintf("/joins/%d/accept", jb), nil)
	if s := c.ok("GET", fmt.Sprintf("/joins/%d", jc), nil)["join"].(map[string]any)["status"]; s != "rejected" {
		t.Fatalf("car full but C is %v", s)
	}
}

// --- the ride ---

func TestRideToTheEnd(t *testing.T) {
	d := signUp(t, "driver", "Karim Driver")
	r := signUp(t, "rider", "Rafi Rider")
	trip := d.postTrip(time.Hour, 1)
	join := id(r.ok("POST", fmt.Sprintf("/trips/%d/join", trip), bid(chankharpul, moghbazar, 9000)), "join")
	d.ok("POST", fmt.Sprintf("/joins/%d/accept", join), nil)

	d.fails(409, "start the trip", "POST", fmt.Sprintf("/joins/%d/pickup", join), nil)
	d.fails(409, "", "POST", fmt.Sprintf("/trips/%d/complete", trip), nil) // not started
	d.ok("POST", fmt.Sprintf("/trips/%d/start", trip), nil)
	d.fails(409, "", "POST", fmt.Sprintf("/trips/%d/start", trip), nil)   // twice
	d.fails(409, "", "POST", fmt.Sprintf("/joins/%d/dropoff", join), nil) // not on board yet

	// Live location reaches the rider only once the trip runs.
	d.ok("POST", "/drivers/me/location", map[string]any{"lat": 23.72, "lng": 90.40, "heading": 0})
	if res := r.do("GET", fmt.Sprintf("/trips/%d/driver-location", trip), nil); res.status != 200 {
		t.Fatalf("driver location for accepted rider: %d %s", res.status, res.raw)
	}
	stranger := signUp(t, "rider", "Stranger")
	if res := stranger.do("GET", fmt.Sprintf("/trips/%d/driver-location", trip), nil); res.status < 400 {
		t.Fatalf("a rider not on the trip can follow the driver: %d", res.status)
	}

	d.ok("POST", fmt.Sprintf("/joins/%d/pickup", join), nil)
	d.fails(409, "still on board", "POST", fmt.Sprintf("/trips/%d/complete", trip), nil)
	if r := d.do("POST", fmt.Sprintf("/trips/%d/complete", trip), nil); r.body["error"] != "A rider is still on board. Drop them off before you finish the trip." {
		t.Fatalf("on-board message: %v", r.body["error"])
	}
	d.fails(409, "", "POST", fmt.Sprintf("/trips/%d/cancel", trip), nil)
	r.fails(409, "", "POST", fmt.Sprintf("/joins/%d/withdraw", join), nil) // can't withdraw on board

	d.ok("POST", fmt.Sprintf("/joins/%d/dropoff", join), nil)
	pay := r.ok("GET", fmt.Sprintf("/payments/joins/%d", join), nil)
	if amount, _ := pay["amount"].(float64); int(amount) != 9000 || pay["method"] != "cash" {
		t.Fatalf("payment: %v", pay)
	}
	// The cash shows up in the driver's earnings, and only theirs.
	earned := d.ok("GET", "/trips/earnings", nil)["earnings"].([]any)
	if len(earned) != 1 || earned[0].(map[string]any)["amount"] != 9000.0 ||
		int(earned[0].(map[string]any)["join_id"].(float64)) != join {
		t.Fatalf("earnings: %v", earned)
	}
	other := signUp(t, "driver", "Other driver")
	if e := other.ok("GET", "/trips/earnings", nil)["earnings"].([]any); len(e) != 0 {
		t.Fatalf("another driver sees earnings: %v", e)
	}
	d.fails(400, "", "GET", "/trips/earnings?from=2026-01-01T00:00:00Z&to=2025-01-01T00:00:00Z", nil)
	r.fails(403, "", "GET", "/trips/earnings", nil)
	d.ok("POST", fmt.Sprintf("/trips/%d/complete", trip), nil)
	// The past trip says it carried a rider (its seats_taken is back to 0).
	for _, x := range d.ok("GET", "/trips/mine?past=true", nil)["trips"].([]any) {
		m := x.(map[string]any)
		if int(m["id"].(float64)) == trip && m["riders_carried"] != 1.0 {
			t.Fatalf("finished trip riders_carried = %v", m["riders_carried"])
		}
	}
	if s := r.ok("GET", fmt.Sprintf("/joins/%d", join), nil)["join"].(map[string]any)["status"]; s != "dropped_off" {
		t.Fatalf("after the trip the ride is %v", s)
	}
	// The rider can bid on other trips again.
	trip2 := d.postTrip(2*time.Hour, 1)
	r.ok("POST", fmt.Sprintf("/trips/%d/join", trip2), bid(chankharpul, moghbazar, 9000))
}

func TestCancelTripClosesRequests(t *testing.T) {
	d := signUp(t, "driver", "Karim Driver")
	a, b := signUp(t, "rider", "Rider A"), signUp(t, "rider", "Rider B")
	trip := d.postTrip(time.Hour, 1)
	ja := id(a.ok("POST", fmt.Sprintf("/trips/%d/join", trip), bid(chankharpul, moghbazar, 9000)), "join")
	jb := id(b.ok("POST", fmt.Sprintf("/trips/%d/join", trip), bid(chankharpul, moghbazar, 9000)), "join")
	d.ok("POST", fmt.Sprintf("/joins/%d/accept", ja), nil)
	d.ok("POST", fmt.Sprintf("/trips/%d/cancel", trip), nil)
	for _, c := range []struct {
		u    *user
		join int
	}{{a, ja}, {b, jb}} {
		s := c.u.ok("GET", fmt.Sprintf("/joins/%d", c.join), nil)["join"].(map[string]any)["status"]
		if s != "cancelled" && s != "rejected" {
			t.Fatalf("join %d after cancel: %v", c.join, s)
		}
	}
	// A cancelled trip is gone from search and can't be started.
	for _, x := range a.ok("GET", "/trips/", nil)["trips"].([]any) {
		if int(x.(map[string]any)["id"].(float64)) == trip {
			t.Fatal("cancelled trip still listed")
		}
	}
	d.fails(409, "", "POST", fmt.Sprintf("/trips/%d/start", trip), nil)
	// A, freed by the cancel, can bid again.
	a.ok("POST", fmt.Sprintf("/trips/%d/join", d.postTrip(2*time.Hour, 1)), bid(chankharpul, moghbazar, 9000))
}

func TestRoutePreview(t *testing.T) {
	d := signUp(t, "driver", "Karim Driver")
	m := d.ok("POST", "/trips/route-preview", map[string]any{"stops": []any{stop(jatrabari, "J"), stop(gulshan1, "G")}})
	if m["polyline"] == "" || m["distance_meters"].(float64) < 8000 {
		t.Fatalf("preview: %v", m)
	}
	d.fails(400, "", "POST", "/trips/route-preview", map[string]any{"stops": []any{stop(jatrabari, "J")}})
}

// --- races: double taps and two phones at once ---

func TestConcurrentAcceptsTakeOneSeat(t *testing.T) {
	d := signUp(t, "driver", "Karim Driver")
	trip := d.postTrip(time.Hour, 1)
	var joins []int
	for i := range 4 {
		r := signUp(t, "rider", fmt.Sprintf("Rider %d", i))
		joins = append(joins, id(r.ok("POST", fmt.Sprintf("/trips/%d/join", trip), bid(chankharpul, moghbazar, 9000)), "join"))
	}
	codes := make(chan int, len(joins))
	for _, j := range joins {
		go func() { codes <- d.do("POST", fmt.Sprintf("/joins/%d/accept", j), nil).status }()
	}
	accepted := 0
	for range joins {
		if <-codes == 200 {
			accepted++
		}
	}
	if accepted != 1 {
		t.Fatalf("%d riders accepted onto a 1-seat trip", accepted)
	}
	tr := d.ok("GET", fmt.Sprintf("/trips/%d", trip), nil)["trip"].(map[string]any)
	if tr["seats_taken"].(float64) != 1 {
		t.Fatalf("seats_taken = %v", tr["seats_taken"])
	}
}

func TestDoubleTapBidMakesOneRequest(t *testing.T) {
	d := signUp(t, "driver", "Karim Driver")
	r := signUp(t, "rider", "Rafi Rider")
	trip := d.postTrip(time.Hour, 1)
	codes := make(chan int, 5)
	for range 5 {
		go func() {
			codes <- r.do("POST", fmt.Sprintf("/trips/%d/join", trip), bid(chankharpul, moghbazar, 9000)).status
		}()
	}
	created := 0
	for range 5 {
		if <-codes == 201 {
			created++
		}
	}
	reqs := d.ok("GET", fmt.Sprintf("/trips/%d/requests", trip), nil)["requests"].([]any)
	if created != 1 || len(reqs) != 1 {
		t.Fatalf("5 quick taps made %d bids (%d requests)", created, len(reqs))
	}
}

func TestWebSocketTokenWorks(t *testing.T) {
	r := signUp(t, "rider", "Rafi Rider")
	// A plain GET (no upgrade) with a valid token gets past auth (400 from the upgrader, not 401).
	req, _ := http.NewRequest("GET", api.URL+"/ws?token="+r.token, nil)
	res, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	res.Body.Close()
	if res.StatusCode == 401 {
		t.Fatal("token in the query string rejected")
	}
	bad, _ := http.Get(api.URL + "/ws?token=nonsense")
	bad.Body.Close()
	if bad.StatusCode != 401 {
		t.Fatalf("bad ws token: %d", bad.StatusCode)
	}
}

func TestPlaceNames(t *testing.T) {
	r := signUp(t, "rider", "Rafi Rider")
	res := r.ok("GET", "/places/reverse?lat=23.7236&lng=90.3985", nil)
	if _, ok := res["name"]; !ok {
		t.Fatalf("reverse: %v", res)
	}
	r.fails(400, "", "GET", "/places/reverse?lat=abc&lng=90", nil)
	if res := call(t, "", "GET", "/places/reverse?lat=23.7&lng=90.4", nil); res.status != 401 {
		t.Fatalf("place names without signing in: %d", res.status)
	}
}

func TestExpiredTripsAreHidden(t *testing.T) {
	d := signUp(t, "driver", "Late Driver")
	r := signUp(t, "rider", "Rafi Rider")
	// Posted to leave in 5 minutes; the clock can't be moved here, so check the rule on a
	// trip whose departure we push into the past directly.
	trip := d.postTrip(5*time.Minute, 1)
	if err := testDB.Exec("UPDATE trips SET departure_at = ? WHERE id = ?", time.Now().Add(-time.Hour).UTC(), trip).Error; err != nil {
		t.Fatal(err)
	}
	for _, x := range r.ok("GET", "/trips/", nil)["trips"].([]any) {
		if int(x.(map[string]any)["id"].(float64)) == trip {
			t.Fatal("a trip due an hour ago that never started is still listed")
		}
	}
	r.fails(409, "hasn't started", "POST", fmt.Sprintf("/trips/%d/join", trip), bid(chankharpul, moghbazar, 9000))
	// The driver can still start it late.
	d.ok("POST", fmt.Sprintf("/trips/%d/start", trip), nil)
}

func TestBidFloor(t *testing.T) {
	d := signUp(t, "driver", "Karim Driver")
	r := signUp(t, "rider", "Rafi Rider")
	trip := d.postTrip(time.Hour, 1)
	r.fails(400, "half the estimate", "POST", fmt.Sprintf("/trips/%d/join", trip), bid(chankharpul, moghbazar, 100))
}

func TestTimeFilterWithoutPoints(t *testing.T) {
	d := signUp(t, "driver", "Karim Driver")
	r := signUp(t, "rider", "Rafi Rider")
	soon := d.postTrip(10*time.Minute, 1)
	tomorrow := d.postTrip(24*time.Hour, 1)
	listed := func(at time.Time) map[int]bool {
		got := map[int]bool{}
		q := "?at=" + url.QueryEscape(at.UTC().Format(time.RFC3339))
		for _, x := range r.ok("GET", "/trips/"+q, nil)["trips"].([]any) {
			got[int(x.(map[string]any)["id"].(float64))] = true
		}
		return got
	}
	// Picking "tomorrow" with no pins must not list a trip leaving in 10 minutes.
	got := listed(time.Now().Add(24 * time.Hour))
	if got[soon] {
		t.Fatal("trip leaving in 10 minutes listed for a time tomorrow")
	}
	if !got[tomorrow] {
		t.Fatal("trip leaving tomorrow not listed for that time")
	}
	if got := listed(time.Now().Add(15 * time.Minute)); !got[soon] || got[tomorrow] {
		t.Fatalf("time filter now: soon=%v tomorrow=%v", got[soon], got[tomorrow])
	}
}

// Radif's rule (Dec 17): several riders can bid on one trip; the driver sees
// every bid and chooses whom to accept (not necessarily the first or highest).
func TestSeveralBidsDriverChooses(t *testing.T) {
	d := signUp(t, "driver", "Karim Driver")
	trip := d.postTrip(time.Hour, 1)
	bids := []int{9000, 12000, 8000}
	joins := make([]int, len(bids))
	for i, amount := range bids {
		r := signUp(t, "rider", fmt.Sprintf("Rider %d", i))
		joins[i] = id(r.ok("POST", fmt.Sprintf("/trips/%d/join", trip), bid(chankharpul, moghbazar, amount)), "join")
	}
	reqs := d.ok("GET", fmt.Sprintf("/trips/%d/requests", trip), nil)["requests"].([]any)
	seen := map[int]int{}
	for _, x := range reqs {
		m := x.(map[string]any)
		seen[int(m["id"].(float64))] = int(m["bid_amount"].(float64))
		if m["status"] != "pending" || m["estimated_fare"] == nil {
			t.Fatalf("request: %v", m)
		}
	}
	for i, j := range joins {
		if seen[j] != bids[i] {
			t.Fatalf("driver sees bids %v, want all of %v", seen, bids)
		}
	}
	// The driver picks the lowest bid; on a 1-seat bike the others are then rejected.
	d.ok("POST", fmt.Sprintf("/joins/%d/accept", joins[2]), nil)
	for _, x := range d.ok("GET", fmt.Sprintf("/trips/%d/requests", trip), nil)["requests"].([]any) {
		m := x.(map[string]any)
		want := "rejected"
		if int(m["id"].(float64)) == joins[2] {
			want = "accepted"
		}
		if m["status"] != want {
			t.Fatalf("join %v is %v, want %s", m["id"], m["status"], want)
		}
	}
}

// Radif's rule (Dec 17): once the driver starts the trip, bidding is closed. The trip
// leaves riders' search, new bids are refused and bids still waiting are turned down.
func TestBiddingClosesWhenTripStarts(t *testing.T) {
	d := signUpWith(t, "driver", "Car Driver", "car", true)
	trip := d.postTrip(5*time.Minute, 3)
	path := fmt.Sprintf("/trips/%d/join", trip)
	a := signUp(t, "rider", "Rider A")
	b := signUp(t, "rider", "Rider B")
	ja := id(a.ok("POST", path, bid(chankharpul, moghbazar, 9000)), "join")
	jb := id(b.ok("POST", path, bid(chankharpul, moghbazar, 8000)), "join")
	d.ok("POST", fmt.Sprintf("/joins/%d/accept", ja), nil)

	listed := func(u *user) bool {
		for _, x := range u.ok("GET", "/trips/", nil)["trips"].([]any) {
			if int(x.(map[string]any)["id"].(float64)) == trip {
				return true
			}
		}
		return false
	}
	late := signUp(t, "rider", "Late Rider")
	if !listed(late) {
		t.Fatal("scheduled trip with free seats not listed")
	}

	d.ok("POST", fmt.Sprintf("/trips/%d/start", trip), nil)

	if listed(late) {
		t.Fatal("a started trip is still listed for riders")
	}
	late.fails(409, "bidding is closed", "POST", path, bid(chankharpul, moghbazar, 9000))
	status := func(u *user, join int) string {
		return u.ok("GET", fmt.Sprintf("/joins/%d", join), nil)["join"].(map[string]any)["status"].(string)
	}
	if s := status(b, jb); s != "rejected" {
		t.Fatalf("B's waiting bid is %q after the start, want rejected", s)
	}
	if s := status(a, ja); s != "accepted" {
		t.Fatalf("A was accepted before the start but is now %q", s)
	}
	// The accepted rider still rides: picked up and dropped off as usual.
	d.ok("POST", fmt.Sprintf("/joins/%d/pickup", ja), nil)
	d.ok("POST", fmt.Sprintf("/joins/%d/dropoff", ja), nil)
	d.ok("POST", fmt.Sprintf("/trips/%d/complete", trip), nil)
}

// By default (REQUIRE_DRIVER_DOCUMENTS off) a new driver posts and drives a trip
// right after sign-up, without uploading any documents.
func TestDocumentsOptional(t *testing.T) {
	withDocs := api
	api = apiNoDocs
	defer func() { api = withDocs }()

	d := signUpWith(t, "driver", "Fresh driver", "bike", false)
	o := d.ok("GET", "/drivers/me/documents", nil)
	if o["required"] != false || o["can_drive"] != true || o["status"] == "approved" {
		t.Fatalf("overview with documents optional: %v", o)
	}
	trip := d.postTrip(time.Hour, 1)
	d.ok("POST", fmt.Sprintf("/trips/%d/start", trip), nil)

	// The same driver is blocked where documents are required.
	api = withDocs
	if o := d.ok("GET", "/drivers/me/documents", nil); o["required"] != true || o["can_drive"] != false {
		t.Fatalf("overview with documents required: %v", o)
	}
	d.fails(403, "upload your documents", "POST", "/trips/", map[string]any{
		"stops":        []any{stop(jatrabari, "Jatrabari"), stop(gulshan1, "Gulshan 1")},
		"departure_at": time.Now().Add(2 * time.Hour).Format(time.RFC3339),
		"seats":        1,
	})
}

// A rider can take the driver's whole route: pickup at the start, dropoff at the end,
// priced at 22 BDT per km of the full road route.
func TestFullRide(t *testing.T) {
	d := signUp(t, "driver", "Full route driver")
	trip := d.postTrip(time.Hour, 1)
	r := signUp(t, "rider", "Full ride rider")
	path := fmt.Sprintf("/trips/%d/quote", trip)
	m := r.ok("POST", path, map[string]any{"pickup": jatrabari, "dropoff": gulshan1})
	tripView := r.ok("GET", fmt.Sprintf("/trips/%d", trip), nil)["trip"].(map[string]any)
	full := tripView["distance_meters"].(float64)
	dist := m["distance_meters"].(float64)
	if dist < full*0.95 || dist > full*1.05 {
		t.Fatalf("full ride distance %v, trip %v", dist, full)
	}
	want := math.Ceil(22*dist/1000) * 100
	if m["estimated_fare"].(float64) != want {
		t.Fatalf("full ride fare %v, want %v", m["estimated_fare"], want)
	}
	j := r.ok("POST", fmt.Sprintf("/trips/%d/join", trip), bid(jatrabari, gulshan1, int(want)))
	if j["join"].(map[string]any)["status"] != "pending" {
		t.Fatalf("full ride join: %v", j)
	}
}

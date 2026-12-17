# Testing TAZU

Three layers of automated tests, plus a manual pass on a phone or emulator.

| Layer | Where | Runs against | Command |
| --- | --- | --- | --- |
| Unit and widget | `packages/core/test`, `apps/*/test` | nothing (pure Dart) | `melos run test` |
| Backend unit | `backend/internal/**/*_test.go` | nothing | `cd backend && go test ./...` |
| Backend API | `backend/internal/server/api_test.go` | real MySQL + Redis | see below |
| App end to end | `apps/*/test/e2e` | the real app screens + a running API | see below |

## Running the integration tests

Start MySQL and Redis (`docker compose up -d`), then:

```bash
# Backend API tests (create their own users and trips; the database need not be empty)
cd backend
TAZU_TEST_MYSQL_DSN='tazu:tazu@tcp(localhost:3306)/tazu?parseTime=true&multiStatements=true' \
TAZU_TEST_REDIS_ADDR=localhost:6379 go test ./internal/server/

# App end-to-end tests: start the API first (DEV_OTP_CODE=123456)
go run ./cmd/api &
cd ../apps/rider_app  && TAZU_E2E_API=http://localhost:8080 flutter test test/e2e
cd ../driver_app      && TAZU_E2E_API=http://localhost:8080 flutter test test/e2e
```

The admin password for approving drivers in the app tests is `tazu-admin` (the development default); set `TAZU_E2E_ADMIN_PASSWORD` if the API uses another `ADMIN_PASSWORD`.

Without those variables the integration tests are skipped, so `melos run test` and `go test ./...` stay fast.

The end-to-end tests drive the real screens with taps and drags (including tapping the map at real Dhaka coordinates), sign up through the phone screen, and talk to the real API. Map tiles come from a local stand-in server and GPS is faked, so they need no internet.

## Test plan

✅ automated, 👀 manual pass on the emulator.

### Sign in and register (both apps)

- ✅ New number: code, then "Create your account"; a rider gives a name, a driver also gives vehicle, model and plate.
- ✅ Wrong code refused; a code works once; a registered number signs straight in.
- ✅ The registration token can't be used as a sign-in token; one-letter names and drivers without a vehicle are refused.
- 👀 Sign out and back in; kill and reopen the app (session restored).

### Driver: documents (before the first trip)

_Only with `REQUIRE_DRIVER_DOCUMENTS=true` on the backend. By default (false, for now) a new driver goes straight to Home and can post trips; Documents stays in Menu, marked "Optional for now". The e2e tests check whichever mode the server runs in._

- ✅ Right after sign-up the driver only sees their documents; "Post a trip" is not there. A bike isn't asked for a fitness certificate; a car must give fitness and insurance.
- ✅ Each document needs every side; the photo box asks again if a side is missing; a wrong NID number, a past expiry date, a non-picture file are refused with the reason.
- ✅ Send for review only once everything required is there; then "We are checking your documents".
- ✅ Admin rejects one document with a reason: the app shows it live; re-upload (the earlier pictures come back in the form), send again.
- ✅ Admin approves: the trips screen opens by itself; posting works. Unapproved, in-review, rejected or suspended drivers can't post or start trips.
- ✅ An expired required paper (e.g. tax token) stops new trips with the reason; uploading the new one lets them drive again.
- ✅ A different vehicle (type or plate) drops its papers and the driver is reviewed again.
- ✅ Pictures: a driver sees only their own; the admin pages need the admin password and refuse other sites' forms.
- 👀 Camera and gallery on a real phone (Android and iOS permissions); the date picker; the admin page in a browser.

### Driver: post a trip

- ✅ Tap From, To, then via stops; the road route and its km/time appear.
- ✅ Move a stop (its move button, then tap the map), remove a stop, Undo.
- ✅ Posting needs a name for every stop.
- ✅ Server refuses: one stop, a past departure, impossible coordinates; a bike always has 1 seat, a car 1 to 4.
- ✅ 10-stop limit says so instead of ignoring taps.
- 👀 Change the departure date and time; car seats selector.

### Rider: find a ride

- ✅ Without points: every upcoming trip. Trips 15 minutes past departure that never started are hidden and refuse bids.
- ✅ Pickup then dropoff: only drivers passing both, in order, with a fare estimate.
- ✅ With both points set, a tap moves nothing and the map doesn't jump; to move a pin, press its button, then tap. × removes a point; Undo brings it back; Clear resets everything.
- ✅ Place names fill in from the map (Nominatim) unless the rider typed one.
- ✅ Wrong direction, or a dropoff far from the route: trip not listed.
- ✅ The results line always describes the results shown (no stale "N drivers pass…").
- 👀 "Any time" filter: pick a date and time.

### Rider: trip page, quote and bid

- ✅ Points from the search are kept if inside the shaded band.
- ✅ A tap outside the 1 km band (500 m each side) is refused with the distance; nothing changes.
- ✅ Changing a point drops the old price at once and quotes again; no bid on stale points.
- ✅ Fare = 22 BDT × road km, rounded up to whole taka; a bid without an amount is the estimate; bids below half the estimate are refused, with the reason shown on the page.
- ✅ The trip page opens on the rider's part of the route, so the band is wide enough to tap; zoom buttons on every map.
- ✅ Bids must be whole taka, not negative, not absurdly high; one open bid per trip; double taps make one bid.
- ✅ Bid sent: My rides shows "Waiting for the driver"; the driver's accept shows up live.
- 👀 Bid −10/+10 buttons (−10 stops at half the estimate); pickup time picker: a time more than 2 hours from the driver's ETA is refused on the page; after-midnight trips; message.

### Driver: requests and the ride

- ✅ A bid arrives live with the rider's message; phones hidden until accept, shown after.
- ✅ Accept; reject; a withdrawn or rejected bid can't be accepted.
- ✅ Last seat taken: other pending bids rejected. Accepted rider's bids on other trips withdrawn; they can't bid elsewhere until the ride ends.
- ✅ Four accepts at once on a 1-seat trip: exactly one rider gets the seat.
- ✅ Pick up only after starting; drop off only after pick up; finishing or cancelling with a rider on board is refused.
- ✅ Drop off records the cash payment at the bid; finish completes the trip.
- ✅ Cancel closes every request and frees the riders.
- ✅ Only riders on a running trip can follow the driver's location.
- 👀 Live driver dot on the rider's ride page while the driver moves; No-show; Remove.

### Realtime, permissions, network

- ✅ WebSocket token in the URL works and is never written to the server log.
- ✅ Sign-out doesn't hang on a dead network.
- 👀 Location permission prompt when a trip starts; denied permission shows a message.
- 👀 Airplane mode during a bid: an error, then it works on retry.
- 👀 Map tiles load on every map (home, trip page, ride page, driver trip page).

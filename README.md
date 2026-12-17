# TAZU

Shared rides along a driver's own route. Riders don't request rides here: **drivers post where they are going and when**, and riders on the way bid to join part of the trip.

> A driver sets *Jatrabari → Gulshan 1, Friday 9 AM* on the map and the route is drawn on the roads. A rider searches for trips going their way, sees each driver's road route, opens one and taps a pickup and dropoff **inside the 1 km wide corridor** around the route (500 m either side), so the driver can pick them up on the way. They see the estimate (**22 BDT per road km**) and send a bid; several riders can bid and the driver chooses whom to accept. Bidding closes when the driver starts the trip.

Both riders and drivers register with their phone number (drivers also register their vehicle).

This repository is a monorepo with:

- **Two Flutter apps**, `rider_app` and `driver_app`, built on one shared package, `tazu_core`.
- **A Go backend**, built as a modular monolith (one binary, clear module boundaries), backed by MySQL and Redis.

The full loop runs end to end: register, post a trip, find it, bid, accept, start, pick up, drop off, cash payment. Everything past that is marked with `TODO`.

## Layout

```
TAZU/
├── pubspec.yaml            Dart workspace root + melos scripts
├── docker-compose.yml      MySQL 8.4 + Redis 7 for local dev (and the API, optionally)
├── .env.example            Ports and credentials for docker-compose
├── apps/
│   ├── rider_app/          Find trips going your way, pick pickup/dropoff, see the fare, bid, follow the driver
│   └── driver_app/         Post a trip (route + time), accept or reject bids, start, pick up, drop off
├── packages/
│   └── core/               tazu_core: models, API client, auth + registration, WebSocket client,
│                           push (FCM), location, map widget, theme, login and sign-up screens
└── backend/
    ├── cmd/api/            The API server
    ├── cmd/simdriver/      Dev tool: a fake driver that posts a trip and can accept and drive it
    ├── migrations/         SQL migrations (embedded, applied on start)
    └── internal/
        ├── config/         Env-based config
        ├── server/         Router: wires all modules together
        ├── platform/       Shared infrastructure: database, cache (Redis), realtime (WebSocket hub), httpx, geo
        └── modules/
            ├── auth/           Phone + OTP sign-in, registration, JWT, middleware
            ├── users/          Rider/driver accounts, driver vehicle profile, push token
            ├── trips/          Driver trips, route matching, rider bids (join requests), their lifecycles
            ├── location/       Live driver position in Redis, forwarded to riders on the trip
            ├── payments/       Fare estimate (per km), cash payment records
            └── notifications/  Push notifications (logs in dev, FCM placeholder)
```

Module dependencies only point one way: `trips → payments / notifications / users`. `location` reaches `trips` only through a callback wired in `server`. Modules never import `server`. If a module ever needs to become its own service, its boundary is already there.

## How shared rides work

**Trip** (posted by a driver): an ordered route (start, any via stops, end), a departure time and seats (bikes carry one rider, cars 1 to 4).
`scheduled → started → completed`, or `cancelled`.

**Join request** (a rider's bid on a trip): pickup and dropoff, pickup time, the estimate and the bid.
`pending → accepted → picked_up → dropped_off`. A pending bid can also end `rejected` (driver), `withdrawn` (rider) or `cancelled` (trip cancelled). An accepted rider can withdraw, or the driver can remove them before pickup.

Rules the backend enforces:

- **On the way (the corridor)**: pickup and dropoff must each be within `ROUTE_MAX_DETOUR_KM` (0.5 km) of the driver's road route, i.e. inside a 1 km wide corridor, and the pickup must come before the dropoff in the driver's direction. Trips carry `corridor_meters`; the apps shade the corridor and the rider app refuses taps outside it.
- **Road routes**: when the driver posts, the backend asks the routing provider (see "Road routes" below) for the road path through the stops, its road distance and travel time. Riders are matched against that road path.
- **Fare estimate**: `FARE_PER_KM` (22 BDT) × the rider's **road distance** from pickup to dropoff, rounded up to a whole taka. Search results show an estimate along the driver's path (`~121 BDT` in the app); opening a trip quotes the exact road distance, and that is what the bid is checked against. The estimate is the suggested bid; the rider can bid more or less.
- **Pickup ETA**: departure time + distance along the road path to the pickup, at the trip's own road speed (or `AVG_SPEED_KMH` without a provider). It's the default pickup time.
- **Seats**: accepted and on-board riders hold a seat; a seat frees up when a rider is dropped off. When the last seat is taken the other pending bids are rejected. When a rider's bid is accepted, their pending bids on other trips are withdrawn, and they can't bid again until that ride ends.
- **Privacy**: phone numbers are only shown to the other side once a bid is accepted.
- **Payment**: cash, at the accepted bid, recorded when the rider is dropped off.
- Without a routing provider everything still works with straight lines between stops.

## Prerequisites

- Docker (for MySQL and Redis)
- Go 1.26+
- Flutter 3.50+ (Dart 3.14+)
- Melos: `dart pub global activate melos` (optional, for the workspace scripts)

## Run it

### 1. Backend

```bash
cp .env.example .env                    # optional, only to change ports/passwords
docker compose up -d                    # MySQL + Redis
cd backend
cp .env.example .env
go run ./cmd/api                        # migrates the DB, listens on :8080
curl localhost:8080/healthz             # {"mysql":"ok","redis":"ok","status":"ok"}
```

Or run the API in Docker too: `docker compose --profile backend up -d --build` (needs `backend/.env`).

In development `DEV_OTP_CODE=123456` is accepted for every phone number and SMS messages are only logged. A new number is asked to register (name, plus vehicle for drivers) right after the code.

### 2. Apps

```bash
flutter pub get                         # from the repo root: resolves the whole workspace
cd apps/rider_app && flutter run        # or: melos run rider
cd apps/driver_app && flutter run       # or: melos run driver
```

The apps call `http://10.0.2.2:8080` by default, which is your machine as seen from the Android emulator. Override it per run:

```bash
flutter run --dart-define=API_BASE_URL=http://localhost:8080        # iOS simulator
flutter run --dart-define=API_BASE_URL=http://192.168.1.20:8080     # real phone on your Wi-Fi
```

### 3. Try it without two phones

Start a fake driver, then find its trip in the rider app:

```bash
cd backend
go run ./cmd/simdriver -accept -drive
```

It registers (first run) and signs in as a bike driver, posts **Jatrabari → Chankharpul → Gulshan 1** leaving in 30 minutes (`-depart 2h` to change), and prints every event. In the rider app set pickup at Chankharpul and dropoff near Moghbazar (inside the corridor), open the trip and send a bid. With `-accept` it accepts every bid; with `-drive` it then starts the trip, picks you up and drops you off.

### Tests

Unit tests run with `melos run test` and `cd backend && go test ./...`. The backend API tests and the apps' end-to-end tests need MySQL, Redis and a running API: see [TESTING.md](TESTING.md), which also has the full test plan.

### Workspace scripts

```bash
melos run analyze     # flutter analyze in every package
melos run test        # flutter test in every package
melos run format      # dart format (120 columns)
cd backend && make test vet
```

## Road routes (OSRM, free)

Routes, distances and times come from [OSRM](https://project-osrm.org) on OpenStreetMap data. No account or card is needed. The backend picks a provider from `backend/.env`:

| Setting | Provider | Notes |
| --- | --- | --- |
| `OSRM_URL` empty (default) | Public OSRM demo server, `router.project-osrm.org` | Works out of the box. Fine for development, but its usage policy allows light use only, and it has no motorbike profile (car routing is used for bikes, which matches Dhaka roads well enough). |
| `OSRM_URL=http://localhost:5000` | Your own OSRM with the Bangladesh map | Build it once with `./scripts/osrm-bangladesh.sh` (downloads the Bangladesh extract from Geofabrik, needs Docker and ~6 GB free RAM, 10 to 20 minutes), then `docker compose --profile osrm up -d`. Use this before real traffic. |
| `GOOGLE_ROUTES_API_KEY` | Google Routes API (optional, paid) | Used instead of OSRM when set. Bikes get two-wheeler routing. Needs a Google Cloud billing account. |
| `ROUTING_PROVIDER=straight` | Straight lines | No network calls; distances and fares use straight lines between points. |

Road answers are cached in Redis for 7 days. If the provider fails, the backend falls back to straight lines rather than blocking the trip, and logs a warning.

## Maps (OpenStreetMap, free)

The map is `TazuMap` in `tazu_core`, the only place that imports a map library ([flutter_map](https://pub.dev/packages/flutter_map)), so a later switch to Mapbox or Google Maps only touches that file. It draws OpenStreetMap tiles and needs **no API key** and no native setup.

The default tiles come from the public `tile.openstreetmap.org` server, which is fine for development but has a [fair-use policy](https://operations.osmfoundation.org/policies/tiles/) and requires the "© OpenStreetMap contributors" credit shown on the map. Before release, point `TazuMap.tileUrl` (set it in each app's `main.dart`) at a tile provider with a production plan (for example MapTiler, Stadia Maps or Thunderforest, which have free tiers) or a self-hosted tile server.

## Place names (Nominatim, free)

When a rider or driver taps the map, the name field fills in by itself ("Moghbazar Road, Moghbazar") unless they typed their own. The backend asks OpenStreetMap's [Nominatim](https://nominatim.org) (`GET /api/v1/places/reverse?lat=&lng=`), keeps answers in Redis for 30 days and sends at most one request a second, as the public server's policy asks. Set `NOMINATIM_URL` to your own Nominatim before real traffic, `GEOCODE_LANGUAGE=bn` for Bangla names, or `NOMINATIM_URL=off` to turn names off.

## Push notifications (FCM)

Placeholders only for now. The WebSocket already carries every event while the app is open, so push is needed only for background alerts.

- **Apps**: in each app folder run `flutterfire configure` (from `dart pub global activate flutterfire_cli`). Then pass `DefaultFirebaseOptions.currentPlatform` into `PushService.init` in `tazu_core/lib/src/services.dart`. Until then `PushService` skips itself quietly.
- **Backend**: implement `FCMSender` in `backend/internal/modules/notifications/fcm.go` (steps are in the file) and set `FCM_PROJECT_ID` and `FCM_CREDENTIALS_FILE`. Until then pushes are written to the log.

## Driver documents

A new driver signs up (name, vehicle), then sees only the **documents** page until an admin approves them. What is asked follows what Uber and Pathao ask of drivers in Bangladesh:

| Document | Pictures | Also asks | Bike | Car |
| --- | --- | --- | --- | --- |
| Your photo | 1 | | required | required |
| National ID card (NID) | front, back | NID number (10, 13 or 17 digits) | required | required |
| Driving licence | front, back | licence number, expiry date | required | required |
| Vehicle registration certificate | front, back | registration number | required | required |
| Tax token | 1 | expiry date | required | required |
| Fitness certificate | 1 | expiry date | not asked | required |
| Insurance certificate | 1 | expiry date | optional | required |
| Vehicle photo (plate readable) | 1 | | required | required |
| BRTA ride-sharing enlistment | 1 | expiry date | optional | optional |

Pictures are JPEG, PNG, WebP or PDF, 8 MB each at most, kept in `UPLOAD_DIR` (swap `driverdocs.FileStore` for object storage before running several servers) and only shown to the driver and admins.

`new → (all required uploaded, driver taps Send for review) → in_review → approved`, or `rejected` with a reason per document; the driver uploads those again and sends them again. Only approved drivers can post or start trips, and only while none of their required papers has expired (the app says which one to renew). Switching to another vehicle (type or plate) drops its papers and the driver is reviewed again.

**Reviewing**: open `http://localhost:8080/admin/` (HTTP Basic sign-in `ADMIN_USER` / `ADMIN_PASSWORD`; in development the password defaults to `tazu-admin`). It lists drivers waiting for review; a driver's page shows every picture with Approve / Reject (with a reason the driver reads) per document, and Approve driver / Reject driver. The driver's app updates live. The same actions are a JSON API under `/api/v1/admin` (below).

## API

All routes are under `/api/v1` and take/return JSON. Authenticated routes need `Authorization: Bearer <jwt>`.

| Method | Path | Who | What |
| --- | --- | --- | --- |
| POST | `/auth/otp/request` | anyone | `{phone, role}` sends a code. `role` is `rider` or `driver` |
| POST | `/auth/otp/verify` | anyone | `{phone, role, code}`. Registered: `{registered: true, token, user_id, role}`. New number: `{registered: false, registration_token}` (valid 30 min) |
| POST | `/auth/register` | anyone | `{registration_token, name}` plus, for drivers, `vehicle_type (bike\|car), vehicle_model, vehicle_plate`. Returns `{token, user_id, role}` |
| GET | `/users/me` | any | `{user, driver?}` (driver = vehicle profile) |
| PATCH | `/users/me` | any | `{name}` |
| PUT | `/users/me/fcm-token` | any | `{token}` push target for this device |
| PUT | `/users/me/vehicle` | driver | `{vehicle_type, vehicle_model, vehicle_plate}` |
| GET | `/drivers/me/documents/` | driver | Status (`new`, `in_review`, `approved`, `rejected`), `can_drive`, `blocked` (why not), `missing`, and every document with what was uploaded |
| POST | `/drivers/me/documents/{type}` | driver | multipart: `front`+`back` or `photo` files, `number`, `expires_on` (YYYY-MM-DD). Replaces the document; it waits for review again |
| POST | `/drivers/me/documents/submit` | driver | Send for review (needs every required document, none rejected or expired) |
| GET | `/drivers/me/documents/files/{id}` | driver | One of your own pictures |
| GET | `/admin/drivers?status=in_review`, `/admin/drivers/{id}` | admin (Basic) | Drivers to review; one driver with their documents |
| POST | `/admin/drivers/{id}/approve`, `/reject` `{note}` | admin | Approve the driver (pending documents with them), or reject / suspend them |
| POST | `/admin/drivers/{id}/documents/{type}/approve`, `/reject` `{reason}` | admin | One document |
| GET | `/admin/files/{id}` | admin | Any document picture |
| POST | `/drivers/me/location` | driver | `{lat, lng, heading}` HTTP fallback for the WebSocket |
| POST | `/trips/route-preview` | driver | `{stops}` returns the road route `{route_polyline, distance_meters, duration_seconds, road_route}` before posting |
| POST | `/trips/` | driver | `{stops: [{lat, lng, address}], departure_at, seats, note}`: stops are start, via..., end. The trip gets its road path (`route_polyline`, encoded polyline), road `distance_meters` and `duration_seconds` |
| GET | `/trips/mine` | driver | Upcoming and running trips with `pending_count`; `?past=true` for finished ones |
| GET | `/trips/{id}/requests` | driver | Every bid on the trip, with the rider |
| POST | `/trips/{id}/start`, `/complete`, `/cancel` | driver | Trip lifecycle |
| GET | `/trips/` | rider | Open trips with free seats. Add `pickup_lat, pickup_lng, dropoff_lat, dropoff_lng` to get only trips going your way, each with `match` (distance, pickup ETA, estimate). Optional `at` (RFC 3339) keeps trips passing within 2 h of it |
| GET | `/trips/{id}` | any | One trip (riders: open ones or ones they bid on; drivers: their own) |
| POST | `/trips/{id}/quote` | rider | `{pickup, dropoff}` returns the `match` with the road distance (`road_distance: true`) and the rider's road path, without bidding |
| POST | `/trips/{id}/join` | rider | `{pickup, pickup_address, dropoff, dropoff_address, pickup_at?, bid_amount?, message}` sends a bid (defaults: the ETA and the estimate) |
| GET | `/trips/{id}/driver-location` | rider | Driver's last position, once your bid is accepted |
| GET | `/joins/mine` | rider | Your bids with their trips and drivers |
| GET | `/joins/{id}` | any | One bid you are part of |
| POST | `/joins/{id}/withdraw` | rider | Withdraw a pending bid or cancel an accepted ride |
| POST | `/joins/{id}/accept`, `/reject` | driver | Answer a bid |
| POST | `/joins/{id}/pickup`, `/dropoff`, `/drop` | driver | Rider on board; rider dropped off (records the cash payment); or remove an accepted rider before pickup |
| GET | `/payments/joins/{id}` | any | Payment for a ride you are part of |

Money is always an integer in minor units (`12100` = 121 BDT). Fares and bids are whole taka.

### Real-time (WebSocket)

Connect to `ws://host:8080/ws?token=<jwt>`. Every message is `{"type": "...", "data": {...}}`.

| Direction | Type | When |
| --- | --- | --- |
| server → driver | `join.created` | A rider sent a bid: the request with `rider` |
| server → driver | `driver.verification` | Review result: `{status, review_note}` |
| server → both | `join.updated` | A bid changed status (driver gets it with `rider`, rider with `trip`) |
| server → both | `trip.updated` | A trip started, finished, was cancelled, or its seats changed |
| server → rider | `driver.location` | Your driver moved: `{trip_id, driver_id, lat, lng, heading}` (accepted and on-board riders, while the trip runs) |
| driver → server | `driver.location` | `{lat, lng, heading}` every few seconds while a trip runs |

### Redis keys

| Key | Type | Holds |
| --- | --- | --- |
| `driver:<id>` | hash | Last position (`lat`, `lng`, `heading`, `at`). Expires 2 min after the last update |
| `otp:<role>:<phone>` | string | Pending login code (5 min) |
| `route:<provider>:<vehicle>:<points>` | string | Cached road route (7 days) |

## Where to go next

Roughly in order of need:

- Address search and reverse geocoding (for example Nominatim or Photon on OpenStreetMap data), so stops get names without typing.
- Counter-offers (the driver proposes a price back) and ratings.
- Reminders before departure, and auto-closing trips nobody started.
- Background location for drivers during trips (Android foreground service, iOS background mode).
- A real SMS gateway for OTPs, FCM sending, and driver document checks (licence, registration).
- bKash / Nagad payments, promo codes.
- Redis pub/sub in `realtime.Hub` before running more than one API instance.
- State management in the apps (Riverpod or Bloc) once screens multiply; `TazuServices` is the seam for it.

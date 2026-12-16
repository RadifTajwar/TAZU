# TAZU

A ride-hailing platform: riders request rides, nearby drivers get the offer in real time, the first to accept takes the trip.

This repository is a monorepo with:

- **Two Flutter apps**, `rider_app` and `driver_app`, built on one shared package, `tazu_core`.
- **A Go backend**, built as a modular monolith (one binary, clear module boundaries), backed by MySQL and Redis.

It is a working skeleton: the full ride loop (log in, go online, request, offer, accept, start, complete, cash payment) runs end to end, and everything past that is marked with `TODO`.

## Layout

```
TAZU/
├── pubspec.yaml            Dart workspace root + melos scripts
├── docker-compose.yml      MySQL 8.4 + Redis 7 for local dev (and the API, optionally)
├── .env.example            Ports and credentials for docker-compose
├── apps/
│   ├── rider_app/          Pick dropoff on the map, see fare, request, track driver
│   └── driver_app/         Go online, stream GPS, accept offers, start and complete trips
├── packages/
│   └── core/               tazu_core: models, API client, auth, WebSocket client,
│                           push (FCM), location, map widget, theme, login screen
└── backend/
    ├── cmd/api/            The API server
    ├── cmd/simdriver/      Dev tool: a fake driver that goes online and can auto-accept
    ├── migrations/         SQL migrations (embedded, applied on start)
    └── internal/
        ├── config/         Env-based config
        ├── server/         Router: wires all modules together
        ├── platform/       Shared infrastructure: database, cache (Redis), realtime (WebSocket hub), httpx, geo
        └── modules/
            ├── auth/           Phone + OTP login, JWT, middleware
            ├── users/          Rider/driver accounts, driver vehicle profile, push token
            ├── rides/          Ride lifecycle and state machine
            ├── matching/       Nearest free drivers via Redis GEOSEARCH
            ├── location/       Live driver position and availability in Redis
            ├── payments/       Fare estimate, cash payment records
            └── notifications/  Push notifications (logs in dev, FCM placeholder)
```

Module dependencies only point one way: `rides → matching → location`, and `rides → payments / notifications`. Modules never import `server`. If a module ever needs to become its own service, its boundary is already there.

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

In development `DEV_OTP_CODE=123456` is accepted for every phone number and SMS messages are only logged.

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

### 3. Try a ride without two phones

Start a fake driver near the default map center (Dhaka), then request a bike ride from the rider app:

```bash
cd backend
go run ./cmd/simdriver -phone 01700000001 -lat 23.8103 -lng 90.4125 -accept
```

It logs in, goes online, streams location over WebSocket, and accepts, starts and completes the first ride it is offered. Use your rider's pickup point for `-lat`/`-lng`, within `MATCH_RADIUS_KM` (3 km).

### Workspace scripts

```bash
melos run analyze     # flutter analyze in every package
melos run test        # flutter test in every package
melos run format      # dart format (120 columns)
cd backend && make test vet
```

## Maps (Google Maps)

The map is `TazuMap` in `tazu_core`, the only place that imports `google_maps_flutter`, so switching to Mapbox later only touches that file.

1. Create an API key in Google Cloud with **Maps SDK for Android** and **Maps SDK for iOS** enabled.
2. Android: add `MAPS_API_KEY=your-key` to `apps/<app>/android/local.properties` (git-ignored), or export `MAPS_API_KEY`.
3. iOS: create `apps/<app>/ios/Flutter/Secrets.xcconfig` (git-ignored) containing `MAPS_API_KEY=your-key`.

Without a key the apps still run; the map area is just blank.

## Push notifications (FCM)

Placeholders only for now. The WebSocket already carries every event while the app is open, so push is needed only for background alerts.

- **Apps**: in each app folder run `flutterfire configure` (from `dart pub global activate flutterfire_cli`). Then pass `DefaultFirebaseOptions.currentPlatform` into `PushService.init` in `tazu_core/lib/src/services.dart`. Until then `PushService` skips itself quietly.
- **Backend**: implement `FCMSender` in `backend/internal/modules/notifications/fcm.go` (steps are in the file) and set `FCM_PROJECT_ID` and `FCM_CREDENTIALS_FILE`. Until then pushes are written to the log.

## API

All routes are under `/api/v1` and take/return JSON. Authenticated routes need `Authorization: Bearer <jwt>`.

| Method | Path | Who | What |
| --- | --- | --- | --- |
| POST | `/auth/otp/request` | anyone | `{phone, role}` sends a code. `role` is `rider` or `driver` |
| POST | `/auth/otp/verify` | anyone | `{phone, role, code}` returns `{token, user_id, role}` |
| GET | `/users/me` | any | Profile (plus vehicle for drivers) |
| PATCH | `/users/me` | any | `{name}` |
| PUT | `/users/me/fcm-token` | any | `{token}` push target for this device |
| PUT | `/users/me/vehicle` | driver | `{vehicle_type: bike\|car, vehicle_plate}` |
| POST | `/drivers/me/online` | driver | `{lat, lng}` joins the matching pool |
| POST | `/drivers/me/offline` | driver | Leaves the pool |
| POST | `/drivers/me/location` | driver | `{lat, lng, heading}` HTTP fallback for the WebSocket |
| POST | `/rides/estimate` | rider | `{vehicle_type, pickup:{lat,lng}, dropoff:{lat,lng}}` returns distance and fare |
| POST | `/rides/` | rider | Same body plus addresses: creates the ride and offers it to nearby drivers |
| GET | `/rides/active` | any | Current unfinished ride, or `null` |
| GET | `/rides/` | any | Ride history (`?limit=20`) |
| GET | `/rides/{id}` | any | One ride you are part of |
| POST | `/rides/{id}/accept` | driver | First driver to accept wins (others get `409`) |
| POST | `/rides/{id}/start` | driver | Rider picked up |
| POST | `/rides/{id}/complete` | driver | Ends the trip and records a cash payment |
| POST | `/rides/{id}/cancel` | any | `{reason}` rider before the trip starts, driver after accepting |
| GET | `/payments/rides/{id}` | any | Payment for a ride you are part of |

Money is always an integer in minor units (`8000` = 80.00 BDT).

### Real-time (WebSocket)

Connect to `ws://host:8080/ws?token=<jwt>`. Every message is `{"type": "...", "data": {...}}`.

| Direction | Type | When |
| --- | --- | --- |
| server → driver | `ride.offer` | A ride was requested nearby: `{ride, distance_to_pickup_km}` |
| server → driver | `ride.offer_closed` | Another driver took it: `{ride_id}` |
| server → both | `ride.updated` | Any status change: the full ride |
| server → rider | `driver.location` | Your driver moved: `{ride_id, driver_id, lat, lng, heading}` |
| driver → server | `driver.location` | `{lat, lng, heading}` every few seconds while online |

### Redis keys

| Key | Type | Holds |
| --- | --- | --- |
| `drivers:geo:<bike\|car>` | GEO | Online drivers' positions, searched with `GEOSEARCH` |
| `driver:<id>` | hash | Status (`online`/`busy`), vehicle, position, active ride. Expires 2 min after the last update, so drivers whose app died drop out |
| `ride:<id>:offers` | set | Drivers who were offered the ride |
| `otp:<role>:<phone>` | string | Pending login code (5 min) |

## Where to go next

The skeleton leaves these as `TODO`s, roughly in order of need:

- Auto-cancel requests nobody accepts, and widen the search radius.
- Address search and reverse geocoding (Places API), and road distance/ETA (Directions API) instead of straight-line distance.
- Background location for drivers during trips (Android foreground service, iOS background mode).
- A real SMS gateway for OTPs, FCM sending, and driver onboarding/verification.
- Ratings, ride history screens, promo codes, and card/wallet payments.
- Redis pub/sub in `realtime.Hub` before running more than one API instance.
- State management in the apps (Riverpod or Bloc) once screens multiply; `TazuServices` is the seam for it.

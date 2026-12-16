# tazu_core

Shared code for the rider and driver apps:

| Folder | What's in it |
| --- | --- |
| `config/` | `Env`: API base URL from `--dart-define` |
| `models/` | `User`, `Ride`, `FareEstimate`, `GeoPoint` |
| `api/` | `ApiClient` (Dio + bearer token) and typed APIs: auth, rides, driver |
| `auth/` | `TokenStorage` (secure storage) and `AuthController` |
| `realtime/` | `RealtimeClient`: WebSocket with auto-reconnect |
| `push/` | `PushService`: FCM placeholder |
| `location/` | `LocationService`: GPS permission, current position, stream |
| `maps/` | `TazuMap`: Google Maps behind TAZU types |
| `theme/` | `TazuTheme` |
| `widgets/` | `PhoneLoginScreen`, `SessionGate` (splash / login / home switch) |
| `services.dart` | `TazuServices`: builds and holds all of the above for an app |

Import everything with `import 'package:tazu_core/tazu_core.dart';`.

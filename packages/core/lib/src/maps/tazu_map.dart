import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../models/geo_point.dart';
import '../theme/tazu_theme.dart';
import 'geo_math.dart';

enum PinKind { origin, stop, destination, pickup, dropoff, driver }

class MapPin {
  const MapPin(this.id, this.point, this.kind, {this.title});

  final String id;
  final GeoPoint point;
  final PinKind kind;
  final String? title;
}

/// A line drawn through points, e.g. a driver's route or a rider's part of it.
class MapLine {
  const MapLine(this.id, this.points, {this.highlight = false});

  final String id;
  final List<GeoPoint> points;

  /// Drawn thicker and in the brand color (the rider's segment).
  final bool highlight;
}

/// A band of [halfWidthMeters] on each side of [path]: where riders may put their pickup and dropoff.
class MapCorridor {
  const MapCorridor(this.path, this.halfWidthMeters);

  final List<GeoPoint> path;
  final double halfWidthMeters;
}

/// OpenStreetMap (via flutter_map) wrapped behind TAZU's own types, so the apps
/// never import a maps SDK directly and a switch of map provider only touches this file.
///
/// No API key is needed. Tiles come from [tileUrl]; the default is the public
/// OpenStreetMap server, which is fine for development but has a fair-use
/// policy (https://operations.osmfoundation.org/policies/tiles/). For production
/// point [tileUrl] at a paid or self-hosted tile server.
class TazuMap extends StatefulWidget {
  const TazuMap({
    super.key,
    required this.center,
    this.pins = const [],
    this.lines = const [],
    this.corridor,
    this.fit = const [],
    this.onTap,
    this.showMyLocation = true,
    this.zoom = 14,
    this.locate,
    this.onExpand,
    this.expandIcon = Icons.open_in_full,
    this.showZoom = true,
    this.controlsPadding = const EdgeInsets.only(right: 8, bottom: 40),
  });

  /// Raster tile URL template.
  static String tileUrl = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

  /// Sent in the User-Agent of tile requests, as the OSM tile policy asks.
  static String userAgentPackageName = 'app.tazu';

  /// Keep downloaded tiles on disk (flutter_map's built-in cache). Tests turn it off.
  static bool cacheTiles = true;

  final GeoPoint center;
  final List<MapPin> pins;
  final List<MapLine> lines;

  /// Shaded band around a route (drawn as overlapping circles).
  final MapCorridor? corridor;

  /// When not empty, the camera zooms to show all of these points.
  final List<GeoPoint> fit;
  final ValueChanged<GeoPoint>? onTap;

  /// Shows a blue dot at the device's position (only if location permission
  /// was already granted; the map never asks for it) and a button to center on it.
  final bool showMyLocation;
  final double zoom;

  /// Finds the device's position when the my-location button is pressed (asking for
  /// permission if needed). Defaults to the platform GPS.
  final Future<GeoPoint> Function()? locate;

  /// Shows an expand button in the top left (open the map full screen, or close it).
  final VoidCallback? onExpand;
  final IconData expandIcon;
  final bool showZoom;

  /// Where the round map buttons sit: keep them above a bottom sheet.
  final EdgeInsets controlsPadding;

  @override
  State<TazuMap> createState() => _TazuMapState();
}

class _TazuMapState extends State<TazuMap> {
  final _controller = MapController();
  var _ready = false;
  StreamSubscription<Position>? _positionSub;
  LatLng? _me;
  double _heading = 0;
  var _locating = false;

  // Built once: a new TileLayer (and tile provider) on every rebuild of a busy
  // screen made tiles restart loading, and new MapOptions reset the camera options.
  late final TileLayer _tiles = TileLayer(
    urlTemplate: TazuMap.tileUrl,
    userAgentPackageName: TazuMap.userAgentPackageName,
    tileProvider: NetworkTileProvider(cachingProvider: TazuMap.cacheTiles ? null : const DisabledMapCachingProvider()),
    // Retry tiles that failed (e.g. a network blip) once they scroll back into view.
    evictErrorTileStrategy: EvictErrorTileStrategy.notVisibleRespectMargin,
    errorTileCallback: (tile, error, _) => debugPrint('TazuMap: tile ${tile.coordinates} failed: $error'),
  );
  late final MapOptions _options = MapOptions(
    initialCenter: _latLng(widget.center),
    initialZoom: widget.zoom,
    // Start already fitted to the route, instead of jumping there after the first frame.
    initialCameraFit: _cameraFit(widget.fit),
    interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
    onMapReady: () => _ready = true,
    onTap: (_, p) => widget.onTap?.call(GeoPoint(p.latitude, p.longitude)),
  );

  @override
  void initState() {
    super.initState();
    if (widget.showMyLocation) _watchMe();
  }

  Future<void> _watchMe() async {
    try {
      final permission = await Geolocator.checkPermission();
      if (permission != LocationPermission.always && permission != LocationPermission.whileInUse) return;
      if (!mounted) return;
      _positionSub = Geolocator.getPositionStream(locationSettings: const LocationSettings(distanceFilter: 10)).listen(
        (p) => setState(() {
          _me = LatLng(p.latitude, p.longitude);
          if (p.heading > 0) _heading = p.heading;
        }),
        onError: (_) {},
      );
    } catch (_) {
      // No location plugin (tests) or location turned off: just no blue dot.
    }
  }

  @override
  void didUpdateWidget(TazuMap old) {
    super.didUpdateWidget(old);
    if (!_samePoints(old.fit, widget.fit) && widget.fit.isNotEmpty) {
      _fit();
    } else if (widget.fit.isEmpty && (old.center.lat != widget.center.lat || old.center.lng != widget.center.lng)) {
      if (_ready) _controller.move(_latLng(widget.center), _controller.camera.zoom);
    }
  }

  static bool _samePoints(List<GeoPoint> a, List<GeoPoint> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].lat != b[i].lat || a[i].lng != b[i].lng) return false;
    }
    return true;
  }

  /// The camera fit for [pts]: all of them with a margin, or null for fewer than two points.
  CameraFit? _cameraFit(List<GeoPoint> pts) => pts.length < 2
      ? null
      : CameraFit.bounds(
          bounds: LatLngBounds.fromPoints([for (final p in pts) _latLng(p)]),
          padding: const EdgeInsets.all(56),
          maxZoom: 17,
        );

  void _fit() {
    final pts = widget.fit;
    if (!_ready || pts.isEmpty) return;
    final fit = _cameraFit(pts);
    if (fit == null) {
      _controller.move(_latLng(pts.first), widget.zoom);
    } else {
      _controller.fitCamera(fit);
    }
  }

  static LatLng _latLng(GeoPoint p) => LatLng(p.lat, p.lng);

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        FlutterMap(
          mapController: _controller,
          options: _options,
          children: [
            _tiles,
            CircleLayer(circles: _corridorCircles(TazuTheme.brand)),
            PolylineLayer(
              polylines: [
                // Normal lines first so the highlighted one is drawn on top.
                for (final line in [
                  ...widget.lines.where((l) => !l.highlight),
                  ...widget.lines.where((l) => l.highlight),
                ])
                  Polyline(
                    points: [for (final p in line.points) _latLng(p)],
                    strokeWidth: line.highlight ? 6 : 4,
                    color: line.highlight ? TazuTheme.ink : const Color(0xFF8A8F94),
                    borderStrokeWidth: line.highlight ? 0 : 1,
                    borderColor: const Color(0xFFFFFFFF),
                  ),
              ],
            ),
            MarkerLayer(
              markers: [
                for (final pin in widget.pins)
                  Marker(
                    key: ValueKey(pin.id),
                    point: _latLng(pin.point),
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    child: _Pin(kind: pin.kind, title: pin.title),
                  ),
                if (_me != null)
                  Marker(
                    key: const ValueKey('me'),
                    point: _me!,
                    width: 40,
                    height: 40,
                    child: _Me(heading: _heading),
                  ),
              ],
            ),
            SimpleAttributionLayer.singleLink(text: '© OpenStreetMap contributors'),
          ],
        ),
        if (widget.onExpand != null)
          Positioned(
            left: 12,
            top: 12,
            child: _MapButton(
              icon: widget.expandIcon,
              tooltip: widget.expandIcon == Icons.open_in_full ? 'Full screen map' : 'Close map',
              onPressed: widget.onExpand!,
              big: true,
            ),
          ),
        // My location, and zoom buttons: pinching is awkward one-handed (and on an emulator).
        Positioned(
          right: widget.controlsPadding.right,
          bottom: widget.controlsPadding.bottom,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.showZoom) ...[
                _MapButton(icon: Icons.add, tooltip: 'Zoom in', onPressed: () => _zoomBy(1)),
                _MapButton(icon: Icons.remove, tooltip: 'Zoom out', onPressed: () => _zoomBy(-1)),
              ],
              if (widget.showMyLocation)
                _MapButton(
                  icon: _locating ? Icons.more_horiz : Icons.my_location,
                  tooltip: 'My location',
                  onPressed: _goToMe,
                  big: true,
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// Centers on the device, asking for location permission the first time.
  Future<void> _goToMe() async {
    if (_locating) return;
    setState(() => _locating = true);
    try {
      LatLng me;
      if (widget.locate != null) {
        final p = await widget.locate!();
        me = _latLng(p);
      } else {
        var permission = await Geolocator.checkPermission();
        if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
        if (permission != LocationPermission.always && permission != LocationPermission.whileInUse) {
          throw Exception('no permission');
        }
        final p = await Geolocator.getCurrentPosition();
        me = LatLng(p.latitude, p.longitude);
      }
      if (!mounted) return;
      setState(() => _me = me);
      if (_positionSub == null && widget.locate == null) _watchMe();
      if (_ready) _controller.move(me, math.max(_controller.camera.zoom, 15));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(const SnackBar(content: Text('Turn on location to see where you are.')));
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  void _zoomBy(double delta) {
    if (!_ready) return;
    final camera = _controller.camera;
    _controller.move(camera.center, (camera.zoom + delta).clamp(3, 18));
  }

  List<CircleMarker> _corridorCircles(Color color) {
    final c = widget.corridor;
    if (c == null || c.path.length < 2) return const [];
    final r = c.halfWidthMeters;
    // Circles every 0.6 radius keep the band's edge within ~5% of its true width.
    final centers = samplePath(c.path, math.max(r * 0.6, 50));
    return [
      for (final p in centers)
        CircleMarker(point: _latLng(p), radius: r, useRadiusInMeter: true, color: color.withValues(alpha: 0.07)),
    ];
  }

  @override
  void dispose() {
    _positionSub?.cancel();
    _controller.dispose();
    super.dispose();
  }
}

class _Pin extends StatelessWidget {
  const _Pin({required this.kind, this.title});

  final PinKind kind;
  final String? title;

  @override
  Widget build(BuildContext context) {
    const ink = TazuTheme.ink;
    const white = Color(0xFFFFFFFF);
    const ring = [BoxShadow(color: Color(0x55000000), blurRadius: 6, offset: Offset(0, 2))];
    final Widget mark = switch (kind) {
      // The rider's points: big and black, a dot to get on and a square to get off.
      PinKind.pickup => Container(
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          color: ink,
          shape: BoxShape.circle,
          border: Border.all(color: white, width: 4),
          boxShadow: ring,
        ),
      ),
      PinKind.dropoff => Container(
        width: 20,
        height: 20,
        decoration: BoxDecoration(
          color: ink,
          border: Border.all(color: white, width: 4),
          boxShadow: ring,
        ),
      ),
      // The driver's route: smaller, so the rider's points stand out.
      PinKind.origin => Container(
        width: 16,
        height: 16,
        decoration: BoxDecoration(
          color: white,
          shape: BoxShape.circle,
          border: Border.all(color: ink, width: 4),
          boxShadow: ring,
        ),
      ),
      PinKind.destination => Container(
        width: 16,
        height: 16,
        decoration: BoxDecoration(
          color: white,
          border: Border.all(color: ink, width: 4),
          boxShadow: ring,
        ),
      ),
      PinKind.stop => Container(
        width: 12,
        height: 12,
        decoration: BoxDecoration(
          color: white,
          shape: BoxShape.circle,
          border: Border.all(color: const Color(0xFF6B7075), width: 3),
        ),
      ),
      PinKind.driver => Container(
        width: 36,
        height: 36,
        decoration: const BoxDecoration(color: ink, shape: BoxShape.circle, boxShadow: ring),
        child: const Icon(Icons.directions_car, color: white, size: 20),
      ),
    };
    final t = title;
    // A plain label, not a tooltip: a pin must not catch taps and drags meant for the map
    // (tapping near a pin is how riders move it).
    final pin = Center(child: mark);
    return t == null || t.isEmpty ? pin : Semantics(label: t, child: pin);
  }
}

/// The device's position: a black arrow in a white disc, turned to the heading.
class _Me extends StatelessWidget {
  const _Me({required this.heading});

  final double heading;

  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      width: 34,
      height: 34,
      decoration: const BoxDecoration(
        color: Color(0xFFFFFFFF),
        shape: BoxShape.circle,
        boxShadow: [BoxShadow(color: Color(0x44000000), blurRadius: 8, offset: Offset(0, 2))],
      ),
      child: Transform.rotate(
        angle: heading * math.pi / 180,
        child: const Icon(Icons.navigation, color: TazuTheme.ink, size: 20),
      ),
    ),
  );
}

class _MapButton extends StatelessWidget {
  const _MapButton({required this.icon, required this.tooltip, required this.onPressed, this.big = false});

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final bool big;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        shape: BoxShape.circle,
        boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 8, offset: Offset(0, 2))],
      ),
      child: IconButton(
        icon: Icon(icon),
        tooltip: tooltip,
        onPressed: onPressed,
        visualDensity: big ? VisualDensity.standard : VisualDensity.compact,
        padding: big ? const EdgeInsets.all(12) : null,
      ),
    ),
  );
}

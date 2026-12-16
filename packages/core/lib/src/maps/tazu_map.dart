import 'dart:math' as math;

import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../models/geo_point.dart';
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

/// Google Maps wrapped behind TAZU's own types, so the apps never import the
/// maps SDK directly and a switch to Mapbox only touches this file.
///
/// The API key lives in the native projects: see the README ("Maps").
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
  });

  final GeoPoint center;
  final List<MapPin> pins;
  final List<MapLine> lines;

  /// Shaded band around a route (drawn as overlapping circles).
  final MapCorridor? corridor;

  /// When not empty, the camera zooms to show all of these points.
  final List<GeoPoint> fit;
  final ValueChanged<GeoPoint>? onTap;
  final bool showMyLocation;
  final double zoom;

  @override
  State<TazuMap> createState() => _TazuMapState();
}

class _TazuMapState extends State<TazuMap> {
  GoogleMapController? _controller;

  @override
  void didUpdateWidget(TazuMap old) {
    super.didUpdateWidget(old);
    if (!_samePoints(old.fit, widget.fit) && widget.fit.isNotEmpty) {
      _fit();
    } else if (widget.fit.isEmpty && (old.center.lat != widget.center.lat || old.center.lng != widget.center.lng)) {
      _controller?.animateCamera(CameraUpdate.newLatLng(_latLng(widget.center)));
    }
  }

  static bool _samePoints(List<GeoPoint> a, List<GeoPoint> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].lat != b[i].lat || a[i].lng != b[i].lng) return false;
    }
    return true;
  }

  void _fit() {
    final pts = widget.fit;
    if (_controller == null || pts.isEmpty) return;
    if (pts.length == 1) {
      _controller!.animateCamera(CameraUpdate.newLatLngZoom(_latLng(pts.first), widget.zoom));
      return;
    }
    var south = pts.first.lat, north = pts.first.lat, west = pts.first.lng, east = pts.first.lng;
    for (final p in pts) {
      if (p.lat < south) south = p.lat;
      if (p.lat > north) north = p.lat;
      if (p.lng < west) west = p.lng;
      if (p.lng > east) east = p.lng;
    }
    _controller!.animateCamera(
      CameraUpdate.newLatLngBounds(LatLngBounds(southwest: LatLng(south, west), northeast: LatLng(north, east)), 56),
    );
  }

  static LatLng _latLng(GeoPoint p) => LatLng(p.lat, p.lng);

  static double _hue(PinKind kind) => switch (kind) {
    PinKind.origin => BitmapDescriptor.hueGreen,
    PinKind.stop => BitmapDescriptor.hueYellow,
    PinKind.destination => BitmapDescriptor.hueRed,
    PinKind.pickup => BitmapDescriptor.hueCyan,
    PinKind.dropoff => BitmapDescriptor.hueViolet,
    PinKind.driver => BitmapDescriptor.hueAzure,
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GoogleMap(
      initialCameraPosition: CameraPosition(target: _latLng(widget.center), zoom: widget.zoom),
      myLocationEnabled: widget.showMyLocation,
      myLocationButtonEnabled: widget.showMyLocation,
      zoomControlsEnabled: false,
      onMapCreated: (c) {
        _controller = c;
        // Give the map a frame to lay out before fitting bounds.
        Future<void>.delayed(const Duration(milliseconds: 300), _fit);
      },
      onTap: widget.onTap == null ? null : (p) => widget.onTap!(GeoPoint(p.latitude, p.longitude)),
      markers: {
        for (final pin in widget.pins)
          Marker(
            markerId: MarkerId(pin.id),
            position: _latLng(pin.point),
            icon: BitmapDescriptor.defaultMarkerWithHue(_hue(pin.kind)),
            infoWindow: InfoWindow(title: pin.title),
          ),
      },
      circles: _corridorCircles(scheme.primary),
      polylines: {
        for (final line in widget.lines)
          Polyline(
            polylineId: PolylineId(line.id),
            points: [for (final p in line.points) _latLng(p)],
            width: line.highlight ? 7 : 4,
            color: line.highlight ? scheme.primary : scheme.outline,
            zIndex: line.highlight ? 1 : 0,
          ),
      },
    );
  }

  Set<Circle> _corridorCircles(Color color) {
    final c = widget.corridor;
    if (c == null || c.path.length < 2) return const {};
    final r = c.halfWidthMeters;
    // Circles every 0.6 radius keep the band's edge within ~5% of its true width.
    final centers = samplePath(c.path, math.max(r * 0.6, 50));
    return {
      for (var i = 0; i < centers.length; i++)
        Circle(
          circleId: CircleId('corridor$i'),
          center: _latLng(centers[i]),
          radius: r,
          strokeWidth: 0,
          fillColor: color.withValues(alpha: 0.06),
          consumeTapEvents: false,
        ),
    };
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }
}

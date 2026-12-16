import 'dart:math' as math;

import '../models/geo_point.dart';

const _earthRadius = 6371000.0;

double _rad(double deg) => deg * math.pi / 180;

/// Great-circle distance in meters.
double distanceMeters(GeoPoint a, GeoPoint b) {
  final dLat = _rad(b.lat - a.lat);
  final dLng = _rad(b.lng - a.lng);
  final h =
      math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(_rad(a.lat)) * math.cos(_rad(b.lat)) * math.sin(dLng / 2) * math.sin(dLng / 2);
  return 2 * _earthRadius * math.asin(math.sqrt(h));
}

/// Distance from [p] to the closest spot on [path], in meters. Same math as the backend's geo.Route.Project.
double distanceToPathMeters(GeoPoint p, List<GeoPoint> path) {
  if (path.isEmpty) return double.infinity;
  if (path.length == 1) return distanceMeters(p, path.first);
  var best = double.infinity;
  for (var i = 1; i < path.length; i++) {
    final a = path[i - 1], b = path[i];
    final kx = math.cos(_rad((a.lat + b.lat) / 2));
    final dx = (b.lng - a.lng) * kx, dy = b.lat - a.lat;
    final l2 = dx * dx + dy * dy;
    var t = l2 == 0 ? 0.0 : (((p.lng - a.lng) * kx) * dx + (p.lat - a.lat) * dy) / l2;
    t = t.clamp(0.0, 1.0);
    final closest = GeoPoint(a.lat + (b.lat - a.lat) * t, a.lng + (b.lng - a.lng) * t);
    final d = distanceMeters(p, closest);
    if (d < best) best = d;
  }
  return best;
}

/// Points every [stepMeters] along [path] (ends included), used to draw a corridor as overlapping circles.
List<GeoPoint> samplePath(List<GeoPoint> path, double stepMeters) {
  if (path.length < 2) return List.of(path);
  final out = <GeoPoint>[path.first];
  var carry = 0.0;
  for (var i = 1; i < path.length; i++) {
    final a = path[i - 1], b = path[i];
    final seg = distanceMeters(a, b);
    var at = stepMeters - carry;
    while (at <= seg) {
      final t = at / seg;
      out.add(GeoPoint(a.lat + (b.lat - a.lat) * t, a.lng + (b.lng - a.lng) * t));
      at += stepMeters;
    }
    carry = seg - (at - stepMeters);
  }
  out.add(path.last);
  return out;
}

import '../models/geo_point.dart';

/// Decodes a Google encoded polyline (precision 5), the format the API uses for road paths.
List<GeoPoint> decodePolyline(String encoded) {
  final out = <GeoPoint>[];
  var index = 0, lat = 0, lng = 0;
  int? next() {
    var result = 0, shift = 0;
    while (index < encoded.length) {
      final b = encoded.codeUnitAt(index++) - 63;
      result |= (b & 0x1f) << shift;
      shift += 5;
      if (b < 0x20) return (result & 1) != 0 ? ~(result >> 1) : result >> 1;
    }
    return null;
  }

  while (index < encoded.length) {
    final dLat = next();
    final dLng = next();
    if (dLat == null || dLng == null) break;
    lat += dLat;
    lng += dLng;
    out.add(GeoPoint(lat / 1e5, lng / 1e5));
  }
  return out;
}

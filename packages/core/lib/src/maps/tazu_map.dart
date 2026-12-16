import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../models/geo_point.dart';

enum PinKind { pickup, dropoff, driver }

class MapPin {
  const MapPin(this.id, this.point, this.kind, {this.title});

  final String id;
  final GeoPoint point;
  final PinKind kind;
  final String? title;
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
    this.onTap,
    this.showMyLocation = true,
    this.zoom = 15,
  });

  final GeoPoint center;
  final List<MapPin> pins;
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
    if (old.center.lat != widget.center.lat || old.center.lng != widget.center.lng) {
      _controller?.animateCamera(CameraUpdate.newLatLng(_latLng(widget.center)));
    }
  }

  static LatLng _latLng(GeoPoint p) => LatLng(p.lat, p.lng);

  static double _hue(PinKind kind) => switch (kind) {
    PinKind.pickup => BitmapDescriptor.hueGreen,
    PinKind.dropoff => BitmapDescriptor.hueRed,
    PinKind.driver => BitmapDescriptor.hueAzure,
  };

  @override
  Widget build(BuildContext context) {
    return GoogleMap(
      initialCameraPosition: CameraPosition(target: _latLng(widget.center), zoom: widget.zoom),
      myLocationEnabled: widget.showMyLocation,
      myLocationButtonEnabled: widget.showMyLocation,
      zoomControlsEnabled: false,
      onMapCreated: (c) => _controller = c,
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
    );
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }
}

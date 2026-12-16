import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

import '../widgets/request_panel.dart';
import '../widgets/ride_panel.dart';

/// Map with pickup (your location) and dropoff (tap the map), then the ride in progress.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.services});

  final TazuServices services;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  TazuServices get s => widget.services;

  GeoPoint _center = kDefaultMapCenter;
  GeoPoint? _pickup;
  GeoPoint? _dropoff;
  GeoPoint? _driver;
  Ride? _ride;
  final _subs = <StreamSubscription<RealtimeEvent>>[];

  @override
  void initState() {
    super.initState();
    _subs
      ..add(s.realtime.on('ride.updated').listen((e) => _setRide(Ride.fromJson(e.data))))
      ..add(
        s.realtime.on('driver.location').listen((e) {
          if (e.data['ride_id'] == _ride?.id) setState(() => _driver = GeoPoint.fromJson(e.data));
        }),
      );
    _locate();
    s.rides.active().then((r) => r == null ? null : _setRide(r)).catchError((_) {});
  }

  Future<void> _locate() async {
    try {
      final here = await s.location.current();
      if (mounted) setState(() => _center = _pickup = here);
    } on LocationException catch (e) {
      _toast(e.message);
      setState(() => _pickup = _center);
    }
  }

  void _setRide(Ride ride) {
    if (!mounted) return;
    setState(() {
      _ride = ride;
      if (!ride.status.isActive) _driver = null;
    });
  }

  void _toast(String msg) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  void dispose() {
    for (final sub in _subs) {
      sub.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ride = _ride;
    final pins = <MapPin>[
      if (ride != null) ...[
        MapPin('pickup', ride.pickup, PinKind.pickup, title: 'Pickup'),
        MapPin('dropoff', ride.dropoff, PinKind.dropoff, title: 'Dropoff'),
      ] else ...[
        if (_pickup != null) MapPin('pickup', _pickup!, PinKind.pickup, title: 'Pickup'),
        if (_dropoff != null) MapPin('dropoff', _dropoff!, PinKind.dropoff, title: 'Dropoff'),
      ],
      if (_driver != null) MapPin('driver', _driver!, PinKind.driver, title: 'Your driver'),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('TAZU'),
        actions: [IconButton(icon: const Icon(Icons.logout), tooltip: 'Sign out', onPressed: s.auth.signOut)],
      ),
      body: Stack(
        children: [
          Positioned.fill(
            child: TazuMap(
              center: _center,
              pins: pins,
              onTap: ride == null ? (p) => setState(() => _dropoff = p) : null,
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: ride == null
                    ? RequestPanel(
                        rides: s.rides,
                        pickup: _pickup,
                        dropoff: _dropoff,
                        onRequested: _setRide,
                        onError: _toast,
                      )
                    : RidePanel(
                        ride: ride,
                        rides: s.rides,
                        onChanged: _setRide,
                        onDone: () => setState(() {
                          _ride = null;
                          _dropoff = null;
                        }),
                        onError: _toast,
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

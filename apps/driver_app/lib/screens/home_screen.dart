import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

import '../widgets/offer_card.dart';
import '../widgets/trip_panel.dart';

/// Online/offline toggle, incoming ride offers and the current trip.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.services});

  final TazuServices services;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  TazuServices get s => widget.services;

  GeoPoint _position = kDefaultMapCenter;
  bool _online = false;
  bool _busy = false;
  Ride? _trip;
  final _offers = <int, Ride>{};
  StreamSubscription<({GeoPoint point, double heading})>? _gps;
  final _subs = <StreamSubscription<RealtimeEvent>>[];

  @override
  void initState() {
    super.initState();
    _subs
      ..add(
        s.realtime.on('ride.offer').listen((e) {
          final ride = Ride.fromJson(e.data['ride'] as Map<String, dynamic>);
          if (_online && _trip == null) setState(() => _offers[ride.id] = ride);
        }),
      )
      ..add(
        s.realtime.on('ride.offer_closed').listen((e) {
          setState(() => _offers.remove(e.data['ride_id']));
        }),
      )
      ..add(s.realtime.on('ride.updated').listen((e) => _setTrip(Ride.fromJson(e.data))));
    s.location
        .current()
        .then((p) {
          if (mounted) setState(() => _position = p);
        })
        .catchError((Object _) {});
    s.rides
        .active()
        .then((r) {
          if (r != null) _setTrip(r);
        })
        .catchError((Object _) {});
  }

  void _setTrip(Ride ride) {
    if (!mounted) return;
    setState(() {
      _trip = ride.status.isActive ? ride : null;
      if (_trip != null) _offers.clear();
    });
  }

  Future<void> _toggleOnline(bool online) async {
    setState(() => _busy = true);
    try {
      if (online) {
        final here = await s.location.current();
        await s.driver.goOnline(here);
        _position = here;
        _startStreaming();
      } else {
        await s.driver.goOffline();
        await _gps?.cancel();
        _gps = null;
        _offers.clear();
      }
      setState(() => _online = online);
    } catch (e) {
      _toast(e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Streams GPS to the backend over WebSocket (HTTP fallback when disconnected).
  /// TODO: keep streaming in the background with a foreground service (Android)
  /// and background location mode (iOS) while on a trip.
  void _startStreaming() {
    _gps?.cancel();
    _gps = s.location.watch().listen((fix) {
      setState(() => _position = fix.point);
      if (s.realtime.isConnected) {
        s.realtime.sendLocation(fix.point, heading: fix.heading);
      } else {
        s.driver.updateLocation(fix.point, heading: fix.heading).catchError((Object _) {});
      }
    });
  }

  Future<void> _accept(Ride offer) async {
    try {
      _setTrip(await s.rides.accept(offer.id));
    } on ApiException catch (e) {
      setState(() => _offers.remove(offer.id));
      _toast(e.message);
    }
  }

  void _toast(String msg) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  void dispose() {
    _gps?.cancel();
    for (final sub in _subs) {
      sub.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final trip = _trip;
    return Scaffold(
      appBar: AppBar(
        title: Text(_online ? 'Online' : 'Offline'),
        actions: [
          Switch(value: _online, onChanged: _busy || trip != null ? null : _toggleOnline),
          IconButton(icon: const Icon(Icons.logout), tooltip: 'Sign out', onPressed: _online ? null : s.auth.signOut),
        ],
      ),
      body: Stack(
        children: [
          Positioned.fill(
            child: TazuMap(
              center: _position,
              pins: [
                if (trip != null) ...[
                  MapPin('pickup', trip.pickup, PinKind.pickup, title: 'Pickup'),
                  MapPin('dropoff', trip.dropoff, PinKind.dropoff, title: 'Dropoff'),
                ],
              ],
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (trip != null)
                      TripPanel(trip: trip, rides: s.rides, onChanged: _setTrip, onError: _toast)
                    else if (!_online)
                      const Card(
                        child: Padding(
                          padding: EdgeInsets.all(16),
                          child: Text('Go online to start receiving ride requests.'),
                        ),
                      )
                    else if (_offers.isEmpty)
                      const Card(
                        child: Padding(padding: EdgeInsets.all(16), child: Text('Waiting for ride requests nearby…')),
                      )
                    else
                      for (final offer in _offers.values)
                        OfferCard(
                          ride: offer,
                          onAccept: () => _accept(offer),
                          onDecline: () => setState(() => _offers.remove(offer.id)),
                        ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

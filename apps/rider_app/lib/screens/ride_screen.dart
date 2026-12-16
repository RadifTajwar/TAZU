import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

/// One bid: its status, the driver (with phone once accepted), the driver's live
/// position while the trip runs, and withdraw / cancel.
class RideScreen extends StatefulWidget {
  const RideScreen({super.key, required this.services, required this.join});

  final TazuServices services;
  final JoinRequest join;

  @override
  State<RideScreen> createState() => _RideScreenState();
}

class _RideScreenState extends State<RideScreen> {
  TazuServices get s => widget.services;

  late JoinRequest _join = widget.join;
  GeoPoint? _driverAt;
  bool _busy = false;
  final _subs = <StreamSubscription<RealtimeEvent>>[];

  @override
  void initState() {
    super.initState();
    _refresh();
    _subs
      ..add(
        s.realtime.on('join.updated').listen((e) {
          if (e.data['id'] == _join.id) _apply(JoinRequest.fromJson(e.data));
        }),
      )
      ..add(
        s.realtime.on('trip.updated').listen((e) {
          if (e.data['id'] == _join.tripId) _refresh();
        }),
      )
      ..add(
        s.realtime.on('driver.location').listen((e) {
          if (e.data['trip_id'] == _join.tripId && mounted) {
            setState(() => _driverAt = GeoPoint.fromJson(e.data));
          }
        }),
      );
  }

  void _apply(JoinRequest j) {
    if (!mounted) return;
    setState(() => _join = j);
    if (j.status.isRiding && _driverAt == null) {
      s.trips
          .driverLocation(j.tripId)
          .then((p) {
            if (mounted && p != null) setState(() => _driverAt = p);
          })
          .catchError((Object _) {});
    }
  }

  Future<void> _refresh() async {
    try {
      _apply(await s.trips.getJoin(_join.id));
    } on ApiException catch (_) {}
  }

  Future<void> _withdraw() async {
    final riding = _join.status == JoinStatus.accepted;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(riding ? 'Cancel this ride? The driver will be told.' : 'Withdraw your bid?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('No')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Yes')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      _apply(await s.trips.withdraw(_join.id));
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    for (final sub in _subs) {
      sub.cancel();
    }
    super.dispose();
  }

  String get _headline => switch (_join.status) {
    JoinStatus.pending => 'Waiting for the driver to answer your bid',
    JoinStatus.accepted => 'Accepted! Be at your pickup by ${formatClock(_join.pickupAt)}',
    JoinStatus.pickedUp => 'On board. Enjoy the ride',
    JoinStatus.droppedOff => 'You have arrived. Pay ${_join.bidLabel} in cash',
    JoinStatus.rejected => 'The driver did not accept this bid',
    JoinStatus.withdrawn => 'You withdrew this bid',
    JoinStatus.cancelled => 'This ride was cancelled',
  };

  @override
  Widget build(BuildContext context) {
    final j = _join;
    final trip = j.trip;
    final driver = trip?.driver;
    final text = Theme.of(context).textTheme;
    final route = trip == null ? <GeoPoint>[] : [for (final st in trip.stops) st.point];
    return Scaffold(
      appBar: AppBar(title: Text(j.status.label)),
      body: ListView(
        children: [
          SizedBox(
            height: 260,
            child: TazuMap(
              center: j.pickup.point,
              fit: [j.pickup.point, j.dropoff.point, ?_driverAt],
              lines: [
                if (route.isNotEmpty) MapLine('route', route),
                MapLine('mine', [j.pickup.point, j.dropoff.point], highlight: true),
              ],
              pins: [
                MapPin('pickup', j.pickup.point, PinKind.pickup, title: 'Pickup'),
                MapPin('dropoff', j.dropoff.point, PinKind.dropoff, title: 'Dropoff'),
                if (_driverAt != null) MapPin('driver', _driverAt!, PinKind.driver, title: driver?.name ?? 'Driver'),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(_headline, style: text.titleLarge),
                const SizedBox(height: 12),
                RouteSummary(stops: [j.pickup, j.dropoff]),
                const SizedBox(height: 8),
                Text(
                  'Pickup ${formatWhen(j.pickupAt)} · ${formatDistance(j.distanceMeters)} · '
                  'your bid ${j.bidLabel} (estimate ${j.estimateLabel})',
                ),
                if (driver != null) ...[
                  const Divider(height: 32),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(child: Text(driver.name.isEmpty ? '?' : driver.name[0].toUpperCase())),
                    title: Text(driver.name),
                    subtitle: Text(
                      [
                        driver.vehicle?.label ?? '',
                        if (trip != null) 'Trip ${trip.status.label.toLowerCase()}',
                      ].where((x) => x.isNotEmpty).join(' · '),
                    ),
                    trailing: driver.phone == null
                        ? null
                        : TextButton.icon(
                            icon: const Icon(Icons.phone),
                            label: Text(driver.phone!),
                            onPressed: () {
                              Clipboard.setData(ClipboardData(text: driver.phone!));
                              ScaffoldMessenger.of(context)
                                  .showSnackBar(const SnackBar(content: Text('Phone number copied')));
                            },
                          ),
                  ),
                  if (trip != null) RouteSummary(stops: trip.stops, dense: true),
                ],
                if (j.status == JoinStatus.pending || j.status == JoinStatus.accepted) ...[
                  const SizedBox(height: 24),
                  OutlinedButton(
                    onPressed: _busy ? null : _withdraw,
                    child: Text(j.status == JoinStatus.pending ? 'Withdraw bid' : 'Cancel ride'),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

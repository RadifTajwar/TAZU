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
  /// The driver's whole route and the estimate, folded away until asked for.
  bool _details = false;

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

  void _copyPhone(String phone) {
    Clipboard.setData(ClipboardData(text: phone));
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Phone number copied')));
  }

  @override
  Widget build(BuildContext context) {
    final j = _join;
    final trip = j.trip;
    final driver = trip?.driver;
    final text = Theme.of(context).textTheme;
    final route = trip?.path ?? const <GeoPoint>[];
    final canCancel = j.status == JoinStatus.pending || j.status == JoinStatus.accepted;
    return Scaffold(
      body: MapSheetLayout(
        sheetFraction: 0.5,
        leading: const MapBackButton(),
        overlay: _banner(context, j),
        map: TazuMap(
          center: j.pickup.point,
          locate: s.location.current,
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
        bottom: canCancel
            ? OutlinedButton(
                onPressed: _busy ? null : _withdraw,
                child: Text(j.status == JoinStatus.pending ? 'Withdraw bid' : 'Cancel ride'),
              )
            : null,
        children: [
          Text(j.status.label, style: text.labelLarge?.copyWith(color: _statusColor(context, j.status))),
          const SizedBox(height: 4),
          Text(_headline, style: text.headlineSmall),
          if (j.status == JoinStatus.pending) ...[
            const SizedBox(height: 14),
            const LinearProgressIndicator(minHeight: 3),
          ],
          if (driver != null) ...[
            const SizedBox(height: 8),
            MonoRow(
              leading: InitialAvatar(driver.name, size: 52),
              title: driver.name,
              subtitle: [
                driver.vehicle?.model ?? '',
                if (driver.vehicle != null) driver.vehicle!.plate,
              ].where((x) => x.isNotEmpty).join('\n'),
            ),
            if (driver.phone != null)
              MonoRow(
                icon: Icons.phone,
                title: driver.phone!,
                subtitle: 'Tap to copy the number',
                onTap: () => _copyPhone(driver.phone!),
              ),
          ],
          const SizedBox(height: 16),
          RouteSummary(stops: [j.pickup, j.dropoff]),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Text(
                  'Pickup ${formatWhen(j.pickupAt)}\n${formatDistance(j.distanceMeters)} · you pay in cash',
                  style: text.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
              ),
              Text(j.bidLabel, style: text.headlineSmall),
            ],
          ),
          if (trip != null) ...[
            const SizedBox(height: 8),
            TextButton.icon(
              style: TextButton.styleFrom(padding: EdgeInsets.zero, alignment: Alignment.centerLeft),
              onPressed: () => setState(() => _details = !_details),
              icon: Icon(_details ? Icons.expand_less : Icons.expand_more),
              label: Text(_details ? 'Hide trip details' : 'Trip details'),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: !_details
                  ? const SizedBox(width: double.infinity)
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SectionLabel('The driver’s route'),
                        RouteSummary(stops: trip.stops, dense: true),
                        const SizedBox(height: 8),
                        Text('You offered ${j.bidLabel}; the estimate was ${j.estimateLabel}.', style: text.bodySmall),
                      ],
                    ),
            ),
          ],
        ],
      ),
    );
  }

  /// A black banner over the map for the moments that matter most.
  Widget? _banner(BuildContext context, JoinRequest j) {
    final line = switch (j.status) {
      JoinStatus.accepted => 'Pickup around ${formatClock(j.pickupAt)}',
      JoinStatus.pickedUp => 'On the way to ${j.dropoff.label}',
      _ => null,
    };
    if (line == null) return null;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(color: TazuTheme.ink, borderRadius: BorderRadius.circular(14)),
      child: Text(
        line,
        style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800),
      ),
    );
  }
}

/// Green for good news, amber while waiting, red for a no, grey for the rest.
Color _statusColor(BuildContext context, JoinStatus status) => switch (status) {
  JoinStatus.accepted || JoinStatus.pickedUp || JoinStatus.droppedOff => StatusColors.good(context),
  JoinStatus.pending => StatusColors.waiting(context),
  JoinStatus.rejected || JoinStatus.cancelled => StatusColors.bad(context),
  JoinStatus.withdrawn => StatusColors.neutral(context),
};

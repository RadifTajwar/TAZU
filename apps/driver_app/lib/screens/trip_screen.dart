import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

import '../widgets/request_card.dart';
import '../widgets/trip_card.dart';

/// One of the driver's trips: the route, incoming bids to accept or reject, the
/// riders taken, and the trip controls (start, complete, cancel). While the trip
/// runs, the driver's GPS is streamed so riders can follow along.
class TripScreen extends StatefulWidget {
  const TripScreen({super.key, required this.services, required this.tripId});

  final TazuServices services;
  final int tripId;

  @override
  State<TripScreen> createState() => _TripScreenState();
}

class _TripScreenState extends State<TripScreen> {
  TazuServices get s => widget.services;

  Trip? _trip;
  List<JoinRequest> _requests = const [];
  String? _error;
  final _busy = <int>{};
  bool _tripBusy = false;
  StreamSubscription<({GeoPoint point, double heading})>? _gps;
  final _subs = <StreamSubscription<RealtimeEvent>>[];

  @override
  void initState() {
    super.initState();
    _load();
    _subs
      ..add(s.realtime.on('join.created').listen(_onJoinEvent))
      ..add(s.realtime.on('join.updated').listen(_onJoinEvent))
      ..add(
        s.realtime.on('trip.updated').listen((e) {
          if (e.data['id'] == widget.tripId) _load();
        }),
      );
  }

  void _onJoinEvent(RealtimeEvent e) {
    if (e.data['trip_id'] != widget.tripId) return;
    final j = JoinRequest.fromJson(e.data);
    setState(() => _requests = [j, ..._requests.where((r) => r.id != j.id)]);
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait([s.trips.get(widget.tripId), s.trips.requests(widget.tripId)]);
      if (!mounted) return;
      setState(() {
        _trip = results[0] as Trip;
        _requests = results[1] as List<JoinRequest>;
        _error = null;
      });
      _syncGps();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  /// Streams GPS over the WebSocket while the trip runs (HTTP fallback when disconnected).
  /// TODO: keep streaming in the background (Android foreground service, iOS background mode).
  void _syncGps() {
    final running = _trip?.status == TripStatus.started;
    if (running && _gps == null) {
      // Send where we are now, so riders see the driver at once rather than
      // "location not known yet" until the GPS reports a move.
      s.location.current().then((p) => s.driver.updateLocation(p)).catchError((Object _) {});
      _gps = s.location.watch().listen((fix) {
        if (s.realtime.isConnected) {
          s.realtime.sendLocation(fix.point, heading: fix.heading);
        } else {
          s.driver.updateLocation(fix.point, heading: fix.heading).catchError((Object _) {});
        }
      }, onError: (Object e) => _toast(e.toString()));
    } else if (!running && _gps != null) {
      _gps!.cancel();
      _gps = null;
    }
  }

  Future<void> _requestAction(JoinRequest r, String action) async {
    setState(() => _busy.add(r.id));
    try {
      final updated = await switch (action) {
        'accept' => s.trips.accept(r.id),
        'reject' => s.trips.reject(r.id),
        'pickup' => s.trips.pickUp(r.id),
        'dropoff' => s.trips.dropOff(r.id),
        _ => s.trips.drop(r.id),
      };
      if (action == 'dropoff') _toast('Collect ${updated.bidLabel} in cash from ${r.rider?.name ?? 'the rider'}.');
      await _load();
    } on ApiException catch (e) {
      _toast(e.message);
      await _load();
    } finally {
      if (mounted) setState(() => _busy.remove(r.id));
    }
  }

  Future<void> _tripAction(Future<Trip> Function(int id) action, {String? confirm}) async {
    if (confirm != null) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          content: Text(confirm),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('No')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Yes')),
          ],
        ),
      );
      if (ok != true) return;
    }
    setState(() => _tripBusy = true);
    try {
      await action(widget.tripId);
      await _load();
    } on ApiException catch (e) {
      _toast(e.message);
    } finally {
      if (mounted) setState(() => _tripBusy = false);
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
    if (trip == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(child: _error == null ? const CircularProgressIndicator() : Text(_error!)),
      );
    }
    final text = Theme.of(context).textTheme;
    final pending = _requests.where((r) => r.status == JoinStatus.pending).toList();
    final riding = _requests.where((r) => r.status.isRiding).toList();
    final done = _requests.where((r) => !r.status.isLive).toList();
    final started = trip.status == TripStatus.started;

    final carried = _requests.where((r) => r.status == JoinStatus.droppedOff).length;
    Widget? mainButton;
    if (trip.status == TripStatus.scheduled) {
      mainButton = FilledButton.icon(
        onPressed: _tripBusy
            ? null
            : () => _tripAction(
                s.trips.start,
                confirm: pending.isEmpty
                    ? null
                    : 'Bidding closes when you start. ${pending.length == 1 ? 'The bid you have not accepted' : 'The ${pending.length} bids you have not accepted'} will be turned down. Start the trip?',
              ),
        icon: const Icon(Icons.play_arrow),
        label: const Text('Start trip'),
      );
    } else if (started) {
      mainButton = FilledButton.icon(
        onPressed: _tripBusy
            ? null
            : () => _tripAction(
                s.trips.complete,
                confirm: riding.any((r) => r.status == JoinStatus.accepted)
                    ? 'Riders you have not picked up will be cancelled. Finish the trip?'
                    : 'Finish the trip?',
              ),
        icon: const Icon(Icons.flag),
        label: const Text('Finish trip'),
      );
    }

    return Scaffold(
      body: MapSheetLayout(
        sheetFraction: 0.6,
        onRefresh: _load,
        leading: const MapBackButton(),
        trailing: DecoratedBox(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            shape: BoxShape.circle,
            boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 8, offset: Offset(0, 2))],
          ),
          child: _menu(trip),
        ),
        map: TazuMap(
          center: trip.origin.point,
          fit: trip.path,
          // Riders can be picked up and dropped anywhere in this band.
          corridor: MapCorridor(trip.path, trip.corridorMeters.toDouble()),
          lines: [
            MapLine('route', trip.path),
            for (final r in riding) MapLine('rider${r.id}', [r.pickup.point, r.dropoff.point], highlight: true),
          ],
          pins: [
            for (var i = 0; i < trip.stops.length; i++)
              MapPin(
                'stop$i',
                trip.stops[i].point,
                i == 0
                    ? PinKind.origin
                    : i == trip.stops.length - 1
                    ? PinKind.destination
                    : PinKind.stop,
                title: trip.stops[i].label,
              ),
            for (final r in [...riding, ...pending]) ...[
              MapPin('p${r.id}', r.pickup.point, PinKind.pickup, title: '${r.rider?.name ?? 'Rider'}: pickup'),
              MapPin('d${r.id}', r.dropoff.point, PinKind.dropoff, title: '${r.rider?.name ?? 'Rider'}: dropoff'),
            ],
          ],
        ),
        bottom: mainButton,
        children: [
          Text(formatWhen(trip.departureAt), style: text.headlineSmall),
          const SizedBox(height: 4),
          Text(
            [
              if (trip.status != TripStatus.scheduled) trip.status.label,
              seatsLine(trip, carried: carried),
              '${formatDistance(trip.distanceMeters)}'
                  '${trip.roadRoute ? ', about ${formatDuration(trip.durationSeconds)}' : ''}',
            ].join(' · '),
            style: text.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 14),
          RouteSummary(stops: trip.stops, dense: true),
          if (trip.note.isNotEmpty) ...[const SizedBox(height: 8), Text('“${trip.note}”', style: text.bodySmall)],
          if (trip.status.isOpen) ...[
            // What needs an answer first: the bids. Then the riders already on the trip.
            if (started) ...[
              _header('Riders', riding.isEmpty ? 'Nobody on this trip.' : null),
              for (final r in riding) _card(r, started),
              _header('Bids', 'Bidding closed when you started the trip.'),
            ] else ...[
              _header(
                pending.isEmpty ? 'Bids' : '${pending.length} rider${pending.length == 1 ? ' wants' : 's want'} in',
                pending.isEmpty
                    ? (trip.seatsLeft > 0
                          ? 'No bids yet. Riders on your way will send them here.'
                          : 'Your trip is full.')
                    : '${trip.seatsLeft} seat${trip.seatsLeft == 1 ? '' : 's'} left. Accept the riders you want.',
              ),
              for (final r in pending) _card(r, started),
            ],
            if (!started && riding.isNotEmpty) ...[_header('Riders', null), for (final r in riding) _card(r, started)],
          ] else
            for (final r in riding) _card(r, started),
          if (done.isNotEmpty) ...[
            _header('Closed', null),
            for (final r in done)
              MonoRow(
                leading: InitialAvatar(r.rider?.name ?? '', size: 36),
                title: '${r.rider?.name ?? 'Rider'} · ${r.bidLabel}',
                subtitle: '${r.pickup.label} to ${r.dropoff.label}',
                trailing: Text(r.status.label, style: text.bodySmall),
              ),
          ],
        ],
      ),
    );
  }

  Widget _menu(Trip trip) => PopupMenuButton<String>(
    enabled: trip.status.isOpen && !_tripBusy,
    tooltip: 'More',
    onSelected: (_) => _tripAction(s.trips.cancel, confirm: 'Cancel this trip? Every rider and bid is cancelled.'),
    itemBuilder: (_) => const [PopupMenuItem(value: 'cancel', child: Text('Cancel trip'))],
  );

  Widget _header(String title, String? empty) => Padding(
    padding: const EdgeInsets.only(top: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
        if (empty != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(empty, style: Theme.of(context).textTheme.bodySmall),
          ),
      ],
    ),
  );

  Widget _card(JoinRequest r, bool started) =>
      RequestCard(request: r, tripStarted: started, busy: _busy.contains(r.id), onAction: (a) => _requestAction(r, a));
}

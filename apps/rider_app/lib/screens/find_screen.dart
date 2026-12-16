import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

import '../widgets/point_fields.dart';
import '../widgets/trip_tile.dart';
import 'join_trip_screen.dart';

/// Find drivers going your way. Without a pickup and dropoff it lists every
/// upcoming trip; with both, only trips that pass them in order, each with
/// your fare estimate (22 BDT per km of your part of the trip).
class FindScreen extends StatefulWidget {
  const FindScreen({super.key, required this.services, required this.onBid});

  final TazuServices services;

  /// Called after a bid is sent, to switch to "My rides".
  final VoidCallback onBid;

  @override
  State<FindScreen> createState() => _FindScreenState();
}

class _FindScreenState extends State<FindScreen> {
  TazuServices get s => widget.services;

  GeoPoint _center = kDefaultMapCenter;
  GeoPoint? _pickup;
  GeoPoint? _dropoff;
  final _pickupName = TextEditingController();
  final _dropoffName = TextEditingController();
  PointTarget _target = PointTarget.pickup;
  DateTime? _at;
  List<Trip>? _trips;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    s.location
        .current()
        .then((p) {
          if (mounted) setState(() => _center = p);
        })
        .catchError((Object _) {});
    _search();
  }

  @override
  void dispose() {
    _pickupName.dispose();
    _dropoffName.dispose();
    super.dispose();
  }

  void _onMapTap(GeoPoint p) {
    setState(() {
      if (_target == PointTarget.pickup) {
        _pickup = p;
        if (_dropoff == null) _target = PointTarget.dropoff;
      } else {
        _dropoff = p;
      }
    });
    if (_pickup != null && _dropoff != null) _search();
  }

  Future<void> _pickTime() async {
    final now = DateTime.now();
    final base = _at ?? now;
    final date = await showDatePicker(
      context: context,
      initialDate: base,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 14)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(base));
    if (time == null) return;
    setState(() => _at = DateTime(date.year, date.month, date.day, time.hour, time.minute));
    _search();
  }

  void _clear() {
    setState(() {
      _pickup = null;
      _dropoff = null;
      _pickupName.clear();
      _dropoffName.clear();
      _target = PointTarget.pickup;
      _at = null;
    });
    _search();
  }

  Future<void> _search() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final trips = await s.trips.search(pickup: _pickup, dropoff: _dropoff, at: _at);
      if (mounted) setState(() => _trips = trips);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _open(Trip trip) async {
    final sent = await Navigator.of(context).push<JoinRequest>(
      MaterialPageRoute(
        builder: (_) => JoinTripScreen(
          services: s,
          trip: trip,
          pickup: _pickup == null ? null : Stop(_pickup!, _pickupName.text.trim()),
          dropoff: _dropoff == null ? null : Stop(_dropoff!, _dropoffName.text.trim()),
          pickupAt: _at,
        ),
      ),
    );
    if (sent != null) {
      widget.onBid();
      _search();
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final matched = _pickup != null && _dropoff != null;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Where are you going?'),
        actions: [IconButton(icon: const Icon(Icons.logout), tooltip: 'Sign out', onPressed: s.auth.signOut)],
      ),
      body: Column(
        children: [
          SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.3,
            child: TazuMap(
              center: _center,
              onTap: _onMapTap,
              pins: [
                if (_pickup != null) MapPin('pickup', _pickup!, PinKind.pickup, title: 'Pickup'),
                if (_dropoff != null) MapPin('dropoff', _dropoff!, PinKind.dropoff, title: 'Dropoff'),
              ],
              // The routes of the drivers found, so you can see which way each one goes.
              lines: [for (final t in (_trips ?? const <Trip>[]).take(10)) MapLine('trip${t.id}', t.path)],
              fit: matched ? [_pickup!, _dropoff!] : const [],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: Column(
              children: [
                PointFields(
                  target: _target,
                  onTarget: (t) => setState(() => _target = t),
                  pickup: _pickup,
                  dropoff: _dropoff,
                  pickupName: _pickupName,
                  dropoffName: _dropoffName,
                ),
                Row(
                  children: [
                    ActionChip(
                      avatar: const Icon(Icons.schedule, size: 18),
                      label: Text(_at == null ? 'Any time' : formatWhen(_at!)),
                      onPressed: _pickTime,
                    ),
                    const Spacer(),
                    if (_pickup != null || _dropoff != null || _at != null)
                      TextButton(onPressed: _clear, child: const Text('Clear')),
                  ],
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(child: _results(text, matched)),
        ],
      ),
    );
  }

  Widget _results(TextTheme text, bool matched) {
    final trips = _trips;
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!),
            TextButton(onPressed: _search, child: const Text('Retry')),
          ],
        ),
      );
    }
    if (trips == null || (_loading && trips.isEmpty)) return const Center(child: CircularProgressIndicator());
    return RefreshIndicator(
      onRefresh: _search,
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8, left: 4),
            child: Text(
              matched
                  ? '${trips.length} driver${trips.length == 1 ? '' : 's'} pass your pickup and dropoff'
                  : 'Upcoming trips. Tap where you are going from and to, to see the drivers going your way.',
              style: text.bodyMedium,
            ),
          ),
          if (trips.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                matched
                    ? 'No driver is going that way yet. Try another time, or move your points closer to a main road.'
                    : 'No trips posted yet.',
                textAlign: TextAlign.center,
              ),
            ),
          for (final t in trips) TripTile(trip: t, onTap: () => _open(t)),
        ],
      ),
    );
  }
}

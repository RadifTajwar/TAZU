import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

import '../widgets/point_picker.dart';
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
  final _points = PointPicker();
  bool _wasComplete = false;
  final _pickupName = TextEditingController();
  final _dropoffName = TextEditingController();
  DateTime? _at;
  List<Trip>? _trips;

  /// Whether [_trips] answer a pickup and dropoff (not just "all upcoming trips").
  bool _tripsMatched = false;
  bool _loading = false;
  String? _error;
  int _searchSeq = 0;
  final _list = ScrollController();

  GeoPoint? get _pickup => _points.pickup;
  GeoPoint? get _dropoff => _points.dropoff;

  @override
  void initState() {
    super.initState();
    s.location
        .current()
        .then((p) {
          if (mounted) setState(() => _center = p);
        })
        .catchError((Object _) {});
    _points.addListener(_pointsChanged);
    syncPlaceNames(_points, PlaceNames(s.trips), pickupName: _pickupName, dropoffName: _dropoffName);
    _search();
  }

  @override
  void dispose() {
    _points.dispose();
    _list.dispose();
    _pickupName.dispose();
    _dropoffName.dispose();
    super.dispose();
  }

  void _onMapTap(GeoPoint p) {
    if (_points.tap(p) == null) hintMove(context);
  }

  /// Searches again when both points are set (drivers passing them), and when
  /// they stop being both set (all upcoming trips again).
  void _pointsChanged() {
    setState(() {});
    final complete = _points.complete;
    if (complete || _wasComplete) _search();
    _wasComplete = complete;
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
    _pickupName.clear();
    _dropoffName.clear();
    _at = null;
    if (_points.isEmpty) {
      setState(() {});
      _search();
    } else {
      _points.clearAll(); // searches again through the listener
    }
  }

  Future<void> _search() async {
    // Only the latest search may show its answer: an older, slower one must not
    // overwrite the results for points the rider has since moved.
    final seq = ++_searchSeq;
    final pickup = _points.complete ? _pickup : null;
    final dropoff = _points.complete ? _dropoff : null;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final trips = await s.trips.search(pickup: pickup, dropoff: dropoff, at: _at);
      if (mounted && seq == _searchSeq) {
        setState(() {
          _trips = trips;
          _tripsMatched = pickup != null;
        });
        // New results start at the top, with the line saying what they are.
        if (_list.hasClients) _list.jumpTo(0);
      }
    } on ApiException catch (e) {
      if (mounted && seq == _searchSeq) setState(() => _error = e.message);
    } finally {
      if (mounted && seq == _searchSeq) setState(() => _loading = false);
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
              zoom: 12, // most of the city, so riders see which way the drivers go
              onTap: _onMapTap,
              pins: [
                if (_pickup != null) MapPin('pickup', _pickup!, PinKind.pickup, title: 'Pickup'),
                if (_dropoff != null) MapPin('dropoff', _dropoff!, PinKind.dropoff, title: 'Dropoff'),
              ],
              // The routes of the drivers found, so you can see which way each one goes.
              lines: [for (final t in (_trips ?? const <Trip>[]).take(10)) MapLine('trip${t.id}', t.path)],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: Column(
              children: [
                PointFields(picker: _points, pickupName: _pickupName, dropoffName: _dropoffName),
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
          Expanded(child: _results(text)),
        ],
      ),
    );
  }

  Widget _results(TextTheme text) {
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
    if (trips == null) return const Center(child: CircularProgressIndicator());
    // The summary says what the list shows, which can lag the points while a new search runs.
    final summary = _tripsMatched
        ? '${trips.length} driver${trips.length == 1 ? '' : 's'} pass your pickup and dropoff'
        : 'Upcoming trips. Tap where you are going from and to, to see the drivers going your way.';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_loading) const LinearProgressIndicator(minHeight: 2) else const SizedBox(height: 2),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: Text(summary, style: text.bodyMedium),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _search,
            child: ListView(
              controller: _list,
              padding: const EdgeInsets.all(12),
              children: [
                if (trips.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(switch ((_tripsMatched, _at != null)) {
                      (true, true) =>
                        'No driver passes your points around ${formatWhen(_at!)}. Try another time, or "Any time".',
                      (true, false) =>
                        'No driver is going that way yet. Try another time, or move your points closer to a main road.',
                      (false, true) => 'No trips around ${formatWhen(_at!)}. Try another time, or "Any time".',
                      (false, false) => 'No trips posted yet.',
                    }, textAlign: TextAlign.center),
                  ),
                for (final t in trips) TripTile(trip: t, onTap: () => _open(t)),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

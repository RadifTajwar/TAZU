import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

/// Post a trip: tap the map to set where you start, any places you will pass
/// through, and where you end, then pick when you leave.
class PostTripScreen extends StatefulWidget {
  const PostTripScreen({super.key, required this.services});

  final TazuServices services;

  @override
  State<PostTripScreen> createState() => _PostTripScreenState();
}

class _StopDraft {
  _StopDraft(this.point) : address = TextEditingController();

  GeoPoint point;
  final TextEditingController address;

  Stop toStop() => Stop(point, address.text.trim());
}

class _PostTripScreenState extends State<PostTripScreen> {
  TazuServices get s => widget.services;

  GeoPoint _center = kDefaultMapCenter;
  final _stops = <_StopDraft>[];
  late DateTime _departure;
  int _seats = 1;
  final _note = TextEditingController();
  bool _busy = false;

  late final _names = PlaceNames(s.trips);

  /// The stop the next map tap moves, if the driver chose one; otherwise a tap adds a stop.
  int? _moving;

  /// Earlier versions of the stops, for undo.
  final _history = <List<(GeoPoint, String)>>[];

  /// The road route through the stops, refreshed whenever they change.
  RoutePreview? _preview;
  bool _previewing = false;
  Timer? _previewDebounce;
  int _previewSeq = 0;

  bool get _isCar => s.auth.user?.vehicle?.type == VehicleType.car;

  @override
  void initState() {
    super.initState();
    final soon = DateTime.now().add(const Duration(minutes: 30));
    _departure = DateTime(soon.year, soon.month, soon.day, soon.hour, (soon.minute ~/ 15) * 15);
    s.location
        .current()
        .then((p) {
          if (mounted) setState(() => _center = p);
        })
        .catchError((Object _) {});
  }

  @override
  void dispose() {
    for (final d in _stops) {
      _names.forget(d.address);
      d.address.dispose();
    }
    _note.dispose();
    _previewDebounce?.cancel();
    super.dispose();
  }

  void _stopsChanged() {
    _previewDebounce?.cancel();
    if (_stops.length < 2) {
      setState(() => _preview = null);
      return;
    }
    _previewDebounce = Timer(const Duration(milliseconds: 400), _loadPreview);
  }

  Future<void> _loadPreview() async {
    final seq = ++_previewSeq;
    setState(() => _previewing = true);
    try {
      final p = await s.trips.routePreview([for (final d in _stops) d.toStop()]);
      if (mounted && seq == _previewSeq) setState(() => _preview = p);
    } on ApiException catch (_) {
      if (mounted && seq == _previewSeq) setState(() => _preview = null);
    } finally {
      if (mounted && seq == _previewSeq) setState(() => _previewing = false);
    }
  }

  /// Remembers the stops as they are now, so the next change can be undone.
  void _save() {
    _history.add([for (final d in _stops) (d.point, d.address.text)]);
    if (_history.length > 50) _history.removeAt(0);
  }

  void _undo() {
    if (_history.isEmpty) return;
    final previous = _history.removeLast();
    setState(() {
      for (final d in _stops) {
        _names.forget(d.address); // a name still on its way must not land in a disposed field
        d.address.dispose();
      }
      _stops
        ..clear()
        ..addAll([for (final (point, name) in previous) _StopDraft(point)..address.text = name]);
      _moving = null;
    });
    _stopsChanged();
  }

  /// Taps add the start, then the end, then via stops between them (in the order
  /// you pass them). After choosing a stop's move button, the next tap moves it.
  void _onMapTap(GeoPoint p) {
    final moving = _moving;
    if (moving == null && _stops.length >= 10) {
      return _toast('A trip can have at most 10 stops. Remove one, or use its move button to change it.');
    }
    _save();
    late _StopDraft changed;
    setState(() {
      if (moving != null && moving < _stops.length) {
        changed = _stops[moving]..point = p;
        _moving = null;
      } else if (_stops.length < 2) {
        _stops.add(changed = _StopDraft(p));
      } else {
        _stops.insert(_stops.length - 1, changed = _StopDraft(p));
      }
    });
    _names.fill(changed.address, p); // the place name, unless the driver typed one
    _stopsChanged();
  }

  void _toggleMove(int i) => setState(() => _moving = _moving == i ? null : i);

  void _remove(int i) {
    _save();
    setState(() {
      final removed = _stops.removeAt(i).address;
      _names.forget(removed); // a name still on its way must not land in a disposed field
      removed.dispose();
      _moving = null;
    });
    _stopsChanged();
  }

  void _moveUp(int i) {
    if (i <= 0) return;
    _save();
    setState(() {
      _stops.insert(i - 1, _stops.removeAt(i));
      _moving = null;
    });
    _stopsChanged();
  }

  String _labelFor(int i) {
    if (i == 0) return 'From';
    if (i == _stops.length - 1 && _stops.length > 1) return 'To';
    return 'Via';
  }

  Future<void> _pickDeparture() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _departure,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 14)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_departure));
    if (time == null) return;
    final picked = DateTime(date.year, date.month, date.day, time.hour, time.minute);
    if (picked.isBefore(DateTime.now().subtract(const Duration(minutes: 5)))) {
      return _toast('${formatWhen(picked)} has already passed. Pick a time from now on.');
    }
    setState(() => _departure = picked);
  }

  Future<void> _submit() async {
    if (_stops.length < 2) return _toast('Tap the map to set where you start and where you end.');
    if (_stops.any((d) => d.address.text.trim().isEmpty)) {
      return _toast('Give every stop a name riders will recognise, like "Chankharpul".');
    }
    setState(() => _busy = true);
    try {
      final trip = await s.trips.create(
        stops: [for (final d in _stops) d.toStop()],
        departureAt: _departure,
        seats: _isCar ? _seats : 1,
        note: _note.text.trim(),
      );
      if (mounted) Navigator.of(context).pop(trip);
    } on ApiException catch (e) {
      _toast(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toast(String msg) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final points = [for (final d in _stops) d.point];
    return Scaffold(
      appBar: AppBar(title: const Text('Post a trip')),
      body: Column(
        children: [
          SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.38,
            child: Stack(
              children: [
                Positioned.fill(
                  child: TazuMap(
                    center: _center,
                    zoom: 12, // most of the city: a trip usually crosses it
                    onTap: _onMapTap,
                    lines: [
                      if (_preview != null && _preview!.path.length > 1)
                        MapLine('route', _preview!.path, highlight: true)
                      else if (points.length > 1)
                        MapLine('route', points),
                    ],
                    pins: [
                      for (var i = 0; i < _stops.length; i++)
                        MapPin(
                          'stop$i',
                          _stops[i].point,
                          i == 0
                              ? PinKind.origin
                              : i == _stops.length - 1
                              ? PinKind.destination
                              : PinKind.stop,
                          title: _labelFor(i),
                        ),
                    ],
                  ),
                ),
                Positioned(
                  left: 12,
                  right: 12,
                  top: 12,
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(switch (_stops.length) {
                              _ when _moving != null && _moving! < _stops.length =>
                                'Tap the map where "${_labelFor(_moving!)}" should be.',
                              0 => 'Tap the map where you start.',
                              1 => 'Now tap where you are going.',
                              _ =>
                                'Tap to add places you pass through (like Chankharpul), so riders there can find you.',
                            }),
                          ),
                          IconButton(
                            icon: const Icon(Icons.undo),
                            tooltip: 'Undo',
                            onPressed: _history.isEmpty ? null : _undo,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                for (var i = 0; i < _stops.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Row(
                      children: [
                        SizedBox(width: 40, child: Text(_labelFor(i), style: text.labelLarge)),
                        Expanded(
                          child: TextField(
                            controller: _stops[i].address,
                            textCapitalization: TextCapitalization.words,
                            decoration: InputDecoration(
                              isDense: true,
                              hintText: i == 0
                                  ? 'Jatrabari'
                                  : i == _stops.length - 1
                                  ? 'Gulshan 1'
                                  : 'Chankharpul',
                            ),
                          ),
                        ),
                        IconButton(
                          key: ValueKey('move-stop-$i'),
                          isSelected: _moving == i,
                          icon: const Icon(Icons.edit_location_alt_outlined),
                          selectedIcon: const Icon(Icons.edit_location_alt),
                          tooltip: 'Move on the map',
                          onPressed: () => _toggleMove(i),
                        ),
                        if (i > 0 && i < _stops.length - 1)
                          IconButton(
                            icon: const Icon(Icons.arrow_upward),
                            tooltip: 'Earlier in the route',
                            onPressed: i > 1 ? () => _moveUp(i) : null,
                          ),
                        IconButton(
                          key: ValueKey('remove-stop-$i'),
                          icon: const Icon(Icons.close),
                          tooltip: 'Remove',
                          onPressed: () => _remove(i),
                        ),
                      ],
                    ),
                  ),
                if (_stops.length >= 2)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: _previewing
                        ? const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.route),
                    title: Text(switch (_preview) {
                      null => 'Finding the road route…',
                      final p when p.road =>
                        '${formatDistance(p.distanceMeters)} by road · about ${formatDuration(p.durationSeconds)}',
                      final p => '${formatDistance(p.distanceMeters)} (straight line, road routing is off)',
                    }),
                    subtitle: const Text('Riders whose pickup and dropoff are near this route can join.'),
                  ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.schedule),
                  title: const Text('Leaving'),
                  subtitle: Text(formatWhen(_departure)),
                  trailing: const Icon(Icons.edit),
                  onTap: _pickDeparture,
                ),
                if (_isCar)
                  // Label above the buttons: side by side, the label wrapped onto 3 lines on phones.
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.event_seat),
                            const SizedBox(width: 16),
                            Text('Seats for riders', style: text.titleMedium),
                          ],
                        ),
                        const SizedBox(height: 8),
                        SegmentedButton<int>(
                          showSelectedIcon: false,
                          segments: [for (var n = 1; n <= 4; n++) ButtonSegment(value: n, label: Text('$n'))],
                          selected: {_seats},
                          onSelectionChanged: (v) => setState(() => _seats = v.first),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 8),
                TextField(
                  controller: _note,
                  maxLength: 255,
                  decoration: const InputDecoration(
                    labelText: 'Note for riders (optional)',
                    hintText: 'Helmet provided',
                  ),
                ),
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: _busy ? null : _submit,
                  child: _busy
                      ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('Post trip'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

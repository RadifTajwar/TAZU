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
      d.address.dispose();
    }
    _note.dispose();
    super.dispose();
  }

  /// Taps add the start, then the end, then via stops between them (in the order you pass them).
  void _onMapTap(GeoPoint p) {
    setState(() {
      if (_stops.length < 2) {
        _stops.add(_StopDraft(p));
      } else if (_stops.length < 10) {
        _stops.insert(_stops.length - 1, _StopDraft(p));
      }
    });
  }

  void _remove(int i) => setState(() => _stops.removeAt(i).address.dispose());

  void _moveUp(int i) {
    if (i <= 0) return;
    setState(() => _stops.insert(i - 1, _stops.removeAt(i)));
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
    setState(() => _departure = DateTime(date.year, date.month, date.day, time.hour, time.minute));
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
                    onTap: _onMapTap,
                    lines: [if (points.length > 1) MapLine('route', points)],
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
                      child: Text(switch (_stops.length) {
                        0 => 'Tap the map where you start.',
                        1 => 'Now tap where you are going.',
                        _ => 'Tap to add places you pass through (like Chankharpul), so riders there can find you.',
                      }),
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
                        if (i > 0 && i < _stops.length - 1)
                          IconButton(
                            icon: const Icon(Icons.arrow_upward),
                            tooltip: 'Earlier in the route',
                            onPressed: i > 1 ? () => _moveUp(i) : null,
                          ),
                        IconButton(icon: const Icon(Icons.close), tooltip: 'Remove', onPressed: () => _remove(i)),
                      ],
                    ),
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
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.event_seat),
                    title: const Text('Seats for riders'),
                    trailing: SegmentedButton<int>(
                      segments: [for (var n = 1; n <= 4; n++) ButtonSegment(value: n, label: Text('$n'))],
                      selected: {_seats},
                      onSelectionChanged: (v) => setState(() => _seats = v.first),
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

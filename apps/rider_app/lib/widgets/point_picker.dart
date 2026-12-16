import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

/// Which point the next map tap sets.
enum PointTarget { pickup, dropoff }

/// The rider's pickup and dropoff while they tap the map.
///
/// - A tap sets the pickup first, then the dropoff.
/// - Once both are set, a tap moves whichever pin is closer to the tap.
/// - Choosing a row ([select]) makes the next tap set that point, whatever is nearer.
/// - Each point can be cleared, and every change can be undone.
class PointPicker extends ChangeNotifier {
  PointPicker({this._pickup, this._dropoff});

  GeoPoint? _pickup;
  GeoPoint? _dropoff;
  PointTarget? _selected;
  final _history = <(GeoPoint?, GeoPoint?)>[];

  GeoPoint? get pickup => _pickup;
  GeoPoint? get dropoff => _dropoff;
  bool get complete => _pickup != null && _dropoff != null;
  bool get isEmpty => _pickup == null && _dropoff == null;
  bool get canUndo => _history.isNotEmpty;

  /// The point the user chose to set next, if they chose one.
  PointTarget? get selected => _selected;

  /// The point a tap at an unknown place would set: the chosen one, else the
  /// first one missing. Null when both are set and nothing is chosen (a tap
  /// then moves the nearer pin).
  PointTarget? get next =>
      _selected ??
      (_pickup == null
          ? PointTarget.pickup
          : _dropoff == null
          ? PointTarget.dropoff
          : null);

  /// Makes the next tap set [target]. Selecting the chosen one again unselects it.
  void select(PointTarget target) {
    _selected = _selected == target ? null : target;
    notifyListeners();
  }

  /// Sets or moves a point at [p]. Returns which point changed.
  PointTarget tap(GeoPoint p) {
    final target = next ?? _nearest(p);
    _save();
    if (target == PointTarget.pickup) {
      _pickup = p;
    } else {
      _dropoff = p;
    }
    _selected = null;
    notifyListeners();
    return target;
  }

  PointTarget _nearest(GeoPoint p) =>
      distanceMeters(p, _pickup!) <= distanceMeters(p, _dropoff!) ? PointTarget.pickup : PointTarget.dropoff;

  void clear(PointTarget target) {
    if ((target == PointTarget.pickup ? _pickup : _dropoff) == null) return;
    _save();
    if (target == PointTarget.pickup) {
      _pickup = null;
    } else {
      _dropoff = null;
    }
    _selected = null;
    notifyListeners();
  }

  void clearAll() {
    if (isEmpty) return;
    _save();
    _pickup = null;
    _dropoff = null;
    _selected = null;
    notifyListeners();
  }

  /// Puts both points back as they were before the last change.
  void undo() {
    if (_history.isEmpty) return;
    final (pickup, dropoff) = _history.removeLast();
    _pickup = pickup;
    _dropoff = dropoff;
    _selected = null;
    notifyListeners();
  }

  void _save() {
    _history.add((_pickup, _dropoff));
    if (_history.length > 50) _history.removeAt(0);
  }
}

/// Pickup and dropoff rows under the map: a name for each place, a button to
/// choose which point the next tap sets, a clear button per point, and undo.
class PointFields extends StatelessWidget {
  const PointFields({super.key, required this.picker, required this.pickupName, required this.dropoffName});

  final PointPicker picker;
  final TextEditingController pickupName;
  final TextEditingController dropoffName;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: picker,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _row(context, PointTarget.pickup, Icons.trip_origin, 'Pickup', picker.pickup, pickupName, 'Chankharpul'),
          const SizedBox(height: 8),
          _row(context, PointTarget.dropoff, Icons.place, 'Dropoff', picker.dropoff, dropoffName, 'Tejgaon'),
          Row(
            children: [
              Expanded(child: Text(_hint(), style: text.bodySmall)),
              TextButton.icon(
                onPressed: picker.canUndo ? picker.undo : null,
                icon: const Icon(Icons.undo, size: 18),
                label: const Text('Undo'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _hint() => switch (picker.next) {
    PointTarget.pickup => picker.pickup == null ? 'Tap the map where you get on.' : 'Tap the map to move your pickup.',
    PointTarget.dropoff =>
      picker.dropoff == null ? 'Now tap the map where you get off.' : 'Tap the map to move your dropoff.',
    null => 'Tap near a pin to move it, or press × to remove it.',
  };

  Widget _row(
    BuildContext context,
    PointTarget t,
    IconData icon,
    String label,
    GeoPoint? point,
    TextEditingController name,
    String hint,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final active = picker.next == t;
    return Row(
      children: [
        IconButton.filledTonal(
          key: ValueKey('select-${t.name}'),
          isSelected: active,
          icon: Icon(icon),
          tooltip: point == null ? 'Set $label on the map' : 'Move $label: then tap the map',
          onPressed: () => picker.select(t),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: TextField(
            key: ValueKey('name-${t.name}'),
            controller: name,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              isDense: true,
              labelText: point == null ? '$label: tap the map' : '$label name',
              hintText: hint,
              enabledBorder: active
                  ? OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: scheme.primary, width: 2),
                    )
                  : null,
            ),
          ),
        ),
        if (point != null)
          IconButton(
            key: ValueKey('clear-${t.name}'),
            icon: const Icon(Icons.close),
            tooltip: 'Remove $label',
            onPressed: () {
              picker.clear(t);
              name.clear();
            },
          ),
      ],
    );
  }
}

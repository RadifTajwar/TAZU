import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

/// Which point the next map tap sets.
enum PointTarget { pickup, dropoff }

/// Pickup and dropoff rows: tap a row to choose which point the map sets, and
/// name the place so the driver knows where to stop.
class PointFields extends StatelessWidget {
  const PointFields({
    super.key,
    required this.target,
    required this.onTarget,
    required this.pickup,
    required this.dropoff,
    required this.pickupName,
    required this.dropoffName,
  });

  final PointTarget target;
  final ValueChanged<PointTarget> onTarget;
  final GeoPoint? pickup;
  final GeoPoint? dropoff;
  final TextEditingController pickupName;
  final TextEditingController dropoffName;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _row(context, PointTarget.pickup, Icons.trip_origin, 'Pickup', pickup, pickupName, 'Chankharpul'),
        const SizedBox(height: 8),
        _row(context, PointTarget.dropoff, Icons.place, 'Dropoff', dropoff, dropoffName, 'Tejgaon'),
      ],
    );
  }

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
    final selected = target == t;
    return Row(
      children: [
        IconButton.filledTonal(
          isSelected: selected,
          icon: Icon(icon),
          tooltip: 'Set $label on the map',
          onPressed: () => onTarget(t),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: TextField(
            controller: name,
            onTap: () => onTarget(t),
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              isDense: true,
              labelText: point == null ? '$label: tap the map' : label,
              hintText: hint,
              enabledBorder: selected
                  ? OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: scheme.primary, width: 2),
                    )
                  : null,
            ),
          ),
        ),
      ],
    );
  }
}

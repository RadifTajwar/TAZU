import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

/// Status of the current ride, with cancel while it hasn't started.
class RidePanel extends StatelessWidget {
  const RidePanel({
    super.key,
    required this.ride,
    required this.rides,
    required this.onChanged,
    required this.onDone,
    required this.onError,
  });

  final Ride ride;
  final RidesApi rides;
  final ValueChanged<Ride> onChanged;
  final VoidCallback onDone;
  final ValueChanged<String> onError;

  Future<void> _cancel() async {
    try {
      onChanged(await rides.cancel(ride.id, reason: 'Cancelled by rider'));
    } on ApiException catch (e) {
      onError(e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final canCancel = ride.status == RideStatus.requested || ride.status == RideStatus.accepted;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (ride.status == RideStatus.requested)
                  const Padding(
                    padding: EdgeInsets.only(right: 12),
                    child: SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                  ),
                Expanded(child: Text(ride.status.label, style: text.titleLarge)),
                Text(ride.fareLabel, style: text.titleMedium),
              ],
            ),
            const SizedBox(height: 8),
            Text('${ride.vehicleType.name} · ${(ride.distanceMeters / 1000).toStringAsFixed(1)} km'),
            if (ride.status == RideStatus.completed) ...[
              const SizedBox(height: 8),
              Text('Please pay ${ride.fareLabel} in cash.', style: text.bodyLarge),
            ],
            const SizedBox(height: 12),
            if (canCancel)
              OutlinedButton(onPressed: _cancel, child: const Text('Cancel ride'))
            else if (!ride.status.isActive)
              FilledButton(onPressed: onDone, child: const Text('Done')),
          ],
        ),
      ),
    );
  }
}

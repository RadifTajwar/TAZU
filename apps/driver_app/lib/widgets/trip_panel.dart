import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

/// The accepted trip: arrive and start, then complete and collect cash.
class TripPanel extends StatefulWidget {
  const TripPanel({super.key, required this.trip, required this.rides, required this.onChanged, required this.onError});

  final Ride trip;
  final RidesApi rides;
  final ValueChanged<Ride> onChanged;
  final ValueChanged<String> onError;

  @override
  State<TripPanel> createState() => _TripPanelState();
}

class _TripPanelState extends State<TripPanel> {
  bool _busy = false;

  Future<void> _run(Future<Ride> Function(int id) action) async {
    setState(() => _busy = true);
    try {
      widget.onChanged(await action(widget.trip.id));
    } on ApiException catch (e) {
      widget.onError(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final trip = widget.trip;
    final text = Theme.of(context).textTheme;
    final accepted = trip.status == RideStatus.accepted;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(accepted ? 'Head to pickup' : 'On trip', style: text.titleLarge)),
                Text(trip.fareLabel, style: text.titleMedium),
              ],
            ),
            const SizedBox(height: 8),
            Text(accepted ? 'Pickup: ${trip.pickupAddress}' : 'Dropoff: ${trip.dropoffAddress}'),
            const SizedBox(height: 12),
            if (accepted) ...[
              FilledButton(
                onPressed: _busy ? null : () => _run(widget.rides.start),
                child: const Text('Rider on board, start trip'),
              ),
              TextButton(
                onPressed: _busy ? null : () => _run((id) => widget.rides.cancel(id, reason: 'Cancelled by driver')),
                child: const Text('Cancel'),
              ),
            ] else
              FilledButton(
                onPressed: _busy ? null : () => _run(widget.rides.complete),
                child: Text('Complete and collect ${trip.fareLabel}'),
              ),
          ],
        ),
      ),
    );
  }
}

import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

class OfferCard extends StatelessWidget {
  const OfferCard({super.key, required this.ride, required this.onAccept, required this.onDecline});

  final Ride ride;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text('New ${ride.vehicleType.name} request', style: text.titleMedium)),
                Text(ride.fareLabel, style: text.titleMedium),
              ],
            ),
            const SizedBox(height: 8),
            Text('From: ${ride.pickupAddress}'),
            Text('To: ${ride.dropoffAddress}'),
            Text('${(ride.distanceMeters / 1000).toStringAsFixed(1)} km trip'),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(onPressed: onDecline, child: const Text('Decline')),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(onPressed: onAccept, child: const Text('Accept')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

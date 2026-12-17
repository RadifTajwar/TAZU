import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

/// One of the rider's bids in "My rides".
class RideCard extends StatelessWidget {
  const RideCard({super.key, required this.join, required this.onTap});

  final JoinRequest join;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final trip = join.trip;
    final color = switch (join.status) {
      JoinStatus.accepted || JoinStatus.pickedUp => scheme.primary,
      JoinStatus.pending => scheme.tertiary,
      JoinStatus.rejected || JoinStatus.cancelled => scheme.error,
      _ => scheme.outline,
    };
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(join.status.label, style: text.titleMedium?.copyWith(color: color)),
                  ),
                  Text(join.bidLabel, style: text.titleMedium),
                ],
              ),
              const SizedBox(height: 8),
              RouteSummary(stops: [join.pickup, join.dropoff], dense: true),
              const SizedBox(height: 8),
              Text(
                [
                  'Pickup ${formatWhen(join.pickupAt)}',
                  if (trip?.driver != null) 'with ${trip!.driver!.name}',
                ].join(' · '),
                style: text.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

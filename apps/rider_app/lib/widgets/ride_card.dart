import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

/// One of the rider's bids in "My rides". Live ones ([highlight]) are grey
/// cards; past ones are plain rows.
class RideCard extends StatelessWidget {
  const RideCard({super.key, required this.join, required this.onTap, this.highlight = false});

  final JoinRequest join;
  final VoidCallback onTap;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final trip = join.trip;
    final color = switch (join.status) {
      JoinStatus.accepted || JoinStatus.pickedUp || JoinStatus.droppedOff => StatusColors.good(context),
      JoinStatus.pending => StatusColors.waiting(context),
      JoinStatus.rejected || JoinStatus.cancelled => StatusColors.bad(context),
      _ => StatusColors.neutral(context),
    };
    final details = [
      'Pickup ${formatWhen(join.pickupAt)}',
      if (trip?.driver != null) 'with ${trip!.driver!.name}',
    ].join(' · ');
    final body = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        IconTile(trip?.vehicleType == VehicleType.bike ? Icons.two_wheeler : Icons.directions_car),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(join.status.label, style: text.labelLarge?.copyWith(color: color)),
                  ),
                  Text(join.bidLabel, style: text.titleMedium),
                ],
              ),
              const SizedBox(height: 4),
              RouteSummary(stops: [join.pickup, join.dropoff], dense: true),
              const SizedBox(height: 4),
              Text(details, style: text.bodySmall),
            ],
          ),
        ),
      ],
    );
    if (highlight) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Material(
          color: scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: Padding(padding: const EdgeInsets.all(14), child: body),
          ),
        ),
      );
    }
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
        ),
        child: body,
      ),
    );
  }
}

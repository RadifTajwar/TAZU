import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

/// One of the driver's trips in the list.
class TripCard extends StatelessWidget {
  const TripCard({super.key, required this.trip, required this.onTap});

  final Trip trip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconTile(trip.vehicleType == VehicleType.bike ? Icons.two_wheeler : Icons.directions_car),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(formatWhen(trip.departureAt), style: text.titleMedium)),
                      if (trip.pendingCount > 0)
                        Badge(
                          label: Text('${trip.pendingCount} bid${trip.pendingCount == 1 ? '' : 's'}'),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          largeSize: 22,
                        )
                      else
                        Text(trip.status.label, style: text.labelLarge?.copyWith(color: scheme.onSurfaceVariant)),
                    ],
                  ),
                  const SizedBox(height: 6),
                  RouteSummary(stops: trip.stops, dense: true),
                  const SizedBox(height: 6),
                  Text('${formatDistance(trip.distanceMeters)} · ${seatsLine(trip)}', style: text.bodySmall),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "1/2 seats taken" while a trip is open; "Carried 2 riders" once it's over
/// (seats free up at each drop-off, so the seat count would read 0).
String seatsLine(Trip trip, {int? carried}) {
  if (!trip.status.isOpen) {
    final n = carried ?? trip.ridersCarried;
    return n == 0 ? 'No riders' : 'Carried $n rider${n == 1 ? '' : 's'}';
  }
  return '${trip.seatsTaken}/${trip.seatsTotal} seat${trip.seatsTotal == 1 ? '' : 's'} taken';
}

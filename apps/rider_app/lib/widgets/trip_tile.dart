import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

/// A driver's trip in the search results: when, where to, who, and (with a match) your price.
/// Kept to three short lines; the full route and details are on the trip page.
class TripTile extends StatelessWidget {
  const TripTile({super.key, required this.trip, required this.onTap});

  final Trip trip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final m = trip.match;
    final driver = trip.driver;
    final muted = text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          children: [
            IconTile(trip.vehicleType == VehicleType.bike ? Icons.two_wheeler : Icons.directions_car, size: 52),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(formatWhen(trip.departureAt), style: text.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 2),
                  RouteLine(trip.origin.label, trip.destination.label, style: text.bodyLarge),
                  const SizedBox(height: 2),
                  Text(
                    [
                      if (driver != null) driver.name,
                      if (driver?.vehicle != null) driver!.vehicle!.model,
                      '${trip.seatsLeft} seat${trip.seatsLeft == 1 ? '' : 's'} left',
                    ].join(' · '),
                    style: muted,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (m != null)
                    Text(
                      'Pickup ~${formatClock(m.pickupEta)} · your part ${formatDistance(m.distanceMeters)}',
                      style: muted,
                    ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            if (m != null)
              Text(
                // Search estimates follow the driver's path; the exact road fare comes with the quote.
                '${m.roadDistance ? '' : '~'}${formatMoney(m.estimatedFare, m.currency)}',
                style: text.titleLarge?.copyWith(fontWeight: FontWeight.w800),
              )
            else
              Icon(Icons.chevron_right, color: scheme.outline),
          ],
        ),
      ),
    );
  }
}

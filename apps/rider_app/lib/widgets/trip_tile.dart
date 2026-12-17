import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

/// A driver's trip in the search results. With a match it shows the rider's
/// estimate and when the driver should reach their pickup.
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
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconTile(trip.vehicleType == VehicleType.bike ? Icons.two_wheeler : Icons.directions_car, size: 48),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text('Leaves ${formatWhen(trip.departureAt)}', style: text.titleMedium)),
                      if (m != null)
                        Text(
                          // Search estimates follow the driver's path; the exact road fare comes with the quote.
                          '${m.roadDistance ? '' : '~'}${formatMoney(m.estimatedFare, m.currency)}',
                          style: text.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  RouteSummary(stops: trip.stops, dense: true),
                  const SizedBox(height: 6),
                  Text(
                    [
                      if (driver != null) driver.name,
                      if (driver?.vehicle != null) driver!.vehicle!.model,
                      '${trip.seatsLeft} seat${trip.seatsLeft == 1 ? '' : 's'} left',
                    ].join(' · '),
                    style: text.bodySmall,
                  ),
                  if (m != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      'Reaches your pickup around ${formatClock(m.pickupEta)} · your part ${formatDistance(m.distanceMeters)}',
                      style: text.bodySmall?.copyWith(color: scheme.onSurface, fontWeight: FontWeight.w600),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

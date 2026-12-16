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
                  Icon(trip.vehicleType == VehicleType.bike ? Icons.two_wheeler : Icons.directions_car),
                  const SizedBox(width: 8),
                  Expanded(child: Text('Leaves ${formatWhen(trip.departureAt)}', style: text.titleMedium)),
                  if (m != null)
                    Text(
                      // Search estimates follow the driver's path; the exact road fare comes with the quote.
                      '${m.roadDistance ? '' : '~'}${formatMoney(m.estimatedFare, m.currency)}',
                      style: text.titleLarge?.copyWith(fontWeight: FontWeight.bold, color: scheme.primary),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              RouteSummary(stops: trip.stops, dense: true),
              const SizedBox(height: 8),
              Text(
                [
                  if (driver != null) driver.name,
                  if (driver?.vehicle != null) driver!.vehicle!.model,
                  '${trip.seatsLeft} seat${trip.seatsLeft == 1 ? '' : 's'} left',
                ].join(' · '),
                style: text.bodySmall,
              ),
              if (m != null) ...[
                const SizedBox(height: 4),
                Text(
                  'Reaches your pickup around ${formatClock(m.pickupEta)} · your part ${formatDistance(m.distanceMeters)}',
                  style: text.bodySmall?.copyWith(color: scheme.primary),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

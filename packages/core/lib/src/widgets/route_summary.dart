import 'package:material_ui/material_ui.dart';

import '../models/trip.dart';

/// A trip's stops as a vertical timeline: origin, via stops, destination.
class RouteSummary extends StatelessWidget {
  const RouteSummary({super.key, required this.stops, this.dense = false});

  final List<Stop> stops;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = dense ? Theme.of(context).textTheme.bodyMedium : Theme.of(context).textTheme.bodyLarge;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < stops.length; i++)
          Row(
            children: [
              Icon(
                i == 0
                    ? Icons.trip_origin
                    : i == stops.length - 1
                    ? Icons.place
                    : Icons.more_vert,
                size: 18,
                color: i == 0
                    ? scheme.primary
                    : i == stops.length - 1
                    ? scheme.error
                    : scheme.outline,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: dense ? 1 : 3),
                  child: Text(
                    i > 0 && i < stops.length - 1 ? 'via ${stops[i].label}' : stops[i].label,
                    style: style,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

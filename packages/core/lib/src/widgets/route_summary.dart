import 'package:material_ui/material_ui.dart';

import '../models/trip.dart';

/// A trip's stops as a vertical timeline: a dot for the start, small rings for
/// the places passed through, a square for the end, joined by a thin line.
class RouteSummary extends StatelessWidget {
  const RouteSummary({super.key, required this.stops, this.dense = false});

  final List<Stop> stops;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final style = (dense ? text.bodyMedium : text.bodyLarge)?.copyWith(fontWeight: FontWeight.w600);
    final via = (dense ? text.bodySmall : text.bodyMedium);
    final gap = dense ? 4.0 : 8.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < stops.length; i++)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 14,
                  child: Column(
                    children: [
                      Expanded(
                        child: _Line(visible: i > 0, color: scheme.outlineVariant),
                      ),
                      _Marker(first: i == 0, last: i == stops.length - 1, color: scheme.onSurface),
                      Expanded(
                        child: _Line(visible: i < stops.length - 1, color: scheme.outlineVariant),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: gap),
                    child: Text(
                      i > 0 && i < stops.length - 1 ? 'via ${stops[i].label}' : stops[i].label,
                      style: i > 0 && i < stops.length - 1 ? via : style,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.visible, required this.color});

  final bool visible;
  final Color color;

  @override
  Widget build(BuildContext context) => Center(child: Container(width: 2, color: visible ? color : null));
}

class _Marker extends StatelessWidget {
  const _Marker({required this.first, required this.last, required this.color});

  final bool first;
  final bool last;
  final Color color;

  @override
  Widget build(BuildContext context) {
    if (last) return Container(width: 10, height: 10, color: color);
    if (first) {
      return Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      );
    }
    return Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: color, width: 2),
      ),
    );
  }
}

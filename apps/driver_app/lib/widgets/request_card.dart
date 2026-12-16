import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

/// A rider's bid (or an accepted rider) on the driver's trip, with the actions that fit its state.
class RequestCard extends StatelessWidget {
  const RequestCard({
    super.key,
    required this.request,
    required this.tripStarted,
    required this.onAction,
    this.busy = false,
  });

  final JoinRequest request;
  final bool tripStarted;
  final bool busy;

  /// Called with one of: accept, reject, pickup, dropoff, drop.
  final ValueChanged<String> onAction;

  @override
  Widget build(BuildContext context) {
    final r = request;
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final diff = r.bidAmount - r.estimatedFare;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                CircleAvatar(child: Text(_initial(r.rider?.name))),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(r.rider?.name ?? 'Rider', style: text.titleMedium),
                      Text(r.rider?.phone ?? r.status.label, style: text.bodySmall?.copyWith(color: scheme.outline)),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(r.bidLabel, style: text.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                    Text(
                      diff == 0
                          ? 'suggested fare'
                          : '${diff > 0 ? '+' : '−'}${formatMoney(diff.abs(), r.currency)} vs ${r.estimateLabel}',
                      style: text.bodySmall?.copyWith(color: diff < 0 ? scheme.error : scheme.outline),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),
            RouteSummary(stops: [r.pickup, r.dropoff], dense: true),
            const SizedBox(height: 4),
            Text('Pickup ${formatWhen(r.pickupAt)} · ${formatDistance(r.distanceMeters)}', style: text.bodySmall),
            if (r.message.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('“${r.message}”', style: text.bodyMedium?.copyWith(fontStyle: FontStyle.italic)),
            ],
            ..._actions(),
          ],
        ),
      ),
    );
  }

  List<Widget> _actions() {
    Widget pair(String left, String leftAction, String right, String rightAction) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton(onPressed: busy ? null : () => onAction(leftAction), child: Text(left)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: FilledButton(
              onPressed: busy || rightAction.isEmpty ? null : () => onAction(rightAction),
              child: Text(right),
            ),
          ),
        ],
      ),
    );
    return switch (request.status) {
      JoinStatus.pending => [pair('Reject', 'reject', 'Accept', 'accept')],
      JoinStatus.accepted when tripStarted => [pair('No-show', 'drop', 'Picked up', 'pickup')],
      JoinStatus.accepted => [pair('Remove', 'drop', 'Start trip first', '')],
      JoinStatus.pickedUp => [
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: FilledButton(
            onPressed: busy ? null : () => onAction('dropoff'),
            child: Text('Dropped off, collect ${request.bidLabel}'),
          ),
        ),
      ],
      _ => const [],
    };
  }

  static String _initial(String? name) => (name == null || name.isEmpty) ? '?' : name[0].toUpperCase();
}

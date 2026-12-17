import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

import '../drive_map_screen.dart';
import '../driver_data.dart';
import '../driver_shell.dart';

/// Home: what's next, a live map you can open full screen, this week's money, and "Post a trip".
class HomeTab extends StatelessWidget {
  const HomeTab({super.key, required this.nav});

  final DriverNav nav;

  @override
  Widget build(BuildContext context) {
    final data = nav.data;
    return ListenableBuilder(
      listenable: data,
      builder: (context, _) {
        final text = Theme.of(context).textTheme;
        final scheme = Theme.of(context).colorScheme;
        final next = data.next;
        final docs = data.docs;
        final upcoming = data.upcoming ?? const <Trip>[];
        return SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: RefreshIndicator(
                  onRefresh: data.load,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          _CircleAction(
                            icon: Icons.shield_outlined,
                            tooltip: 'Safety',
                            onPressed: () => showSafetySheet(context, driver: true),
                          ),
                          const SizedBox(width: 8),
                          _CircleAction(icon: Icons.list_alt, tooltip: 'My trips', onPressed: nav.myTrips),
                        ],
                      ),
                      Text(
                        next == null
                            ? 'Ready to drive?'
                            : next.status == TripStatus.started
                            ? 'On the road'
                            : 'Next trip',
                        style: text.displaySmall?.copyWith(fontSize: 40),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        next == null
                            ? 'Post where you are going. Riders on the way bid to join.'
                            : formatWhen(next.departureAt),
                        style: text.titleMedium?.copyWith(fontWeight: FontWeight.w400),
                      ),
                      if (docs != null && !docs.canDrive) ...[
                        const SizedBox(height: 16),
                        GreyPanel(
                          child: Row(
                            children: [
                              const Icon(Icons.warning_amber),
                              const SizedBox(width: 12),
                              Expanded(child: Text(docs.blocked)),
                              TextButton(onPressed: nav.documents, child: const Text('Update')),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 20),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: SizedBox(
                          height: 300,
                          child: TazuMap(
                            key: ValueKey('home-map-${next?.id}'),
                            center: next?.origin.point ?? dhaka,
                            zoom: 12,
                            fit: next?.path ?? const [],
                            lines: tripLines(next),
                            pins: tripPins(next),
                            showZoom: false,
                            controlsPadding: const EdgeInsets.only(right: 12, bottom: 12),
                            locate: nav.s.location.current,
                            onExpand: () => openDriveMap(context, nav),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      // One card: the next trip when there is one, else this week's money.
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 250),
                        child: next == null
                            ? _WeekCard(data: nav.data, onTap: () => nav.goTab(2))
                            : _NextTripCard(trip: next, onTap: () => nav.openTrip(next.id)),
                      ),
                      if (upcoming.length > 1)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            onPressed: nav.myTrips,
                            child: Text('${upcoming.length - 1} more upcoming trip${upcoming.length == 2 ? '' : 's'}'),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: FilledButton.icon(
                  onPressed: nav.postTrip,
                  style: FilledButton.styleFrom(
                    shape: const StadiumBorder(),
                    minimumSize: const Size.fromHeight(58),
                    textStyle: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  icon: const Icon(Icons.add_road),
                  label: const Text('Post a trip'),
                ),
              ),
              Divider(height: 1, color: scheme.outlineVariant),
            ],
          ),
        );
      },
    );
  }
}

/// Dhaka, where the map starts when there is no trip to show.
const dhaka = GeoPoint(23.7806, 90.4070);

List<MapLine> tripLines(Trip? t) => t == null ? const [] : [MapLine('route-${t.id}', t.path, highlight: true)];

List<MapPin> tripPins(Trip? t) => t == null
    ? const []
    : [
        MapPin('from', t.origin.point, PinKind.origin, title: t.origin.label),
        for (final (i, v) in t.via.indexed) MapPin('via-$i', v.point, PinKind.stop, title: v.label),
        MapPin('to', t.destination.point, PinKind.destination, title: t.destination.label),
      ];

class _CircleAction extends StatelessWidget {
  const _CircleAction({required this.icon, required this.tooltip, required this.onPressed});

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IconButton.filled(
      icon: Icon(icon),
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        minimumSize: const Size(48, 48),
        backgroundColor: scheme.surfaceContainer,
        foregroundColor: scheme.onSurface,
      ),
    );
  }
}

/// "This week: BDT 213 earnings · 3 riders", opens Earnings.
class _WeekCard extends StatelessWidget {
  const _WeekCard({required this.data, required this.onTap});

  final DriverData data;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final w = data.week;
    final riders = w?.rides.length ?? 0;
    return Material(
      shape: RoundedRectangleBorder(
        side: BorderSide(color: scheme.outlineVariant, width: 1.5),
        borderRadius: BorderRadius.circular(16),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 12, 14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Tag('This week'),
                    const SizedBox(height: 6),
                    Text(
                      '${moneyBig(w?.total ?? 0, w?.currency ?? 'BDT')} earnings',
                      style: text.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      riders == 0
                          ? 'No riders yet · 0% commission'
                          : '$riders rider${riders == 1 ? '' : 's'} · 0% commission',
                      style: text.bodyMedium?.copyWith(color: StatusColors.good(context)),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}

/// The next trip in one glance: when, where to, and how many riders are waiting.
class _NextTripCard extends StatelessWidget {
  const _NextTripCard({required this.trip, required this.onTap});

  final Trip trip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final n = trip.pendingCount;
    return Material(
      color: scheme.surfaceContainer,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 12, 16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    RouteLine(
                      trip.origin.label,
                      trip.destination.label,
                      style: text.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      n > 0
                          ? '$n rider${n == 1 ? '' : 's'} waiting for your answer'
                          : '${trip.seatsLeft} seat${trip.seatsLeft == 1 ? '' : 's'} open · no bids yet',
                      style: text.bodyMedium?.copyWith(
                        color: n > 0 ? scheme.onSurface : scheme.onSurfaceVariant,
                        fontWeight: n > 0 ? FontWeight.w700 : null,
                      ),
                    ),
                  ],
                ),
              ),
              if (n > 0) Badge(label: Text('$n'), largeSize: 24, padding: const EdgeInsets.symmetric(horizontal: 8)),
              const SizedBox(width: 4),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}

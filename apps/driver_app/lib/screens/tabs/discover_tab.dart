import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

import '../../widgets/trip_card.dart';
import '../driver_shell.dart';

/// Discover: the next two weeks day by day with your trips on each day.
/// Busy routes and promotions are placeholders until the server has them.
class DiscoverTab extends StatefulWidget {
  const DiscoverTab({super.key, required this.nav});

  final DriverNav nav;

  @override
  State<DiscoverTab> createState() => _DiscoverTabState();
}

class _DiscoverTabState extends State<DiscoverTab> {
  late DateTime _day = _today();

  static DateTime _today() {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.nav.data;
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final start = _today();
    const letters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    return SafeArea(
      child: ListenableBuilder(
        listenable: data,
        builder: (context, _) {
          final all = [...?data.upcoming, ...?data.past];
          bool sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;
          final trips = all.where((t) => sameDay(t.departureAt, _day)).toList()
            ..sort((a, b) => a.departureAt.compareTo(b.departureAt));
          return ListView(
            children: [
              const PageHeading('Discover'),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    for (final (icon, label) in [
                      (Icons.trending_up, 'Busy routes'),
                      (Icons.local_offer_outlined, 'Promotions'),
                      (Icons.bookmark_border, 'Saved routes'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 10),
                        child: ActionChip(
                          avatar: Icon(icon, size: 20),
                          label: Text(label),
                          onPressed: () => showComingSoon(context, label),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 64,
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  itemCount: 14,
                  itemBuilder: (_, i) {
                    final d = start.add(Duration(days: i));
                    final selected = sameDay(d, _day);
                    final busy = all.any((t) => sameDay(t.departureAt, d));
                    return InkWell(
                      key: ValueKey('day-$i'),
                      onTap: () => setState(() => _day = d),
                      child: Container(
                        width: 52,
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: selected ? scheme.onSurface : scheme.outlineVariant,
                              width: selected ? 3 : 2,
                            ),
                          ),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              letters[d.weekday - 1],
                              style: text.labelMedium?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                            Text(
                              '${d.day}',
                              style: text.titleLarge?.copyWith(
                                fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                                color: selected || busy ? scheme.onSurface : scheme.outline,
                              ),
                            ),
                            Container(
                              width: 5,
                              height: 5,
                              decoration: BoxDecoration(
                                color: busy ? scheme.onSurface : Colors.transparent,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              if (trips.isEmpty)
                EmptyState(
                  icon: Icons.explore_outlined,
                  title: 'Nothing yet',
                  body:
                      'No trips on ${formatWhen(_day).split(',').first.toLowerCase() == 'today' ? 'this day' : formatWhen(_day).split(',').first}. '
                      'Busy routes and promotions will show up here soon.',
                  action: OutlinedButton(onPressed: widget.nav.postTrip, child: const Text('Post a trip')),
                )
              else
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                  child: Column(
                    children: [for (final t in trips) TripCard(trip: t, onTap: () => widget.nav.openTrip(t.id))],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

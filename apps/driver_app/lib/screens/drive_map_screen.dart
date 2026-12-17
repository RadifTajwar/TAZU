import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

import 'driver_shell.dart';
import 'tabs/home_tab.dart';

Future<void> openDriveMap(BuildContext context, DriverNav nav) => Navigator.of(context).push(
  PageRouteBuilder<void>(
    pageBuilder: (_, _, _) => DriveMapScreen(nav: nav),
    transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
  ),
);

/// The map full screen: pan and zoom freely, find yourself, see today's money,
/// and post a trip with the big round button. The sheet at the bottom says what's next.
class DriveMapScreen extends StatelessWidget {
  const DriveMapScreen({super.key, required this.nav});

  final DriverNav nav;

  @override
  Widget build(BuildContext context) {
    final data = nav.data;
    return Scaffold(
      body: ListenableBuilder(
        listenable: data,
        builder: (context, _) {
          final next = data.next;
          final text = Theme.of(context).textTheme;
          final scheme = Theme.of(context).colorScheme;
          final bottomInset = MediaQuery.paddingOf(context).bottom;
          return Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                child: TazuMap(
                  center: next?.origin.point ?? dhaka,
                  zoom: 13,
                  fit: next?.path ?? const [],
                  lines: tripLines(next),
                  pins: tripPins(next),
                  locate: nav.s.location.current,
                  controlsPadding: EdgeInsets.only(right: 12, bottom: 110 + bottomInset),
                ),
              ),
              // Floating top bar: back home, today's earnings, my trips.
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                child: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                    child: Row(
                      children: [
                        RoundIconButton(
                          icon: Icons.close_fullscreen,
                          tooltip: 'Close map',
                          onPressed: () => Navigator.pop(context),
                        ),
                        const Spacer(),
                        MapPill(
                          onTap: () {
                            Navigator.pop(context);
                            nav.goTab(2);
                          },
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(data.currency, style: const TextStyle(color: TazuTheme.brand)),
                              const SizedBox(width: 6),
                              Text(moneyBig(data.today, data.currency).split(' ').last),
                              const SizedBox(width: 4),
                              const Icon(Icons.expand_more, size: 20),
                            ],
                          ),
                        ),
                        const Spacer(),
                        RoundIconButton(icon: Icons.list_alt, tooltip: 'My trips', onPressed: nav.myTrips),
                      ],
                    ),
                  ),
                ),
              ),
              // The big round "post" button over the sheet.
              Positioned(
                left: 0,
                right: 0,
                bottom: 82 + bottomInset,
                child: Center(
                  child: Material(
                    color: TazuTheme.ink,
                    shape: const CircleBorder(side: BorderSide(color: Colors.white, width: 4)),
                    elevation: 6,
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: nav.postTrip,
                      child: const SizedBox(
                        width: 76,
                        height: 76,
                        child: Center(
                          child: Text(
                            'POST',
                            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 17),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              // Bottom sheet: what's next.
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
                    boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 16, offset: Offset(0, -2))],
                  ),
                  child: Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      onTap: next == null ? nav.postTrip : () => nav.openTrip(next.id),
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(16, 8, 16, 12 + bottomInset),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 40,
                              height: 4,
                              decoration: BoxDecoration(
                                color: scheme.outlineVariant,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                            const SizedBox(height: 14),
                            Row(
                              children: [
                                Icon(next == null ? Icons.add_road : Icons.schedule),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        next == null
                                            ? 'No trips posted'
                                            : next.status == TripStatus.started
                                            ? 'On the road to ${next.destination.label}'
                                            : 'Next: ${formatWhen(next.departureAt)}',
                                        style: text.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      Text(
                                        next == null
                                            ? 'Press POST to share your route'
                                            : next.pendingCount > 0
                                            ? '${next.pendingCount} rider${next.pendingCount == 1 ? '' : 's'} waiting for you'
                                            : 'To ${next.destination.label}',
                                        style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ),
                                ),
                                const Icon(Icons.chevron_right),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

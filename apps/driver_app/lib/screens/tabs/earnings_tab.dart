import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

import '../driver_shell.dart';

/// Earnings: a week at a time (bars per day), riders, trips and distance, and the cash wallet.
class EarningsTab extends StatefulWidget {
  const EarningsTab({super.key, required this.nav, required this.visible});

  final DriverNav nav;
  final bool visible;

  @override
  State<EarningsTab> createState() => _EarningsTabState();
}

class _EarningsTabState extends State<EarningsTab> {
  late DateTime _monday = weekStart(DateTime.now());
  EarningsWeek? _week;
  String? _error;

  bool get _thisWeek => _monday == weekStart(DateTime.now());

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(EarningsTab old) {
    super.didUpdateWidget(old);
    if (widget.visible && !old.visible) _load();
  }

  Future<void> _load() async {
    final monday = _monday;
    try {
      final w = await widget.nav.s.trips.week(monday);
      if (mounted && monday == _monday) {
        setState(() {
          _week = w;
          _error = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  void _shift(int weeks) {
    setState(() {
      _monday = _monday.add(Duration(days: 7 * weeks));
      _week = null;
    });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final w = _week;
    return SafeArea(
      child: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          children: [
            PageHeading(
              'Earnings',
              action: PillButton(icon: Icons.help, label: 'Help', onPressed: () => showHelpSheet(context)),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(weekLabel(_monday), style: text.titleMedium)),
                      IconButton(
                        icon: const Icon(Icons.chevron_left),
                        tooltip: 'Previous week',
                        onPressed: () => _shift(-1),
                      ),
                      IconButton(
                        icon: const Icon(Icons.chevron_right),
                        tooltip: 'Next week',
                        onPressed: _thisWeek ? null : () => _shift(1),
                      ),
                    ],
                  ),
                  Text(
                    moneyBig(w?.total ?? 0, w?.currency ?? 'BDT'),
                    key: const ValueKey('week-total'),
                    style: text.displaySmall?.copyWith(fontSize: 38),
                  ),
                  const SizedBox(height: 16),
                  if (_error != null && w == null)
                    ErrorPanel(_error!)
                  else if (w == null)
                    const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()))
                  else
                    WeekBars(values: w.perDay, today: _thisWeek ? DateTime.now().difference(_monday).inDays : null),
                  const SizedBox(height: 12),
                  StatLine('Riders dropped off', '${w?.rides.length ?? 0}'),
                  StatLine('Trips', '${w?.trips ?? 0}'),
                  StatLine('Distance with riders', w == null ? '0 m' : w.distanceLabel, last: true),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: w == null || w.rides.isEmpty ? null : () => _details(context, w),
                    child: const Text('See details'),
                  ),
                  const SizedBox(height: 28),
                  Text('Wallet', style: text.headlineSmall),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      border: Border.all(color: scheme.outlineVariant, width: 1.5),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('Cash collected', style: text.titleMedium?.copyWith(color: scheme.onSurfaceVariant)),
                        const SizedBox(height: 8),
                        Text(moneyBig(w?.total ?? 0, w?.currency ?? 'BDT'), style: text.headlineMedium),
                        const SizedBox(height: 8),
                        Text(
                          'Riders pay you in cash when they get off. TAZU takes no commission yet, so it is all yours.',
                          style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                        const SizedBox(height: 14),
                        OutlinedButton(
                          onPressed: () => showComingSoon(context, 'bKash and Nagad payouts'),
                          child: const Text('Payout methods'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const MenuSection('More ways to earn'),
            MenuRow(
              icon: Icons.u_turn_left,
              title: 'Post your return trip',
              subtitle: 'Fill the seats on the way back too',
              onTap: widget.nav.postTrip,
            ),
            MenuRow(
              icon: Icons.card_giftcard,
              title: 'Refer friends',
              subtitle: 'Invite drivers and riders to TAZU',
              onTap: () => showComingSoon(context, 'Referrals'),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  void _details(BuildContext context, EarningsWeek w) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          appBar: AppBar(title: Text(weekLabel(w.start))),
          body: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            children: [
              for (final e in w.rides.reversed)
                MonoRow(
                  icon: Icons.person_outline,
                  title: formatWhen(e.droppedOffAt),
                  subtitle: '${formatDistance(e.distanceMeters)} · cash',
                  trailing: Text(
                    formatMoney(e.amount, e.currency),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  onTap: () => widget.nav.openTrip(e.tripId),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

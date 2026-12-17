import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

import '../widgets/ride_card.dart';
import 'ride_screen.dart';

/// Every bid the rider has sent: waiting, accepted, on board, and past ones.
class MyRidesScreen extends StatefulWidget {
  const MyRidesScreen({super.key, required this.services, required this.visible});

  final TazuServices services;

  /// Reloads when the tab is shown.
  final bool visible;

  @override
  State<MyRidesScreen> createState() => _MyRidesScreenState();
}

class _MyRidesScreenState extends State<MyRidesScreen> {
  TazuServices get s => widget.services;

  List<JoinRequest>? _joins;
  String? _error;
  final _subs = <StreamSubscription<RealtimeEvent>>[];

  @override
  void initState() {
    super.initState();
    _load();
    _subs
      ..add(s.realtime.on('join.updated').listen((_) => _load()))
      ..add(s.realtime.on('trip.updated').listen((_) => _load()));
  }

  @override
  void didUpdateWidget(MyRidesScreen old) {
    super.didUpdateWidget(old);
    if (widget.visible && !old.visible) _load();
  }

  Future<void> _load() async {
    try {
      final joins = await s.trips.myJoins();
      if (mounted) {
        setState(() {
          _joins = joins;
          _error = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  void dispose() {
    for (final sub in _subs) {
      sub.cancel();
    }
    super.dispose();
  }

  Future<void> _open(JoinRequest j) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RideScreen(services: s, join: j),
      ),
    );
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final joins = _joins;
    final live = joins?.where((j) => j.status.isLive).toList() ?? const [];
    final past = joins?.where((j) => !j.status.isLive).toList() ?? const [];
    return Scaffold(
      body: SafeArea(
        child: joins == null
            ? Center(child: _error == null ? const CircularProgressIndicator() : Text(_error!))
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
                  children: [
                    const SheetTitle('My rides', large: true),
                    if (joins.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 32),
                        child: Text(
                          'No rides yet. Find a driver going your way and send a bid.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    if (live.isNotEmpty) const SectionLabel('Upcoming'),
                    for (final j in live) RideCard(join: j, onTap: () => _open(j), highlight: true),
                    if (past.isNotEmpty) const SectionLabel('Past'),
                    for (final j in past) RideCard(join: j, onTap: () => _open(j)),
                  ],
                ),
              ),
      ),
    );
  }
}

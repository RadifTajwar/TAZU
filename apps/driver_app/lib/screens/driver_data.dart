import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

/// What the driver's tabs show, loaded once and kept fresh by live updates:
/// upcoming and past trips, document status, and this week's earnings.
class DriverData extends ChangeNotifier {
  DriverData(this.s) {
    for (final type in ['join.created', 'join.updated', 'trip.updated', 'driver.verification']) {
      _subs.add(s.realtime.on(type).listen((_) => load()));
    }
    load();
  }

  final TazuServices s;
  final _subs = <StreamSubscription<RealtimeEvent>>[];

  List<Trip>? upcoming;
  List<Trip>? past;
  DriverVerification? docs;
  EarningsWeek? week;
  String? error;
  var _disposed = false;

  /// The next trip to drive: one on the road, else the soonest scheduled.
  Trip? get next => upcoming == null || upcoming!.isEmpty
      ? null
      : upcoming!.firstWhere((t) => t.status == TripStatus.started, orElse: () => upcoming!.first);

  /// What riders paid today (minor units).
  int get today {
    final w = week;
    if (w == null) return 0;
    final i = DateTime.now().difference(w.start).inDays;
    return i >= 0 && i < 7 ? w.perDay[i] : 0;
  }

  String get currency => week?.currency ?? 'BDT';

  Future<void> load() async {
    await Future.wait([_trips(), _docs(), _earnings()]);
  }

  Future<void> _trips() async {
    try {
      final r = await Future.wait([s.trips.mine(), s.trips.mine(past: true)]);
      upcoming = r[0];
      past = r[1];
      error = null;
      s.inbox.noteWaitingBids(upcoming!);
    } on ApiException catch (e) {
      error = e.message;
    }
    _changed();
  }

  // An expired paper (e.g. the tax token) stops new trips: the home tab says so.
  Future<void> _docs() async {
    try {
      docs = await s.documents.overview();
      _changed();
    } on ApiException {
      // The trips list shows network errors.
    }
  }

  Future<void> _earnings() async {
    try {
      week = await s.trips.week(weekStart(DateTime.now()));
      _changed();
    } on ApiException {
      // Shown as zero.
    }
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    for (final sub in _subs) {
      sub.cancel();
    }
    super.dispose();
  }
}

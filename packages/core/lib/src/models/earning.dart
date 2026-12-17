/// One rider a driver dropped off: what they paid in cash and when.
class Earning {
  const Earning({
    required this.joinId,
    required this.tripId,
    required this.amount,
    required this.currency,
    required this.distanceMeters,
    required this.droppedOffAt,
  });

  final int joinId;
  final int tripId;

  /// Minor units.
  final int amount;
  final String currency;
  final int distanceMeters;
  final DateTime droppedOffAt;

  factory Earning.fromJson(Map<String, dynamic> json) => Earning(
    joinId: json['join_id'] as int,
    tripId: json['trip_id'] as int,
    amount: json['amount'] as int,
    currency: json['currency'] as String? ?? 'BDT',
    distanceMeters: json['distance_meters'] as int? ?? 0,
    droppedOffAt: DateTime.parse(json['dropped_off_at'] as String).toLocal(),
  );
}

/// Monday 00:00 (local) of the week that holds [t].
DateTime weekStart(DateTime t) => DateTime(t.year, t.month, t.day).subtract(Duration(days: t.weekday - 1));

/// A week of earnings, summed per day (Monday first).
class EarningsWeek {
  EarningsWeek(this.start, this.rides);

  /// Monday 00:00, local time.
  final DateTime start;
  final List<Earning> rides;

  DateTime get end => start.add(const Duration(days: 7));

  int get total => rides.fold(0, (sum, e) => sum + e.amount);
  int get distanceMeters => rides.fold(0, (sum, e) => sum + e.distanceMeters);
  int get trips => {for (final e in rides) e.tripId}.length;
  String get currency => rides.isEmpty ? 'BDT' : rides.first.currency;

  /// Seven totals, Monday to Sunday.
  List<int> get perDay {
    final days = List.filled(7, 0);
    for (final e in rides) {
      final i = e.droppedOffAt.difference(start).inDays;
      if (i >= 0 && i < 7) days[i] += e.amount;
    }
    return days;
  }
}

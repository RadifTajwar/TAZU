import 'package:flutter_test/flutter_test.dart';
import 'package:tazu_core/tazu_core.dart';

void main() {
  test('a week of earnings sums per day, Monday first', () {
    final monday = DateTime(2026, 12, 14);
    Earning e(int trip, int amount, DateTime at) =>
        Earning(joinId: amount, tripId: trip, amount: amount, currency: 'BDT', distanceMeters: 1000, droppedOffAt: at);
    final w = EarningsWeek(monday, [
      e(1, 9000, DateTime(2026, 12, 15, 9)),
      e(1, 4500, DateTime(2026, 12, 15, 10)),
      e(2, 12000, DateTime(2026, 12, 20, 23, 59)),
    ]);
    expect(w.perDay, [0, 13500, 0, 0, 0, 0, 12000]);
    expect(w.total, 25500);
    expect(w.trips, 2);
    expect(w.distanceLabel, '3.0 km');
    expect(w.totalLabel, 'BDT 255');
    expect(weekStart(DateTime(2026, 12, 20, 18)), monday);
    expect(weekLabel(monday), 'Dec 14 – Dec 20');
    expect(moneyBig(123456700, 'BDT'), 'BDT 1,234,567');
  });

  test('time ago', () {
    final now = DateTime(2026, 12, 17, 12);
    expect(timeAgo(now, now: now), 'now');
    expect(timeAgo(now.subtract(const Duration(minutes: 5)), now: now), '5 min ago');
    expect(timeAgo(now.subtract(const Duration(days: 2)), now: now), '2 days ago');
  });
}

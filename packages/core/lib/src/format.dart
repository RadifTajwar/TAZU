const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// 1500 -> "25 min", 4500 -> "1 h 15 min".
String formatDuration(int seconds) {
  final m = (seconds / 60).round();
  return m < 60 ? '$m min' : '${m ~/ 60} h${m % 60 == 0 ? '' : ' ${m % 60} min'}';
}

/// "9:30 PM"
String formatClock(DateTime t) {
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final m = t.minute.toString().padLeft(2, '0');
  return '$h:$m ${t.hour < 12 ? 'AM' : 'PM'}';
}

/// "Today, 9:00 PM", "Tomorrow, 7:15 AM" or "Fri 19 Dec, 9:00 PM".
String formatWhen(DateTime t, {DateTime? now}) {
  final today = now ?? DateTime.now();
  final day = DateTime(t.year, t.month, t.day);
  final diff = day.difference(DateTime(today.year, today.month, today.day)).inDays;
  final date = switch (diff) {
    0 => 'Today',
    1 => 'Tomorrow',
    -1 => 'Yesterday',
    _ => '${_weekdays[t.weekday - 1]} ${t.day} ${_months[t.month - 1]}',
  };
  return '$date, ${formatClock(t)}';
}

/// Formats minor units as whole currency, e.g. 12100 -> "121 BDT". Fares are always whole taka.
String formatMoney(int minor, String currency) {
  final units = minor / 100;
  final text = units == units.roundToDouble() ? units.toStringAsFixed(0) : units.toStringAsFixed(2);
  return '$text $currency';
}

/// 5470 -> "5.5 km", 800 -> "800 m".
String formatDistance(int meters) => meters < 1000 ? '$meters m' : '${(meters / 1000).toStringAsFixed(1)} km';

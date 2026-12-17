import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../format.dart';
import '../models/join_request.dart';
import '../models/trip.dart';
import '../models/user.dart';
import '../realtime/realtime_client.dart';

/// One notification in the Inbox tab.
class InboxItem {
  InboxItem({required this.key, required this.title, required this.body, required this.at, this.icon, this.tripId});

  /// Same key, same notification: a newer one replaces it.
  final String key;
  final String title;
  final String body;
  final DateTime at;
  final IconData? icon;

  /// The trip it is about (opens it on tap).
  final int? tripId;
  bool read = false;
}

/// The Inbox: what happened to your trips and bids while the app was open, newest first.
///
/// It is built from live updates (and what the apps load at start), so it starts
/// empty after a restart. A saved inbox needs a notifications table on the server.
class Inbox extends ChangeNotifier {
  Inbox(this.role, RealtimeClient realtime) {
    _sub = realtime.events.listen(_onEvent);
  }

  final UserRole role;
  late final StreamSubscription<RealtimeEvent> _sub;
  final _items = <InboxItem>[];

  List<InboxItem> get items => List.unmodifiable(_items);
  int get unread => _items.where((i) => !i.read).length;

  void add(InboxItem item) {
    _items.removeWhere((i) => i.key == item.key);
    _items.add(item);
    _items.sort((a, b) => b.at.compareTo(a.at));
    notifyListeners();
  }

  void markAllRead() {
    if (unread == 0) return;
    for (final i in _items) {
      i.read = true;
    }
    notifyListeners();
  }

  void clear() {
    _items.clear();
    notifyListeners();
  }

  /// Driver: a note for each upcoming trip that has bids waiting.
  void noteWaitingBids(List<Trip> trips) {
    for (final t in trips.where((t) => t.pendingCount > 0)) {
      final n = t.pendingCount;
      add(
        InboxItem(
          key: 'bids-${t.id}-$n',
          title: n == 1 ? '1 rider wants to join' : '$n riders want to join',
          body: 'Your trip to ${t.destination.label}, ${formatWhen(t.departureAt)}',
          at: DateTime.now(),
          icon: Icons.person_add_alt,
          tripId: t.id,
        ),
      );
    }
  }

  void _onEvent(RealtimeEvent ev) {
    final item = switch ((role, ev.type)) {
      (UserRole.driver, 'join.created') => _newBid(ev.data),
      (UserRole.driver, 'join.updated') => _driverJoinUpdate(ev.data),
      (UserRole.driver, 'driver.verification') => _verification(ev.data),
      (UserRole.rider, 'join.updated') => _riderJoinUpdate(ev.data),
      _ => null,
    };
    if (item != null) add(item);
  }

  static Map<String, dynamic> _join(Map<String, dynamic> data) =>
      data['join'] is Map<String, dynamic> ? data['join'] as Map<String, dynamic> : data;

  InboxItem? _newBid(Map<String, dynamic> data) {
    try {
      final j = JoinRequest.fromJson(_join(data));
      final who = j.rider?.name ?? 'A rider';
      return InboxItem(
        key: 'join-${j.id}-new',
        title: 'New bid: ${j.bidLabel}',
        body: '$who, ${j.pickup.label} to ${j.dropoff.label}',
        at: DateTime.now(),
        icon: Icons.person_add_alt,
        tripId: j.tripId,
      );
    } catch (_) {
      return null;
    }
  }

  InboxItem? _driverJoinUpdate(Map<String, dynamic> data) {
    try {
      final j = JoinRequest.fromJson(_join(data));
      if (j.status != JoinStatus.withdrawn && j.status != JoinStatus.cancelled) return null;
      return InboxItem(
        key: 'join-${j.id}-${j.status.name}',
        title: 'A rider withdrew',
        body: '${j.rider?.name ?? 'A rider'} is no longer joining your trip.',
        at: DateTime.now(),
        icon: Icons.person_remove_outlined,
        tripId: j.tripId,
      );
    } catch (_) {
      return null;
    }
  }

  InboxItem? _riderJoinUpdate(Map<String, dynamic> data) {
    try {
      final j = JoinRequest.fromJson(_join(data));
      final (title, icon) = switch (j.status) {
        JoinStatus.accepted => ('Your bid was accepted', Icons.check_circle_outline),
        JoinStatus.rejected => ('Your bid was not accepted', Icons.cancel_outlined),
        JoinStatus.pickedUp => ('You are on board', Icons.directions_car_outlined),
        JoinStatus.droppedOff => ('You have arrived. Please pay ${j.bidLabel} in cash.', Icons.flag_outlined),
        JoinStatus.cancelled => ('Your ride was cancelled', Icons.cancel_outlined),
        _ => (null, null),
      };
      if (title == null) return null;
      return InboxItem(
        key: 'join-${j.id}-${j.status.name}',
        title: title,
        body: '${j.pickup.label} to ${j.dropoff.label}',
        at: DateTime.now(),
        icon: icon,
        tripId: j.tripId,
      );
    } catch (_) {
      return null;
    }
  }

  InboxItem _verification(Map<String, dynamic> data) {
    final approved = data['status'] == 'approved';
    return InboxItem(
      key: 'verification-${data['status']}',
      title: approved ? 'You are approved to drive' : 'Your documents need attention',
      body: approved ? 'Post your first trip and riders on the way can bid.' : 'Open Documents to see what to fix.',
      at: DateTime.now(),
      icon: Icons.badge_outlined,
    );
  }

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}

/// "now", "5 min ago", "3 h ago", "2 days ago".
String timeAgo(DateTime t, {DateTime? now}) {
  final d = (now ?? DateTime.now()).difference(t);
  if (d.inMinutes < 1) return 'now';
  if (d.inHours < 1) return '${d.inMinutes} min ago';
  if (d.inDays < 1) return '${d.inHours} h ago';
  return d.inDays == 1 ? 'yesterday' : '${d.inDays} days ago';
}

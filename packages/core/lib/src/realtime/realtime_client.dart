import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../config/env.dart';
import '../models/geo_point.dart';

/// A message on the TAZU WebSocket: `{"type": "...", "data": {...}}`.
///
/// Server -> client types: `join.created` (driver), `join.updated`, `trip.updated`,
/// `driver.location` (riders on the driver's running trip).
/// Client -> server types: `driver.location`.
class RealtimeEvent {
  const RealtimeEvent(this.type, this.data);

  final String type;
  final Map<String, dynamic> data;
}

/// Keeps one WebSocket open to the API and reconnects with backoff when it drops.
class RealtimeClient {
  RealtimeClient({Uri? url}) : _url = url ?? Env.wsUrl;

  final Uri _url;
  final _events = StreamController<RealtimeEvent>.broadcast();
  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _sub;
  String? _token;
  int _attempt = 0;
  Timer? _retry;

  Stream<RealtimeEvent> get events => _events.stream;

  Stream<RealtimeEvent> on(String type) => events.where((e) => e.type == type);

  bool get isConnected => _channel != null;

  void connect(String token) {
    _token = token;
    _open();
  }

  Future<void> _open() async {
    final token = _token;
    if (token == null) return;
    final channel = WebSocketChannel.connect(_url.replace(queryParameters: {'token': token}));
    try {
      await channel.ready;
    } catch (e) {
      debugPrint('realtime: connect failed: $e');
      _scheduleReconnect();
      return;
    }
    _attempt = 0;
    _channel = channel;
    _sub = channel.stream.listen(
      (raw) {
        final json = jsonDecode(raw as String) as Map<String, dynamic>;
        _events.add(RealtimeEvent(json['type'] as String, (json['data'] as Map<String, dynamic>?) ?? const {}));
      },
      onDone: _onClosed,
      onError: (_) => _onClosed(),
    );
  }

  void _onClosed() {
    _channel = null;
    _sub?.cancel();
    _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (_token == null) return;
    _retry?.cancel();
    final delay = Duration(seconds: [1, 2, 5, 10, 30][_attempt.clamp(0, 4)]);
    _attempt++;
    _retry = Timer(delay, _open);
  }

  void send(String type, Map<String, dynamic> data) => _channel?.sink.add(jsonEncode({'type': type, 'data': data}));

  void sendLocation(GeoPoint at, {double heading = 0}) => send('driver.location', {...at.toJson(), 'heading': heading});

  Future<void> disconnect() async {
    _token = null;
    _retry?.cancel();
    await _sub?.cancel();
    await _channel?.sink.close();
    _channel = null;
  }

  Future<void> dispose() async {
    await disconnect();
    await _events.close();
  }
}

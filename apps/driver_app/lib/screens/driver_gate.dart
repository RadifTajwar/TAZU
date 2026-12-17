import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:tazu_core/tazu_core.dart';

import 'documents_screen.dart';
import 'driver_shell.dart';

/// After sign-in: while the server requires documents, a driver who is not approved
/// yet only sees their documents. While documents are optional, the app opens directly.
/// Once approved, the trips screen opens (live, when the review comes in).
class DriverGate extends StatefulWidget {
  const DriverGate({super.key, required this.services});

  final TazuServices services;

  @override
  State<DriverGate> createState() => _DriverGateState();
}

class _DriverGateState extends State<DriverGate> {
  TazuServices get s => widget.services;

  bool? _approved;

  /// Whether the server makes drivers register documents first (REQUIRE_DRIVER_DOCUMENTS).
  var _required = true;
  String? _error;
  StreamSubscription<RealtimeEvent>? _sub;

  @override
  void initState() {
    super.initState();
    _load();
    // Approved, or suspended, while the app is open.
    _sub = s.realtime.on('driver.verification').listen((ev) {
      final status = VerificationStatus.parse(ev.data['status'] as String?);
      _set(!_required || status == VerificationStatus.approved);
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final v = await s.documents.overview();
      // While documents are optional, every driver goes straight to the app.
      _required = v.required;
      _set(!v.required || v.status == VerificationStatus.approved);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  void _set(bool approved) {
    if (mounted && approved != _approved) {
      setState(() {
        _approved = approved;
        _error = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return switch (_approved) {
      true => DriverShell(services: s),
      false => DocumentsScreen(
        services: s,
        onboarding: true,
        onStatus: (v) => _set(!v.required || v.status == VerificationStatus.approved),
      ),
      null => Scaffold(
        body: Center(
          child: _error == null
              ? const CircularProgressIndicator()
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!),
                    TextButton(onPressed: _load, child: const Text('Retry')),
                    TextButton(onPressed: s.auth.signOut, child: const Text('Sign out')),
                  ],
                ),
        ),
      ),
    };
  }
}

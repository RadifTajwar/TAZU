import 'package:material_ui/material_ui.dart';

import '../auth/auth_controller.dart';
import '../services.dart';
import 'phone_login_screen.dart';
import 'register_screen.dart';

/// Shows a splash while the saved session loads, the login screen when signed
/// out, sign-up for new numbers, and [home] when signed in. Opens and closes realtime/push accordingly.
class SessionGate extends StatefulWidget {
  const SessionGate({super.key, required this.services, required this.title, required this.home});

  final TazuServices services;
  final String title;
  final WidgetBuilder home;

  @override
  State<SessionGate> createState() => _SessionGateState();
}

class _SessionGateState extends State<SessionGate> {
  AuthStatus? _last;

  AuthController get _auth => widget.services.auth;

  @override
  void initState() {
    super.initState();
    _auth.addListener(_onAuthChanged);
    _auth.restore();
  }

  void _onAuthChanged() {
    final status = _auth.status;
    if (status == _last) return;
    _last = status;
    if (status == AuthStatus.signedIn) widget.services.onSignedIn();
    if (status == AuthStatus.signedOut) widget.services.onSignedOut();
  }

  @override
  void dispose() {
    _auth.removeListener(_onAuthChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _auth,
      builder: (context, _) => switch (_auth.status) {
        AuthStatus.unknown => const Scaffold(body: Center(child: CircularProgressIndicator())),
        AuthStatus.signedOut => PhoneLoginScreen(auth: _auth, title: widget.title),
        AuthStatus.needsRegistration => RegisterScreen(auth: _auth),
        AuthStatus.signedIn => widget.home(context),
      },
    );
  }
}

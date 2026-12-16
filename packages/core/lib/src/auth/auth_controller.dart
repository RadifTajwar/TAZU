import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import '../api/auth_api.dart';
import '../models/user.dart';
import 'token_storage.dart';

enum AuthStatus { unknown, signedOut, signedIn }

/// Holds the signed-in state for one app. Each app signs in with its own [role].
class AuthController extends ChangeNotifier {
  AuthController({required this.role, required this.tokens, required ApiClient api}) : _auth = AuthApi(api) {
    api.onUnauthorized = signOut;
  }

  final UserRole role;
  final TokenStorage tokens;
  final AuthApi _auth;

  AuthStatus status = AuthStatus.unknown;
  User? user;
  String? token;

  /// Restores a saved session on app start.
  Future<void> restore() async {
    token = await tokens.read();
    if (token == null) return _set(AuthStatus.signedOut);
    try {
      user = await _auth.me();
      _set(AuthStatus.signedIn);
    } on ApiException {
      await signOut();
    }
  }

  Future<void> requestOtp(String phone) => _auth.requestOtp(phone, role);

  Future<void> verifyOtp(String phone, String code) async {
    token = await _auth.verifyOtp(phone, role, code);
    await tokens.write(token!);
    user = await _auth.me();
    _set(AuthStatus.signedIn);
  }

  Future<void> registerPushToken(String fcmToken) => _auth.registerPushToken(fcmToken);

  Future<void> signOut() async {
    await tokens.clear();
    token = null;
    user = null;
    _set(AuthStatus.signedOut);
  }

  void _set(AuthStatus s) {
    status = s;
    notifyListeners();
  }
}

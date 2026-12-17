import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import '../api/auth_api.dart';
import '../models/trip.dart';
import '../models/user.dart';
import 'token_storage.dart';

enum AuthStatus { unknown, signedOut, needsRegistration, signedIn }

/// Holds the signed-in state for one app. Each app signs in with its own [role].
///
/// Sign-in is phone + code. A number that has no account yet moves to
/// [AuthStatus.needsRegistration]; [register] then creates the account.
class AuthController extends ChangeNotifier {
  AuthController({required this.role, required this.tokens, required ApiClient api}) : _auth = AuthApi(api) {
    api.onUnauthorized = () {
      if (status == AuthStatus.signedIn) signOut();
    };
  }

  final UserRole role;
  final TokenStorage tokens;
  final AuthApi _auth;

  AuthStatus status = AuthStatus.unknown;
  User? user;
  String? token;
  String? _registrationToken;
  String? pendingPhone;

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
    final res = await _auth.verifyOtp(phone, role, code);
    if (!res.registered) {
      _registrationToken = res.registrationToken;
      pendingPhone = phone;
      return _set(AuthStatus.needsRegistration);
    }
    await _signIn(res.token!);
  }

  /// Creates the account for the verified phone. Drivers must pass their vehicle.
  Future<void> register({
    required String name,
    VehicleType? vehicleType,
    String? vehicleModel,
    String? vehiclePlate,
  }) async {
    final reg = _registrationToken;
    if (reg == null) throw StateError('verify your phone first');
    try {
      final jwt = await _auth.register(
        reg,
        name: name,
        vehicleType: vehicleType,
        vehicleModel: vehicleModel,
        vehiclePlate: vehiclePlate,
      );
      _registrationToken = null;
      await _signIn(jwt);
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        // The registration window expired: start over from the phone number.
        _registrationToken = null;
        _set(AuthStatus.signedOut);
      }
      rethrow;
    }
  }

  Future<void> _signIn(String jwt) async {
    token = jwt;
    await tokens.write(jwt);
    user = await _auth.me();
    _set(AuthStatus.signedIn);
  }

  Future<void> registerPushToken(String fcmToken) => _auth.registerPushToken(fcmToken);

  /// Leaves the registration form and goes back to the phone screen.
  void cancelRegistration() {
    _registrationToken = null;
    _set(AuthStatus.signedOut);
  }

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

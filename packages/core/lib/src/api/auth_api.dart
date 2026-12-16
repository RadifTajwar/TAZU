import '../models/user.dart';
import 'api_client.dart';

class AuthApi {
  AuthApi(this._api);

  final ApiClient _api;

  Future<void> requestOtp(String phone, UserRole role) =>
      _api.post('/auth/otp/request', {'phone': phone, 'role': role.name});

  /// Returns the JWT.
  Future<String> verifyOtp(String phone, UserRole role, String code) async {
    final res = await _api.post('/auth/otp/verify', {'phone': phone, 'role': role.name, 'code': code});
    return res['token'] as String;
  }

  Future<User> me() async {
    final res = await _api.get('/users/me');
    return User.fromJson(res['user'] as Map<String, dynamic>);
  }

  Future<void> registerPushToken(String token) => _api.put('/users/me/fcm-token', {'token': token});
}

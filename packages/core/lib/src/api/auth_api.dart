import '../models/trip.dart';
import '../models/user.dart';
import 'api_client.dart';

/// The answer to a verified code: a signed-in user, or a new one who must register.
class VerifyResult {
  const VerifyResult({this.token, this.registrationToken});

  final String? token;
  final String? registrationToken;

  bool get registered => token != null;

  factory VerifyResult.fromJson(Map<String, dynamic> json) => VerifyResult(
    token: json['registered'] == true ? json['token'] as String? : null,
    registrationToken: json['registration_token'] as String?,
  );
}

class AuthApi {
  AuthApi(this._api);

  final ApiClient _api;

  Future<void> requestOtp(String phone, UserRole role) =>
      _api.post('/auth/otp/request', {'phone': phone, 'role': role.name});

  Future<VerifyResult> verifyOtp(String phone, UserRole role, String code) async =>
      VerifyResult.fromJson(await _api.post('/auth/otp/verify', {'phone': phone, 'role': role.name, 'code': code}));

  /// Creates the account and returns the JWT. Vehicle fields are required for drivers.
  Future<String> register(
    String registrationToken, {
    required String name,
    VehicleType? vehicleType,
    String? vehicleModel,
    String? vehiclePlate,
  }) async {
    final res = await _api.post('/auth/register', {
      'registration_token': registrationToken,
      'name': name,
      'vehicle_type': ?vehicleType?.name,
      'vehicle_model': ?vehicleModel,
      'vehicle_plate': ?vehiclePlate,
    });
    return res['token'] as String;
  }

  Future<User> me() async => User.fromMe(await _api.get('/users/me'));

  Future<void> registerPushToken(String token) => _api.put('/users/me/fcm-token', {'token': token});
}

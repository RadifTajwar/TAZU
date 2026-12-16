import 'trip.dart';

enum UserRole {
  rider,
  driver;

  static UserRole parse(String value) =>
      UserRole.values.firstWhere((r) => r.name == value, orElse: () => UserRole.rider);
}

class User {
  const User({required this.id, required this.phone, required this.name, required this.role, this.vehicle});

  final int id;
  final String phone;
  final String name;
  final UserRole role;

  /// Drivers only.
  final Vehicle? vehicle;

  /// `GET /users/me` returns `{user, driver?}`.
  factory User.fromMe(Map<String, dynamic> json) {
    final u = json['user'] as Map<String, dynamic>;
    final d = json['driver'] as Map<String, dynamic>?;
    return User(
      id: u['id'] as int,
      phone: u['phone'] as String,
      name: u['name'] as String? ?? '',
      role: UserRole.parse(u['role'] as String),
      vehicle: d == null ? null : Vehicle.fromJson(d),
    );
  }
}

class Vehicle {
  const Vehicle({required this.type, required this.model, required this.plate});

  final VehicleType type;
  final String model;
  final String plate;

  factory Vehicle.fromJson(Map<String, dynamic> json) => Vehicle(
    type: VehicleType.parse(json['vehicle_type'] as String? ?? 'bike'),
    model: json['vehicle_model'] as String? ?? '',
    plate: json['vehicle_plate'] as String? ?? '',
  );

  String get label => [model, plate].where((s) => s.isNotEmpty).join(' · ');
}

/// The other side of a trip: a rider as the driver sees them, or a driver as riders see them.
/// [phone] is only sent once the two are riding together.
class Person {
  const Person({required this.id, required this.name, this.phone, this.vehicle, this.rating});

  final int id;
  final String name;
  final String? phone;
  final Vehicle? vehicle;
  final double? rating;

  factory Person.fromJson(Map<String, dynamic> json) => Person(
    id: json['id'] as int,
    name: json['name'] as String? ?? '',
    phone: json['phone'] as String?,
    vehicle: json['vehicle_type'] == null ? null : Vehicle.fromJson(json),
    rating: (json['rating'] as num?)?.toDouble(),
  );
}

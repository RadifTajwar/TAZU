enum UserRole {
  rider,
  driver;

  static UserRole parse(String value) =>
      UserRole.values.firstWhere((r) => r.name == value, orElse: () => UserRole.rider);
}

class User {
  const User({required this.id, required this.phone, required this.name, required this.role});

  final int id;
  final String phone;
  final String name;
  final UserRole role;

  factory User.fromJson(Map<String, dynamic> json) => User(
    id: json['id'] as int,
    phone: json['phone'] as String,
    name: json['name'] as String? ?? '',
    role: UserRole.parse(json['role'] as String),
  );
}

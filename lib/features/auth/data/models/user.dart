// lib/features/auth/data/models/user.dart

class User {
  final String id;
  final String name;
  final String email;
  final Role role;

  User({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
  });

  // Factory to parse from JSON
  factory User.fromJson(Map<String, dynamic> json) {
    return User(
      id: json['id'] as String,
      name: json['name'] as String,
      email: json['email'] as String,
      role: Role.values.firstWhere((r) => r.name == json['role']['name']),
    );
  }

  // Convert to JSON
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'email': email,
      'role': {'name': role.name},
    };
  }
}

// Role enum
enum Role {
  admin,
  customer,
  // Add more roles as needed
}

// Extension to get name from Role
extension RoleName on Role {
  String get name {
    return name;
  }
}
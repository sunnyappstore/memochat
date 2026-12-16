import 'package:equatable/equatable.dart';
import '../../../../core/utils/json_parsers.dart';

class UserModel extends Equatable {
  final String id;
  final String email;
  final String name;
  final String role;
  final String avatarColor;
  final String bio;
  final String timezone;
  final DateTime createdAt;

  const UserModel({
    required this.id,
    required this.email,
    required this.name,
    required this.role,
    required this.avatarColor,
    required this.bio,
    required this.timezone,
    required this.createdAt,
  });

  factory UserModel.fromJson(Map<String, dynamic> json) {
    return UserModel(
      id: JsonParsers.safeString(json['id']),
      email: JsonParsers.safeString(json['email']),
      name: JsonParsers.safeString(json['name'], fallback: 'User'),
      role: JsonParsers.safeString(json['role'], fallback: 'user'),
      avatarColor: JsonParsers.safeString(json['avatarColor'], fallback: '#15803d'),
      bio: JsonParsers.safeString(json['bio']),
      timezone: JsonParsers.safeString(json['timezone'], fallback: 'UTC'),
      createdAt: JsonParsers.safeDateTime(json['createdAt']),
    );
  }

  String get initials {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return 'U';
    final parts = trimmed.split(RegExp(r'\s+'));
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  @override
  List<Object?> get props => [id, email, name, role, avatarColor, bio, timezone, createdAt];
}

class AuthSessionModel extends Equatable {
  final String token;
  final UserModel user;

  const AuthSessionModel({required this.token, required this.user});

  factory AuthSessionModel.fromJson(Map<String, dynamic> json) {
    return AuthSessionModel(
      token: JsonParsers.safeString(json['token']),
      user: UserModel.fromJson(JsonParsers.safeMap(json['user'])),
    );
  }

  @override
  List<Object?> get props => [token, user];
}

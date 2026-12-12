// model profil pengguna yang diambil langsung dari endpoint /auth/login & /me backend MySQL
class User {
  final int id;
  final String fullName;
  final String email;
  final String phone;
  final bool emailVerified;
  final String? avatarUrl;

  const User({
    required this.id,
    required this.fullName,
    required this.email,
    required this.phone,
    this.emailVerified = false,
    this.avatarUrl,
  });

  factory User.fromBackendJson(
    Map<String, dynamic> json, {
    String fallbackEmail = '',
  }) {
    final rawEmail = json['email']?.toString().trim() ?? '';
    final rawAvatar = json['avatar_url']?.toString().trim() ?? '';
    return User(
      id: (json['id'] as num?)?.toInt() ?? 0,
      fullName: (json['full_name'] ?? '').toString().trim(),
      email: rawEmail.isNotEmpty
          ? rawEmail.toLowerCase()
          : fallbackEmail.trim().toLowerCase(),
      phone: (json['phone'] ?? '').toString().trim(),
      emailVerified: json['email_verified'] == true,
      avatarUrl: rawAvatar.isNotEmpty ? rawAvatar : null,
    );
  }

  User copyWith({
    int? id,
    String? fullName,
    String? email,
    String? phone,
    bool? emailVerified,
    String? avatarUrl,
    bool clearAvatarUrl = false,
  }) {
    return User(
      id: id ?? this.id,
      fullName: fullName ?? this.fullName,
      email: email ?? this.email,
      phone: phone ?? this.phone,
      emailVerified: emailVerified ?? this.emailVerified,
      avatarUrl: clearAvatarUrl ? null : (avatarUrl ?? this.avatarUrl),
    );
  }
}

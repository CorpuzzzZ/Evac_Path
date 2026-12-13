/// Roles supported by EvacPath local authentication.
enum UserRole {
  admin,
  staff;

  String get label => switch (this) {
    UserRole.admin => 'Admin',
    UserRole.staff => 'Staff',
  };

  static UserRole? tryParse(String? value) => switch (value) {
    'admin' => UserRole.admin,
    'staff' => UserRole.staff,
    _ => null,
  };
}

/// Protected routes inside the application.
enum AppRoute {
  liveMap('/live'),
  sensors('/sensors'),
  maintenance('/maintenance'),
  maintenanceHistory('/maintenance-history');

  final String path;
  const AppRoute(this.path);

  static AppRoute? fromPath(String? path) {
    for (final r in AppRoute.values) {
      if (r.path == path) return r;
    }
    return null;
  }
}

/// Stored local account record containing only salted KDF hash metadata.
class AuthAccount {
  final String username;
  final UserRole role;
  final String saltBase64;
  final String hashBase64;
  final int iterations;

  const AuthAccount({
    required this.username,
    required this.role,
    required this.saltBase64,
    required this.hashBase64,
    required this.iterations,
  });

  String get normalizedUsername => username.trim().toLowerCase();

  AuthAccount copyWith({String? saltBase64, String? hashBase64, int? iterations}) => AuthAccount(
    username: username,
    role: role,
    saltBase64: saltBase64 ?? this.saltBase64,
    hashBase64: hashBase64 ?? this.hashBase64,
    iterations: iterations ?? this.iterations,
  );

  Map<String, dynamic> toJson() => {
    'username': username,
    'role': role.name,
    'salt': saltBase64,
    'hash': hashBase64,
    'iterations': iterations,
  };

  static AuthAccount? fromJson(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final username = raw['username'];
    final role = UserRole.tryParse(raw['role'] as String?);
    final salt = raw['salt'];
    final hash = raw['hash'];
    final iterations = raw['iterations'];
    if (username is! String ||
        username.trim().isEmpty ||
        role == null ||
        salt is! String ||
        salt.isEmpty ||
        hash is! String ||
        hash.isEmpty ||
        iterations is! int ||
        iterations < 1) {
      return null;
    }
    return AuthAccount(
      username: username.trim(),
      role: role,
      saltBase64: salt,
      hashBase64: hash,
      iterations: iterations,
    );
  }
}

/// Persisted sign-in session with an explicit expiration timestamp.
class AuthSession {
  final String username;
  final UserRole role;
  final DateTime issuedAt;
  final DateTime expiresAt;

  const AuthSession({required this.username, required this.role, required this.issuedAt, required this.expiresAt});

  bool isExpiredAt(DateTime now) => !now.isBefore(expiresAt);

  Map<String, dynamic> toJson() => {
    'username': username,
    'role': role.name,
    'issuedAt': issuedAt.toIso8601String(),
    'expiresAt': expiresAt.toIso8601String(),
  };

  static AuthSession? fromJson(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final username = raw['username'];
    final role = UserRole.tryParse(raw['role'] as String?);
    final issuedRaw = raw['issuedAt'];
    final expiresRaw = raw['expiresAt'];
    if (username is! String ||
        username.trim().isEmpty ||
        role == null ||
        issuedRaw is! String ||
        expiresRaw is! String) {
      return null;
    }
    final issuedAt = DateTime.tryParse(issuedRaw);
    final expiresAt = DateTime.tryParse(expiresRaw);
    if (issuedAt == null || expiresAt == null) return null;
    return AuthSession(username: username.trim(), role: role, issuedAt: issuedAt, expiresAt: expiresAt);
  }
}

/// User-facing authentication or authorization error.
class AuthException implements Exception {
  final String message;
  const AuthException(this.message);

  @override
  String toString() => message;
}

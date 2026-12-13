import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/auth_models.dart';

/// Key-value storage abstraction for credentials and session state.
abstract class SecureKeyValueStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// Platform secure storage backed by `flutter_secure_storage`.
///
/// Uses Keychain on iOS/macOS, Keystore/Encrypted storage on Android,
/// DPAPI on Windows, libsecret on Linux, and WebCrypto + localStorage on Web
/// (note: browser storage does not provide hardware-backed protection).
class FlutterSecureStorageStore implements SecureKeyValueStore {
  final FlutterSecureStorage _storage;

  FlutterSecureStorageStore([FlutterSecureStorage? storage]) : _storage = storage ?? const FlutterSecureStorage();

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) => _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// Secure storage first; if the platform refuses it, the browser's normal
/// storage. A web page opened at a plain-http network address (for example
/// http://192.168.0.201:5055) is not a "secure context", so the browser offers
/// no WebCrypto and secure storage cannot save anything. Only salted password
/// hashes and the session are stored, never a password.
class FallbackKeyValueStore implements SecureKeyValueStore {
  final SecureKeyValueStore primary;
  final SecureKeyValueStore fallback;
  FallbackKeyValueStore({SecureKeyValueStore? primary, SecureKeyValueStore? fallback})
    : primary = primary ?? FlutterSecureStorageStore(),
      fallback = fallback ?? SharedPreferencesStore();

  @override
  Future<String?> read(String key) async {
    try {
      final v = await primary.read(key);
      if (v != null) return v;
    } catch (_) {
      // secure storage not available here
    }
    return fallback.read(key);
  }

  @override
  Future<void> write(String key, String value) async {
    try {
      await primary.write(key, value);
      await fallback.delete(key); // no stale copy left behind
    } catch (_) {
      await fallback.write(key, value);
    }
  }

  @override
  Future<void> delete(String key) async {
    try {
      await primary.delete(key);
    } catch (_) {
      // secure storage not available here
    }
    await fallback.delete(key);
  }
}

/// The browser's / device's normal app storage (shared_preferences).
class SharedPreferencesStore implements SecureKeyValueStore {
  static const _prefix = 'evacpath_auth.';

  @override
  Future<String?> read(String key) async => (await SharedPreferences.getInstance()).getString('$_prefix$key');

  @override
  Future<void> write(String key, String value) async =>
      (await SharedPreferences.getInstance()).setString('$_prefix$key', value);

  @override
  Future<void> delete(String key) async => (await SharedPreferences.getInstance()).remove('$_prefix$key');
}

/// In-memory store for deterministic unit and widget tests.
class InMemorySecureStore implements SecureKeyValueStore {
  final Map<String, String> data = {};

  @override
  Future<String?> read(String key) async => data[key];

  @override
  Future<void> write(String key, String value) async => data[key] = value;

  @override
  Future<void> delete(String key) async => data.remove(key);
}

/// Slow salted PBKDF2-HMAC-SHA256 password hashing helper.
class PasswordHasher {
  static const int defaultIterations = 15000;
  static const int saltLength = 16;
  static const int keyLength = 32;

  final int iterations;
  final Random _random;

  PasswordHasher({this.iterations = defaultIterations, Random? random}) : _random = random ?? Random.secure();

  String generateSaltBase64() {
    final bytes = Uint8List(saltLength);
    for (var i = 0; i < saltLength; i++) {
      bytes[i] = _random.nextInt(256);
    }
    return base64Encode(bytes);
  }

  String hashPassword(String password, String saltBase64, {int? iterationsOverride}) {
    final salt = base64Decode(saltBase64);
    final iter = iterationsOverride ?? iterations;
    final derived = _pbkdf2Sha256(utf8.encode(password), salt, iter, keyLength);
    return base64Encode(derived);
  }

  bool verifyPassword(String password, String saltBase64, String expectedHashBase64, int iter) {
    try {
      final actual = base64Decode(hashPassword(password, saltBase64, iterationsOverride: iter));
      final expected = base64Decode(expectedHashBase64);
      return _constantTimeEquals(actual, expected);
    } catch (_) {
      return false;
    }
  }

  /// RFC 2898 PBKDF2 with HMAC-SHA256.
  static Uint8List _pbkdf2Sha256(List<int> password, List<int> salt, int iterations, int dkLen) {
    final hmac = Hmac(sha256, password);
    const hashLen = 32;
    final blocks = (dkLen + hashLen - 1) ~/ hashLen;
    final out = BytesBuilder(copy: false);

    for (var block = 1; block <= blocks; block++) {
      final blockInput = Uint8List(salt.length + 4)
        ..setRange(0, salt.length, salt)
        ..[salt.length] = (block >> 24) & 0xff
        ..[salt.length + 1] = (block >> 16) & 0xff
        ..[salt.length + 2] = (block >> 8) & 0xff
        ..[salt.length + 3] = block & 0xff;

      var u = hmac.convert(blockInput).bytes;
      final t = Uint8List.fromList(u);
      for (var i = 1; i < iterations; i++) {
        u = hmac.convert(u).bytes;
        for (var j = 0; j < hashLen; j++) {
          t[j] ^= u[j];
        }
      }
      out.add(t);
    }
    return Uint8List.fromList(out.takeBytes().sublist(0, dkLen));
  }

  static bool _constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }
}

/// Backend-agnostic authentication repository contract.
abstract class AuthRepository {
  Future<bool> hasAccounts();

  Future<AuthSession?> loadSession();

  Future<void> setupAccounts({
    required String adminUsername,
    required String adminPassword,
    required String staffUsername,
    required String staffPassword,
  });

  Future<AuthSession> login({required String username, required String password});

  Future<void> logout();

  Future<void> changeOwnPassword({
    required AuthSession session,
    required String currentPassword,
    required String newPassword,
  });

  Future<void> resetStaffPassword({
    required AuthSession session,
    required String currentAdminPassword,
    required String newStaffPassword,
  });

  Future<String?> staffUsername();
}

/// Local offline-capable authentication repository.
///
/// Supports offline operation when connected to the ESP32 Wi-Fi access point.
/// Can be swapped for an API-backed [AuthRepository] implementation later.
class LocalAuthRepository implements AuthRepository {
  static const accountsStorageKey = 'evac_auth_accounts_v1';
  static const sessionStorageKey = 'evac_auth_session_v1';
  static const sessionLifetime = Duration(hours: 8);
  static const int minPasswordLength = 6;
  static const String genericLoginError = 'Incorrect username or password.';

  final SecureKeyValueStore _store;
  final PasswordHasher _hasher;
  final DateTime Function() _clock;

  LocalAuthRepository({SecureKeyValueStore? store, PasswordHasher? hasher, DateTime Function()? clock})
    : _store = store ?? FallbackKeyValueStore(),
      _hasher = hasher ?? PasswordHasher(),
      _clock = clock ?? DateTime.now;

  Future<List<AuthAccount>> _readAccounts() async {
    final raw = await _store.read(accountsStorageKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List<dynamic>) return const [];
      final parsed = <AuthAccount>[];
      for (final item in decoded) {
        final account = AuthAccount.fromJson(item);
        if (account != null) parsed.add(account);
      }
      final hasAdmin = parsed.any((a) => a.role == UserRole.admin);
      final hasStaff = parsed.any((a) => a.role == UserRole.staff);
      if (parsed.length != 2 || !hasAdmin || !hasStaff) return const [];
      return parsed;
    } catch (_) {
      return const [];
    }
  }

  Future<void> _writeAccounts(List<AuthAccount> accounts) async {
    await _store.write(accountsStorageKey, jsonEncode([for (final a in accounts) a.toJson()]));
  }

  void _validateUsername(String username, String label) {
    final trimmed = username.trim();
    if (trimmed.length < 2) {
      throw AuthException('$label must be at least 2 characters.');
    }
  }

  void _validatePassword(String password, String label) {
    if (password.length < minPasswordLength) {
      throw AuthException('$label must be at least $minPasswordLength characters.');
    }
  }

  AuthAccount _buildAccount(String username, UserRole role, String password) {
    final salt = _hasher.generateSaltBase64();
    final hash = _hasher.hashPassword(password, salt);
    return AuthAccount(
      username: username.trim(),
      role: role,
      saltBase64: salt,
      hashBase64: hash,
      iterations: _hasher.iterations,
    );
  }

  @override
  Future<bool> hasAccounts() async => (await _readAccounts()).length == 2;

  @override
  Future<AuthSession?> loadSession() async {
    final raw = await _store.read(sessionStorageKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      final session = AuthSession.fromJson(decoded);
      if (session == null || session.isExpiredAt(_clock())) {
        await _store.delete(sessionStorageKey);
        return null;
      }
      final accounts = await _readAccounts();
      final matchesAccount = accounts.any(
        (a) => a.role == session.role && a.normalizedUsername == session.username.trim().toLowerCase(),
      );
      if (!matchesAccount) {
        await _store.delete(sessionStorageKey);
        return null;
      }
      return session;
    } catch (_) {
      await _store.delete(sessionStorageKey);
      return null;
    }
  }

  @override
  Future<void> setupAccounts({
    required String adminUsername,
    required String adminPassword,
    required String staffUsername,
    required String staffPassword,
  }) async {
    if (await hasAccounts()) {
      throw const AuthException('Local accounts are already set up on this device.');
    }
    _validateUsername(adminUsername, 'Admin username');
    _validateUsername(staffUsername, 'Staff username');
    if (adminUsername.trim().toLowerCase() == staffUsername.trim().toLowerCase()) {
      throw const AuthException('Admin and Staff usernames must be different.');
    }
    _validatePassword(adminPassword, 'Admin password');
    _validatePassword(staffPassword, 'Staff password');

    final admin = _buildAccount(adminUsername, UserRole.admin, adminPassword);
    final staff = _buildAccount(staffUsername, UserRole.staff, staffPassword);
    await _writeAccounts([admin, staff]);
  }

  @override
  Future<AuthSession> login({required String username, required String password}) async {
    final accounts = await _readAccounts();
    if (accounts.isEmpty) {
      throw const AuthException('Local accounts have not been set up yet.');
    }
    final normalized = username.trim().toLowerCase();
    AuthAccount? target;
    for (final account in accounts) {
      if (account.normalizedUsername == normalized) {
        target = account;
        break;
      }
    }
    if (target == null) {
      // Perform equivalent KDF work so username-not-found does not short-circuit noticeably.
      _hasher.verifyPassword(password, accounts.first.saltBase64, accounts.first.hashBase64, accounts.first.iterations);
      throw const AuthException(genericLoginError);
    }
    final ok = _hasher.verifyPassword(password, target.saltBase64, target.hashBase64, target.iterations);
    if (!ok) {
      throw const AuthException(genericLoginError);
    }
    final now = _clock();
    final session = AuthSession(
      username: target.username,
      role: target.role,
      issuedAt: now,
      expiresAt: now.add(sessionLifetime),
    );
    await _store.write(sessionStorageKey, jsonEncode(session.toJson()));
    return session;
  }

  @override
  Future<void> logout() async {
    await _store.delete(sessionStorageKey);
  }

  @override
  Future<void> changeOwnPassword({
    required AuthSession session,
    required String currentPassword,
    required String newPassword,
  }) async {
    if (session.isExpiredAt(_clock())) {
      throw const AuthException('Your session has expired. Please log in again.');
    }
    _validatePassword(newPassword, 'New password');
    final accounts = await _readAccounts();
    final idx = accounts.indexWhere(
      (a) => a.role == session.role && a.normalizedUsername == session.username.trim().toLowerCase(),
    );
    if (idx < 0) {
      throw const AuthException('Account not found.');
    }
    final account = accounts[idx];
    if (!_hasher.verifyPassword(currentPassword, account.saltBase64, account.hashBase64, account.iterations)) {
      throw const AuthException('Current password is incorrect.');
    }
    final updated = List<AuthAccount>.from(accounts);
    final newSalt = _hasher.generateSaltBase64();
    updated[idx] = account.copyWith(
      saltBase64: newSalt,
      hashBase64: _hasher.hashPassword(newPassword, newSalt),
      iterations: _hasher.iterations,
    );
    await _writeAccounts(updated);
  }

  @override
  Future<void> resetStaffPassword({
    required AuthSession session,
    required String currentAdminPassword,
    required String newStaffPassword,
  }) async {
    if (session.role != UserRole.admin) {
      throw const AuthException('Only Admin can reset the Staff password.');
    }
    if (session.isExpiredAt(_clock())) {
      throw const AuthException('Your session has expired. Please log in again.');
    }
    _validatePassword(newStaffPassword, 'New Staff password');
    final accounts = await _readAccounts();
    final adminIdx = accounts.indexWhere((a) => a.role == UserRole.admin);
    final staffIdx = accounts.indexWhere((a) => a.role == UserRole.staff);
    if (adminIdx < 0 || staffIdx < 0) {
      throw const AuthException('Accounts not found.');
    }
    final admin = accounts[adminIdx];
    if (!_hasher.verifyPassword(currentAdminPassword, admin.saltBase64, admin.hashBase64, admin.iterations)) {
      throw const AuthException('Current Admin password is incorrect.');
    }
    final updated = List<AuthAccount>.from(accounts);
    final newSalt = _hasher.generateSaltBase64();
    updated[staffIdx] = updated[staffIdx].copyWith(
      saltBase64: newSalt,
      hashBase64: _hasher.hashPassword(newStaffPassword, newSalt),
      iterations: _hasher.iterations,
    );
    await _writeAccounts(updated);
  }

  @override
  Future<String?> staffUsername() async {
    final accounts = await _readAccounts();
    for (final a in accounts) {
      if (a.role == UserRole.staff) return a.username;
    }
    return null;
  }
}

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/auth_models.dart';
import '../services/auth_service.dart';

enum AuthStatus { loading, needsSetup, signedOut, signedIn }

/// Application authentication state and role-based permission checks.
class AuthStore extends ChangeNotifier {
  final AuthRepository _repo;
  final DateTime Function() _clock;
  Timer? _expiryTimer;

  AuthStatus _status = AuthStatus.loading;
  AuthSession? _session;
  bool _disposed = false;

  /// Accounts created automatically on first launch (no "Set up accounts" screen).
  final ({String adminUsername, String adminPassword, String staffUsername, String staffPassword})? defaultAccounts;

  AuthStore({AuthRepository? repository, DateTime Function()? clock, this.defaultAccounts})
    : _repo = repository ?? LocalAuthRepository(),
      _clock = clock ?? DateTime.now;

  AuthStatus get status => _status;
  AuthSession? get session => _session;

  bool get isSignedIn => _status == AuthStatus.signedIn && _session != null && !_session!.isExpiredAt(_clock());

  UserRole? get role => isSignedIn ? _session!.role : null;
  bool get isAdmin => role == UserRole.admin;
  bool get isStaff => role == UserRole.staff;

  bool get canViewSensorsTab => isAdmin;
  bool get canManageMaintenance => isAdmin;
  bool get canViewMaintenanceHistory => isAdmin;
  bool get canResetStaffPassword => isAdmin;

  /// Enforces role permissions in state/routing regardless of UI visibility.
  bool canAccessRoute(AppRoute route) {
    if (!isSignedIn) return false;
    return switch (_session!.role) {
      UserRole.admin =>
        route == AppRoute.liveMap ||
            route == AppRoute.sensors ||
            route == AppRoute.maintenance ||
            route == AppRoute.maintenanceHistory,
      UserRole.staff => route == AppRoute.liveMap, // Staff: Live Map only
    };
  }

  Future<void> init() async {
    var has = await _repo.hasAccounts();
    if (!has) has = await _createDefaultAccounts();
    if (!has) {
      _session = null;
      _status = AuthStatus.needsSetup;
      _safeNotify();
      return;
    }
    final loaded = await _repo.loadSession();
    if (loaded == null || loaded.isExpiredAt(_clock())) {
      await _repo.logout();
      _session = null;
      _status = AuthStatus.signedOut;
    } else {
      _session = loaded;
      _status = AuthStatus.signedIn;
      _scheduleExpiryCheck();
    }
    _safeNotify();
  }

  Future<void> setupAccounts({
    required String adminUsername,
    required String adminPassword,
    required String staffUsername,
    required String staffPassword,
  }) async {
    await _repo.setupAccounts(
      adminUsername: adminUsername,
      adminPassword: adminPassword,
      staffUsername: staffUsername,
      staffPassword: staffPassword,
    );
    _session = null;
    _status = AuthStatus.signedOut;
    _safeNotify();
  }

  /// Missing or damaged saved accounts: put the built-in ones (back). True when done.
  Future<bool> _createDefaultAccounts() async {
    final d = defaultAccounts;
    if (d == null) return false;
    try {
      await _repo.setupAccounts(
        adminUsername: d.adminUsername,
        adminPassword: d.adminPassword,
        staffUsername: d.staffUsername,
        staffPassword: d.staffPassword,
      );
      return true;
    } catch (_) {
      return _repo.hasAccounts();
    }
  }

  Future<AuthSession> login({required String username, required String password}) async {
    if (!await _repo.hasAccounts()) await _createDefaultAccounts();
    final s = await _repo.login(username: username, password: password);
    _session = s;
    _status = AuthStatus.signedIn;
    _scheduleExpiryCheck();
    _safeNotify();
    return s;
  }

  Future<void> logout() async {
    _expiryTimer?.cancel();
    _expiryTimer = null;
    await _repo.logout();
    _session = null;
    final has = await _repo.hasAccounts();
    _status = has ? AuthStatus.signedOut : AuthStatus.needsSetup;
    _safeNotify();
  }

  Future<void> changeOwnPassword({required String currentPassword, required String newPassword}) async {
    final s = _session;
    if (s == null || !isSignedIn) {
      throw const AuthException('You are not signed in.');
    }
    await _repo.changeOwnPassword(session: s, currentPassword: currentPassword, newPassword: newPassword);
  }

  Future<void> resetStaffPassword({required String currentAdminPassword, required String newStaffPassword}) async {
    final s = _session;
    if (s == null || !isSignedIn) {
      throw const AuthException('You are not signed in.');
    }
    await _repo.resetStaffPassword(
      session: s,
      currentAdminPassword: currentAdminPassword,
      newStaffPassword: newStaffPassword,
    );
  }

  Future<String?> staffUsername() => _repo.staffUsername();

  /// Checks whether the persisted session has expired.
  ///
  /// When [holdForActiveEvacuation] is true, expiry waits until the active
  /// evacuation screen clears so an alarm or route is never hidden.
  Future<bool> enforceExpiry({bool holdForActiveEvacuation = false}) async {
    final s = _session;
    if (s == null) return false;
    if (!s.isExpiredAt(_clock())) return false;
    if (holdForActiveEvacuation) return false;
    await logout();
    return true;
  }

  void _scheduleExpiryCheck() {
    _expiryTimer?.cancel();
    final s = _session;
    if (s == null) return;
    final remaining = s.expiresAt.difference(_clock());
    if (remaining <= Duration.zero) {
      _expiryTimer = Timer(Duration.zero, () => enforceExpiry());
      return;
    }
    // Cap timer duration to avoid 32-bit timer overflow on web/VM.
    const maxStep = Duration(hours: 1);
    final delay = remaining > maxStep ? maxStep : remaining;
    _expiryTimer = Timer(delay, () {
      if (_disposed) return;
      if (_session != null && _session!.isExpiredAt(_clock())) {
        enforceExpiry();
      } else {
        _scheduleExpiryCheck();
      }
    });
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _expiryTimer?.cancel();
    super.dispose();
  }
}

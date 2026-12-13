import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:evac_path_app/config/built_in_accounts.dart';
import 'package:evac_path_app/main.dart';
import 'package:evac_path_app/models/auth_models.dart';
import 'package:evac_path_app/screens/live_screen.dart';
import 'package:evac_path_app/screens/login_screen.dart';
import 'package:evac_path_app/screens/sensors_screen.dart';
import 'package:evac_path_app/services/auth_service.dart';
import 'package:evac_path_app/services/evac_source.dart';
import 'package:evac_path_app/state/auth_store.dart';
import 'package:evac_path_app/state/maintenance.dart';
import 'package:evac_path_app/widgets/floor_map.dart';
import 'package:evac_path_app/widgets/maintenance_ui.dart';

import 'support/fake_esp.dart';
import 'support/sample_health.dart';

class _TestClock {
  DateTime now;
  _TestClock(this.now);
  DateTime call() => now;
}

/// The pretend ESP32 the current test's app reads.
late FakeEsp _esp;

Future<void> _board(WidgetTester tester, EvacSource s, {SampleHealth? health, int? scene}) async {
  if (health != null) _esp.health = health;
  if (scene != null) _esp.scene = scene;
  await poll(tester, s);
}

Future<(AuthStore, EvacSource, MaintenanceStore)> _pumpWithAuth(
  WidgetTester tester, {
  required InMemorySecureStore store,
  required _TestClock clock,
  Size size = const Size(420, 900),
  double textScale = 1.0,
}) async {
  SharedPreferences.setMockInitialValues({});
  final repo = LocalAuthRepository(store: store, hasher: PasswordHasher(iterations: 100), clock: clock.call);
  final auth = AuthStore(repository: repo, clock: clock.call, defaultAccounts: builtInAccounts);
  _esp = FakeEsp();
  final source = _esp.source();
  final maintenance = MaintenanceStore(clock: clock.call);
  await tester.runAsync(() async {
    await auth.init();
    await source.init();
    await maintenance.init();
  });
  maintenance.attach(source);
  await tester.binding.setSurfaceSize(size);
  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(size: size, textScaler: TextScaler.linear(textScale)),
      child: EvacPathApp(auth: auth, source: source, alarm: testAlarm(source), maintenance: maintenance),
    ),
  );
  await tester.pump();
  return (auth, source, maintenance);
}

Future<void> _disposeApp(WidgetTester tester, AuthStore auth, EvacSource source) async {
  auth.dispose();
  source.dispose();
  await tester.binding.setSurfaceSize(null);
}

/// Secure storage that is not available (a browser page on plain http at a network address).
class _BrokenStore implements SecureKeyValueStore {
  @override
  Future<String?> read(String key) => Future.error(UnsupportedError('no WebCrypto'));
  @override
  Future<void> write(String key, String value) => Future.error(UnsupportedError('no WebCrypto'));
  @override
  Future<void> delete(String key) => Future.error(UnsupportedError('no WebCrypto'));
}

void main() {
  test('no secure storage (plain http on a network address): built-in accounts still work', () async {
    final fallback = InMemorySecureStore();
    AuthStore make() => AuthStore(
      repository: LocalAuthRepository(
        store: FallbackKeyValueStore(primary: _BrokenStore(), fallback: fallback),
        hasher: PasswordHasher(iterations: 100),
      ),
      defaultAccounts: builtInAccounts,
    );
    final auth = make();
    await auth.init();
    expect(auth.status, AuthStatus.signedOut);
    expect(fallback.data[LocalAuthRepository.accountsStorageKey]!.contains(builtInPassword), isFalse); // hashed
    final s = await auth.login(username: builtInAdminEmail, password: builtInPassword);
    expect(s.role, UserRole.admin);
    auth.dispose();
    final again = make(); // next page load: still signed in
    await again.init();
    expect(again.isSignedIn, isTrue);
    again.dispose();
  });

  test('built-in test accounts: created on first launch, no setup screen, right roles', () async {
    final store = InMemorySecureStore();
    AuthStore fresh() => AuthStore(
      repository: LocalAuthRepository(store: store, hasher: PasswordHasher(iterations: 100)),
      defaultAccounts: builtInAccounts,
    );
    final auth = fresh();
    await auth.init();
    expect(auth.status, AuthStatus.signedOut); // straight to Login
    expect(store.data[LocalAuthRepository.accountsStorageKey]!.contains(builtInPassword), isFalse); // hashed
    final admin = await auth.login(username: builtInAdminEmail, password: builtInPassword);
    expect(admin.role, UserRole.admin);
    await auth.logout();
    final staff = await auth.login(username: 'STAFF@gmail.com ', password: builtInPassword);
    expect(staff.role, UserRole.staff);
    await auth.logout();
    auth.dispose();

    // a changed password is kept: the built-in one is not put back on the next launch
    final again = fresh();
    await again.init();
    await again.login(username: builtInStaffEmail, password: builtInPassword);
    await again.changeOwnPassword(currentPassword: builtInPassword, newPassword: 'changed-pass-1');
    await again.logout();
    again.dispose();
    final third = fresh();
    await third.init();
    expect(() => third.login(username: builtInStaffEmail, password: builtInPassword), throwsA(isA<AuthException>()));
    third.dispose();
  });

  test('no plaintext password in stored account data, unique salts, and session persistence/expiry', () async {
    final store = InMemorySecureStore();
    final clock = _TestClock(DateTime(2026, 12, 13, 8, 0));
    final repo = LocalAuthRepository(store: store, hasher: PasswordHasher(iterations: 100), clock: clock.call);

    await repo.setupAccounts(
      adminUsername: 'chief_admin',
      adminPassword: 'AdminSecret!99',
      staffUsername: 'floor_staff',
      staffPassword: 'StaffSecret!88',
    );

    final rawAccounts = store.data[LocalAuthRepository.accountsStorageKey]!;
    expect(rawAccounts.contains('AdminSecret!99'), isFalse);
    expect(rawAccounts.contains('StaffSecret!88'), isFalse);
    expect(rawAccounts.contains('"salt"'), isTrue);
    expect(rawAccounts.contains('"hash"'), isTrue);
    expect(rawAccounts.contains('"iterations":100'), isTrue);

    final session = await repo.login(username: 'floor_staff', password: 'StaffSecret!88');
    expect(session.role, UserRole.staff);
    final rawSession = store.data[LocalAuthRepository.sessionStorageKey]!;
    expect(rawSession.contains('StaffSecret!88'), isFalse);

    // Session persists before 8-hour expiry.
    clock.now = clock.now.add(const Duration(hours: 7, minutes: 59));
    final reloaded = AuthStore(repository: repo, clock: clock.call);
    await reloaded.init();
    expect(reloaded.isSignedIn, isTrue);
    expect(reloaded.role, UserRole.staff);
    reloaded.dispose();

    // Session expires at 8 hours.
    clock.now = clock.now.add(const Duration(minutes: 2));
    final expired = AuthStore(repository: repo, clock: clock.call);
    await expired.init();
    expect(expired.isSignedIn, isFalse);
    expect(expired.status, AuthStatus.signedOut);
    expired.dispose();
  });

  test('wrong username or password returns generic error; Admin resets Staff password; Staff cannot reset', () async {
    final store = InMemorySecureStore();
    final clock = _TestClock(DateTime(2026, 12, 13, 8, 0));
    final auth = AuthStore(
      repository: LocalAuthRepository(store: store, hasher: PasswordHasher(iterations: 100), clock: clock.call),
      clock: clock.call,
    );
    await auth.setupAccounts(
      adminUsername: 'admin1',
      adminPassword: 'AdminPass1!',
      staffUsername: 'staff1',
      staffPassword: 'StaffPass1!',
    );

    await expectLater(
      auth.login(username: 'unknown_user', password: 'AdminPass1!'),
      throwsA(isA<AuthException>().having((e) => e.message, 'message', LocalAuthRepository.genericLoginError)),
    );
    await expectLater(
      auth.login(username: 'admin1', password: 'wrong'),
      throwsA(isA<AuthException>().having((e) => e.message, 'message', LocalAuthRepository.genericLoginError)),
    );

    // Staff cannot reset Admin or Staff passwords.
    await auth.login(username: 'staff1', password: 'StaffPass1!');
    await expectLater(
      auth.resetStaffPassword(currentAdminPassword: 'AdminPass1!', newStaffPassword: 'NewStaff2!'),
      throwsA(isA<AuthException>()),
    );
    await auth.logout();

    // Admin resets Staff password after verifying current Admin password.
    await auth.login(username: 'admin1', password: 'AdminPass1!');
    await expectLater(
      auth.resetStaffPassword(currentAdminPassword: 'wrong-admin-password', newStaffPassword: 'NewStaff2!'),
      throwsA(isA<AuthException>()),
    );
    await auth.resetStaffPassword(currentAdminPassword: 'AdminPass1!', newStaffPassword: 'NewStaff2!');
    await auth.logout();

    await expectLater(
      auth.login(username: 'staff1', password: 'StaffPass1!'),
      throwsA(isA<AuthException>().having((e) => e.message, 'message', LocalAuthRepository.genericLoginError)),
    );
    final staffSession = await auth.login(username: 'staff1', password: 'NewStaff2!');
    expect(staffSession.role, UserRole.staff);
    auth.dispose();
  });

  testWidgets('first launch opens Login (never a setup page) -> generic error -> Admin 2-tab shell -> logout', (
    tester,
  ) async {
    final store = InMemorySecureStore();
    final clock = _TestClock(DateTime(2026, 12, 13, 9, 0));
    final (auth, source, _) = await _pumpWithAuth(tester, store: store, clock: clock);

    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.text('Set up accounts'), findsNothing);
    expect(find.text('Create accounts'), findsNothing);

    // Signed-out route protection.
    for (final path in ['/live', '/sensors', '/maintenance', '/maintenance-history']) {
      Navigator.of(tester.element(find.byType(LoginScreen))).pushNamed(path);
      await tester.pumpAndSettle();
      expect(find.byType(LoginScreen), findsOneWidget, reason: 'signed-out user must stay on Login for $path');
      expect(find.byType(HomeShell), findsNothing);
    }

    Navigator.of(tester.element(find.byType(LoginScreen).first)).popUntil((r) => r.isFirst);
    await tester.pumpAndSettle();

    // Wrong password shows generic error.
    await tester.enterText(find.byType(TextFormField).at(0), builtInAdminEmail);
    await tester.enterText(find.byType(TextFormField).at(1), 'WrongPassword');
    await tester.tap(find.descendant(of: find.byType(FilledButton), matching: find.text('Log in')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pumpAndSettle();
    expect(find.text(LocalAuthRepository.genericLoginError), findsOneWidget);

    // Valid Admin login opens ONLY Live Map and Sensors.
    await tester.enterText(find.byType(TextFormField).at(1), builtInPassword);
    await tester.tap(find.descendant(of: find.byType(FilledButton), matching: find.text('Log in')));
    for (var i = 0; i < 10 && find.byType(HomeShell).evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(HomeShell), findsOneWidget);
    final adminTabs = tester
        .widgetList<NavigationDestination>(find.byType(NavigationDestination))
        .map((d) => d.label)
        .toList();
    expect(adminTabs, ['Live Map', 'Sensors']);
    expect(find.text('Drill'), findsNothing);
    expect(find.text('Learn'), findsNothing);
    expect(find.text('Profile'), findsNothing);

    // Admin header account menu exposes username, role, settings, passwords, and Log out.
    await tester.tap(find.byTooltip('Account menu'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(builtInAdminEmail), findsOneWidget);
    expect(find.text('Role: Admin'), findsOneWidget);
    expect(find.text('ESP32 connection'), findsOneWidget);
    expect(find.textContaining('Demo'), findsNothing);
    expect(find.text('Change password'), findsOneWidget);
    expect(find.text('Reset Staff password'), findsOneWidget);
    await tester.tap(find.text('Log out'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pumpAndSettle();

    expect(find.byType(LoginScreen), findsOneWidget);
    await _disposeApp(tester, auth, source);
  });

  testWidgets('Staff login opens only the Live Map, blocks Sensors/maintenance routes, enforces session expiry', (
    tester,
  ) async {
    final store = InMemorySecureStore();
    final clock = _TestClock(DateTime(2026, 12, 13, 9, 0));
    final (auth, source, maintenance) = await _pumpWithAuth(tester, store: store, clock: clock);

    await tester.runAsync(() => auth.login(username: builtInStaffEmail, password: builtInPassword));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // Staff: Live Map only - no tab bar, no Sensors, no other screens.
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.byType(NavigationRail), findsNothing);
    expect(find.byType(LiveScreen), findsOneWidget);
    for (final gone in ['Sensors', 'Drill', 'Learn', 'Profile']) {
      expect(find.text(gone), findsNothing);
    }
    for (final path in ['/drill', '/learn', '/profile']) {
      expect(AppRoute.fromPath(path), isNull, reason: '$path no longer exists');
    }

    // Staff cannot access Sensors or Maintenance routes via Navigator or helpers.
    for (final path in ['/sensors', '/maintenance', '/maintenance-history']) {
      Navigator.of(tester.element(find.byType(HomeShell).last)).pushNamed(path);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(SensorsScreen), findsNothing, reason: 'Staff must not reach $path');
      expect(find.byType(MaintenanceScreen), findsNothing, reason: 'Staff must not reach $path');
      expect(find.byType(MaintenanceHistoryScreen), findsNothing, reason: 'Staff must not reach $path');
    }
    Navigator.of(tester.element(find.byType(HomeShell).last)).popUntil((r) => r.isFirst);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    final staffCtx = tester.element(find.byType(HomeShell));
    await openHistory(staffCtx);
    await tester.pump();
    expect(find.byType(MaintenanceHistoryScreen), findsNothing);
    await showSensorDetailSheet(staffCtx, 'V6');
    await tester.pump();
    expect(find.text('Start maintenance'), findsNothing);

    // Staff on Live Map gets read-only sensor preview ("Contact Admin for repair.") without maintenance buttons.
    await _board(tester, source, health: SampleHealth.v6Broken);
    await tester.tap(find.bySemanticsLabel(RegExp(r'^V6, West link sensor: Broken')));
    await tester.pump();
    expect(find.textContaining('V6 · West link sensor'), findsOneWidget);
    expect(find.text('Contact Admin for repair.'), findsOneWidget);
    expect(find.text('Start maintenance'), findsNothing);

    // Staff account menu: username, Staff role, Change password, Log out - no ESP32 settings, no maintenance.
    await tester.tap(find.byTooltip('Account menu'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(builtInStaffEmail), findsOneWidget);
    expect(find.text('Role: Staff'), findsOneWidget);
    expect(find.text('Change password'), findsOneWidget);
    expect(find.text('Log out'), findsOneWidget);
    expect(find.text('ESP32 connection'), findsNothing);
    expect(find.text('Reset Staff password'), findsNothing);
    await tester.tapAt(const Offset(5, 5)); // close the menu
    await tester.pump(const Duration(milliseconds: 300));

    // Active evacuation instruction is not hidden when session expires mid-hazard.
    await _board(tester, source, scene: 5);
    clock.now = clock.now.add(const Duration(hours: 9));
    await tester.runAsync(() => auth.enforceExpiry(holdForActiveEvacuation: source.status.haz));
    await tester.pump();
    expect(find.text('EVACUATE'), findsOneWidget);

    // Once hazard clears, expired session returns to Login.
    await tester.tap(find.text('View live map'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await _board(tester, source, scene: 0);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);

    // Unused maintenance store reference check.
    expect(maintenance.activeCount, 0);
    await _disposeApp(tester, auth, source);
  });

  for (final (label, size, scale) in [
    ('phone 360x800 2x text', const Size(360, 800), 2.0),
    ('desktop 1280x800', const Size(1280, 800), 1.0),
  ]) {
    testWidgets('no layout overflow on Login, Admin shell, and Staff shell ($label)', (tester) async {
      final store = InMemorySecureStore();
      final clock = _TestClock(DateTime(2026, 12, 13, 10, 0));
      final (auth, source, _) = await _pumpWithAuth(tester, store: store, clock: clock, size: size, textScale: scale);

      // Login screen
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Admin shell
      await tester.runAsync(() => auth.login(username: builtInAdminEmail, password: builtInPassword));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(HomeShell), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Staff shell: Live Map only, calm and during a hazard (alarm bar + alert)
      await tester.runAsync(() => auth.login(username: builtInStaffEmail, password: builtInPassword));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(HomeShell), findsOneWidget);
      expect(find.byType(FloorMap), findsWidgets);
      expect(tester.takeException(), isNull, reason: 'overflow on Staff Live Map ($label)');
      await _board(tester, source, scene: 5);
      expect(find.text('Silence'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'overflow on Staff alarm ($label)');

      await _disposeApp(tester, auth, source);
    });
  }
}

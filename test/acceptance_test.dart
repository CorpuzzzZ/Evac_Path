// Acceptance checks: the 8 test situations, safety rules, whole-app consistency
// and edge states. The app only displays the ESP32, so every situation here is
// made by a pretend ESP32 (support/fake_esp.dart) - simulated test data.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:evac_path_app/logic/health_view.dart';
import 'package:evac_path_app/main.dart';
import 'package:evac_path_app/models/auth_models.dart';
import 'package:evac_path_app/models/evac_models.dart';
import 'package:evac_path_app/models/sensor_health.dart';
import 'package:evac_path_app/services/auth_service.dart';
import 'package:evac_path_app/services/evac_source.dart';
import 'package:evac_path_app/state/auth_store.dart';
import 'package:evac_path_app/state/maintenance.dart';
import 'package:evac_path_app/theme.dart';
import 'package:evac_path_app/widgets/maintenance_ui.dart';
import 'package:evac_path_app/widgets/sensor_panels.dart';

import 'support/fake_esp.dart';
import 'support/sample_health.dart';

Finder banner(String t) => find.descendant(of: find.byType(LiveStatusBanner), matching: find.text(t));

class App {
  final AuthStore auth;
  final FakeEsp esp;
  final EvacSource source;
  final MaintenanceStore store;
  App(this.auth, this.esp, this.source, this.store);
  HealthView get hv => HealthView(source.health);
}

Future<App> pumpApp(
  WidgetTester tester, {
  UserRole role = UserRole.admin,
  Size size = const Size(390, 3200),
  double textScale = 1,
  DateTime Function()? clock,
}) async {
  SharedPreferences.setMockInitialValues({});
  final auth = AuthStore(
    repository: LocalAuthRepository(store: InMemorySecureStore(), hasher: PasswordHasher(iterations: 100)),
  );
  final esp = FakeEsp();
  final app = App(auth, esp, esp.source(), MaintenanceStore(clock: clock));
  await tester.runAsync(() async {
    await auth.setupAccounts(
      adminUsername: 'admin',
      adminPassword: 'admin-password',
      staffUsername: 'staff',
      staffPassword: 'staff-password',
    );
    await auth.login(
      username: role == UserRole.admin ? 'admin' : 'staff',
      password: role == UserRole.admin ? 'admin-password' : 'staff-password',
    );
    await app.source.init();
    await app.store.init();
  });
  app.store.attach(app.source);
  await tester.binding.setSurfaceSize(size);
  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(size: size, textScaler: TextScaler.linear(textScale)),
      child: EvacPathApp(
        key: ObjectKey(app.auth),
        auth: app.auth,
        source: app.source,
        alarm: testAlarm(app.source),
        maintenance: app.store,
      ),
    ),
  );
  await tester.pump();
  return app;
}

Future<void> finish(WidgetTester tester, App app) async {
  app.auth.dispose();
  app.source.dispose();
  await tester.binding.setSurfaceSize(null);
}

/// Test situation [n] (1-8), the same 8 as esp32-gas/fake_esp32.py: the pretend
/// board answers with it. Situation 8 also opens V6's maintenance page (Admin).
Future<void> scenario(WidgetTester tester, App app, int n) async {
  final (scene, health, lost) = switch (n) {
    1 => (0, SampleHealth.allHealthy, false),
    2 => (0, SampleHealth.v6Broken, false),
    3 => (5, SampleHealth.v6Broken, false), // blockage in the lower hallway, away from V6
    4 => (0, SampleHealth.t2Intermittent, false),
    5 => (0, SampleHealth.mq2Suspicious, false),
    6 => (0, SampleHealth.tcaOffline, false),
    7 => (0, SampleHealth.v6Broken, true), // last known: V6 broken
    _ => (0, SampleHealth.v6Broken, false),
  };
  await boardSays(tester, app.esp, app.source, health, scene: scene, lost: lost);
  if (n == 8 && app.auth.canManageMaintenance) {
    final t = MaintTarget.of(app.source.health, 'V6');
    if (t != null) openMaintenance(tester.element(find.byType(Scaffold).first), t);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }
}

Future<void> dismissAlarm(WidgetTester tester) async {
  final b = find.text('View live map');
  if (b.evaluate().isEmpty) return;
  await tester.ensureVisible(b);
  await tester.tap(b);
  await tester.pump(const Duration(milliseconds: 500));
}

Future<void> openSensors(WidgetTester tester) async {
  final navBar = find.byType(NavigationBar);
  final navTarget = navBar.evaluate().isNotEmpty
      ? find.descendant(of: navBar, matching: find.text('Sensors'))
      : find.descendant(of: find.byType(NavigationRail), matching: find.text('Sensors'));
  await tester.ensureVisible(navTarget);
  await tester.pump();
  await tester.tap(navTarget);
  await tester.pump(const Duration(milliseconds: 400));
}

/// Every piece of text on screen.
List<String> allText(WidgetTester tester) => [
  for (final e in find.byType(RichText).evaluate()) (e.widget as RichText).text.toPlainText(),
];

final banned = RegExp(
  r'\b(xp|levels?|points|achievements?|badges?|streaks?|leaderboards?|rankings?|ranks?|confetti|rewards?|'
  r'stars?|bonus(es)?|missions?|score[sd]?|players?|timer|countdown|unlocked?|trophy|trophies|medals?)\b',
  caseSensitive: false,
);

void main() {
  // ------------------------------------------------------------ B. consistency
  testWidgets('Staff has the Live Map only; Admin has Live Map and Sensors', (tester) async {
    final staff = await pumpApp(tester, role: UserRole.staff);
    expect(find.byType(NavigationDestination), findsNothing);
    expect(find.text('Live Map'), findsWidgets);
    expect(find.text('Sensors'), findsNothing);
    await finish(tester, staff);
    final admin = await pumpApp(tester, role: UserRole.admin);
    final labels = tester.widgetList<NavigationDestination>(find.byType(NavigationDestination)).map((d) => d.label);
    expect(labels, ['Live Map', 'Sensors']);
    await finish(tester, admin);
  });

  testWidgets('no game words and no simulation controls (Admin Live Map + Sensors, Staff Live Map)', (tester) async {
    final adminApp = await pumpApp(tester, role: UserRole.admin);
    await scenario(tester, adminApp, 2);
    final seen = <String>[...allText(tester)];
    await openSensors(tester);
    seen.addAll(allText(tester));
    await finish(tester, adminApp);

    final staffApp = await pumpApp(tester, role: UserRole.staff);
    await scenario(tester, staffApp, 2);
    await scenario(tester, staffApp, 3);
    await dismissAlarm(tester);
    seen.addAll(allText(tester));
    final hits = seen.where(banned.hasMatch).toList();
    expect(hits, isEmpty, reason: 'game wording found: $hits');
    final sim = seen.where(
      RegExp(r'\b(demo|simulat\w*|scenario|tap where you are|your route)\b', caseSensitive: false).hasMatch,
    );
    expect(sim, isEmpty, reason: 'the web only displays the ESP32: $sim');
    await finish(tester, staffApp);
  });

  test('green is reserved for confirmed safe / healthy; training uses its own colour', () {
    expect(EvacColors.done, isNot(EvacColors.go));
    expect(statusColor(HealthStatus.healthy), EvacColors.go);
    for (final s in [HealthStatus.warning, HealthStatus.broken, HealthStatus.unknown]) {
      expect(statusColor(s), isNot(EvacColors.go));
    }
  });

  // ------------------------------------------------------------ A + C. scenarios
  testWidgets('1 · all healthy: All clear, 16 of 16', (tester) async {
    final app = await pumpApp(tester);
    await scenario(tester, app, 1);
    expect(banner('All clear'), findsOneWidget);
    expect(banner('16 of 16 sensors online'), findsOneWidget);
    expect(app.hv.unverifiedAreas, isEmpty);
    await finish(tester, app);
  });

  testWidgets('2 · V6 is findable from banner, Sensors count, map marker and card; never unqualified All clear', (
    tester,
  ) async {
    final app = await pumpApp(tester);
    await scenario(tester, app, 2);
    expect(banner('All clear'), findsNothing);
    expect(banner('Monitoring incomplete · 1 sensor needs maintenance'), findsOneWidget); // banner
    expect(find.bySemanticsLabel(RegExp(r'Sensors, 1 needs attention')), findsOneWidget); // count
    expect(find.bySemanticsLabel(RegExp(r'^V6, West link sensor: Broken')), findsOneWidget); // marker
    // west end link is unverified (hatched), so it is never drawn as confirmed green
    expect(app.hv.unverifiedAreas.keys, contains('west_link'));
    expect(app.hv.unverifiedAreas['west_link'], ['V6']);
    await openSensors(tester);
    final card = find.ancestor(of: find.text('West link sensor'), matching: find.byType(SensorCard)); // card
    expect(card, findsOneWidget);
    expect(find.descendant(of: card, matching: find.text('Broken')), findsOneWidget);
    await finish(tester, app);
  });

  testWidgets('3 · hazard + V6 broken: Evacuate and the LED instruction come first, fault second', (tester) async {
    final app = await pumpApp(tester);
    await scenario(tester, app, 3);
    await dismissAlarm(tester);
    final evac = banner('Evacuate');
    final route = banner('Follow the green LED arrows to the nearest open exit');
    final fault = banner('Monitoring incomplete · 1 sensor needs maintenance');
    expect(evac, findsOneWidget);
    expect(route, findsOneWidget);
    expect(fault, findsOneWidget);
    expect(tester.getTopLeft(evac).dy, lessThan(tester.getTopLeft(route).dy));
    expect(tester.getTopLeft(route).dy, lessThan(tester.getTopLeft(fault).dy));
    // the west end cannot be confirmed: hatched, its exits marked unverified
    expect(app.hv.unverifiedAreas.keys, contains('west_link'));
    await finish(tester, app);
  });

  testWidgets('4 · T2 intermittent is a warning, monitoring incomplete', (tester) async {
    final app = await pumpApp(tester);
    await scenario(tester, app, 4);
    expect(app.hv.snap.sensor('T2')!.status, HealthStatus.warning);
    expect(app.hv.snap.summary.broken, 0);
    expect(banner('All clear'), findsNothing);
    expect(banner('No hazard detected'), findsOneWidget);
    await finish(tester, app);
  });

  testWidgets('5 · MQ2 suspicious data is Warning · Check sensor, not proven Broken', (tester) async {
    final app = await pumpApp(tester);
    await scenario(tester, app, 5);
    final mq = app.hv.snap.sensor('MQ2')!;
    expect(mq.status, HealthStatus.warning);
    expect(mq.lastKnown.message, startsWith('Check sensor'));
    expect(app.hv.snap.summary.broken, 0);
    expect(banner('All clear'), findsNothing);
    await openSensors(tester);
    final card = find.ancestor(of: find.text('Lower smoke sensor'), matching: find.byType(SensorCard));
    expect(find.descendant(of: card, matching: find.text('Warning')), findsOneWidget);
    expect(find.descendant(of: card, matching: find.text('Broken')), findsNothing);
    await finish(tester, app);
  });

  testWidgets('6 · TCA offline is ONE device fault, not seven broken sensors', (tester) async {
    final app = await pumpApp(tester);
    await scenario(tester, app, 6);
    final hv = app.hv;
    expect(hv.faultyDevices.map((d) => d.id), ['TCA']);
    expect(hv.snap.summary.broken, 0);
    expect(hv.snap.summary.unknown, 7);
    expect(hv.attentionCount, 1);
    expect(banner('Monitoring incomplete · TCA multiplexer broken · 7 sensors not verified'), findsOneWidget);
    await openSensors(tester);
    expect(find.text('System devices'), findsOneWidget);
    expect(find.text('1 broken · 0 warnings · 0 unknown'), findsNothing);
    await finish(tester, app);
  });

  testWidgets('7 · connection lost: every current state Unknown, data age shown', (tester) async {
    final app = await pumpApp(tester);
    await scenario(tester, app, 7);
    final snap = app.source.health;
    expect(snap.sensors.every((s) => s.status == HealthStatus.unknown), isTrue);
    expect(snap.sensor('V6')!.lastKnown.status, HealthStatus.broken); // last known kept
    expect(banner('Connection lost'), findsOneWidget);
    expect(banner('Sensor status is unknown'), findsOneWidget);
    expect(
      find.descendant(of: find.byType(LiveStatusBanner), matching: find.textContaining('Last successful update')),
      findsOneWidget,
    );
    expect(app.hv.allUnverified, isTrue);
    await finish(tester, app);
  });

  testWidgets('8 · repair check: verification fails while broken, passes after the board reports V6 healthy', (
    tester,
  ) async {
    var now = DateTime(2026, 12, 12, 9);
    final app = await pumpApp(tester, clock: () => now);
    await scenario(tester, app, 8);
    expect(find.text('Maintenance · V6'), findsOneWidget);
    final a = app.store.activeFor('V6')!;
    // one simulated second: a fresh answer from the board
    Future<void> tick([int n = 1]) async {
      for (var i = 0; i < n; i++) {
        now = now.add(const Duration(seconds: 1));
        app.store.onUpdate(app.source.health, haz: false, fresh: true, at: now);
        await tester.pump(const Duration(seconds: 1));
      }
    }

    app.store.readyToVerify(a);
    app.store.startVerify('V6', activity: a);
    await tick(13);
    expect(a.attempts.last.result, VerifyResult.failed);
    expect(a.state, ActivityState.inProgress);
    await tester.pump();
    expect(find.text('V6 is still not healthy'), findsOneWidget);

    // V6 repaired on the model: the board re-checks it (unknown ~4 s), then reports it healthy
    app.esp.health = SampleHealth.v6Reconnecting;
    await poll(tester, app.source);
    app.store.readyToVerify(a);
    app.store.startVerify('V6', activity: a);
    await tick(3);
    expect(app.source.health.sensor('V6')!.status, HealthStatus.unknown); // re-checking
    expect(a.active, isTrue);
    await tick();
    app.esp.health = SampleHealth.allHealthy;
    await poll(tester, app.source);
    await tick(7);
    expect(a.active, isTrue, reason: 'not yet 10 s of healthy data');
    await tick(4);
    expect(a.state, ActivityState.resolved);
    await tester.pump();
    expect(find.text('V6 repaired and verified'), findsWidgets);
    await finish(tester, app);
  });

  // ------------------------------------------------------------ C. maintenance safety
  group('maintenance cannot resolve without stable healthy fresh data', () {
    final t0 = DateTime(2026, 12, 12, 10);
    HealthSnapshot snap(SampleHealth h, {LinkState link = LinkState.connected}) => HealthSnapshot.merge(
      catalog: kSensorCatalog,
      deviceCatalog: kDeviceCatalog,
      report: sampleHealthReport(h),
      link: link,
    );
    Future<(MaintenanceStore, MaintenanceActivity)> setup(String id, String type) async {
      SharedPreferences.setMockInitialValues({});
      var now = t0;
      final s = MaintenanceStore(clock: () => now);
      await s.init();
      final a = s.startOrContinue(targetId: id, targetKind: 'sensor', targetType: type, targetName: id, user: 'U');
      s.readyToVerify(a);
      s.startVerify(id, activity: a);
      return (s, a);
    }

    for (final (name, id, type, h, link) in [
      ('broken', 'V6', 'vl53l0x', SampleHealth.v6Broken, LinkState.connected),
      ('warning (MQ2)', 'MQ2', 'mq2', SampleHealth.mq2Suspicious, LinkState.connected),
      ('warning (T2)', 'T2', 'ds18b20', SampleHealth.t2Intermittent, LinkState.connected),
      ('unknown (re-checking)', 'V6', 'vl53l0x', SampleHealth.v6Reconnecting, LinkState.connected),
      ('unknown (TCA offline)', 'V6', 'vl53l0x', SampleHealth.tcaOffline, LinkState.connected),
      ('disconnected', 'V6', 'vl53l0x', SampleHealth.allHealthy, LinkState.connectionLost),
      ('old firmware (no health)', 'V6', 'vl53l0x', SampleHealth.oldFirmware, LinkState.connected),
    ]) {
      test(name, () async {
        final (s, a) = await setup(id, type);
        for (var i = 1; i <= 120 && s.verify!.running; i++) {
          s.onUpdate(
            snap(h, link: link),
            haz: false,
            fresh: true,
            at: t0.add(Duration(seconds: i)),
          );
        }
        expect(a.active, isTrue);
        expect(a.resolvedAt, isNull);
        expect(a.attempts.single.result, isNot(VerifyResult.verified));
      });
    }

    test('stable healthy fresh data for 10 s resolves', () async {
      final (s, a) = await setup('V6', 'vl53l0x');
      for (var i = 1; i <= 11; i++) {
        s.onUpdate(snap(SampleHealth.allHealthy), haz: false, fresh: true, at: t0.add(Duration(seconds: i)));
      }
      expect(a.state, ActivityState.resolved);
    });
  });

  // ------------------------------------------------------------ B. edge states
  test('malformed /status and /layout never throw; they are rejected', () {
    for (final bad in ['not json', '', '[1,2]', '{"haz": "yes"}', '{"span": {"upper": [1]}}', 'null']) {
      expect(EvacSource.parseStatus(bad), isNull, reason: bad);
    }
    for (final bad in ['{}', '[]', 'x', '[[1, "a"]]']) {
      expect(EvacSource.parseLayout(bad), isNull, reason: bad);
    }
    // damaged health parts are tolerated: bad entries skipped, nothing assumed healthy
    final s = EvacSource.parseStatus(
      '{"haz": false, "system": {"monitoringComplete": "yes"}, "sensors": [{"id": 5}, "x", {"id": "V6"}]}',
    )!;
    final snap = HealthSnapshot.merge(
      catalog: kSensorCatalog,
      deviceCatalog: kDeviceCatalog,
      report: s.health,
      link: LinkState.connected,
    );
    expect(snap.monitoringComplete, isFalse);
    expect(snap.sensor('V6')!.status, HealthStatus.unknown);
    expect(snap.summary.healthy, 0);
  });

  testWidgets('old firmware (no health fields): no hazard, but never an unqualified All clear', (tester) async {
    final app = await pumpApp(tester);
    await boardSays(tester, app.esp, app.source, SampleHealth.oldFirmware);
    expect(banner('All clear'), findsNothing);
    expect(banner('Monitoring incomplete · Sensor status not reported by the ESP32'), findsOneWidget);
    await finish(tester, app);
  });

  testWidgets('nothing received yet (loading): "Connecting…" and unknown status', (tester) async {
    final snap = HealthSnapshot.merge(
      catalog: kSensorCatalog,
      deviceCatalog: kDeviceCatalog,
      report: HealthReport.none,
      link: LinkState.unknown,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LiveStatusBanner(status: EvacStatus.allClear, health: HealthView(snap), secondsSinceUpdate: -1),
        ),
      ),
    );
    expect(find.text('Connecting…'), findsOneWidget);
    expect(find.text('No data received yet'), findsOneWidget);
    expect(find.text('All clear'), findsNothing);
  });

  // ------------------------------------------------------------ D. responsive / a11y
  for (final (name, size, scale) in [
    ('phone portrait 360x800 at 2x text', const Size(360, 800), 2.0),
    ('phone landscape 800x360', const Size(800, 360), 1.0),
    ('tablet 768x1024 at 1.3x text', const Size(768, 1024), 1.3),
    ('desktop 1280x800', const Size(1280, 800), 1.0),
  ]) {
    testWidgets('no overflow in every scenario: $name', (tester) async {
      final app = await pumpApp(tester, size: size, textScale: scale);
      for (var n = 1; n <= 7; n++) {
        await scenario(tester, app, n);
        await dismissAlarm(tester);
        final e = tester.takeException();
        expect(e, isNull, reason: 'scenario $n: ${e is FlutterError ? e.toStringDeep() : e}');
      }
      await openSensors(tester);
      final e = tester.takeException();
      expect(e, isNull, reason: 'Sensors mode: ${e is FlutterError ? e.toStringDeep() : e}');
      await finish(tester, app);
    });
  }

  testWidgets('tap targets and labels: Live Map in Sensors mode meets the 48 px and label guidelines', (tester) async {
    final handle = tester.ensureSemantics();
    final app = await pumpApp(tester, role: UserRole.admin, size: const Size(390, 3200));
    await scenario(tester, app, 2);
    await openSensors(tester);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Live Map')));
    await tester.pump(const Duration(milliseconds: 400));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    handle.dispose();
    await finish(tester, app);
  });

  testWidgets('tap targets and contrast on the Staff Live Map, the alarm bar and the V6 maintenance page', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final staffApp = await pumpApp(tester, role: UserRole.staff, size: const Size(390, 3200));
    await scenario(tester, staffApp, 2);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    await scenario(tester, staffApp, 3);
    await dismissAlarm(tester);
    expect(find.text('Silence'), findsOneWidget);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    await finish(tester, staffApp);

    final adminApp = await pumpApp(tester, role: UserRole.admin, size: const Size(390, 3200));
    await scenario(tester, adminApp, 8); // opens the V6 maintenance page
    expect(find.text('Maintenance · V6'), findsOneWidget);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    handle.dispose();
    await finish(tester, adminApp);
  });
}

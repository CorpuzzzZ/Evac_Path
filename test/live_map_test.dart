// Live Map: Evacuation / Sensors modes and the health status banner (Prompt 3).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:evac_path_app/main.dart';
import 'package:evac_path_app/services/auth_service.dart';
import 'package:evac_path_app/services/evac_source.dart';
import 'package:evac_path_app/state/auth_store.dart';
import 'package:evac_path_app/state/maintenance.dart';
import 'package:evac_path_app/widgets/floor_map.dart';
import 'package:evac_path_app/widgets/sensor_panels.dart';

import 'support/fake_esp.dart';
import 'support/sample_health.dart';

/// Text inside the status banner only (other panels use some of the same words).
Finder banner(String t) => find.descendant(of: find.byType(LiveStatusBanner), matching: find.text(t));

Future<(AuthStore, EvacSource)> pumpApp(
  WidgetTester tester, {
  Size size = const Size(390, 3200),
  double textScale = 1,
}) async {
  SharedPreferences.setMockInitialValues({});
  final auth = AuthStore(
    repository: LocalAuthRepository(store: InMemorySecureStore(), hasher: PasswordHasher(iterations: 100)),
  );
  esp = FakeEsp();
  final source = esp.source();
  await tester.runAsync(() async {
    await auth.setupAccounts(
      adminUsername: 'admin',
      adminPassword: 'admin-password',
      staffUsername: 'staff',
      staffPassword: 'staff-password',
    );
    await auth.login(username: 'admin', password: 'admin-password');
    await source.init();
  });
  await tester.binding.setSurfaceSize(size);
  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(size: size, textScaler: TextScaler.linear(textScale)),
      child: EvacPathApp(auth: auth, source: source, alarm: testAlarm(source), maintenance: MaintenanceStore()),
    ),
  );
  await tester.pump();
  return (auth, source);
}

Future<void> done(WidgetTester tester, (AuthStore, EvacSource) ctx) async {
  ctx.$1.dispose();
  ctx.$2.dispose();
  await tester.binding.setSurfaceSize(null);
}

/// The pretend ESP32 the current test's app reads.
late FakeEsp esp;

Future<void> state(WidgetTester tester, EvacSource s, SampleHealth h, {int scene = 0, bool lost = false}) =>
    boardSays(tester, esp, s, h, scene: scene, lost: lost);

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

void main() {
  testWidgets('1 · all 16 healthy: "All clear", 16 of 16 online, no count indicator', (tester) async {
    final app = await pumpApp(tester);
    final s = app.$2;
    await state(tester, s, SampleHealth.allHealthy);
    expect(banner('All clear'), findsOneWidget);
    expect(banner('16 of 16 sensors online'), findsOneWidget);
    expect(find.text('Live Map'), findsWidgets);
    expect(find.text('Sensors'), findsOneWidget);
    await openSensors(tester);
    expect(find.text('16 of 16 online'), findsOneWidget);
    expect(find.text('0 broken · 0 warnings · 0 unknown'), findsOneWidget);
    expect(find.text('Nothing needs attention.'), findsOneWidget);
    for (final g in ['Distance (11)', 'Smoke (2)', 'Temperature (2)', 'Movement (1)']) {
      expect(find.text(g), findsOneWidget);
    }
    await done(tester, app);
  });

  testWidgets('2 · V6 broken, no hazard: never an unqualified All clear', (tester) async {
    final app = await pumpApp(tester);
    final s = app.$2;
    await state(tester, s, SampleHealth.v6Broken);
    expect(banner('All clear'), findsNothing);
    expect(banner('No hazard detected'), findsOneWidget);
    expect(banner('Monitoring incomplete · 1 sensor needs maintenance'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'Sensors, 1 needs attention')), findsOneWidget);
    // fault marker is on the map in Evacuation mode, with words for screen readers
    expect(find.bySemanticsLabel(RegExp(r'^V6, West link sensor: Broken')), findsOneWidget);

    await openSensors(tester);
    expect(find.text('15 of 16 online'), findsOneWidget);
    expect(find.text('1 broken · 0 warnings · 0 unknown'), findsOneWidget);
    expect(find.text('West end link cannot be verified'), findsOneWidget);
    expect(find.text('Locate'), findsOneWidget);
    expect(find.text('Start maintenance'), findsOneWidget);
    await tester.tap(find.text('Start maintenance'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Maintenance · V6'), findsOneWidget); // the guided checklist (Prompt 4)
    expect(find.textContaining('Confirm there is no active emergency'), findsOneWidget);
    await tester.pageBack();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await done(tester, app);
  });

  testWidgets('3 · V6 broken during a blockage: Evacuate first, fault second; hazard returns to Evacuation', (
    tester,
  ) async {
    final app = await pumpApp(tester);
    final s = app.$2;
    await state(tester, s, SampleHealth.v6Broken);
    await openSensors(tester);
    expect(find.byType(SensorHealthCard), findsOneWidget);
    await state(tester, s, SampleHealth.v6Broken, scene: 5); // object near the east end of the lower hall
    expect(find.byType(SensorHealthCard), findsNothing, reason: 'a new hazard switches back to Evacuation');
    expect(find.text('Evacuate'), findsWidgets);
    expect(find.text('Follow the green LED arrows to the nearest open exit'), findsOneWidget);
    expect(banner('Monitoring incomplete · 1 sensor needs maintenance'), findsOneWidget);
    await done(tester, app);
  });

  testWidgets('4 · connection lost: unknown status and the age of the last update', (tester) async {
    final app = await pumpApp(tester);
    final s = app.$2;
    await state(tester, s, SampleHealth.v6Broken, lost: true);
    expect(banner('Connection lost'), findsOneWidget);
    expect(banner('Sensor status is unknown'), findsOneWidget);
    expect(find.textContaining('Last successful update'), findsOneWidget);
    expect(banner('All clear'), findsNothing);
    await openSensors(tester);
    expect(find.text('Status unknown'), findsOneWidget);
    expect(find.text('Unknown · last known broken'), findsOneWidget);
    await done(tester, app);
  });

  testWidgets('hazard, then the all clear with the link down: no crash, banner updates', (tester) async {
    final app = await pumpApp(tester);
    final s = app.$2;
    await state(tester, s, SampleHealth.v6Broken, scene: 5);
    await tester.tap(find.text('View live map'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tapAt(tester.getCenter(find.byType(FloorMap)) + const Offset(-60, 30));
    await tester.pump();
    expect(find.text('Follow the LEDs'), findsOneWidget);
    expect(find.text('Your route'), findsNothing); // no route worked out by the app
    await state(tester, s, SampleHealth.allHealthy, lost: true); // all clear + connection lost
    expect(tester.takeException(), isNull);
    expect(banner('Connection lost'), findsOneWidget);
    await state(tester, s, SampleHealth.allHealthy);
    expect(banner('All clear'), findsOneWidget);
    await done(tester, app);
  });

  testWidgets('Sensors mode survives the phone <-> desktop layout switch', (tester) async {
    final app = await pumpApp(tester);
    await openSensors(tester);
    expect(find.byType(SensorHealthCard), findsOneWidget);
    await tester.binding.setSurfaceSize(const Size(1400, 3200));
    await tester.pump();
    expect(find.byType(SensorHealthCard), findsOneWidget);
    await done(tester, app);
  });

  testWidgets('TCA offline: one system-device fault, its sensors unknown, not counted as broken', (tester) async {
    final app = await pumpApp(tester);
    final s = app.$2;
    await state(tester, s, SampleHealth.tcaOffline);
    expect(find.textContaining('TCA multiplexer broken'), findsOneWidget);
    await openSensors(tester);
    expect(find.text('System devices'), findsOneWidget);
    expect(find.text('9 of 16 online'), findsOneWidget);
    expect(find.text('0 broken · 0 warnings · 7 unknown'), findsOneWidget);
    await done(tester, app);
  });

  testWidgets('phone width with 2x text: no overflow in either mode', (tester) async {
    final app = await pumpApp(tester, size: const Size(360, 800), textScale: 2);
    final s = app.$2;
    await state(tester, s, SampleHealth.v6Broken, scene: 5);
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('View live map')); // the alarm scrolls at 2x text
    await tester.pump();
    await tester.tap(find.text('View live map'));
    await tester.pump(const Duration(milliseconds: 400));
    await openSensors(tester);
    final list = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.byType(SensorHealthCard), 200, scrollable: list);
    expect(find.byType(SensorHealthCard), findsOneWidget);
    for (var i = 0; i < 12; i++) {
      await tester.drag(list, const Offset(0, -400));
      await tester.pump();
    }
    expect(tester.takeException(), isNull);
    await done(tester, app);
  });

  testWidgets('desktop width: map and side panel together, Sensors mode works', (tester) async {
    final app = await pumpApp(tester, size: const Size(1400, 900));
    final s = app.$2;
    await state(tester, s, SampleHealth.v6Broken);
    await openSensors(tester);
    expect(find.text('15 of 16 online'), findsOneWidget);
    expect(find.text('Live Map'), findsWidgets);
    expect(tester.takeException(), isNull);
    await done(tester, app);
  });

  testWidgets('Admin Sensors tab: search by ID/location/type, filter chips, marker/card selection', (tester) async {
    final app = await pumpApp(tester, size: const Size(1280, 900));
    final s = app.$2;
    await state(tester, s, SampleHealth.v6Broken);
    await openSensors(tester);

    expect(find.text('Sensors'), findsWidgets);
    expect(find.text('15 of 16 online'), findsOneWidget);
    expect(find.text('1 broken · 0 warnings · 0 unknown'), findsOneWidget);
    expect(find.text('VL53L0X distance sensor'), findsWidgets);

    // Search by location ("lobby") -> shows V5, hides V1/MQ1.
    await tester.enterText(find.byType(TextField), 'lobby');
    await tester.pump();
    expect(find.textContaining('V5 · Lobby sensor'), findsOneWidget);
    expect(find.textContaining('V1 · E1 exit sensor'), findsNothing);

    // Search by type ("smoke") -> shows MQ1, MQ2.
    await tester.enterText(find.byType(TextField), 'smoke');
    await tester.pump();
    expect(find.textContaining('MQ1 · Upper smoke sensor'), findsOneWidget);
    expect(find.textContaining('MQ2 · Lower smoke sensor'), findsOneWidget);

    // Clear search and filter by Needs attention -> only V6.
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pump();
    await tester.tap(find.text('Needs attention (1)'));
    await tester.pump();
    expect(find.text('West link sensor'), findsOneWidget);
    expect(find.text('All sensors'), findsNothing);

    // Filter Healthy -> V6 not shown, 15 healthy shown.
    await tester.tap(find.text('Healthy (15)'));
    await tester.pump();
    expect(find.text('Healthy sensors'), findsOneWidget);
    expect(find.text('Nothing needs attention.'), findsNothing);

    // Tap V5 marker on identification map -> selects V5 and opens desktop detail panel.
    await tester.tap(find.bySemanticsLabel(RegExp(r'^V5, Lobby sensor: Healthy')));
    await tester.pump();
    expect(find.text('V5 · Lobby sensor'), findsWidgets);
    expect(find.text('Selected sensor'), findsOneWidget);

    await done(tester, app);
  });

  testWidgets('Admin Live Map fault preview links directly into Sensors tab', (tester) async {
    final app = await pumpApp(tester, size: const Size(1280, 900));
    final s = app.$2;
    await state(tester, s, SampleHealth.v6Broken);
    await tester.tap(find.bySemanticsLabel(RegExp(r'^V6, West link sensor: Broken')));
    await tester.pump();
    expect(find.text('Details'), findsOneWidget);
    await tester.tap(find.text('Details'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('15 of 16 online'), findsOneWidget);
    expect(find.text('V6 · West link sensor'), findsWidgets);
    await done(tester, app);
  });
}

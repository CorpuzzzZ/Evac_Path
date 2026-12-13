// Maintenance activities, verification and history (Prompt 4).
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:evac_path_app/data/maintenance_guides.dart';
import 'package:evac_path_app/main.dart';
import 'package:evac_path_app/models/sensor_health.dart';
import 'package:evac_path_app/services/auth_service.dart';
import 'package:evac_path_app/state/auth_store.dart';
import 'package:evac_path_app/state/maintenance.dart';
import 'package:evac_path_app/widgets/maintenance_ui.dart';

import 'support/fake_esp.dart';
import 'support/sample_health.dart';

final t0 = DateTime(2026, 12, 12, 10);

HealthSnapshot snap(SampleHealth h, {LinkState link = LinkState.connected}) => HealthSnapshot.merge(
  catalog: kSensorCatalog,
  deviceCatalog: kDeviceCatalog,
  report: sampleHealthReport(h),
  link: link,
);

/// A store whose clock the test moves.
class Clock {
  DateTime now = t0;
  DateTime call() => now;
}

Future<(MaintenanceStore, Clock)> newStore() async {
  final c = Clock();
  final s = MaintenanceStore(clock: c.call);
  await s.init();
  return (s, c);
}

MaintenanceActivity startV6(MaintenanceStore s, {String user = 'Alex'}) {
  final v6 = snap(SampleHealth.v6Broken).sensor('V6')!;
  return s.startOrContinue(
    targetId: 'V6',
    targetKind: 'sensor',
    targetType: 'vl53l0x',
    targetName: v6.info.name,
    user: user,
    health: v6.lastKnown,
  );
}

/// Fresh updates once a second from [from] to [to] seconds after t0.
void feed(MaintenanceStore s, Clock c, SampleHealth h, int from, int to, {bool haz = false}) {
  for (var i = from; i <= to; i++) {
    c.now = t0.add(Duration(seconds: i));
    s.onUpdate(snap(h), haz: haz, fresh: true, at: c.now);
  }
}

Future<void> flush() => Future<void>.delayed(Duration.zero);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('starting maintenance records sensor, user, first-seen time and fault', () async {
    final (s, c) = await newStore();
    s.onUpdate(snap(SampleHealth.v6Broken), haz: false, fresh: true, at: t0); // app first sees the fault
    c.now = t0.add(const Duration(minutes: 3));
    final a = startV6(s);
    expect(a.targetId, 'V6');
    expect(a.state, ActivityState.open);
    expect(a.user, 'Alex');
    expect(a.startedAt, c.now);
    expect(a.firstSeenByApp, t0);
    expect(a.detectedStatus, 'broken');
    expect(a.detectedMessage, isNotNull);
    await flush();
    final saved = jsonDecode((await SharedPreferences.getInstance()).getString(MaintenanceStore.storageKey)!);
    expect(saved['version'], 1);
    expect((saved['activities'] as List).single['targetId'], 'V6');
  });

  test('only one active activity per sensor', () async {
    final (s, _) = await newStore();
    final a = startV6(s);
    final b = startV6(s, user: 'Sam');
    expect(b.id, a.id);
    expect(s.activities.length, 1);
    s.startOrContinue(targetId: 'TCA', targetKind: 'device', targetType: 'multiplexer', targetName: 'TCA', user: 'x');
    expect(s.activities.length, 2);
    expect(s.activeCount, 2);
  });

  test('checklist progress, finding and note are saved and reloaded', () async {
    final (s, _) = await newStore();
    final a = startV6(s);
    s.toggleStep(a, 0, true);
    s.toggleStep(a, 1, true);
    s.toggleStep(a, 3, true);
    s.toggleStep(a, 1, false);
    s.setFinding(a, 'Loose wire');
    s.setNote(a, 'SD5 jumper was half out');
    await flush();
    final (r, _) = await newStore();
    final b = r.activeFor('V6')!;
    expect(b.state, ActivityState.inProgress);
    expect(b.stepsDone, {0, 3});
    expect(b.finding, 'Loose wire');
    expect(b.note, 'SD5 jumper was half out');
  });

  test('waiting for part is saved and can resume', () async {
    final (s, _) = await newStore();
    final a = startV6(s);
    s.waitForPart(a);
    await flush();
    final (r, _) = await newStore();
    final b = r.activeFor('V6')!;
    expect(b.state, ActivityState.waitingForPart);
    expect(b.active, isTrue);
    r.resumeWork(b);
    expect(b.state, ActivityState.inProgress);
  });

  test('failed verification keeps the activity In progress with the latest error', () async {
    final (s, c) = await newStore();
    final a = startV6(s);
    s.readyToVerify(a);
    s.startVerify('V6', activity: a);
    feed(s, c, SampleHealth.v6Broken, 1, 11); // waits for one firmware retry first
    expect(s.verify!.running, isTrue);
    feed(s, c, SampleHealth.v6Broken, 12, 12);
    expect(s.verify!.running, isFalse);
    expect(a.state, ActivityState.inProgress);
    expect(a.lastError, isNotNull);
    expect(a.attempts.single.result, VerifyResult.failed);
  });

  test('a sensor that drops out again after looking healthy fails at once', () async {
    final (s, c) = await newStore();
    final a = startV6(s);
    s.readyToVerify(a);
    s.startVerify('V6', activity: a);
    feed(s, c, SampleHealth.allHealthy, 1, 4);
    feed(s, c, SampleHealth.v6Broken, 5, 5);
    expect(a.attempts.single.result, VerifyResult.failed);
    expect(a.active, isTrue);
  });

  test('disconnected verification saves "waiting for connection" and does not resolve', () async {
    final (s, c) = await newStore();
    final a = startV6(s);
    s.readyToVerify(a);
    s.startVerify('V6', activity: a);
    feed(s, c, SampleHealth.allHealthy, 1, 5);
    c.now = t0.add(const Duration(seconds: 6));
    s.onUpdate(snap(SampleHealth.allHealthy, link: LinkState.connectionLost), haz: false, fresh: false, at: c.now);
    expect(a.attempts.single.result, VerifyResult.noConnection);
    expect(a.waitingForConnection, isTrue);
    expect(a.state, ActivityState.readyToVerify);
    expect(a.resolvedAt, isNull);
  });

  test('stable healthy data for 10 s resolves the activity; 9 s does not', () async {
    final (s, c) = await newStore();
    final a = startV6(s);
    s.readyToVerify(a);
    s.startVerify('V6', activity: a);
    feed(s, c, SampleHealth.allHealthy, 1, 10); // healthy from 1 s to 10 s = 9 s
    expect(a.active, isTrue);
    expect(s.verify!.progress(c.now), lessThan(1));
    feed(s, c, SampleHealth.allHealthy, 11, 11);
    expect(a.state, ActivityState.resolved);
    expect(a.resolvedAt, c.now);
    expect(a.attempts.single.result, VerifyResult.verified);
    expect(a.log.last.text, 'V6 repaired and verified');
  });

  test('old (not fresh) answers do not count towards verification', () async {
    final (s, c) = await newStore();
    final a = startV6(s);
    s.readyToVerify(a);
    s.startVerify('V6', activity: a);
    for (var i = 1; i <= 30; i++) {
      c.now = t0.add(Duration(seconds: i));
      s.onUpdate(snap(SampleHealth.allHealthy), haz: false, fresh: i == 1, at: c.now);
    }
    expect(a.active, isTrue);
  });

  test('a plain retest never resolves an activity', () async {
    final (s, c) = await newStore();
    final a = startV6(s);
    s.startVerify('V6');
    feed(s, c, SampleHealth.allHealthy, 1, 15);
    expect(s.verify!.result!.result, VerifyResult.verified);
    expect(a.active, isTrue);
    expect(a.attempts, isEmpty);
  });

  test('a new fault after resolution creates a new activity and keeps the old one', () async {
    final (s, c) = await newStore();
    final a = startV6(s);
    s.readyToVerify(a);
    s.startVerify('V6', activity: a);
    feed(s, c, SampleHealth.allHealthy, 1, 12);
    expect(a.state, ActivityState.resolved);
    c.now = t0.add(const Duration(days: 1));
    final b = startV6(s);
    expect(b.id, isNot(a.id));
    expect(s.activities.length, 2);
    expect(s.byId(a.id)!.state, ActivityState.resolved);
    expect(s.history.first.id, b.id); // active first
  });

  test('a hazard pauses maintenance: verification stops, progress kept, steps locked', () async {
    final (s, c) = await newStore();
    final a = startV6(s);
    s.toggleStep(a, 0, true);
    s.readyToVerify(a);
    s.startVerify('V6', activity: a);
    feed(s, c, SampleHealth.allHealthy, 1, 3);
    feed(s, c, SampleHealth.allHealthy, 4, 4, haz: true);
    expect(s.paused, isTrue);
    expect(a.attempts.single.result, VerifyResult.pausedByHazard);
    expect(a.active, isTrue);
    expect(a.stepsDone, {0});
    s.toggleStep(a, 2, true); // ignored while paused
    expect(a.stepsDone, {0});
    s.startVerify('V6', activity: a); // ignored while paused
    expect(s.verify!.running, isFalse);
    feed(s, c, SampleHealth.allHealthy, 5, 5);
    expect(s.paused, isFalse);
    expect(s.activeFor('V6'), same(a));
  });

  test('damaged or old local data does not crash', () async {
    final s = MaintenanceStore();
    for (final raw in ['not json', '[]', '{"activities": 5}', '{}', '']) {
      s.loadForTest(raw);
      expect(s.activities, isEmpty);
    }
    final good = MaintenanceActivity(
      id: 'V6-1',
      targetId: 'V6',
      targetKind: 'sensor',
      targetType: 'vl53l0x',
      targetName: 'West link sensor',
      state: ActivityState.inProgress,
      startedAt: t0,
      updatedAt: t0,
      user: 'Alex',
    ).toJson();
    s.loadForTest(
      jsonEncode({
        'activities': [
          {'id': 1},
          'text',
          {
            ...good,
            'state': 'someFutureState',
            'stepsDone': [0, 'x', 2],
            'attempts': 'bad',
          },
        ],
      }),
    );
    expect(s.activities.length, 1);
    expect(s.skippedOnLoad, 2);
    expect(s.activities.single.state, ActivityState.open);
    expect(s.activities.single.stepsDone, {0, 2});
  });

  test('connection details for V6 come from the sensor data', () {
    final v6 = kSensorCatalog.firstWhere((s) => s.id == 'V6');
    expect(connectionSummary(v6), 'TCA9548A 0x70 · CH5 · SD5/SC5 · VIN 3.3 V · GND');
    final rows = wiringFor(v6);
    expect(rows.firstWhere((r) => r.label == 'Wire colours').recorded, isFalse);
    final mq = wiringFor(kSensorCatalog.firstWhere((s) => s.id == 'MQ1'));
    expect(mq.firstWhere((r) => r.label == 'Divider ratio').value, notRecorded);
    expect(checklistFor('vl53l0x').length, 8);
    expect(checklistFor('ds18b20').any((g) => g.text.contains('85.0')), isTrue);
  });

  testWidgets('a hazard during maintenance closes the checklist and shows "paused" on the Live Map', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final auth = AuthStore(
      repository: LocalAuthRepository(store: InMemorySecureStore(), hasher: PasswordHasher(iterations: 100)),
    );
    final esp = FakeEsp()..health = SampleHealth.v6Broken;
    final source = esp.source();
    final store = MaintenanceStore();
    await tester.runAsync(() async {
      await auth.setupAccounts(
        adminUsername: 'admin',
        adminPassword: 'admin-password',
        staffUsername: 'staff',
        staffPassword: 'staff-password',
      );
      await auth.login(username: 'admin', password: 'admin-password');
      await source.init();
      await source.pollNow();
      await store.init();
    });
    store.attach(source);
    await tester.binding.setSurfaceSize(const Size(390, 3200));
    await tester.pumpWidget(EvacPathApp(auth: auth, source: source, alarm: testAlarm(source), maintenance: store));
    await tester.pump();

    final ctx = tester.element(find.byType(Scaffold).first);
    final a = startV6(store);
    openActivity(ctx, a.id);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Maintenance · V6'), findsOneWidget);
    await tester.tap(find.byType(Checkbox).first);
    await tester.pump();
    expect(a.stepsDone, {0});

    esp.scene = 5; // the board reports a blockage: hazard
    await poll(tester, source);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Maintenance · V6'), findsNothing); // page closed, alarm on top
    expect(store.paused, isTrue);
    expect(store.activeFor('V6'), isNotNull);
    expect(find.textContaining('Maintenance paused (V6)'), findsOneWidget);

    auth.dispose();
    source.dispose();
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('phone 360 px at 2x text: V6 detail sheet, wiring guide and checklist do not overflow', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final auth = AuthStore(
      repository: LocalAuthRepository(store: InMemorySecureStore(), hasher: PasswordHasher(iterations: 100)),
    );
    final esp = FakeEsp()..health = SampleHealth.v6Broken;
    final source = esp.source();
    final store = MaintenanceStore();
    await tester.runAsync(() async {
      await auth.setupAccounts(
        adminUsername: 'admin',
        adminPassword: 'admin-password',
        staffUsername: 'staff',
        staffPassword: 'staff-password',
      );
      await auth.login(username: 'admin', password: 'admin-password');
      await source.init();
      await source.pollNow();
      await store.init();
    });
    store.attach(source);
    const size = Size(360, 800);
    await tester.binding.setSurfaceSize(size);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: size, textScaler: TextScaler.linear(2)),
        child: EvacPathApp(auth: auth, source: source, alarm: testAlarm(source), maintenance: store),
      ),
    );
    await tester.pump();
    final ctx = tester.element(find.byType(Scaffold).first);
    showSensorDetailSheet(ctx, 'V6');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('V6 · West link sensor'), findsOneWidget);
    expect(find.text('TCA9548A 0x70 · CH5 · SD5/SC5 · VIN 3.3 V · GND'), findsOneWidget);
    await tester.ensureVisible(find.text('Wiring guide'));
    await tester.pump();
    await tester.tap(find.text('Wiring guide'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Wiring guide · V6'), findsOneWidget);
    expect(find.text('Not recorded'), findsWidgets);
    Navigator.of(tester.element(find.text('Wiring guide · V6'))).pop();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.ensureVisible(find.text('Start maintenance'));
    await tester.pump();
    await tester.tap(find.text('Start maintenance'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Maintenance · V6'), findsOneWidget);
    await tester.drag(find.byType(ListView).last, const Offset(0, -4000));
    await tester.pump();
    expect(tester.takeException(), isNull);
    auth.dispose();
    source.dispose();
    await tester.binding.setSurfaceSize(null);
  });
}

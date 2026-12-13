// The web is a display of the ESP32: LEDs mirror the board, the alarm follows
// the board's hazard state, and nothing is simulated or worked out in the app.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:evac_path_app/main.dart';
import 'package:evac_path_app/services/auth_service.dart';
import 'package:evac_path_app/services/evac_source.dart';
import 'package:evac_path_app/state/alarm.dart';
import 'package:evac_path_app/state/auth_store.dart';
import 'package:evac_path_app/state/maintenance.dart';
import 'package:evac_path_app/widgets/floor_map.dart';

import 'support/fake_esp.dart';
import 'support/sample_health.dart';

/// Index of the first scene where the board reports [test].
int sceneWhere(bool Function(Map<String, dynamic>) test) => FakeEsp.scenes.indexWhere(test);

void main() {
  group('the app shows what the ESP32 sends, nothing else', () {
    test('before any answer: the built-in layout (76 LEDs), every LED off, no hazard', () async {
      SharedPreferences.setMockInitialValues({});
      final esp = FakeEsp()..answering = false;
      final s = esp.source();
      expect(s.layout.leds.length, 76);
      for (var n = 1; n <= 76; n++) {
        expect(s.status.ledAt(n), '.');
      }
      expect(s.status.haz, isFalse);
      s.dispose();
    });

    test('every LED state on the map is exactly the board\'s LED string, in every scene', () async {
      SharedPreferences.setMockInitialValues({});
      final esp = FakeEsp();
      final s = esp.source();
      await s.init();
      for (var i = 0; i < FakeEsp.scenes.length; i++) {
        esp.scene = i;
        await s.pollNow();
        final leds = FakeEsp.scenes[i]['leds'] as String;
        expect(s.status.leds, leds, reason: 'scene $i');
        for (var n = 1; n <= leds.length; n++) {
          expect(s.status.ledAt(n), leds[n - 1]);
        }
        expect(s.status.haz, FakeEsp.scenes[i]['haz']);
      }
      s.dispose();
    });

    test('a blockage exists only when the board reports it', () async {
      SharedPreferences.setMockInitialValues({});
      final esp = FakeEsp();
      final s = esp.source();
      await s.init();
      expect(s.status.span, isEmpty);
      expect(s.status.leds.contains('B'), isFalse);
      esp.scene = sceneWhere((j) => (j['span'] as Map).isNotEmpty);
      await s.pollNow();
      expect(s.status.span, isNotEmpty);
      expect(s.status.leds.contains('B'), isTrue);
      esp.scene = 0;
      await s.pollNow();
      expect(s.status.span, isEmpty);
      s.dispose();
    });

    test('board stops answering: last known state is kept, then shown as connection lost', () async {
      SharedPreferences.setMockInitialValues({});
      final esp = FakeEsp()..scene = 5;
      final s = esp.source();
      await s.init();
      await s.pollNow();
      final leds = s.status.leds;
      esp
        ..answering = false
        ..now = esp.now.add(const Duration(seconds: 10));
      await s.pollNow();
      expect(s.connected, isFalse);
      expect(s.error, contains('Cannot reach the ESP32'));
      expect(s.status.leds, leds);
      s.dispose();
    });
  });

  group('alarm sound', () {
    late FakeEsp esp;
    late EvacSource s;
    late FakeAlarmSound sound;
    late AlarmController alarm;
    final blockage = sceneWhere(
      (j) => j['haz'] == true && (j['span'] as Map).isNotEmpty && (j['fire'] as List).isEmpty,
    );
    final fire = sceneWhere((j) => j['haz'] == true && (j['fire'] as List).isNotEmpty);

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      esp = FakeEsp();
      s = esp.source();
      sound = FakeAlarmSound();
      alarm = AlarmController(s, sound: sound);
      await s.init();
      await s.pollNow();
    });
    tearDown(() {
      alarm.dispose();
      s.dispose();
    });

    Future<void> board(int scene) async {
      esp.scene = scene;
      await s.pollNow();
    }

    test('quiet while the board reports no hazard', () {
      expect(alarm.hazard, isFalse);
      expect(sound.playing, isFalse);
    });

    test('sounds when the board reports a hazard and stops at the all clear', () async {
      await board(blockage);
      expect(alarm.hazard, isTrue);
      expect(sound.playing, isTrue);
      await board(0);
      expect(alarm.hazard, isFalse);
      expect(sound.playing, isFalse);
    });

    test('Silence stops it; the same hazard stays silent; a new hazard sounds again', () async {
      await board(blockage);
      alarm.silence();
      expect(sound.playing, isFalse);
      expect(alarm.silenced, isTrue);
      await board(blockage); // the board repeats the same hazard
      expect(sound.playing, isFalse);
      await board(fire); // something new: fire
      expect(fire, isNot(blockage));
      expect(sound.playing, isTrue);
      expect(sound.starts, 2);
    });

    test('after the all clear, the next hazard sounds again even if it was silenced before', () async {
      await board(blockage);
      alarm.silence();
      await board(0);
      expect(alarm.silenced, isFalse);
      await board(blockage);
      expect(sound.playing, isTrue);
    });

    test('connection lost during a hazard: keeps sounding (last known state)', () async {
      await board(blockage);
      esp
        ..answering = false
        ..now = esp.now.add(const Duration(seconds: 10));
      await s.pollNow();
      expect(s.connected, isFalse);
      expect(sound.playing, isTrue);
    });

    test('nobody signed in: no sound; signing in during a hazard starts it', () async {
      alarm.enabled = false;
      await board(blockage);
      expect(sound.playing, isFalse);
      alarm.enabled = true;
      expect(sound.playing, isTrue);
    });

    test('browser blocks sound: reported, and a tap on "Turn on sound" lets it play', () async {
      sound.browserBlocks = true;
      await board(blockage);
      expect(alarm.soundBlocked, isTrue);
      await alarm.enableSound();
      expect(alarm.soundBlocked, isFalse);
    });

    test('hazard keys name each thing the board reports', () {
      final st = EvacSource.parseStatus(
        '{"haz": true, "quake": true, "fire": ["upper"], "smoke": ["lower"], "closed": ["E1"], '
        '"span": {"lower": [44, 54, "B"]}, "lobby_blocked": true, "leds": "GT"}',
      )!;
      expect(AlarmController.hazardKeys(st), {
        'hazard',
        'quake',
        'fire:upper',
        'smoke:lower',
        'block:lower',
        'exit:E1',
        'lobby',
        'trapped',
      });
      expect(AlarmController.hazardKeys(EvacSource.parseStatus('{"haz": false, "fire": ["upper"]}')!), isEmpty);
    });
  });

  testWidgets('Staff Live Map: alarm bar with Silence during a hazard; no tap-to-route', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final auth = AuthStore(
      repository: LocalAuthRepository(store: InMemorySecureStore(), hasher: PasswordHasher(iterations: 100)),
    );
    final esp = FakeEsp();
    final source = esp.source();
    final sound = FakeAlarmSound();
    await tester.runAsync(() async {
      await auth.setupAccounts(
        adminUsername: 'admin',
        adminPassword: 'admin-password',
        staffUsername: 'staff',
        staffPassword: 'staff-password',
      );
      await auth.login(username: 'staff', password: 'staff-password');
      await source.init();
    });
    await tester.binding.setSurfaceSize(const Size(400, 1600));
    await tester.pumpWidget(
      EvacPathApp(
        auth: auth,
        source: source,
        alarm: AlarmController(source, sound: sound),
        maintenance: MaintenanceStore(),
      ),
    );
    await poll(tester, source);
    expect(find.text('Silence'), findsNothing);
    expect(find.text('All clear'), findsWidgets);

    await boardSays(tester, esp, source, SampleHealth.allHealthy, scene: 5);
    expect(find.text('EVACUATE'), findsOneWidget);
    expect(sound.playing, isTrue);
    await tester.tap(find.text('View live map'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('ALARM · Hazard reported by the ESP32'), findsOneWidget);

    // tapping the map does nothing: no "YOU" marker, no route
    await tester.tapAt(tester.getCenter(find.byType(FloorMap)));
    await tester.pump();
    expect(find.text('Your route'), findsNothing);
    expect(find.text('Follow the LEDs'), findsOneWidget);

    await tester.tap(find.text('Silence'));
    await tester.pump();
    expect(sound.playing, isFalse);
    expect(find.text('Alarm silenced · hazard still active'), findsOneWidget);

    await boardSays(tester, esp, source, SampleHealth.allHealthy, scene: 0);
    expect(find.text('Alarm silenced · hazard still active'), findsNothing);
    expect(find.text('Silence'), findsNothing);

    auth.dispose();
    source.dispose();
    await tester.binding.setSurfaceSize(null);
  });
}

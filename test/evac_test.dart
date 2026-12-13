// Tests for the simple EvacPath web: EVACUATE + alarm while the ESP32 reports
// a hazard. A pretend ESP32 answers over HTTP, like the real one.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:evac_path_app/main.dart';
import 'package:evac_path_app/models/evac_status.dart';
import 'package:evac_path_app/services/alarm_sound.dart';
import 'package:evac_path_app/services/evac_source.dart';
import 'package:evac_path_app/state/alarm.dart';

/// Answers /status like the ESP32: {"haz": ..., "on": [...]}.
class FakeEsp {
  List<String> on = [];
  bool answering = true;
  String? rawAnswer;
  DateTime now = DateTime(2026, 12, 13, 16);
  final paths = <String>[];

  late final http.Client client = MockClient((r) async {
    paths.add(r.url.path);
    if (!answering) throw http.ClientException('no answer', r.url);
    if (r.url.path != '/status') return http.Response('', 404);
    return http.Response(rawAnswer ?? jsonEncode({'haz': on.isNotEmpty, 'on': on}), 200);
  });

  EvacSource source() => EvacSource(client: client, pollEvery: null, clock: () => now);
}

class FakeAlarmSound implements AlarmSound {
  bool playing = false;
  int starts = 0;
  bool browserBlocks = false;
  bool unlocked = false;

  @override
  void start() {
    if (!playing) starts++;
    playing = true;
  }

  @override
  void stop() => playing = false;

  @override
  bool get blocked => playing && browserBlocks && !unlocked;

  @override
  bool get allowed => !browserBlocks || unlocked;

  @override
  Future<void> unlock() async => unlocked = true;
}

Future<void> poll(EvacSource s) => s.pollNow();

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('ESP32 answer', () {
    test('tiny answers are read', () {
      final s = EvacSource.parseStatus('{"haz": true, "on": ["V10", "MQ1"]}')!;
      expect(s.haz, isTrue);
      expect(s.on, ['V10', 'MQ1']);
      expect(EvacSource.parseStatus('{"haz": false}')!.haz, isFalse);
    });

    test('anything without a true/false "haz" is rejected, never guessed', () {
      expect(EvacSource.parseStatus('{"on": ["V10"]}'), isNull);
      expect(EvacSource.parseStatus('{"haz": "yes"}'), isNull);
      expect(EvacSource.parseStatus('not json'), isNull);
      expect(EvacSource.parseStatus('[1, 2]'), isNull);
      expect(EvacStatus.fromJson(null), isNull);
    });

    test('the address is cleaned', () {
      expect(EvacSource.cleanAddress(' http://192.168.4.1/ '), '192.168.4.1');
    });
  });

  group('EvacSource', () {
    test('asks only /status, and the link ages into "connection lost"', () async {
      final esp = FakeEsp();
      final src = esp.source();
      expect(src.link, LinkState.unknown);
      await poll(src);
      expect(src.link, LinkState.connected);
      expect(esp.paths, ['/status']);

      esp.on = ['V10'];
      await poll(src);
      expect(src.status.haz, isTrue);

      esp.answering = false;
      esp.now = esp.now.add(const Duration(seconds: 8));
      await poll(src);
      expect(src.link, LinkState.connectionLost);
      expect(src.status.haz, isTrue, reason: 'the last report is kept while the link is down');
      expect(src.error, contains('Cannot reach'));
    });

    test('an unreadable answer keeps the last good report', () async {
      final esp = FakeEsp()..on = ['MQ1'];
      final src = esp.source();
      await poll(src);
      esp.rawAnswer = 'garbage';
      await poll(src);
      expect(src.status.haz, isTrue);
      expect(src.error, contains('cannot read'));
    });

    test('asks every 2 seconds by default', () {
      expect(EvacSource().pollEvery, const Duration(seconds: 2));
    });
  });

  group('Alarm', () {
    test('sounds on a hazard, Silence stops it, a NEW sensor sounds again, all clear resets', () async {
      final esp = FakeEsp();
      final src = esp.source();
      final sound = FakeAlarmSound();
      final alarm = AlarmController(src, sound: sound);
      await poll(src);
      expect(sound.playing, isFalse);

      esp.on = ['V10'];
      await poll(src);
      expect(sound.playing, isTrue);

      alarm.silence();
      expect(sound.playing, isFalse);
      expect(alarm.silenced, isTrue);

      await poll(src); // same hazard: stays silent
      expect(sound.playing, isFalse);

      esp.on = ['V10', 'MQ1']; // new hazard
      await poll(src);
      expect(sound.playing, isTrue);
      expect(sound.starts, 2);

      esp.on = [];
      await poll(src);
      expect(sound.playing, isFalse);
      expect(alarm.hazard, isFalse);

      esp.on = ['V10']; // after the all clear, the same sensor sounds again
      await poll(src);
      expect(sound.playing, isTrue);
    });
  });

  group('Screen', () {
    Future<(FakeEsp, EvacSource, AlarmController, FakeAlarmSound)> pumpApp(
      WidgetTester tester, {
      bool browserBlocks = false,
    }) async {
      final esp = FakeEsp();
      final src = esp.source();
      final sound = FakeAlarmSound()..browserBlocks = browserBlocks;
      final alarm = AlarmController(src, sound: sound);
      await tester.pumpWidget(EvacPathApp(source: src, alarm: alarm));
      return (esp, src, alarm, sound);
    }

    testWidgets('opens straight on the status page: no sign-in, no map, no sensor list', (tester) async {
      await pumpApp(tester);
      expect(find.text('Connecting…'), findsOneWidget);
      expect(find.textContaining('Log in'), findsNothing);
      expect(find.text('Live Map'), findsNothing);
      expect(find.text('Sensors'), findsNothing);
    });

    testWidgets('all clear is green only after the ESP32 confirms it', (tester) async {
      final (_, src, _, _) = await pumpApp(tester);
      expect(find.text('All clear'), findsNothing);
      await tester.runAsync(() => poll(src));
      await tester.pump();
      expect(find.text('All clear'), findsOneWidget);
      expect(find.text('LIVE'), findsOneWidget);
    });

    testWidgets('hazard: EVACUATE, follow the LED lights, Silence', (tester) async {
      final (esp, src, alarm, sound) = await pumpApp(tester);
      esp.on = ['V10'];
      await tester.runAsync(() => poll(src));
      await tester.pump();
      expect(find.text('EVACUATE'), findsOneWidget);
      expect(find.text('Follow the LED lights to the nearest exit.'), findsOneWidget);
      expect(sound.playing, isTrue);

      await tester.tap(find.text('Silence alarm'));
      await tester.pump();
      expect(sound.playing, isFalse);
      expect(find.text('Alarm silenced · hazard still active'), findsOneWidget);
      expect(find.text('EVACUATE'), findsOneWidget, reason: 'silencing does not hide the hazard');

      esp.on = [];
      await tester.runAsync(() => poll(src));
      await tester.pump();
      expect(find.text('EVACUATE'), findsNothing);
      expect(find.text('All clear'), findsOneWidget);
      expect(alarm.hazard, isFalse);
    });

    testWidgets('connection lost is never shown as all clear', (tester) async {
      final (esp, src, _, _) = await pumpApp(tester);
      await tester.runAsync(() => poll(src));
      esp.answering = false;
      esp.now = esp.now.add(const Duration(seconds: 10));
      await tester.runAsync(() => poll(src));
      await tester.pump();
      expect(find.text('Connection lost'), findsOneWidget);
      expect(find.text('All clear'), findsNothing);
      expect(find.text('CONNECTION LOST'), findsOneWidget);
    });

    testWidgets('browser blocks sound: the page offers to turn it on', (tester) async {
      final (esp, src, alarm, sound) = await pumpApp(tester, browserBlocks: true);
      expect(find.text('Turn on alarm sound for this page'), findsOneWidget);
      esp.on = ['MQ1'];
      await tester.runAsync(() => poll(src));
      await tester.pump();
      expect(find.text('Turn on alarm sound'), findsOneWidget);
      await tester.runAsync(() => alarm.enableSound());
      await tester.pump();
      expect(sound.unlocked, isTrue);
      expect(find.text('Silence alarm'), findsOneWidget);
    });

    testWidgets('the ESP32 address can be changed', (tester) async {
      final (esp, src, _, _) = await pumpApp(tester);
      await tester.tap(find.byTooltip('ESP32 connection'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'http://192.168.4.7/');
      await tester.runAsync(() async {
        await tester.tap(find.text('Test & save'));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      expect(src.address, '192.168.4.7');
      expect(find.textContaining('Connected!'), findsOneWidget);
      expect(esp.paths, everyElement('/status'));
    });

    testWidgets('fits a phone screen without overflow', (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final (esp, src, _, _) = await pumpApp(tester, browserBlocks: true);
      esp.on = ['V10'];
      await tester.runAsync(() => poll(src));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('EVACUATE'), findsOneWidget);
    });
  });
}

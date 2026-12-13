// A pretend ESP32 for tests. The app only ever reads the board over HTTP, so
// tests give EvacSource this client and set what the "board" answers.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:evac_path_app/data/board_layout.dart';
import 'package:evac_path_app/services/alarm_sound.dart';
import 'package:evac_path_app/services/evac_source.dart';
import 'package:evac_path_app/state/alarm.dart';

import 'sample_health.dart';
import 'sample_scenes.dart';

class FakeEsp {
  static final List<Map<String, dynamic>> scenes = (jsonDecode(sampleScenesJson) as List<dynamic>)
      .cast<Map<String, dynamic>>();

  int scene = 0;
  SampleHealth health = SampleHealth.allHealthy;

  /// false: the board does not answer (Wi-Fi gone, board off).
  bool answering = true;

  /// Overrides the whole /status answer when set.
  Map<String, dynamic>? statusOverride;

  /// The test clock EvacSource uses (to age the last update).
  DateTime now = DateTime(2026, 12, 13, 10);

  int requests = 0;

  Map<String, dynamic> statusJson() => statusOverride ?? {...scenes[scene], ...sampleHealthJson(health)};

  late final http.Client client = MockClient((r) async {
    requests++;
    if (!answering) throw http.ClientException('no answer', r.url);
    return switch (r.url.path) {
      '/layout' => http.Response(builtInLayoutJson, 200),
      '/status' => http.Response(jsonEncode(statusJson()), 200),
      _ => http.Response('not found', 404),
    };
  });

  /// EvacSource reading this board, polled only when a test asks.
  EvacSource source() => EvacSource(client: client, pollEvery: null, clock: () => now);
}

/// Records what the alarm tone would do.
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
  Future<void> unlock() async => unlocked = true;
}

AlarmController testAlarm(EvacSource s, [FakeAlarmSound? sound]) =>
    AlarmController(s, sound: sound ?? FakeAlarmSound());

/// Let the source read the fake board once, then let the UI settle.
Future<void> poll(WidgetTester tester, EvacSource s) async {
  await tester.runAsync(s.pollNow);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

/// Set what the board reports, then read it.
Future<void> boardSays(
  WidgetTester tester,
  FakeEsp esp,
  EvacSource s,
  SampleHealth h, {
  int scene = 0,
  bool lost = false,
}) async {
  esp
    ..answering = true
    ..health = h
    ..scene = scene;
  await poll(tester, s);
  if (lost) {
    esp
      ..answering = false
      ..now = esp.now.add(const Duration(seconds: 10));
    await poll(tester, s);
  }
}

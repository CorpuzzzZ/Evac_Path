// Sensor-health data foundation (Prompt 2). Fixtures in test/fixtures were
// produced by the real evac_sim.py running in the PC simulator.
import 'dart:convert';
import 'dart:io';

import 'package:evac_path_app/data/board_layout.dart';
import 'package:evac_path_app/models/evac_models.dart';
import 'package:evac_path_app/models/sensor_health.dart';
import 'package:evac_path_app/services/evac_source.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_esp.dart';
import 'support/sample_health.dart';
import 'support/sample_scenes.dart';

Map<String, dynamic> fixture(String name) =>
    jsonDecode(File('test/fixtures/$name').readAsStringSync()) as Map<String, dynamic>;

final layoutV2 = EvacLayout.fromJson(fixture('layout_v2.json'));

HealthSnapshot snap(Map<String, dynamic> statusJson, {LinkState link = LinkState.connected, int since = 0}) =>
    HealthSnapshot.merge(
      catalog: layoutV2.sensors,
      deviceCatalog: layoutV2.devices,
      report: EvacStatus.fromJson(statusJson).health,
      link: link,
      secondsSinceUpdate: since,
    );

void main() {
  test('layout v2 from the firmware: 76 LEDs, 16 sensors with connections, 2 multiplexers', () {
    expect(layoutV2.leds.length, 76);
    expect(layoutV2.sensors.map((s) => s.id), kSensorCatalog.map((s) => s.id));
    final v6 = layoutV2.sensors.firstWhere((s) => s.id == 'V6');
    expect(v6.mux, 'TCA');
    expect(v6.connection['channel'], 5);
    expect(layoutV2.sensors.firstWhere((s) => s.id == 'V8').connection['channel'], 0);
    expect(layoutV2.sensors.firstWhere((s) => s.id == 'V11').mux, 'PCA');
    expect(layoutV2.devices.map((d) => d.id), ['TCA', 'PCA']);
  });

  test('all 16 healthy', () {
    for (final s in [snap(fixture('status_all_ok.json')), snap(sampleHealthJson(SampleHealth.allHealthy))]) {
      expect(s.summary.total, 16);
      expect(s.summary.healthy, 16);
      expect(s.summary.online, 16);
      expect(s.summary.needsAttention, 0);
      expect(s.summary.unknown, 0);
      expect(s.monitoringComplete, isTrue);
      expect(s.devices.every((d) => d.status == HealthStatus.healthy), isTrue);
    }
  });

  test('V6 broken -> monitoringComplete false, west link unverified', () {
    for (final j in [fixture('status_v6_init.json'), sampleHealthJson(SampleHealth.v6Broken)]) {
      final s = snap(j);
      final v6 = s.sensor('V6')!;
      expect(v6.status, HealthStatus.broken);
      expect(v6.lastKnown.errorCode, 'init_failed');
      expect(v6.lastKnown.impact, contains('West end link'));
      expect(s.monitoringComplete, isFalse);
      expect(EvacStatus.fromJson(j).health.unverifiedAreas, contains('west_link'));
      expect(s.summary.broken, 1);
      expect(s.summary.healthy, 15);
      expect(s.summary.needsAttention, 1);
    }
  });

  test('missing health fields -> unknown, never healthy', () {
    final partial = {
      'haz': false,
      'sensors': [
        {'id': 'V1'}, // no status
        {'id': 'V2', 'status': 'fine?'}, // unrecognised status
      ],
    };
    final s = snap(partial);
    expect(s.sensor('V1')!.status, HealthStatus.unknown);
    expect(s.sensor('V2')!.status, HealthStatus.unknown);
    expect(s.sensor('V3')!.status, HealthStatus.unknown); // not sent at all
    expect(s.summary.healthy, 0);
    expect(s.summary.unknown, 16);
    expect(s.monitoringComplete, isFalse); // no system block = not confirmed
  });

  test('TCA offline -> one device fault, V1-V7 unknown (not broken), PCA side healthy', () {
    for (final j in [fixture('status_tca_off.json'), sampleHealthJson(SampleHealth.tcaOffline)]) {
      final s = snap(j);
      expect(s.device('TCA')!.status, HealthStatus.broken);
      expect(s.device('PCA')!.status, HealthStatus.healthy);
      expect(s.devices.where((d) => d.status == HealthStatus.broken).length, 1);
      for (final id in ['V1', 'V2', 'V3', 'V4', 'V5', 'V6', 'V7']) {
        expect(s.sensor(id)!.status, HealthStatus.unknown, reason: id);
        expect(s.sensor(id)!.lastKnown.errorCode, 'mux_offline', reason: id);
      }
      for (final id in ['V8', 'V9', 'V10', 'V11']) {
        expect(s.sensor(id)!.status, HealthStatus.healthy, reason: id);
      }
      expect(s.summary.total, 16); // multiplexers are not sensors
      expect(s.summary.broken, 0);
      expect(s.summary.unknown, 7);
      expect(s.monitoringComplete, isFalse);
    }
  });

  test('MQ-2 suspicious -> warning "Check sensor", not broken', () {
    final fw = snap(fixture('status_mq_low.json')).sensor('MQ1')!; // simulator: MQ1 AO stuck at 0.04 V
    final demo = snap(sampleHealthJson(SampleHealth.mq2Suspicious)).sensor('MQ2')!;
    for (final mq in [fw, demo]) {
      expect(mq.status, HealthStatus.warning);
      expect(mq.lastKnown.errorCode, 'stuck_low');
      expect(mq.lastKnown.message, startsWith('Check sensor'));
      expect(mq.status, isNot(HealthStatus.broken));
    }
  });

  test('connection lost -> current state unknown, last-known values and their age kept', () {
    final j = fixture('status_v6_init.json');
    final live = snap(j);
    final lost = snap(j, link: LinkState.connectionLost, since: 7);
    expect(lost.link, LinkState.connectionLost);
    expect(lost.summary.unknown, 16);
    expect(lost.summary.healthy, 0);
    expect(lost.monitoringComplete, isFalse);
    final before = live.sensor('V8')!;
    final after = lost.sensor('V8')!;
    expect(after.status, HealthStatus.unknown);
    expect(after.lastKnown.status, HealthStatus.healthy);
    expect(after.lastKnown.lastReading, before.lastKnown.lastReading);
    expect(after.lastSeenAgeSeconds, before.lastSeenAgeSeconds! + 7);
    expect(lost.sensor('V6')!.lastKnown.status, HealthStatus.broken);

    final never = snap(const {}, link: LinkState.unknown);
    expect(never.summary.unknown, 16);
    expect(never.monitoringComplete, isFalse);
  });

  test('old hazard / LED JSON still parses; old firmware health is unknown', () {
    final oldLayout = EvacLayout.fromJson(jsonDecode(builtInLayoutJson));
    expect(oldLayout.leds.length, 76);
    expect(oldLayout.sensors.length, 16); // built-in list when /layout has none
    for (final e in jsonDecode(sampleScenesJson) as List<dynamic>) {
      final st = EvacStatus.fromJson(e as Map<String, dynamic>);
      expect(st.health.present, isFalse);
      final s = HealthSnapshot.merge(
        catalog: oldLayout.sensors,
        deviceCatalog: oldLayout.devices,
        report: st.health,
        link: LinkState.connected,
      );
      expect(s.summary.unknown, 16);
      expect(s.reported, isFalse);
      expect(s.monitoringComplete, isFalse);
    }
    // the new firmware answer still carries every old field
    final fw = EvacStatus.fromJson(fixture('status_all_ok.json'));
    expect(fw.leds.length, 76);
    expect(fw.lobby, 'NORTH');
    expect(fw.temps.keys, containsAll(['T1', 'T2']));
    expect(fw.haz, isFalse);
    expect(EvacStatus.fromJson(sampleHealthJson(SampleHealth.oldFirmware)).health.present, isFalse);
  });

  test('null sensor temp and malformed /layout sensor rows do not drop valid payloads', () async {
    final st = EvacSource.parseStatus('{"haz": false, "temps": {"T1": null, "T2": 29.5}}');
    expect(st, isNotNull);
    expect(st!.temps, {'T2': 29.5});

    final lay = EvacLayout.fromJson({
      'leds': jsonDecode(builtInLayoutJson),
      'sensors': [
        {'name': 'missing id'},
        'bad',
      ],
      'devices': [
        {'name': 'missing id'},
      ],
    });
    expect(lay.sensors.length, 16);
    expect(lay.devices.length, 2);
    expect(lay.sensorsFromBoard, isFalse);

    SharedPreferences.setMockInitialValues({});
    final src = FakeEsp().source();
    await src.init();
    src.dispose(); // safe while timers/prefs settle
  });
}

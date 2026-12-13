// Test data only: sensor-health answers shaped exactly like the ESP32 /status
// health part (esp32-gas/SENSOR_HEALTH.md). The app itself never uses these.

import 'package:evac_path_app/models/sensor_health.dart';

enum SampleHealth {
  /// All 16 sensors and both multiplexers healthy.
  allHealthy,

  /// V6 failed at start-up: the west end link is unverified.
  v6Broken,

  /// The TCA9548A stopped answering: one device fault, V1-V7 unreachable.
  tcaOffline,

  /// MQ2 pinned near 0 V after warm-up: "Check sensor" warning, not broken.
  mq2Suspicious,

  /// T2 (DS18B20) misses some readings: warning / intermittent, not broken.
  t2Intermittent,

  /// V6 just answered again after a repair: unknown while the firmware
  /// re-checks it (about 5 s), then [allHealthy]. Demo scenario 8.
  v6Reconnecting,

  /// Older firmware: /status has no health fields at all.
  oldFirmware,
}

const _ids = ['V1', 'V2', 'V3', 'V4', 'V5', 'V6', 'V7', 'V8', 'V9', 'V10', 'V11', 'MQ1', 'MQ2', 'T1', 'T2', 'MPU'];
const _clear = <String, num>{
  'V1': 8190,
  'V2': 8190,
  'V3': 8190,
  'V4': 8190,
  'V5': 120,
  'V6': 8190,
  'V7': 8190,
  'V8': 450,
  'V9': 460,
  'V10': 370,
  'V11': 390,
  'MQ1': 0.7,
  'MQ2': 0.7,
  'T1': 30.0,
  'T2': 30.1,
  'MPU': 0.01,
};

/// The health fields of a /status answer for [s] (empty for [SampleHealth.oldFirmware]).
Map<String, dynamic> sampleHealthJson(SampleHealth s) {
  if (s == SampleHealth.oldFirmware) return {};
  const uptime = 600000; // 10 minutes after start
  Map<String, dynamic> ok(String id) => {
    'id': id,
    'status': 'healthy',
    'errorCode': null,
    'lastReading': _clear[id],
    'lastSeenAgeSeconds': 0,
    'lastOkUptimeMs': uptime,
    'consecutiveErrors': 0,
  };
  final sensors = [for (final id in _ids) ok(id)];
  final devices = <Map<String, dynamic>>[
    {'id': 'TCA', 'type': 'multiplexer', 'status': 'healthy', 'errorCode': null, 'consecutiveErrors': 0},
    {'id': 'PCA', 'type': 'multiplexer', 'status': 'healthy', 'errorCode': null, 'consecutiveErrors': 0},
  ];
  final unverified = <String>[];
  void set(String id, Map<String, dynamic> v) => sensors[_ids.indexOf(id)] = {...ok(id), ...v};

  switch (s) {
    case SampleHealth.v6Broken:
      set('V6', {
        'status': 'broken',
        'errorCode': 'init_failed',
        'lastReading': null,
        'lastSeenAgeSeconds': null,
        'lastOkUptimeMs': null,
        'message': 'Did not respond at start-up - check its wires',
        'impact': 'West end link cannot be verified',
      });
      unverified.add('west_link');
    case SampleHealth.tcaOffline:
      devices[0] = {
        'id': 'TCA',
        'type': 'multiplexer',
        'status': 'broken',
        'errorCode': 'no_response',
        'consecutiveErrors': 3,
        'message': 'Multiplexer did not answer at 0x70',
        'affects': _ids.sublist(0, 7),
      };
      for (final id in _ids.sublist(0, 7)) {
        set(id, {
          'status': 'unknown',
          'errorCode': 'mux_offline',
          'lastSeenAgeSeconds': 42,
          'lastOkUptimeMs': uptime - 42000,
          'message': 'Not reachable: TCA multiplexer offline',
        });
      }
      unverified.addAll(['E1', 'E2', 'E3', 'E4', 'lobby', 'west_link', 'east_link']);
    case SampleHealth.mq2Suspicious:
      set('MQ2', {
        'status': 'warning',
        'errorCode': 'stuck_low',
        'lastReading': 0.04,
        'message': 'Check sensor: reading stuck near 0 V (AO wire or 5 V missing?)',
        'impact': 'Smoke in the lower hallway may not be detected',
      });
      unverified.add('lower');
    case SampleHealth.t2Intermittent:
      set('T2', {
        'status': 'warning',
        'errorCode': 'intermittent',
        'lastReading': 30.2,
        'lastSeenAgeSeconds': 6,
        'lastOkUptimeMs': uptime - 6000,
        'consecutiveErrors': 2,
        'message': 'Some readings failed (CRC errors) - check the lead and connector',
        'impact': 'Heat in the lower hallway may be detected late',
      });
      unverified.add('lower');
    case SampleHealth.v6Reconnecting:
      set('V6', {
        'status': 'unknown',
        'errorCode': 'reconnected',
        'lastReading': 8190,
        'message': 'Answered again - checking its readings',
      });
      unverified.add('west_link');
    case SampleHealth.allHealthy:
    case SampleHealth.oldFirmware:
      break;
  }
  return {
    'system': {
      'uptimeMs': uptime,
      'monitoringComplete': unverified.isEmpty,
      'unverifiedAreas': unverified,
      'mode': 'demo',
    },
    'sensors': sensors,
    'devices': devices,
  };
}

HealthReport sampleHealthReport(SampleHealth s) => HealthReport.fromStatusJson(sampleHealthJson(s));

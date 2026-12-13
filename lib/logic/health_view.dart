import 'package:flutter/material.dart';

import '../models/sensor_health.dart';
import '../theme.dart';
import 'floor_plan.dart';

/// What the Live Map shows about sensor health (pure logic, no widgets).
class HealthView {
  final HealthSnapshot snap;
  const HealthView(this.snap);

  bool get linkUp => snap.link == LinkState.connected;

  /// No current data at all: treat the whole map as unverified.
  bool get allUnverified => !linkUp;

  /// Sensors that are not confirmed healthy (with a live link).
  List<SensorView> get notHealthy =>
      linkUp && snap.reported ? snap.sensors.where((s) => s.status != HealthStatus.healthy).toList() : const [];

  /// Areas whose state cannot be confirmed: id -> sensors responsible.
  Map<String, List<String>> get unverifiedAreas {
    final out = <String, List<String>>{};
    for (final s in notHealthy) {
      if (FloorPlan.areaRect(s.info.area) == null) continue; // motion: whole building, no area to shade
      out.putIfAbsent(s.info.area, () => []).add(s.id);
    }
    return out;
  }

  List<DeviceView> get faultyDevices =>
      linkUp && snap.reported ? snap.devices.where((d) => d.status != HealthStatus.healthy).toList() : const [];

  /// Count on the "Sensors" segment: sensors needing maintenance + faulty multiplexers.
  int get attentionCount => linkUp ? snap.summary.needsAttention + faultyDevices.length : 0;

  /// Sensors worth a card, most serious first. With the link down: the ones that
  /// were not healthy when last heard from.
  List<SensorView> get attention {
    const rank = {HealthStatus.broken: 0, HealthStatus.warning: 1, HealthStatus.unknown: 2};
    final list = linkUp
        ? List<SensorView>.of(notHealthy)
        : snap.sensors.where((s) => snap.reported && s.lastKnown.status != HealthStatus.healthy).toList();
    HealthStatus key(SensorView s) => linkUp ? s.status : s.lastKnown.status;
    list.sort((a, b) => (rank[key(a)] ?? 3).compareTo(rank[key(b)] ?? 3));
    return list;
  }

  /// Plain words for "Monitoring incomplete · ...".
  String incompleteDetail() {
    if (!snap.reported) return 'Sensor status not reported by the ESP32';
    final n = snap.summary.needsAttention;
    final parts = <String>[];
    for (final d in faultyDevices) {
      parts.add('${d.id} multiplexer ${statusWord(d.status).toLowerCase()}');
    }
    if (n > 0) parts.add('$n ${n == 1 ? 'sensor needs' : 'sensors need'} maintenance');
    final u = snap.summary.unknown;
    if (u > 0) parts.add('$u ${u == 1 ? 'sensor' : 'sensors'} not verified');
    return parts.isEmpty ? 'Waiting for sensor checks' : parts.join(' · ');
  }

  /// Areas on [route] that cannot be verified, as plain names with the sensors.
}

String statusWord(HealthStatus s) => switch (s) {
  HealthStatus.healthy => 'Healthy',
  HealthStatus.warning => 'Warning',
  HealthStatus.broken => 'Broken',
  HealthStatus.unknown => 'Unknown',
};

IconData statusIcon(HealthStatus s) => switch (s) {
  HealthStatus.healthy => Icons.check_circle_rounded,
  HealthStatus.warning => Icons.warning_rounded,
  HealthStatus.broken => Icons.build_rounded,
  HealthStatus.unknown => Icons.help_rounded,
};

/// Readable on white (text / icons).
Color statusColor(HealthStatus s) => switch (s) {
  HealthStatus.healthy => EvacColors.go,
  HealthStatus.warning => EvacColors.yellowDeep,
  HealthStatus.broken => EvacColors.danger,
  HealthStatus.unknown => EvacColors.muted,
};

/// Sensor groups for the all-sensors list.
const sensorGroups = [
  ('vl53l0x', 'Distance', Icons.straighten_rounded),
  ('mq2', 'Smoke', Icons.cloud_rounded),
  ('ds18b20', 'Temperature', Icons.thermostat_rounded),
  ('mpu6050', 'Movement', Icons.vibration_rounded),
];

String ageText(int? s) {
  if (s == null) return 'never';
  if (s < 2) return 'just now';
  if (s < 120) return '$s s ago';
  if (s < 7200) return '${s ~/ 60} min ago';
  return '${s ~/ 3600} h ago';
}

String readingText(SensorView v) {
  final r = v.lastKnown.lastReading;
  if (r == null) return 'No successful reading';
  final unit = v.info.unit;
  final value = switch (unit) {
    'mm' => r >= 8190 ? 'nothing in range' : '${(r / 10).toStringAsFixed(1)} cm',
    'C' => '${r.toStringAsFixed(1)} °C',
    'V' => '${r.toStringAsFixed(2)} V',
    'g' => '${r.toStringAsFixed(2)} g',
    _ => '$r',
  };
  return '$value · ${ageText(v.lastSeenAgeSeconds)}';
}

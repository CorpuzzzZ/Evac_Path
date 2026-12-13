// Sensor health sent by the ESP32 (see esp32-gas/SENSOR_HEALTH.md).
// /layout gives who each sensor is, /status gives how it is doing; both are
// merged by id. Anything missing is "unknown" - never assumed healthy.

enum HealthStatus {
  healthy,
  warning,
  broken,
  unknown;

  static HealthStatus parse(Object? v) => switch (v) {
    'healthy' => HealthStatus.healthy,
    'warning' => HealthStatus.warning,
    'broken' => HealthStatus.broken,
    _ => HealthStatus.unknown,
  };
}

/// Can the app currently trust what it shows?
enum LinkState {
  /// Fresh data from the ESP32.
  connected,

  /// Data came before, but the last polls failed: last-known values only.
  connectionLost,

  /// Nothing received yet.
  unknown,
}

int? _int(Object? v) => v is num ? v.toInt() : null;
String? _str(Object? v) => v is String ? v : null;
List<String> _strs(Object? v) => v is List ? v.whereType<String>().toList() : const [];

/// Who a sensor is and where (from /layout).
class SensorInfo {
  final String id; // V1..V11, MQ1, MQ2, T1, T2, MPU
  final String type; // vl53l0x / mq2 / ds18b20 / mpu6050
  final String name;
  final String location;
  final String area; // E1-E4, lobby, west_link, east_link, upper, lower, building
  final double? x; // cm from the west edge (LED coordinates); null = whole hall
  final String unit;
  final Map<String, Object?> connection;

  const SensorInfo({
    required this.id,
    required this.type,
    required this.name,
    required this.location,
    required this.area,
    this.x,
    this.unit = '',
    this.connection = const {},
  });

  factory SensorInfo.fromJson(Map<String, dynamic> j) => SensorInfo(
    id: j['id'] as String,
    type: _str(j['type']) ?? 'unknown',
    name: _str(j['name']) ?? j['id'] as String,
    location: _str(j['location']) ?? '',
    area: _str(j['area']) ?? '',
    x: (j['x'] as num?)?.toDouble(),
    unit: _str(j['unit']) ?? '',
    connection: (j['connection'] as Map?)?.cast<String, Object?>() ?? const {},
  );

  /// Multiplexer this sensor sits behind (TCA / PCA), if any.
  String? get mux => _str(connection['mux']);
}

/// A multiplexer (from /layout).
class DeviceInfo {
  final String id; // TCA / PCA
  final String type; // multiplexer
  final String name;
  final String address;
  final List<String> sensors;

  const DeviceInfo({
    required this.id,
    required this.type,
    required this.name,
    required this.address,
    required this.sensors,
  });

  factory DeviceInfo.fromJson(Map<String, dynamic> j) => DeviceInfo(
    id: j['id'] as String,
    type: _str(j['type']) ?? 'multiplexer',
    name: _str(j['name']) ?? j['id'] as String,
    address: _str(j['address']) ?? '',
    sensors: _strs(j['sensors']),
  );
}

/// How one sensor is doing (from /status).
class SensorHealth {
  final String id;
  final HealthStatus status;
  final String? errorCode;
  final String? message;
  final String? impact;
  final num? lastReading;
  final int? lastSeenAgeSeconds; // at the moment the ESP32 answered
  final int? lastOkUptimeMs;
  final int consecutiveErrors;

  const SensorHealth({
    required this.id,
    this.status = HealthStatus.unknown,
    this.errorCode,
    this.message,
    this.impact,
    this.lastReading,
    this.lastSeenAgeSeconds,
    this.lastOkUptimeMs,
    this.consecutiveErrors = 0,
  });

  factory SensorHealth.fromJson(Map<String, dynamic> j) => SensorHealth(
    id: j['id'] as String,
    status: HealthStatus.parse(j['status']),
    errorCode: _str(j['errorCode']),
    message: _str(j['message']),
    impact: _str(j['impact']),
    lastReading: j['lastReading'] is num ? j['lastReading'] as num : null,
    lastSeenAgeSeconds: _int(j['lastSeenAgeSeconds']),
    lastOkUptimeMs: _int(j['lastOkUptimeMs']),
    consecutiveErrors: _int(j['consecutiveErrors']) ?? 0,
  );
}

/// How one multiplexer is doing (from /status).
class DeviceHealth {
  final String id;
  final String type;
  final HealthStatus status;
  final String? errorCode;
  final String? message;
  final List<String> affects;
  final int consecutiveErrors;

  const DeviceHealth({
    required this.id,
    this.type = 'multiplexer',
    this.status = HealthStatus.unknown,
    this.errorCode,
    this.message,
    this.affects = const [],
    this.consecutiveErrors = 0,
  });

  factory DeviceHealth.fromJson(Map<String, dynamic> j) => DeviceHealth(
    id: j['id'] as String,
    type: _str(j['type']) ?? 'multiplexer',
    status: HealthStatus.parse(j['status']),
    errorCode: _str(j['errorCode']),
    message: _str(j['message']),
    affects: _strs(j['affects']),
    consecutiveErrors: _int(j['consecutiveErrors']) ?? 0,
  );
}

/// The health part of one /status answer.
class HealthReport {
  /// False when the firmware sent no health data at all (older evac_sim.py).
  final bool present;
  final int? uptimeMs;

  /// Only true if the ESP32 said so explicitly.
  final bool monitoringComplete;
  final List<String> unverifiedAreas;
  final Map<String, SensorHealth> sensors;
  final Map<String, DeviceHealth> devices;

  const HealthReport({
    this.present = false,
    this.uptimeMs,
    this.monitoringComplete = false,
    this.unverifiedAreas = const [],
    this.sensors = const {},
    this.devices = const {},
  });

  static const HealthReport none = HealthReport();

  factory HealthReport.fromStatusJson(Map<String, dynamic> j) {
    final sys = j['system'];
    final sensors = j['sensors'];
    final devices = j['devices'];
    if (sys is! Map && sensors is! List && devices is! List) return none;
    final s = sys is Map ? sys.cast<String, dynamic>() : const <String, dynamic>{};
    return HealthReport(
      present: true,
      uptimeMs: _int(s['uptimeMs']),
      monitoringComplete: s['monitoringComplete'] == true,
      unverifiedAreas: _strs(s['unverifiedAreas']),
      sensors: {
        for (final e in (sensors is List ? sensors : const []).whereType<Map>())
          if (e['id'] is String) e['id'] as String: SensorHealth.fromJson(e.cast<String, dynamic>()),
      },
      devices: {
        for (final e in (devices is List ? devices : const []).whereType<Map>())
          if (e['id'] is String) e['id'] as String: DeviceHealth.fromJson(e.cast<String, dynamic>()),
      },
    );
  }
}

/// One sensor as the app should show it: identity + health, merged by id.
class SensorView {
  final SensorInfo info;

  /// What the ESP32 last said (kept when the connection is lost).
  final SensorHealth lastKnown;

  /// What is true now: [HealthStatus.unknown] whenever the link is down.
  final HealthStatus status;

  /// Seconds since the last good reading, counted up while the app gets no answer.
  final int? lastSeenAgeSeconds;

  const SensorView({required this.info, required this.lastKnown, required this.status, this.lastSeenAgeSeconds});

  String get id => info.id;
  bool get needsAttention => status == HealthStatus.warning || status == HealthStatus.broken;
}

class DeviceView {
  final DeviceInfo info;
  final DeviceHealth lastKnown;
  final HealthStatus status;
  const DeviceView({required this.info, required this.lastKnown, required this.status});
  String get id => info.id;
}

/// Counts for the 16 sensors (multiplexers are not sensors).
class HealthSummary {
  final int total;
  final int healthy;
  final int warning;
  final int broken;
  final int unknown;

  const HealthSummary({
    required this.total,
    required this.healthy,
    required this.warning,
    required this.broken,
    required this.unknown,
  });

  /// Sensors that answer (healthy or warning).
  int get online => healthy + warning;

  /// Sensors someone should check (warning or broken).
  int get needsAttention => warning + broken;
}

/// Everything the app knows about sensor health right now.
class HealthSnapshot {
  final LinkState link;
  final List<SensorView> sensors;
  final List<DeviceView> devices;
  final HealthSummary summary;

  /// Safe to say "every area is monitored": only with a live link and the ESP32 confirming it.
  final bool monitoringComplete;

  /// The firmware sent health data (false for an older evac_sim.py).
  final bool reported;

  const HealthSnapshot({
    required this.link,
    required this.sensors,
    required this.devices,
    required this.summary,
    required this.monitoringComplete,
    required this.reported,
  });

  SensorView? sensor(String id) {
    for (final s in sensors) {
      if (s.id == id) return s;
    }
    return null;
  }

  DeviceView? device(String id) {
    for (final d in devices) {
      if (d.id == id) return d;
    }
    return null;
  }

  /// Merge identity (/layout) with health (/status) by id.
  /// [secondsSinceUpdate] = how long ago the [report] arrived.
  factory HealthSnapshot.merge({
    required List<SensorInfo> catalog,
    required List<DeviceInfo> deviceCatalog,
    required HealthReport report,
    required LinkState link,
    int secondsSinceUpdate = 0,
  }) {
    final live = link == LinkState.connected;
    final wait = secondsSinceUpdate < 0 ? 0 : secondsSinceUpdate;
    final sensors = [
      for (final info in catalog)
        () {
          final h = report.sensors[info.id] ?? SensorHealth(id: info.id);
          final age = h.lastSeenAgeSeconds;
          return SensorView(
            info: info,
            lastKnown: h,
            status: live ? h.status : HealthStatus.unknown,
            lastSeenAgeSeconds: age == null ? null : age + (live ? 0 : wait),
          );
        }(),
    ];
    final devices = [
      for (final info in deviceCatalog)
        () {
          final h = report.devices[info.id] ?? DeviceHealth(id: info.id);
          return DeviceView(info: info, lastKnown: h, status: live ? h.status : HealthStatus.unknown);
        }(),
    ];
    int count(HealthStatus s) => sensors.where((v) => v.status == s).length;
    return HealthSnapshot(
      link: link,
      sensors: sensors,
      devices: devices,
      summary: HealthSummary(
        total: sensors.length,
        healthy: count(HealthStatus.healthy),
        warning: count(HealthStatus.warning),
        broken: count(HealthStatus.broken),
        unknown: count(HealthStatus.unknown),
      ),
      monitoringComplete: live && report.present && report.monitoringComplete,
      reported: report.present,
    );
  }
}

/// The 16 sensors and 2 multiplexers of the EvacPath model. Used when the
/// ESP32 runs an older evac_sim.py whose /layout has no sensor list, so the
/// app still knows all 16 (as unknown). Connections are the wiring verified on
/// 2026-12-02 (TCA 0x70 CH0-6 = V1-V7, PCA 0x71 CH0-3 = V8-V11) and the pins in
/// evac_sim.py (MQ-2 GPIO34/35, DS18B20 GPIO4, MPU6050 0x68).
const List<SensorInfo> kSensorCatalog = [
  SensorInfo(
    id: 'V1',
    type: 'vl53l0x',
    unit: 'mm',
    name: 'E1 exit sensor',
    location: 'E1 exit leg',
    area: 'E1',
    x: 0,
    connection: {'bus': 'i2c', 'mux': 'TCA', 'muxAddress': '0x70', 'channel': 0, 'address': '0x29'},
  ),
  SensorInfo(
    id: 'V2',
    type: 'vl53l0x',
    unit: 'mm',
    name: 'E2 exit sensor',
    location: 'E2 exit leg',
    area: 'E2',
    x: 0,
    connection: {'bus': 'i2c', 'mux': 'TCA', 'muxAddress': '0x70', 'channel': 1, 'address': '0x29'},
  ),
  SensorInfo(
    id: 'V3',
    type: 'vl53l0x',
    unit: 'mm',
    name: 'E3 exit sensor',
    location: 'E3 exit leg',
    area: 'E3',
    x: 60,
    connection: {'bus': 'i2c', 'mux': 'TCA', 'muxAddress': '0x70', 'channel': 2, 'address': '0x29'},
  ),
  SensorInfo(
    id: 'V4',
    type: 'vl53l0x',
    unit: 'mm',
    name: 'E4 exit sensor',
    location: 'E4 exit leg',
    area: 'E4',
    x: 60,
    connection: {'bus': 'i2c', 'mux': 'TCA', 'muxAddress': '0x70', 'channel': 3, 'address': '0x29'},
  ),
  SensorInfo(
    id: 'V5',
    type: 'vl53l0x',
    unit: 'mm',
    name: 'Lobby sensor',
    location: 'Elevator lobby',
    area: 'lobby',
    x: 30,
    connection: {'bus': 'i2c', 'mux': 'TCA', 'muxAddress': '0x70', 'channel': 4, 'address': '0x29'},
  ),
  SensorInfo(
    id: 'V6',
    type: 'vl53l0x',
    unit: 'mm',
    name: 'West link sensor',
    location: 'West end link',
    area: 'west_link',
    x: 0,
    connection: {'bus': 'i2c', 'mux': 'TCA', 'muxAddress': '0x70', 'channel': 5, 'address': '0x29'},
  ),
  SensorInfo(
    id: 'V7',
    type: 'vl53l0x',
    unit: 'mm',
    name: 'East link sensor',
    location: 'East end link',
    area: 'east_link',
    x: 60,
    connection: {'bus': 'i2c', 'mux': 'TCA', 'muxAddress': '0x70', 'channel': 6, 'address': '0x29'},
  ),
  SensorInfo(
    id: 'V8',
    type: 'vl53l0x',
    unit: 'mm',
    name: 'Upper hallway west sensor',
    location: 'Upper hallway, west end',
    area: 'upper',
    x: 0,
    connection: {'bus': 'i2c', 'mux': 'PCA', 'muxAddress': '0x71', 'channel': 0, 'address': '0x29'},
  ),
  SensorInfo(
    id: 'V9',
    type: 'vl53l0x',
    unit: 'mm',
    name: 'Upper hallway east sensor',
    location: 'Upper hallway, east end',
    area: 'upper',
    x: 60,
    connection: {'bus': 'i2c', 'mux': 'PCA', 'muxAddress': '0x71', 'channel': 1, 'address': '0x29'},
  ),
  SensorInfo(
    id: 'V10',
    type: 'vl53l0x',
    unit: 'mm',
    name: 'Lower hallway west sensor',
    location: 'Lower hallway, west end',
    area: 'lower',
    x: 0,
    connection: {'bus': 'i2c', 'mux': 'PCA', 'muxAddress': '0x71', 'channel': 2, 'address': '0x29'},
  ),
  SensorInfo(
    id: 'V11',
    type: 'vl53l0x',
    unit: 'mm',
    name: 'Lower hallway east sensor',
    location: 'Lower hallway, east end',
    area: 'lower',
    x: 60,
    connection: {'bus': 'i2c', 'mux': 'PCA', 'muxAddress': '0x71', 'channel': 3, 'address': '0x29'},
  ),
  SensorInfo(
    id: 'MQ1',
    type: 'mq2',
    unit: 'V',
    name: 'Upper smoke sensor',
    location: 'Upper hallway',
    area: 'upper',
    connection: {'bus': 'adc', 'gpio': 34},
  ),
  SensorInfo(
    id: 'MQ2',
    type: 'mq2',
    unit: 'V',
    name: 'Lower smoke sensor',
    location: 'Lower hallway',
    area: 'lower',
    connection: {'bus': 'adc', 'gpio': 35},
  ),
  SensorInfo(
    id: 'T1',
    type: 'ds18b20',
    unit: 'C',
    name: 'Upper heat sensor',
    location: 'Upper hallway',
    area: 'upper',
    connection: {'bus': 'onewire', 'gpio': 4, 'index': 0},
  ),
  SensorInfo(
    id: 'T2',
    type: 'ds18b20',
    unit: 'C',
    name: 'Lower heat sensor',
    location: 'Lower hallway',
    area: 'lower',
    connection: {'bus': 'onewire', 'gpio': 4, 'index': 1},
  ),
  SensorInfo(
    id: 'MPU',
    type: 'mpu6050',
    unit: 'g',
    name: 'Motion sensor',
    location: 'Building',
    area: 'building',
    connection: {'bus': 'i2c', 'address': '0x68'},
  ),
];

const List<DeviceInfo> kDeviceCatalog = [
  DeviceInfo(
    id: 'TCA',
    type: 'multiplexer',
    name: 'TCA9548A multiplexer',
    address: '0x70',
    sensors: ['V1', 'V2', 'V3', 'V4', 'V5', 'V6', 'V7'],
  ),
  DeviceInfo(
    id: 'PCA',
    type: 'multiplexer',
    name: 'PCA9548A multiplexer',
    address: '0x71',
    sensors: ['V8', 'V9', 'V10', 'V11'],
  ),
];

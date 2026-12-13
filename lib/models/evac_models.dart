// Data sent by the ESP32 (evac_sim.py -> evac_web.py): /layout and /status.

import 'sensor_health.dart';

class LedInfo {
  final int n; // LED number on the model (#1 - #76)
  final double x; // cm from the west edge (strips / exits)
  final String piece; // "Strip 1", "E1 exit", "Lobby W", ...
  final String type; // strip / exit / lobby
  final String hall; // upper / lower
  final String way; // LEFT / RIGHT / NORTH / SOUTH

  const LedInfo(this.n, this.x, this.piece, this.type, this.hall, this.way);

  factory LedInfo.fromJson(List<dynamic> j) => LedInfo(
    (j[0] as num).toInt(),
    (j[1] as num).toDouble(),
    j[2] as String,
    j[3] as String,
    j[4] as String,
    j[5] as String,
  );
}

class EvacLayout {
  final List<LedInfo> leds;

  /// The 16 sensors; the built-in list when the firmware does not send one.
  final List<SensorInfo> sensors;
  final List<DeviceInfo> devices;

  /// True when the sensor list (with connections) came from the ESP32's /layout,
  /// false when the app's built-in list is used.
  final bool sensorsFromBoard;

  const EvacLayout(
    this.leds, {
    this.sensors = kSensorCatalog,
    this.devices = kDeviceCatalog,
    this.sensorsFromBoard = false,
  });

  /// Accepts the old /layout (a bare list of LED rows) and v2 ({"leds", "sensors", "devices"}).
  factory EvacLayout.fromJson(Object? j) {
    List<LedInfo> leds(Object? l) =>
        (l is List ? l : const []).map((e) => LedInfo.fromJson(e as List<dynamic>)).toList();
    if (j is! Map) return EvacLayout(leds(j));
    final s = j['sensors'];
    final d = j['devices'];
    final parsedSensors = s is List
        ? s
              .whereType<Map>()
              .map((e) => e.cast<String, dynamic>())
              .where((e) => e['id'] is String)
              .map(SensorInfo.fromJson)
              .toList()
        : const <SensorInfo>[];
    final parsedDevices = d is List
        ? d
              .whereType<Map>()
              .map((e) => e.cast<String, dynamic>())
              .where((e) => e['id'] is String)
              .map(DeviceInfo.fromJson)
              .toList()
        : const <DeviceInfo>[];
    return EvacLayout(
      leds(j['leds']),
      sensors: parsedSensors.isNotEmpty ? parsedSensors : kSensorCatalog,
      devices: parsedDevices.isNotEmpty ? parsedDevices : kDeviceCatalog,
      sensorsFromBoard: parsedSensors.isNotEmpty,
    );
  }
}

class Span {
  final double start; // cm from the west end
  final double end;
  final String seenBy;
  const Span(this.start, this.end, this.seenBy);
  double get thickness => end - start;
}

class EvacStatus {
  final bool haz;
  final bool quake;
  final bool lobbyBlocked;
  final String lobby; // NORTH / SOUTH / OFF / TRAP
  final Map<String, Span> span; // hall -> blockage
  final List<String> closed; // closed exits, e.g. ["E1"]
  final List<String> smoke; // halls with smoke / gas
  final List<String> fire; // halls with fire
  final String leds; // one char per LED: G go, B blocked, T no way out, . off
  final Map<String, double> temps;
  final Map<String, double> cm;
  final String scene;

  /// Sensor health from the same answer; [HealthReport.none] from older firmware.
  final HealthReport health;

  const EvacStatus({
    required this.haz,
    required this.quake,
    required this.lobbyBlocked,
    required this.lobby,
    required this.span,
    required this.closed,
    required this.smoke,
    required this.fire,
    required this.leds,
    required this.temps,
    required this.cm,
    required this.scene,
    this.health = HealthReport.none,
  });

  static const EvacStatus allClear = EvacStatus(
    haz: false,
    quake: false,
    lobbyBlocked: false,
    lobby: 'OFF',
    span: {},
    closed: [],
    smoke: [],
    fire: [],
    leds: '',
    temps: {},
    cm: {},
    scene: '',
  );

  factory EvacStatus.fromJson(Map<String, dynamic> j) {
    final spans = <String, Span>{};
    (j['span'] as Map<String, dynamic>? ?? {}).forEach((k, v) {
      final l = v as List<dynamic>;
      spans[k] = Span((l[0] as num).toDouble(), (l[1] as num).toDouble(), l[2] as String);
    });
    Map<String, double> nums(Object? m) => {
      for (final e in (m as Map<String, dynamic>? ?? {}).entries)
        if (e.value is num) e.key: (e.value as num).toDouble(),
    };
    List<String> strs(Object? l) => (l as List<dynamic>? ?? []).whereType<String>().toList();
    return EvacStatus(
      haz: j['haz'] as bool? ?? false,
      quake: j['quake'] as bool? ?? false,
      lobbyBlocked: j['lobby_blocked'] as bool? ?? false,
      lobby: j['lobby'] as String? ?? 'OFF',
      span: spans,
      closed: strs(j['closed']),
      smoke: strs(j['smoke']),
      fire: strs(j['fire']),
      leds: j['leds'] as String? ?? '',
      temps: nums(j['temps']),
      cm: nums(j['cm']),
      scene: j['scene'] as String? ?? '',
      health: HealthReport.fromStatusJson(j),
    );
  }

  /// State of LED #n: 'G' way out, 'B' blocked, 'T' no way out, '.' off.
  String ledAt(int n) => (n >= 1 && n <= leds.length) ? leds[n - 1] : '.';

  bool get trapped => leds.contains('T');

  /// Plain-language list of what is happening, most important first.
  List<String> messages() {
    final m = <String>[];
    const hallName = {'upper': 'upper hallway', 'lower': 'lower hallway'};
    if (quake) m.add('Earthquake detected - move calmly, watch for falling objects');
    for (final h in fire) {
      final t = temps[h == 'upper' ? 'T1' : 'T2'];
      m.add('FIRE in the ${hallName[h] ?? h}${t != null ? ' (${t.toStringAsFixed(1)} °C)' : ''}');
    }
    for (final h in smoke) {
      m.add('Smoke / gas in the ${hallName[h] ?? h} - stay low, avoid it');
    }
    span.forEach((h, s) {
      m.add(
        'Blockage in the ${hallName[h] ?? h} at ${_cm(s.start)}–${_cm(s.end)} cm '
        '(${s.thickness.toStringAsFixed(1)} cm thick)',
      );
    });
    for (final e in closed) {
      m.add('Exit $e is blocked - use another exit');
    }
    if (lobbyBlocked) m.add('The lobby is blocked');
    if (trapped) m.add('Some areas have NO safe way out (red) - stay put and wait for help');
    return m;
  }

  static String _cm(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
}

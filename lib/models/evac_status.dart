/// What the ESP32 reports on /status: only whether there is a hazard, and which
/// sensors report one (for the alarm: a new sensor sounds again after Silence).
///
/// The ESP32 decides everything (blockages, routes, LEDs). The app never makes
/// up a hazard of its own.
class EvacStatus {
  /// The ESP32 reports a hazard: evacuate.
  final bool haz;

  /// Sensors reporting a hazard now, e.g. ["MQ1", "V10"]. Not shown to people.
  final List<String> on;

  const EvacStatus({required this.haz, this.on = const []});

  static const allClear = EvacStatus(haz: false);

  /// null when the answer has no true/false "haz" (never throws).
  static EvacStatus? fromJson(Object? j) {
    if (j is! Map<String, dynamic>) return null;
    final haz = j['haz'];
    if (haz is! bool) return null;
    final on = j['on'];
    return EvacStatus(haz: haz, on: on is List ? on.whereType<String>().toList() : const []);
  }
}

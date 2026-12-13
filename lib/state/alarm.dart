import 'package:flutter/foundation.dart';

import '../models/evac_status.dart';
import '../services/alarm_sound.dart';
import '../services/evac_source.dart';

/// The web alarm. It sounds while the ESP32 reports a hazard, until the user
/// presses Silence or the ESP32 no longer reports a hazard.
///
/// Silence covers the sensors reporting at that moment. A sensor that starts
/// reporting afterwards (a new hazard) sounds again. The all clear resets.
class AlarmController extends ChangeNotifier {
  final EvacSource source;
  final AlarmSound sound;

  Set<String> _active = const {};
  Set<String> _silenced = const {};
  bool _playing = false;
  bool _blocked = false;

  AlarmController(this.source, {AlarmSound? sound}) : sound = sound ?? AlarmSound.create() {
    source.addListener(_update);
    _update();
  }

  /// The ESP32 reports a hazard (the last report while the link is down).
  bool get hazard => _active.isNotEmpty;

  /// The tone should be playing now.
  bool get sounding => _active.any((k) => !_silenced.contains(k));

  /// A hazard is active but the user silenced the tone.
  bool get silenced => hazard && !sounding;

  /// The browser is holding the tone back until the user taps the page.
  bool get soundBlocked => _blocked;

  /// The browser already lets this page play sound (after a click or tap).
  bool get soundAllowed => sound.allowed;

  /// What the ESP32 reports, as keys: a new key means a new hazard.
  static Set<String> hazardKeys(EvacStatus s) => s.haz ? {'hazard', ...s.on} : const {};

  void silence() {
    _silenced = {..._active};
    _update();
  }

  /// Call from a click or tap so the browser lets the tone play.
  Future<void> enableSound() async {
    await sound.unlock();
    _update();
  }

  void _update() {
    _active = hazardKeys(source.status);
    if (_active.isEmpty) _silenced = const {};
    final want = sounding;
    if (want && !_playing) sound.start();
    if (!want && _playing) sound.stop();
    _playing = want;
    _blocked = want && sound.blocked;
    notifyListeners();
  }

  @override
  void dispose() {
    source.removeListener(_update);
    sound.stop();
    super.dispose();
  }
}

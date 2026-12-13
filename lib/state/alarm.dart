import 'package:flutter/foundation.dart';

import '../models/evac_models.dart';
import '../services/alarm_sound.dart';
import '../services/evac_source.dart';

/// The web alarm. It sounds while the ESP32 reports a hazard, until the user
/// presses Silence or the ESP32 no longer reports a hazard.
///
/// Silence covers the hazards reported at that moment. A new kind of hazard
/// (new fire, smoke, blockage, closed exit, quake, lobby, trapped area) sounds
/// again. The all clear resets everything.
class AlarmController extends ChangeNotifier {
  final EvacSource source;
  final AlarmSound sound;

  Set<String> _active = const {};
  Set<String> _silenced = const {};
  bool _playing = false;
  bool _blocked = false;
  bool _enabled = true;

  AlarmController(this.source, {AlarmSound? sound}) : sound = sound ?? AlarmSound.create() {
    source.addListener(_update);
    _update();
  }

  /// The ESP32 reports a hazard (the last known state while the link is down).
  bool get hazard => _active.isNotEmpty;

  /// The tone should be playing now.
  bool get sounding => _enabled && _active.any((k) => !_silenced.contains(k));

  /// Off while nobody is signed in (the map is behind the sign-in screen).
  bool get enabled => _enabled;
  set enabled(bool v) {
    if (v == _enabled) return;
    _enabled = v;
    _update();
  }

  /// A hazard is active but the user silenced the tone.
  bool get silenced => hazard && _active.every(_silenced.contains);

  /// The browser is holding the tone back until the user taps the page.
  bool get soundBlocked => _blocked;

  /// Things the ESP32 reports, as keys: a new key means a new hazard.
  static Set<String> hazardKeys(EvacStatus s) {
    if (!s.haz) return const {};
    return {
      'hazard',
      if (s.quake) 'quake',
      for (final h in s.fire) 'fire:$h',
      for (final h in s.smoke) 'smoke:$h',
      for (final h in s.span.keys) 'block:$h',
      for (final e in s.closed) 'exit:$e',
      if (s.lobbyBlocked) 'lobby',
      if (s.trapped) 'trapped',
    };
  }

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

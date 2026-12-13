import 'alarm_sound_stub.dart' if (dart.library.js_interop) 'alarm_sound_web.dart' as impl;

/// The alarm tone. On the web it is a two-tone siren made with Web Audio
/// (no sound file needed); elsewhere the system alert sound repeats.
abstract class AlarmSound {
  /// Start the tone (does nothing if already playing).
  void start();

  /// Stop the tone.
  void stop();

  /// True while the tone should play but the browser has not allowed sound yet
  /// (browsers only allow sound after the user has clicked or tapped the page).
  bool get blocked;

  /// The browser already lets this page play sound (always true outside the web).
  bool get allowed;

  /// Call from a click or tap: lets the browser play sound.
  Future<void> unlock();

  static AlarmSound create() => impl.createAlarmSound();
}

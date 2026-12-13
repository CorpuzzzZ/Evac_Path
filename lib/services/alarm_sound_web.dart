import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'alarm_sound.dart';

AlarmSound createAlarmSound() => _WebAlarmSound();

/// Two-tone siren (880 / 660 Hz) made with Web Audio.
class _WebAlarmSound implements AlarmSound {
  web.AudioContext? _ctx;
  web.OscillatorNode? _osc;
  web.GainNode? _gain;
  Timer? _swap;
  bool _on = false;
  bool _high = true;

  web.AudioContext _context() => _ctx ??= web.AudioContext();

  @override
  void start() {
    if (_on) return;
    _on = true;
    final ctx = _context();
    ctx.resume();
    final gain = ctx.createGain();
    gain.gain.value = 0.12;
    gain.connect(ctx.destination);
    final osc = ctx.createOscillator();
    osc.type = 'square';
    osc.frequency.value = 880;
    osc.connect(gain);
    osc.start();
    _osc = osc;
    _gain = gain;
    _swap = Timer.periodic(const Duration(milliseconds: 450), (_) {
      _high = !_high;
      _osc?.frequency.setValueAtTime(_high ? 880 : 660, ctx.currentTime);
    });
  }

  @override
  void stop() {
    if (!_on) return;
    _on = false;
    _swap?.cancel();
    _swap = null;
    _osc?.stop();
    _osc?.disconnect();
    _gain?.disconnect();
    _osc = null;
    _gain = null;
  }

  @override
  bool get blocked => _on && _ctx != null && _ctx!.state != 'running';

  @override
  bool get allowed => _ctx != null && _ctx!.state == 'running';

  @override
  Future<void> unlock() async {
    await _context().resume().toDart;
  }
}

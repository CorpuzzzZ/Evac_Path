import 'dart:async';

import 'package:flutter/services.dart';

import 'alarm_sound.dart';

AlarmSound createAlarmSound() => _SystemAlarmSound();

class _SystemAlarmSound implements AlarmSound {
  Timer? _t;

  @override
  void start() {
    if (_t != null) return;
    void beep() => SystemSound.play(SystemSoundType.alert);
    beep();
    _t = Timer.periodic(const Duration(milliseconds: 1500), (_) => beep());
  }

  @override
  void stop() {
    _t?.cancel();
    _t = null;
  }

  @override
  bool get blocked => false;

  @override
  bool get allowed => true;

  @override
  Future<void> unlock() async {}
}

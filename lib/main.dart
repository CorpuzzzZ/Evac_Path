import 'package:flutter/material.dart';

import 'screens/evac_screen.dart';
import 'services/evac_source.dart';
import 'state/alarm.dart';
import 'theme.dart';

/// EvacPath web: shows EVACUATE + an alarm while the ESP32 reports a hazard.
/// One page, no sign-in. The ESP32 decides everything; the LEDs in the
/// building show the way out.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final source = EvacSource();
  await source.init();
  runApp(EvacPathApp(source: source, alarm: AlarmController(source)));
}

class EvacPathApp extends StatelessWidget {
  final EvacSource source;
  final AlarmController alarm;
  const EvacPathApp({super.key, required this.source, required this.alarm});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'EvacPath',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: EvacScreen(source: source, alarm: alarm),
    );
  }
}

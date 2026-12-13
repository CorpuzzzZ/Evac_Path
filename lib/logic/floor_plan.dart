import 'dart:ui';

import '../models/evac_models.dart';
import '../models/sensor_health.dart';

/// Floor plan of the EvacPath miniature in cm (60 x 36 board, north up).
class FloorPlan {
  static const double width = 60;
  static const double height = 36;

  // what the map shows (a margin around the board for the exit labels)
  static const Rect view = Rect.fromLTWH(-6, -3, 72, 42);

  static const Rect upperHall = Rect.fromLTWH(0, 7.5, 60, 6.75);
  static const Rect lowerHall = Rect.fromLTWH(0, 21.75, 60, 6.75);
  static const Rect lobby = Rect.fromLTWH(24.375, 14.25, 11.25, 7.5);
  static const Rect roomQ = Rect.fromLTWH(7.5, 14.25, 16.875, 7.5);
  static const Rect roomR = Rect.fromLTWH(35.625, 14.25, 16.875, 7.5);
  static const Rect roomsTop = Rect.fromLTWH(0, 0, 60, 7.5);
  static const Rect roomsBottom = Rect.fromLTWH(0, 28.5, 60, 7.5);

  /// 16 small rooms, 7.5 x 7.5 cm: A-H along the north wall, I-P along the south wall.
  static final Map<String, Rect> rooms = {
    for (var i = 0; i < 8; i++) 'ABCDEFGH'[i]: Rect.fromLTWH(i * 7.5, 0, 7.5, 7.5),
    for (var i = 0; i < 8; i++) 'IJKLMNOP'[i]: Rect.fromLTWH(i * 7.5, 28.5, 7.5, 7.5),
  };

  /// Doorways (x from .. to, cm) on the hallway side: two per small room,
  /// two on the north side of Q and of R.
  static final List<(double, double, double)> doors = [
    for (var i = 0; i < 8; i++) ...[
      (i * 7.5 + 1.2, i * 7.5 + 2.5, 7.5),
      (i * 7.5 + 5.0, i * 7.5 + 6.3, 7.5),
      (i * 7.5 + 1.2, i * 7.5 + 2.5, 28.5),
      (i * 7.5 + 5.0, i * 7.5 + 6.3, 28.5),
    ],
    (10.1, 12.8, 14.25),
    (16.7, 19.5, 14.25),
    (38.2, 41.0, 14.25),
    (44.8, 47.6, 14.25),
  ];

  /// Open corridor at each end, between the two hallways (the exit legs run through it).
  static const Rect westEnd = Rect.fromLTWH(0, 14.25, 7.5, 7.5);
  static const Rect eastEnd = Rect.fromLTWH(52.5, 14.25, 7.5, 7.5);

  // exit legs between the halls at both ends
  static const Map<String, Rect> exitLeg = {
    'E1': Rect.fromLTWH(0, 14.25, 7.5, 3),
    'E2': Rect.fromLTWH(0, 18.75, 7.5, 3),
    'E3': Rect.fromLTWH(52.5, 14.25, 7.5, 3),
    'E4': Rect.fromLTWH(52.5, 18.75, 7.5, 3),
  };
  static const Map<String, String> exitHall = {'E1': 'upper', 'E2': 'lower', 'E3': 'upper', 'E4': 'lower'};
  static const List<String> exits = ['E1', 'E2', 'E3', 'E4'];

  static double hallMid(String hall) => hall == 'upper' ? 10.875 : 25.125;
  static Rect hallRect(String hall) => hall == 'upper' ? upperHall : lowerHall;

  static double exitY(String e) => exitLeg[e]!.center.dy;
  static bool exitIsWest(String e) => e == 'E1' || e == 'E2';

  /// Where an exit label sits (outside the board).
  static Offset exitLabel(String e) => Offset(exitIsWest(e) ? -3 : 63, exitY(e));

  static const Map<String, double> _rowY = {
    'Strip 1': 8.6,
    'Strip 2': 13.05,
    'Strip 3': 22.9,
    'Strip 4': 27.3,
    'E1 exit': 15.75,
    'E3 exit': 15.75,
    'E2 exit': 20.25,
    'E4 exit': 20.25,
  };

  /// Where an LED is drawn on the map.
  static Offset ledPos(LedInfo l) {
    if (l.piece == 'Lobby W') return Offset(27.0, l.n == 73 ? 19.7 : 16.3);
    if (l.piece == 'Lobby E') return Offset(32.9, l.n == 75 ? 16.3 : 19.7);
    return Offset(l.x.clamp(0.9, 59.1), _rowY[l.piece] ?? hallMid(l.hall));
  }

  /// Which area a tapped point is in: 'upper', 'lower' or 'lobby'.
  static String areaAt(Offset p) {
    if (lobby.contains(p)) return 'lobby';
    if (p.dy < 18) return 'upper';
    return 'lower';
  }

  // ---- sensors (Sensors mode markers + unverified areas)

  /// The west / east end corridors that V6 / V7 watch (the "end link"). V6 / V7 sit
  /// at the south end of the corridor and look north across both exit rows.
  static const Rect westLink = westEnd;
  static const Rect eastLink = eastEnd;

  /// Fixed marker positions from the model's layout drawing, for sensors whose spot
  /// the ESP32 does not send.
  static const Map<String, Offset> _fixedPos = {
    'V5': Offset(30, 15.0),
    'V6': Offset(3.7, 21.1),
    'V7': Offset(56.3, 21.1),
    'MQ1': Offset(25.9, 7.9),
    'T1': Offset(34.0, 7.9),
    'T2': Offset(25.9, 28.0),
    'MQ2': Offset(34.0, 28.0),
  };

  /// Where a sensor is drawn: exit sensors at the inner end of their leg (V1/V2 sit
  /// 8 cm, V3/V4 6 cm from the board edge), hall sensors at their x from /layout.
  static Offset? sensorPos(SensorInfo s) {
    double hx(double fallback) => (s.x ?? fallback).clamp(1.2, 58.8);
    final fixed = _fixedPos[s.id];
    if (fixed != null) return fixed;
    switch (s.area) {
      case 'E1':
      case 'E2':
        return Offset(6.9, exitY(s.area));
      case 'E3':
      case 'E4':
        return Offset(53.0, exitY(s.area));
      case 'lobby':
        return Offset(30, lobby.top + 0.75);
      case 'west_link':
        return Offset(3.7, westLink.bottom - 0.65);
      case 'east_link':
        return Offset(56.3, eastLink.bottom - 0.65);
      case 'upper':
      case 'lower':
        // whole-hall sensors (smoke / heat) have no x: put them where nothing else is drawn
        final fallback = switch (s.type) {
          'mq2' => 11.0,
          'ds18b20' => 49.0,
          _ => 30.0,
        };
        return Offset(hx(fallback), hallMid(s.area));
      case 'building':
        return const Offset(9, 3.75);
    }
    return null;
  }

  /// The floor area a sensor watches (null = whole building / nothing to shade).
  static Rect? areaRect(String area) => switch (area) {
    'E1' || 'E2' || 'E3' || 'E4' => exitLeg[area],
    'lobby' => lobby,
    'west_link' => westLink,
    'east_link' => eastLink,
    'upper' => upperHall,
    'lower' => lowerHall,
    _ => null,
  };

  /// Areas an LED's arrow relies on: its hall / exit leg / the lobby, and for exit
  /// legs the end link on the same side.
  static List<String> ledAreas(LedInfo l) {
    if (l.type == 'lobby') return const ['lobby'];
    if (l.type == 'exit') {
      final e = l.piece.substring(0, 2);
      return [e, exitIsWest(e) ? 'west_link' : 'east_link'];
    }
    return [l.hall];
  }

  static const Map<String, String> areaName = {
    'E1': 'Exit E1',
    'E2': 'Exit E2',
    'E3': 'Exit E3',
    'E4': 'Exit E4',
    'lobby': 'Lobby',
    'west_link': 'West end link',
    'east_link': 'East end link',
    'upper': 'Upper hallway',
    'lower': 'Lower hallway',
    'building': 'Whole building',
  };
}

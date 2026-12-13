import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../data/board_layout.dart';
import '../models/evac_models.dart';
import '../models/sensor_health.dart';

/// The ESP32 is the only source of truth. The app polls its /layout and
/// /status answers and shows them; it never makes up a hazard, a blockage,
/// an LED state or a sensor reading of its own.
class EvacSource extends ChangeNotifier {
  String address = '192.168.4.1';

  /// Drawn from the built-in copy until the board sends its own /layout.
  EvacLayout layout = EvacLayout.fromJson(jsonDecode(builtInLayoutJson));
  EvacStatus status = EvacStatus.allClear;

  DateTime? lastOk;
  String? error;
  bool _layoutFromBoard = false;
  Timer? _timer;
  bool _busy = false;
  bool _disposed = false;
  int _epoch = 0;
  final http.Client _client;

  /// How often to ask the board. Null: only when [pollNow] is called (tests).
  final Duration? pollEvery;
  final DateTime Function() _now;

  EvacSource({http.Client? client, this.pollEvery = const Duration(seconds: 1), DateTime Function()? clock})
    : _client = client ?? http.Client(),
      _now = clock ?? DateTime.now;

  Future<void> init() async {
    final p = await SharedPreferences.getInstance();
    if (_disposed) return;
    address = p.getString('esp32_address') ?? address;
    _start();
  }

  bool get connected => lastOk != null && _now().difference(lastOk!).inSeconds <= 4;

  int get secondsSinceUpdate => lastOk == null ? -1 : _now().difference(lastOk!).inSeconds;

  /// Connected / Connection lost (showing last-known data) / Unknown (nothing yet).
  LinkState get link {
    if (lastOk == null) return LinkState.unknown;
    return connected ? LinkState.connected : LinkState.connectionLost;
  }

  /// Sensor health merged with the sensor list. While the link is down every
  /// sensor is unknown, but the last-known values and their age are kept.
  HealthSnapshot get health => HealthSnapshot.merge(
    catalog: layout.sensors,
    deviceCatalog: layout.devices,
    report: status.health,
    link: link,
    secondsSinceUpdate: secondsSinceUpdate,
  );

  Future<void> setAddress(String a) async {
    address = cleanAddress(a);
    (await SharedPreferences.getInstance()).setString('esp32_address', address);
    if (_disposed) return;
    _layoutFromBoard = false;
    _start();
  }

  static String cleanAddress(String a) => a.trim().replaceAll(RegExp(r'^https?://'), '').replaceAll(RegExp(r'/+$'), '');

  void _start() {
    if (_disposed) return;
    _epoch++;
    _timer?.cancel();
    error = null;
    status = EvacStatus.allClear;
    lastOk = null;
    notifyListeners();
    _poll();
    final every = pollEvery;
    if (every != null) _timer = Timer.periodic(every, (_) => _poll());
  }

  Uri _uri(String path) => Uri.parse('http://$address/$path');

  /// Ask the board now, after any poll already under way (tests).
  @visibleForTesting
  Future<void> pollNow() async {
    while (_busy) {
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
    await _poll();
  }

  Future<void> _poll() async {
    if (_disposed || _busy) return;
    _busy = true;
    final pollEpoch = _epoch;
    try {
      if (!_layoutFromBoard) {
        final r = await _client.get(_uri('layout')).timeout(const Duration(seconds: 3));
        if (_disposed || pollEpoch != _epoch) return;
        if (r.statusCode == 200) {
          final l = parseLayout(r.body);
          if (l != null) {
            layout = l;
            _layoutFromBoard = true;
          }
        }
      }
      final r = await _client.get(_uri('status')).timeout(const Duration(seconds: 3));
      if (_disposed || pollEpoch != _epoch) return;
      if (r.statusCode == 200) {
        final s = parseStatus(r.body);
        if (s == null) {
          // keep the last good data; it ages and becomes "connection lost"
          error = 'The ESP32 sent data the app cannot read';
        } else {
          status = s;
          lastOk = _now();
          error = null;
        }
      } else {
        error = 'ESP32 answered ${r.statusCode}';
      }
    } catch (e) {
      if (!_disposed && pollEpoch == _epoch) {
        error = 'Cannot reach the ESP32 at $address';
      }
    } finally {
      _busy = false;
      if (!_disposed && pollEpoch == _epoch) notifyListeners();
    }
  }

  /// null when the text is not a usable /status answer (never throws).
  static EvacStatus? parseStatus(String body) {
    try {
      final j = jsonDecode(body);
      return j is Map<String, dynamic> ? EvacStatus.fromJson(j) : null;
    } catch (_) {
      return null;
    }
  }

  /// null when the text is not a usable /layout answer (never throws).
  static EvacLayout? parseLayout(String body) {
    try {
      final l = EvacLayout.fromJson(jsonDecode(body));
      return l.leds.isEmpty ? null : l;
    } catch (_) {
      return null;
    }
  }

  /// One-off check for the settings screen.
  Future<String> testConnection(String addr) async {
    final clean = cleanAddress(addr);
    try {
      final r = await _client.get(Uri.parse('http://$clean/status')).timeout(const Duration(seconds: 3));
      if (r.statusCode == 200) {
        final s = parseStatus(r.body);
        if (s == null) return 'The ESP32 answered, but the app cannot read its data.';
        return 'Connected! ${s.haz ? 'Hazard active' : 'All clear'}.';
      }
      return 'The ESP32 answered with code ${r.statusCode}.';
    } catch (_) {
      return 'No answer. Is this device on the "EvacPath" Wi-Fi and evac_sim.py running?';
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _epoch++;
    _timer?.cancel();
    _client.close();
    super.dispose();
  }
}

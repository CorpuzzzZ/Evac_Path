import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/evac_status.dart';

/// Connected / connection lost (showing the last report) / unknown (nothing yet).
enum LinkState { unknown, connected, connectionLost }

/// The ESP32 is the only source of truth. The app asks its /status every few
/// seconds and shows the answer; it never makes up a hazard of its own.
///
/// It asks rarely and the answer is tiny on purpose: the ESP32 has little
/// memory for Wi-Fi next to its sensor program.
class EvacSource extends ChangeNotifier {
  static const defaultAddress = '192.168.4.1';

  String address = defaultAddress;
  EvacStatus status = EvacStatus.allClear;

  DateTime? lastOk;
  String? error;
  Timer? _timer;
  bool _busy = false;
  bool _disposed = false;
  int _epoch = 0;
  final http.Client _client;

  /// How often to ask the ESP32. Null: only when [pollNow] is called (tests).
  final Duration? pollEvery;

  /// No answer for this long = connection lost (three missed answers).
  final Duration lostAfter;
  final DateTime Function() _now;

  EvacSource({
    http.Client? client,
    this.pollEvery = const Duration(seconds: 2),
    this.lostAfter = const Duration(seconds: 7),
    DateTime Function()? clock,
  }) : _client = client ?? http.Client(),
       _now = clock ?? DateTime.now;

  Future<void> init() async {
    final p = await SharedPreferences.getInstance();
    if (_disposed) return;
    address = p.getString('esp32_address') ?? address;
    _start();
  }

  bool get connected => lastOk != null && _now().difference(lastOk!) <= lostAfter;

  int get secondsSinceUpdate => lastOk == null ? -1 : _now().difference(lastOk!).inSeconds;

  LinkState get link {
    if (lastOk == null) return LinkState.unknown;
    return connected ? LinkState.connected : LinkState.connectionLost;
  }

  Future<void> setAddress(String a) async {
    address = cleanAddress(a);
    (await SharedPreferences.getInstance()).setString('esp32_address', address);
    if (_disposed) return;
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

  /// Ask the ESP32 now, after any request already under way (tests).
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
      final r = await _client.get(Uri.parse('http://$address/status')).timeout(const Duration(seconds: 3));
      if (_disposed || pollEpoch != _epoch) return;
      if (r.statusCode == 200) {
        final s = parseStatus(r.body);
        if (s == null) {
          // keep the last good report; it ages and becomes "connection lost"
          error = 'The ESP32 sent data the app cannot read';
        } else {
          status = s;
          lastOk = _now();
          error = null;
        }
      } else {
        error = 'ESP32 answered ${r.statusCode}';
      }
    } catch (_) {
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
      return EvacStatus.fromJson(jsonDecode(body));
    } catch (_) {
      return null;
    }
  }

  /// One-off check for the connection settings.
  Future<String> testConnection(String addr) async {
    final clean = cleanAddress(addr);
    try {
      final r = await _client.get(Uri.parse('http://$clean/status')).timeout(const Duration(seconds: 3));
      if (r.statusCode == 200) {
        final s = parseStatus(r.body);
        if (s == null) return 'The ESP32 answered, but the app cannot read its data.';
        return 'Connected! ${s.haz ? 'Hazard reported' : 'All clear'}.';
      }
      return 'The ESP32 answered with code ${r.statusCode}.';
    } catch (_) {
      return 'No answer. Is this device on the "EvacPath" Wi-Fi and the ESP32 switched on?';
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

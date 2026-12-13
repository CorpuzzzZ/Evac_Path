import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/sensor_health.dart';
import '../services/evac_source.dart';

// Maintenance activities and their history.
//
// Stored ONLY on this phone / computer (shared_preferences key
// 'evac_maintenance_v1'). It does not sync between devices. The current health
// of a sensor always comes from the ESP32 - nothing here
// can make a sensor healthy. An activity is Resolved only after fresh data has
// shown the sensor healthy for long enough (see [VerifyRule]).

enum ActivityState {
  open('Open'),
  inProgress('In progress'),
  waitingForPart('Waiting for part'),
  readyToVerify('Ready to verify'),
  resolved('Resolved');

  final String label;
  const ActivityState(this.label);

  static ActivityState parse(Object? v) =>
      ActivityState.values.firstWhere((s) => s.name == v, orElse: () => ActivityState.open);
}

/// "What did you find?"
const kFindings = [
  'Loose wire',
  'Broken jumper',
  'Wrong channel/connection',
  'Sensor replaced',
  'Sensor repositioned',
  'Waiting for part',
  'No fault found',
  'Other',
];

enum VerifyResult {
  verified('Verified - stable healthy data'),
  failed('Still not healthy'),
  noConnection('Waiting for connection'),
  inconclusive('No stable result'),
  cancelled('Cancelled'),
  pausedByHazard('Stopped - hazard active');

  final String label;
  const VerifyResult(this.label);

  static VerifyResult parse(Object? v) =>
      VerifyResult.values.firstWhere((s) => s.name == v, orElse: () => VerifyResult.inconclusive);
}

/// Resolved needs fresh ESP32 data showing the sensor healthy for at least
/// [seconds] AND in at least [updates] separate fresh answers (the app polls
/// /status once a second, so 10 s ≈ 10 answers; 8 allows for a missed poll).
///
/// The app never sends anything to the ESP32: the firmware already retries an
/// offline part every 10 s (RETRY_S) and re-checks it for ~5 s after it answers.
/// So a sensor that is still warning / broken is reported as failed only after
/// [retryWindowSeconds] (one firmware retry has happened), or at once if it
/// drops out again after a healthy streak had started.
class VerifyRule {
  static const seconds = 10;
  static const updates = 8;
  static const retryWindowSeconds = 12;

  /// Unknown (e.g. "reconnected - checking", MQ-2 warm-up) for this long
  /// without a stable healthy result ends the attempt as inconclusive.
  static const unknownTimeoutSeconds = 90;
}

class VerifyAttempt {
  final DateTime at;
  final VerifyResult result;
  final String? detail;
  final int healthyUpdates;
  final int healthySeconds;

  const VerifyAttempt({
    required this.at,
    required this.result,
    this.detail,
    this.healthyUpdates = 0,
    this.healthySeconds = 0,
  });

  Map<String, dynamic> toJson() => {
    'at': at.toIso8601String(),
    'result': result.name,
    'detail': detail,
    'healthyUpdates': healthyUpdates,
    'healthySeconds': healthySeconds,
  };

  static VerifyAttempt fromJson(Map<String, dynamic> j) => VerifyAttempt(
    at: DateTime.tryParse('${j['at']}') ?? DateTime.fromMillisecondsSinceEpoch(0),
    result: VerifyResult.parse(j['result']),
    detail: j['detail'] is String ? j['detail'] as String : null,
    healthyUpdates: j['healthyUpdates'] is int ? j['healthyUpdates'] as int : 0,
    healthySeconds: j['healthySeconds'] is int ? j['healthySeconds'] as int : 0,
  );
}

class LogEntry {
  final DateTime at;
  final String text;
  const LogEntry(this.at, this.text);
  Map<String, dynamic> toJson() => {'at': at.toIso8601String(), 'text': text};
  static LogEntry fromJson(Map<String, dynamic> j) =>
      LogEntry(DateTime.tryParse('${j['at']}') ?? DateTime.fromMillisecondsSinceEpoch(0), '${j['text'] ?? ''}');
}

class MaintenanceActivity {
  final String id;
  final String targetId; // V6, MQ1, TCA ...
  final String targetKind; // sensor / device
  final String targetType; // vl53l0x / mq2 / ds18b20 / mpu6050 / multiplexer
  final String targetName;
  ActivityState state;

  /// Verification could not finish because the ESP32 was not reachable.
  bool waitingForConnection;
  final DateTime startedAt; // this phone / computer's clock
  DateTime updatedAt;
  DateTime? resolvedAt;
  final String user;

  // what was known when the activity started
  final DateTime? firstSeenByApp; // when this app first saw the fault (if it was watching)
  final String? detectedStatus;
  final String? detectedCode;
  final String? detectedMessage;
  final int? detectedUptimeMs; // ESP32 uptime at start
  final int? lastOkUptimeMs; // ESP32 uptime of the last good reading

  final Set<int> stepsDone;
  String? finding;
  String note;

  /// Latest error seen while verifying (kept when a retest fails).
  String? lastError;
  final List<VerifyAttempt> attempts;
  final List<LogEntry> log;

  MaintenanceActivity({
    required this.id,
    required this.targetId,
    required this.targetKind,
    required this.targetType,
    required this.targetName,
    required this.state,
    required this.startedAt,
    required this.updatedAt,
    required this.user,
    this.waitingForConnection = false,
    this.resolvedAt,
    this.firstSeenByApp,
    this.detectedStatus,
    this.detectedCode,
    this.detectedMessage,
    this.detectedUptimeMs,
    this.lastOkUptimeMs,
    Set<int>? stepsDone,
    this.finding,
    this.note = '',
    this.lastError,
    List<VerifyAttempt>? attempts,
    List<LogEntry>? log,
  }) : stepsDone = stepsDone ?? {},
       attempts = attempts ?? [],
       log = log ?? [];

  bool get active => state != ActivityState.resolved;

  Map<String, dynamic> toJson() => {
    'id': id,
    'targetId': targetId,
    'targetKind': targetKind,
    'targetType': targetType,
    'targetName': targetName,
    'state': state.name,
    'waitingForConnection': waitingForConnection,
    'startedAt': startedAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    'resolvedAt': resolvedAt?.toIso8601String(),
    'user': user,
    'firstSeenByApp': firstSeenByApp?.toIso8601String(),
    'detectedStatus': detectedStatus,
    'detectedCode': detectedCode,
    'detectedMessage': detectedMessage,
    'detectedUptimeMs': detectedUptimeMs,
    'lastOkUptimeMs': lastOkUptimeMs,
    'stepsDone': stepsDone.toList()..sort(),
    'finding': finding,
    'note': note,
    'lastError': lastError,
    'attempts': attempts.map((a) => a.toJson()).toList(),
    'log': log.map((l) => l.toJson()).toList(),
  };

  /// Throws on data that cannot be an activity (caller skips it).
  static MaintenanceActivity fromJson(Map<String, dynamic> j) {
    DateTime? t(Object? v) => v is String ? DateTime.tryParse(v) : null;
    String? s(Object? v) => v is String ? v : null;
    int? n(Object? v) => v is int ? v : null;
    List<Map<String, dynamic>> maps(Object? v) =>
        (v is List ? v : const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
    final started = t(j['startedAt'])!;
    return MaintenanceActivity(
      id: j['id'] as String,
      targetId: j['targetId'] as String,
      targetKind: s(j['targetKind']) ?? 'sensor',
      targetType: s(j['targetType']) ?? 'unknown',
      targetName: s(j['targetName']) ?? j['targetId'] as String,
      state: ActivityState.parse(j['state']),
      waitingForConnection: j['waitingForConnection'] == true,
      startedAt: started,
      updatedAt: t(j['updatedAt']) ?? started,
      resolvedAt: t(j['resolvedAt']),
      user: s(j['user']) ?? 'Not recorded',
      firstSeenByApp: t(j['firstSeenByApp']),
      detectedStatus: s(j['detectedStatus']),
      detectedCode: s(j['detectedCode']),
      detectedMessage: s(j['detectedMessage']),
      detectedUptimeMs: n(j['detectedUptimeMs']),
      lastOkUptimeMs: n(j['lastOkUptimeMs']),
      stepsDone: (j['stepsDone'] is List ? j['stepsDone'] as List : const []).whereType<int>().toSet(),
      finding: s(j['finding']),
      note: s(j['note']) ?? '',
      lastError: s(j['lastError']),
      attempts: maps(j['attempts']).map(VerifyAttempt.fromJson).toList(),
      log: maps(j['log']).map(LogEntry.fromJson).toList(),
    );
  }
}

/// A running retest / verification (one at a time).
class VerifySession {
  final String targetId;
  final String? activityId; // null = plain retest from the detail view
  final DateTime startedAt;
  DateTime? healthySince;
  DateTime? lastAt; // time of the latest fresh update
  int healthyUpdates = 0;
  VerifyAttempt? result; // set when finished
  String? lastSeen; // latest status words seen

  VerifySession({required this.targetId, required this.activityId, required this.startedAt});

  bool get running => result == null;

  double progress(DateTime now) {
    if (healthySince == null) return 0;
    final s = now.difference(healthySince!).inMilliseconds / 1000 / VerifyRule.seconds;
    final u = healthyUpdates / VerifyRule.updates;
    return (s < u ? s : u).clamp(0.0, 1.0);
  }
}

class MaintenanceStore extends ChangeNotifier {
  static const storageKey = 'evac_maintenance_v1';

  final DateTime Function() clock;
  MaintenanceStore({DateTime Function()? clock}) : clock = clock ?? DateTime.now;

  final List<MaintenanceActivity> activities = [];

  /// Entries that could not be read at start-up (kept out, never crash).
  int skippedOnLoad = 0;

  VerifySession? verify;

  /// A hazard is active: maintenance is paused (progress kept).
  bool paused = false;

  final Map<String, DateTime> _firstSeen = {};
  EvacSource? _source;
  DateTime? _lastOk;

  Future<void> init() async {
    final p = await SharedPreferences.getInstance();
    _load(p.getString(storageKey));
    notifyListeners();
  }

  void _load(String? raw) {
    activities.clear();
    skippedOnLoad = 0;
    if (raw == null) return;
    List<dynamic> list;
    try {
      final j = jsonDecode(raw);
      list = j is Map && j['activities'] is List ? j['activities'] as List : const [];
    } catch (_) {
      return; // damaged: start empty instead of crashing
    }
    for (final e in list) {
      try {
        activities.add(MaintenanceActivity.fromJson((e as Map).cast<String, dynamic>()));
      } catch (_) {
        skippedOnLoad++;
      }
    }
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(storageKey, jsonEncode({'version': 1, 'activities': activities.map((a) => a.toJson()).toList()}));
  }

  void _changed(MaintenanceActivity? a) {
    if (a != null) a.updatedAt = clock();
    _save();
    notifyListeners();
  }

  void _log(MaintenanceActivity a, String text) => a.log.add(LogEntry(clock(), text));

  // ---------------------------------------------------------------- queries
  MaintenanceActivity? activeFor(String targetId) {
    for (final a in activities) {
      if (a.targetId == targetId && a.active) return a;
    }
    return null;
  }

  MaintenanceActivity? byId(String id) {
    for (final a in activities) {
      if (a.id == id) return a;
    }
    return null;
  }

  /// Newest first; active ones before resolved ones.
  List<MaintenanceActivity> get history {
    final l = [...activities];
    l.sort((a, b) {
      if (a.active != b.active) return a.active ? -1 : 1;
      return b.startedAt.compareTo(a.startedAt);
    });
    return l;
  }

  int get activeCount => activities.where((a) => a.active).length;

  // ---------------------------------------------------------------- actions
  /// Continue the active activity for this sensor / device, or start a new one.
  /// A resolved activity is never reopened: a later fault gets a new record.
  MaintenanceActivity startOrContinue({
    required String targetId,
    required String targetKind,
    required String targetType,
    required String targetName,
    required String user,
    SensorHealth? health,
    DeviceHealth? device,
    int? uptimeMs,
  }) {
    final existing = activeFor(targetId);
    if (existing != null) return existing;
    final now = clock();
    final a = MaintenanceActivity(
      id: '$targetId-${now.microsecondsSinceEpoch}',
      targetId: targetId,
      targetKind: targetKind,
      targetType: targetType,
      targetName: targetName,
      state: ActivityState.open,
      startedAt: now,
      updatedAt: now,
      user: user,
      firstSeenByApp: _firstSeen[targetId],
      detectedStatus: (health?.status ?? device?.status)?.name,
      detectedCode: health?.errorCode ?? device?.errorCode,
      detectedMessage: health?.message ?? device?.message,
      detectedUptimeMs: uptimeMs,
      lastOkUptimeMs: health?.lastOkUptimeMs,
    );
    _log(a, 'Maintenance started by $user');
    activities.add(a);
    _changed(a);
    return a;
  }

  void toggleStep(MaintenanceActivity a, int step, bool done) {
    if (paused || !a.active) return;
    done ? a.stepsDone.add(step) : a.stepsDone.remove(step);
    if (a.state == ActivityState.open) {
      a.state = ActivityState.inProgress;
      _log(a, 'Work in progress');
    }
    _changed(a);
  }

  void setFinding(MaintenanceActivity a, String? f) {
    if (!a.active) return;
    a.finding = f;
    _changed(a);
  }

  void setNote(MaintenanceActivity a, String note) {
    if (!a.active) return;
    a.note = note.length > 300 ? note.substring(0, 300) : note;
    _changed(a);
  }

  void waitForPart(MaintenanceActivity a) {
    if (!a.active) return;
    a.state = ActivityState.waitingForPart;
    _log(a, 'Waiting for part');
    _changed(a);
  }

  void resumeWork(MaintenanceActivity a) {
    if (!a.active) return;
    a.state = ActivityState.inProgress;
    _log(a, 'Work resumed');
    _changed(a);
  }

  void readyToVerify(MaintenanceActivity a) {
    if (paused || !a.active) return;
    a.state = ActivityState.readyToVerify;
    _log(a, 'Ready to verify');
    _changed(a);
  }

  // ---------------------------------------------------------------- verification
  /// Watch fresh health data for [targetId]. With [activity] the result is saved
  /// to it; without, it is a plain retest. There is no way to resolve without it.
  void startVerify(String targetId, {MaintenanceActivity? activity}) {
    if (paused) return;
    if (verify?.running == true) _finish(VerifyResult.cancelled, 'Replaced by a new check');
    verify = VerifySession(targetId: targetId, activityId: activity?.id, startedAt: clock());
    if (activity != null) _log(activity, 'Verification started');
    notifyListeners();
  }

  void cancelVerify() {
    if (verify?.running == true) _finish(VerifyResult.cancelled, null);
  }

  /// Follow the ESP32 source (call once from main).
  void attach(EvacSource source) {
    _source?.removeListener(_onSource);
    _source = source..addListener(_onSource);
    _lastOk = source.lastOk;
  }

  void _onSource() {
    final s = _source!;
    final fresh = s.lastOk != null && s.lastOk != _lastOk;
    _lastOk = s.lastOk;
    onUpdate(s.health, haz: s.status.haz, fresh: fresh, at: clock());
  }

  /// One update from the ESP32. [fresh] = a new answer arrived.
  void onUpdate(HealthSnapshot snap, {required bool haz, required bool fresh, required DateTime at}) {
    // remember when the app first saw each fault
    if (snap.link == LinkState.connected && snap.reported) {
      for (final v in snap.sensors) {
        _seen(v.id, v.status, at);
      }
      for (final d in snap.devices) {
        _seen(d.id, d.status, at);
      }
    }
    // a hazard pauses maintenance (nothing is deleted)
    if (haz != paused) {
      paused = haz;
      for (final a in activities.where((a) => a.active)) {
        _log(a, haz ? 'Paused - hazard active' : 'Hazard cleared - maintenance can continue');
      }
      if (haz && verify?.running == true) _finish(VerifyResult.pausedByHazard, 'A hazard became active');
      _save();
      notifyListeners();
    }
    final v = verify;
    if (v == null || !v.running) return;

    if (snap.link != LinkState.connected) {
      _finish(VerifyResult.noConnection, 'The ESP32 is not answering');
      return;
    }
    if (!snap.reported) {
      _finish(VerifyResult.inconclusive, 'This ESP32 program does not report sensor health');
      return;
    }
    if (!fresh) return;
    final (status, msg) = _statusOf(snap, v.targetId);
    v.lastSeen = msg == null ? status.name : '${status.name}: $msg';
    v.lastAt = at;
    switch (status) {
      case HealthStatus.healthy:
        v.healthySince ??= at;
        v.healthyUpdates++;
        final secs = at.difference(v.healthySince!).inMilliseconds / 1000;
        if (secs >= VerifyRule.seconds && v.healthyUpdates >= VerifyRule.updates) {
          _finish(VerifyResult.verified, null);
          return;
        }
      case HealthStatus.warning:
      case HealthStatus.broken:
        final hadStreak = v.healthySince != null;
        v.healthySince = null;
        v.healthyUpdates = 0;
        if (hadStreak || at.difference(v.startedAt).inSeconds >= VerifyRule.retryWindowSeconds) {
          _finish(VerifyResult.failed, msg ?? status.name);
          return;
        }
      case HealthStatus.unknown:
        v.healthySince = null;
        v.healthyUpdates = 0;
        if (at.difference(v.startedAt).inSeconds >= VerifyRule.unknownTimeoutSeconds) {
          _finish(VerifyResult.inconclusive, msg ?? 'Status stayed unknown');
          return;
        }
    }
    notifyListeners();
  }

  void _seen(String id, HealthStatus st, DateTime at) {
    if (st == HealthStatus.healthy) {
      _firstSeen.remove(id);
    } else {
      _firstSeen.putIfAbsent(id, () => at);
    }
  }

  (HealthStatus, String?) _statusOf(HealthSnapshot snap, String id) {
    final s = snap.sensor(id);
    if (s != null) return (s.status, s.lastKnown.message ?? s.lastKnown.errorCode);
    final d = snap.device(id);
    if (d != null) return (d.status, d.lastKnown.message ?? d.lastKnown.errorCode);
    return (HealthStatus.unknown, 'Not in the sensor list');
  }

  void _finish(VerifyResult r, String? detail) {
    final v = verify!;
    final now = clock();
    final attempt = VerifyAttempt(
      at: now,
      result: r,
      detail: detail,
      healthyUpdates: v.healthyUpdates,
      healthySeconds: v.healthySince == null ? 0 : now.difference(v.healthySince!).inSeconds,
    );
    v.result = attempt;
    final a = v.activityId == null ? null : byId(v.activityId!);
    if (a != null && a.active) {
      a.attempts.add(attempt);
      switch (r) {
        case VerifyResult.verified:
          a.state = ActivityState.resolved;
          a.resolvedAt = now;
          a.waitingForConnection = false;
          a.lastError = null;
          _log(a, '${a.targetId} repaired and verified');
        case VerifyResult.failed:
          a.state = ActivityState.inProgress;
          a.waitingForConnection = false;
          a.lastError = detail;
          _log(a, 'Verification failed: ${detail ?? 'still not healthy'}');
        case VerifyResult.noConnection:
          a.waitingForConnection = true;
          _log(a, 'Verification waiting for connection');
        case VerifyResult.inconclusive:
        case VerifyResult.cancelled:
        case VerifyResult.pausedByHazard:
          _log(a, 'Verification ${r.label.toLowerCase()}');
      }
      _changed(a);
    } else {
      notifyListeners();
    }
  }

  @visibleForTesting
  void loadForTest(String? raw) => _load(raw);

  @override
  void dispose() {
    _source?.removeListener(_onSource);
    super.dispose();
  }
}

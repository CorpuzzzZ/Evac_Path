import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../data/maintenance_guides.dart';
import '../logic/health_view.dart';
import '../models/sensor_health.dart';
import '../state/maintenance.dart';
import '../theme.dart';
import 'common.dart';
import 'sensor_panels.dart' show HealthChip;

// Sensor detail, wiring guide, guided maintenance and its history.
// Health shown here always comes from the ESP32; the maintenance
// record is saved on this device only (no sync between devices).

String fmtTime(DateTime t) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
}

/// A sensor or a multiplexer, as one maintenance target.
class MaintTarget {
  final String id;
  final String kind; // sensor / device
  final String type;
  final String name;
  final String location;
  final HealthStatus status; // what is true now (unknown while the link is down)
  final HealthStatus lastKnownStatus;
  final String? message;
  final String? impact;
  final int consecutiveErrors;
  final SensorView? sensor;
  final DeviceView? device;

  const MaintTarget({
    required this.id,
    required this.kind,
    required this.type,
    required this.name,
    required this.location,
    required this.status,
    required this.lastKnownStatus,
    this.message,
    this.impact,
    this.consecutiveErrors = 0,
    this.sensor,
    this.device,
  });

  static MaintTarget? of(HealthSnapshot snap, String id) {
    final s = snap.sensor(id);
    if (s != null) {
      final h = s.lastKnown;
      return MaintTarget(
        id: id,
        kind: 'sensor',
        type: s.info.type,
        name: s.info.name,
        location: s.info.location,
        status: s.status,
        lastKnownStatus: h.status,
        message: h.message,
        impact: h.impact,
        consecutiveErrors: h.consecutiveErrors,
        sensor: s,
      );
    }
    final d = snap.device(id);
    if (d == null) return null;
    final h = d.lastKnown;
    return MaintTarget(
      id: id,
      kind: 'device',
      type: 'multiplexer',
      name: d.info.name,
      location: 'Main I2C bus (SDA GPIO21 / SCL GPIO22)',
      status: d.status,
      lastKnownStatus: h.status,
      message: h.message,
      impact: h.status == HealthStatus.healthy || d.info.sensors.isEmpty
          ? null
          : 'Sensors ${d.info.sensors.join(', ')} cannot be read while it is offline.',
      consecutiveErrors: h.consecutiveErrors,
      device: d,
    );
  }

  bool get needsWork => lastKnownStatus == HealthStatus.warning || lastKnownStatus == HealthStatus.broken;

  String get connection => sensor != null
      ? connectionSummary(sensor!.info)
      : '${device!.info.name} ${device!.info.address} · SDA GPIO21 · SCL GPIO22 · VIN 3.3 V · GND';

  List<WireRow> get wiring => sensor != null ? wiringFor(sensor!.info) : deviceWiring(device!.info);

  List<GuideStep> get checklist => checklistFor(type, connection: sensor == null ? '' : connection);
}

/// Start (or continue) the activity for [t] and open the checklist.
Future<void> openMaintenance(BuildContext context, MaintTarget t) {
  final scope = AppScope.of(context);
  if (!scope.auth.canManageMaintenance) return Future.value();
  final src = scope.source;
  final a = scope.maintenance.startOrContinue(
    targetId: t.id,
    targetKind: t.kind,
    targetType: t.type,
    targetName: t.name,
    user: scope.auth.session?.username ?? 'Admin',
    health: t.sensor?.lastKnown,
    device: t.device?.lastKnown,
    uptimeMs: src.status.health.uptimeMs,
  );
  return openActivity(context, a.id);
}

Future<void> openActivity(BuildContext context, String activityId) {
  if (!AppScope.of(context).auth.canManageMaintenance) return Future.value();
  return Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MaintenanceScreen(activityId: activityId)));
}

Future<void> openHistory(BuildContext context) {
  if (!AppScope.of(context).auth.canViewMaintenanceHistory) return Future.value();
  return Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const MaintenanceHistoryScreen()));
}

/// Phone: sensor detail as a bottom sheet.
Future<void> showSensorDetailSheet(BuildContext context, String id, {VoidCallback? onLocate}) {
  if (!AppScope.of(context).auth.canManageMaintenance) return Future.value();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (ctx, scroll) => SingleChildScrollView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: SensorDetail(
          targetId: id,
          onClose: () => Navigator.of(ctx).pop(),
          onLocate: onLocate == null
              ? null
              : () {
                  Navigator.of(ctx).pop();
                  onLocate();
                },
        ),
      ),
    ),
  );
}

Widget _line(IconData i, String t, {Color color = EvacColors.ink, FontWeight? weight}) => Padding(
  padding: const EdgeInsets.only(top: 6),
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 1),
        child: Icon(i, size: 18, color: EvacColors.muted),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          t,
          style: TextStyle(color: color, height: 1.3, fontWeight: weight),
        ),
      ),
    ],
  ),
);

Widget _heading(String t) => Padding(
  padding: const EdgeInsets.only(top: 16, bottom: 2),
  child: Semantics(
    header: true,
    child: Text(t, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
  ),
);

Color stateColor(ActivityState s) => switch (s) {
  ActivityState.resolved => EvacColors.go,
  ActivityState.waitingForPart => EvacColors.yellowDeep,
  ActivityState.readyToVerify => EvacColors.orangeDeep,
  _ => EvacColors.redDeep,
};

IconData stateIcon(ActivityState s) => switch (s) {
  ActivityState.open => Icons.assignment_rounded,
  ActivityState.inProgress => Icons.handyman_rounded,
  ActivityState.waitingForPart => Icons.inventory_2_rounded,
  ActivityState.readyToVerify => Icons.fact_check_rounded,
  ActivityState.resolved => Icons.verified_rounded,
};

class ActivityChip extends StatelessWidget {
  final MaintenanceActivity a;
  const ActivityChip(this.a, {super.key});
  @override
  Widget build(BuildContext context) => InfoChip(
    label: 'Maintenance: ${a.state.label}${a.waitingForConnection && a.active ? ' · waiting for connection' : ''}',
    icon: stateIcon(a.state),
    color: stateColor(a.state),
  );
}

/// Everything about one sensor / multiplexer. Used in the phone bottom sheet
/// and the desktop right panel.
class SensorDetail extends StatelessWidget {
  final String targetId;
  final VoidCallback? onClose;
  final VoidCallback? onLocate;
  const SensorDetail({super.key, required this.targetId, this.onClose, this.onLocate});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([scope.source, scope.maintenance]),
      builder: (context, _) {
        final src = scope.source;
        final store = scope.maintenance;
        final hv = HealthView(src.health);
        final t = MaintTarget.of(hv.snap, targetId);
        if (t == null) return Text('$targetId is not in the sensor list.');
        final linkUp = hv.linkUp;
        final active = store.activeFor(t.id);
        final lastResolved = store.history.where((a) => a.targetId == t.id && !a.active).firstOrNull;
        final haz = src.status.haz;
        final chipText = linkUp || t.lastKnownStatus == HealthStatus.unknown
            ? null
            : 'Unknown · last known ${statusWord(t.lastKnownStatus).toLowerCase()}';
        final fromBoard = src.layout.sensorsFromBoard;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      '${t.id} · ${t.name}',
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
                    ),
                  ),
                ),
                if (onClose != null)
                  IconButton(tooltip: 'Close details', onPressed: onClose, icon: const Icon(Icons.close_rounded)),
              ],
            ),
            Text(typeName[t.type] ?? t.type, style: const TextStyle(color: EvacColors.muted)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                HealthChip(status: linkUp ? t.status : HealthStatus.unknown, text: chipText),
                if (active != null) ActivityChip(active),
              ],
            ),
            _line(Icons.place_rounded, t.location),
            if (t.lastKnownStatus != HealthStatus.healthy && t.message != null)
              _line(Icons.info_outline_rounded, t.message!, weight: FontWeight.w600),
            if (t.lastKnownStatus == HealthStatus.healthy && linkUp) _line(Icons.check_rounded, 'Working normally.'),
            if (t.sensor != null) _line(Icons.history_rounded, 'Last successful reading: ${readingText(t.sensor!)}'),
            if (t.consecutiveErrors > 0) _line(Icons.error_outline_rounded, 'Errors in a row: ${t.consecutiveErrors}'),
            if (!linkUp)
              _line(
                Icons.wifi_off_rounded,
                'Connection lost - this is the last known state, not the current one.',
                color: EvacColors.redDeep,
              ),
            if (t.impact != null && t.lastKnownStatus != HealthStatus.healthy) ...[
              _heading('What cannot be verified'),
              _line(Icons.report_rounded, t.impact!, color: EvacColors.redDeep),
            ],
            _heading('Connection'),
            Container(
              margin: const EdgeInsets.only(top: 6),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: EvacColors.canvas,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: EvacColors.line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(t.connection, style: const TextStyle(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text(
                    t.device != null
                        ? 'From the multiplexer list and the pins in evac_sim.py.'
                        : fromBoard
                        ? 'From the ESP32 /layout.'
                        : 'From the app\'s built-in sensor list (this ESP32 program does not send connection details).',
                    style: const TextStyle(color: EvacColors.muted, fontSize: 13),
                  ),
                ],
              ),
            ),
            _heading('Maintenance'),
            if (active != null) ...[
              _line(
                stateIcon(active.state),
                '${active.state.label} · started ${fmtTime(active.startedAt)} by ${active.user}',
              ),
              _line(Icons.checklist_rounded, '${active.stepsDone.length} of ${t.checklist.length} steps done'),
              if (active.lastError != null)
                _line(Icons.error_outline_rounded, 'Latest error: ${active.lastError}', color: EvacColors.redDeep),
            ] else
              _line(
                Icons.assignment_outlined,
                lastResolved == null
                    ? 'No maintenance recorded on this device.'
                    : 'Last repaired and verified ${fmtTime(lastResolved.resolvedAt ?? lastResolved.updatedAt)}.',
              ),
            if (haz || store.paused)
              _line(
                Icons.warning_rounded,
                'Hazard active - maintenance is paused. Follow the Live Map.',
                color: EvacColors.redDeep,
                weight: FontWeight.w700,
              ),
            VerifyPanel(targetId: t.id, activity: null),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (active != null || t.needsWork)
                  FilledButton.icon(
                    onPressed: haz || store.paused ? null : () => openMaintenance(context, t),
                    icon: const Icon(Icons.build_rounded),
                    label: Text(active != null ? 'Continue maintenance' : 'Start maintenance'),
                  ),
                OutlinedButton.icon(
                  onPressed: haz || store.paused || _running(store, t.id) ? null : () => store.startVerify(t.id),
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Retest'),
                ),
                OutlinedButton.icon(
                  onPressed: () => showWiringGuide(context, t),
                  icon: const Icon(Icons.cable_rounded),
                  label: const Text('Wiring guide'),
                ),
                if (onLocate != null)
                  OutlinedButton.icon(
                    onPressed: onLocate,
                    icon: const Icon(Icons.my_location_rounded),
                    label: const Text('Locate on map'),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}

bool _running(MaintenanceStore s, String id) => s.verify?.running == true && s.verify!.targetId == id;

/// Connection panel / checklist from known project data only.
Future<void> showWiringGuide(BuildContext context, MaintTarget t) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (ctx) => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text('Wiring guide · ${t.id}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
          ),
          Text(t.name, style: const TextStyle(color: EvacColors.muted)),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: EvacColors.yellowSoft, borderRadius: BorderRadius.circular(12)),
            child: const Text(
              'Switch the model off before moving wires. Never connect the laptop USB and the XL4005 5 V '
              'supply to the ESP32 at the same time.',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(height: 8),
          for (final r in t.wiring)
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      r.recorded ? Icons.check_box_outline_blank_rounded : Icons.help_outline_rounded,
                      size: 20,
                      color: EvacColors.muted,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: Text(r.label, style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                    Expanded(
                      flex: 3,
                      child: Text(
                        r.value,
                        style: TextStyle(
                          color: r.recorded ? EvacColors.ink : EvacColors.muted,
                          fontStyle: r.recorded ? null : FontStyle.italic,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
          const Text(
            '"Not recorded" means the project code and /layout do not say - check the model itself.',
            style: TextStyle(color: EvacColors.muted, fontSize: 13),
          ),
          const SizedBox(height: 12),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Close')),
        ],
      ),
    ),
  );
}

/// Progress / result of a retest (activity == null) or of "Verify repair".
class VerifyPanel extends StatelessWidget {
  final String targetId;
  final MaintenanceActivity? activity;
  const VerifyPanel({super.key, required this.targetId, required this.activity});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    if (!scope.auth.canManageMaintenance) return const SizedBox.shrink();
    final store = scope.maintenance;
    final v = store.verify;
    if (v == null || v.targetId != targetId || v.activityId != activity?.id) return const SizedBox.shrink();
    final Widget body;
    if (v.running) {
      final now = v.lastAt ?? v.startedAt;
      final secs = v.healthySince == null ? 0 : now.difference(v.healthySince!).inSeconds;
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            activity == null ? 'Retesting $targetId…' : 'Verifying the repair of $targetId…',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          LinearProgressIndicator(
            value: v.progress(now),
            minHeight: 8,
            borderRadius: BorderRadius.circular(8),
            color: EvacColors.go,
            backgroundColor: EvacColors.line,
            semanticsLabel: 'Verification progress',
          ),
          const SizedBox(height: 6),
          Text(
            v.healthySince == null
                ? 'Waiting for healthy data. The ESP32 retries an offline sensor every 10 s by itself.'
                : 'Healthy for $secs of ${VerifyRule.seconds} s · ${v.healthyUpdates} of ${VerifyRule.updates} '
                      'fresh updates',
          ),
          if (v.lastSeen != null)
            Text('Latest from the ESP32: ${v.lastSeen}', style: const TextStyle(color: EvacColors.muted)),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: store.cancelVerify,
              icon: const Icon(Icons.stop_circle_outlined),
              label: const Text('Cancel check'),
            ),
          ),
        ],
      );
    } else {
      final r = v.result!;
      final ok = r.result == VerifyResult.verified;
      final (IconData icon, Color color, String title) = switch (r.result) {
        VerifyResult.verified => (
          Icons.verified_rounded,
          EvacColors.go,
          activity == null
              ? '$targetId is healthy (stable for ${VerifyRule.seconds} s)'
              : '$targetId repaired and verified',
        ),
        VerifyResult.failed => (Icons.build_rounded, EvacColors.danger, '$targetId is still not healthy'),
        VerifyResult.noConnection => (
          Icons.wifi_off_rounded,
          EvacColors.yellowDeep,
          'Waiting for connection - nothing was resolved',
        ),
        _ => (Icons.help_outline_rounded, EvacColors.yellowDeep, r.result.label),
      };
      final more = switch (r.result) {
        VerifyResult.failed when activity != null => 'The activity stays In progress. Latest error: ${r.detail}',
        VerifyResult.failed => 'Latest error: ${r.detail}',
        VerifyResult.noConnection =>
          'The ESP32 is not answering. Progress is saved; verify again when it is connected.',
        VerifyResult.verified when activity == null && store.activeFor(targetId) != null =>
          'To close the maintenance record, use "Verify repair" in the activity.',
        VerifyResult.verified => 'Healthy in ${r.healthyUpdates} fresh updates over ${r.healthySeconds} s.',
        _ => r.detail ?? '',
      };
      body = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(fontWeight: FontWeight.w900, color: ok ? EvacColors.go : EvacColors.ink),
                ),
                if (more.isNotEmpty) Text(more),
              ],
            ),
          ),
        ],
      );
    }
    return Semantics(
      liveRegion: true,
      child: Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: EvacColors.canvas,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: EvacColors.line, width: 1.4),
        ),
        child: body,
      ),
    );
  }
}

/// The guided checklist for one activity.
class MaintenanceScreen extends StatefulWidget {
  final String activityId;
  const MaintenanceScreen({super.key, required this.activityId});

  @override
  State<MaintenanceScreen> createState() => _MaintenanceScreenState();
}

class _MaintenanceScreenState extends State<MaintenanceScreen> {
  final _note = TextEditingController();
  bool _loaded = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    if (!scope.auth.canManageMaintenance) {
      return Scaffold(
        appBar: AppBar(title: const Text('Restricted')),
        body: const Center(child: Text('Admin sign-in is required for maintenance.')),
      );
    }
    final store = scope.maintenance;
    return ListenableBuilder(
      listenable: Listenable.merge([scope.source, store]),
      builder: (context, _) {
        final a = store.byId(widget.activityId);
        if (a == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Maintenance')),
            body: const Center(child: Text('This maintenance record is no longer on this device.')),
          );
        }
        if (!_loaded) {
          _note.text = a.note;
          _loaded = true;
        }
        final src = scope.source;
        final hv = HealthView(src.health);
        final t = MaintTarget.of(hv.snap, a.targetId);
        final steps = checklistFor(a.targetType, connection: t?.sensor == null ? '' : t!.connection);
        final paused = src.status.haz || store.paused;
        final locked = paused || !a.active;
        final verifying = _running(store, a.targetId) && store.verify!.activityId == a.id;

        final children = <Widget>[
          if (paused)
            Semantics(
              liveRegion: true,
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: EvacColors.danger, borderRadius: BorderRadius.circular(16)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Hazard active - maintenance paused',
                      style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900),
                    ),
                    const Text(
                      'Your progress is saved. Go to the Live Map and follow the evacuation route.',
                      style: TextStyle(color: Colors.white),
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: EvacColors.redDeep,
                        ),
                        onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst),
                        icon: const Icon(Icons.map_rounded),
                        label: const Text('Open Live Map'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (!a.active)
            Panel(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.verified_rounded, color: EvacColors.go, size: 30),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${a.targetId} repaired and verified',
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
                        ),
                        Text(
                          'Resolved ${fmtTime(a.resolvedAt ?? a.updatedAt)} after stable healthy data. '
                          'The record is saved on this device.',
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton(onPressed: () => openHistory(context), child: const Text('View history')),
                            FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Done')),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          // ---- status
          Panel(
            title: '${a.targetId} · ${a.targetName}',
            icon: Icons.build_circle_rounded,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    ActivityChip(a),
                    if (t != null)
                      HealthChip(
                        status: hv.linkUp ? t.status : HealthStatus.unknown,
                        text: hv.linkUp ? 'Now: ${statusWord(t.status)}' : 'Now: unknown (no connection)',
                      ),
                  ],
                ),
                _line(Icons.person_rounded, 'Started ${fmtTime(a.startedAt)} by ${a.user} (this device\'s clock)'),
                if (a.detectedMessage != null) _line(Icons.info_outline_rounded, 'Fault: ${a.detectedMessage}'),
                if (a.lastError != null)
                  _line(
                    Icons.error_outline_rounded,
                    'Latest error: ${a.lastError}',
                    color: EvacColors.redDeep,
                    weight: FontWeight.w700,
                  ),
                if (a.waitingForConnection && a.active)
                  _line(
                    Icons.wifi_off_rounded,
                    'Waiting for connection - verify again when the ESP32 answers.',
                    color: EvacColors.yellowDeep,
                  ),
              ],
            ),
          ),
          // ---- checklist
          Panel(
            title: 'Checklist · ${a.stepsDone.length} of ${steps.length} done',
            icon: Icons.checklist_rounded,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < steps.length; i++)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: a.stepsDone.contains(i),
                    onChanged: locked ? null : (v) => store.toggleStep(a, i, v == true),
                    title: Text('${i + 1}. ${steps[i].text}'),
                    subtitle: steps[i].safety
                        ? const Row(
                            children: [
                              Icon(Icons.health_and_safety_rounded, size: 16, color: EvacColors.redDeep),
                              SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  'Safety step',
                                  style: TextStyle(color: EvacColors.redDeep, fontWeight: FontWeight.w700),
                                ),
                              ),
                            ],
                          )
                        : null,
                  ),
              ],
            ),
          ),
          // ---- findings
          Panel(
            title: 'What did you find?',
            icon: Icons.search_rounded,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final f in kFindings)
                      ChoiceChip(
                        label: Text(f),
                        selected: a.finding == f,
                        materialTapTargetSize: MaterialTapTargetSize.padded,
                        onSelected: !a.active ? null : (on) => store.setFinding(a, on ? f : null),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _note,
                  enabled: a.active,
                  maxLength: 300,
                  maxLines: 3,
                  minLines: 1,
                  decoration: const InputDecoration(labelText: 'Short note (optional)', border: OutlineInputBorder()),
                  onChanged: (v) => store.setNote(a, v),
                ),
              ],
            ),
          ),
          // ---- actions
          if (a.active)
            Panel(
              title: 'Next step',
              icon: Icons.flag_rounded,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (a.state == ActivityState.waitingForPart)
                        OutlinedButton.icon(
                          onPressed: locked ? null : () => store.resumeWork(a),
                          icon: const Icon(Icons.play_arrow_rounded),
                          label: const Text('Part arrived - resume'),
                        )
                      else
                        OutlinedButton.icon(
                          onPressed: locked || verifying ? null : () => store.waitForPart(a),
                          icon: const Icon(Icons.inventory_2_rounded),
                          label: const Text('Waiting for part'),
                        ),
                      if (a.state != ActivityState.readyToVerify)
                        FilledButton.icon(
                          onPressed: locked ? null : () => store.readyToVerify(a),
                          icon: const Icon(Icons.fact_check_rounded),
                          label: const Text('Ready to verify'),
                        )
                      else
                        FilledButton.icon(
                          onPressed: locked || verifying ? null : () => store.startVerify(a.targetId, activity: a),
                          icon: const Icon(Icons.verified_rounded),
                          label: const Text('Verify repair'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Resolved only after fresh ESP32 data shows ${a.targetId} healthy for at least '
                    '${VerifyRule.seconds} s (${VerifyRule.updates}+ updates). There is no manual "repaired" button.',
                    style: const TextStyle(color: EvacColors.muted, fontSize: 13),
                  ),
                  VerifyPanel(targetId: a.targetId, activity: a),
                ],
              ),
            ),
          if (a.attempts.isNotEmpty || a.log.isNotEmpty)
            Panel(title: 'Record', icon: Icons.history_rounded, child: ActivityRecord(a, showHeader: false)),
          const Text(
            'Saved on this device only - it does not sync to other phones or computers. '
            'Sensor health always comes from the ESP32.',
            style: TextStyle(color: EvacColors.muted, fontSize: 13),
          ),
        ];
        return Scaffold(
          appBar: AppBar(title: Text('Maintenance · ${a.targetId}')),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
                children: [
                  for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(height: 12), children[i]],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// All details of one activity (history card and the activity page).
class ActivityRecord extends StatelessWidget {
  final MaintenanceActivity a;
  final bool showHeader;
  const ActivityRecord(this.a, {super.key, this.showHeader = true});

  @override
  Widget build(BuildContext context) {
    final steps = checklistFor(a.targetType);
    String row(String k, String v) => '$k: $v';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showHeader) ...[
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '${a.targetId} · ${a.targetName}',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
              ),
              ActivityChip(a),
            ],
          ),
        ],
        _line(
          Icons.notification_important_outlined,
          row(
            'Detected',
            [
              if (a.firstSeenByApp != null) 'first seen by this app ${fmtTime(a.firstSeenByApp!)}',
              if (a.detectedStatus != null) a.detectedStatus!,
              if (a.detectedMessage != null) a.detectedMessage!,
              if (a.detectedUptimeMs != null) 'ESP32 uptime ${a.detectedUptimeMs! ~/ 1000} s',
            ].join(' · ').ifEmpty('not recorded'),
          ),
        ),
        _line(Icons.play_circle_outline_rounded, row('Started', '${fmtTime(a.startedAt)} by ${a.user}')),
        if (a.resolvedAt != null) _line(Icons.verified_outlined, row('Resolved', fmtTime(a.resolvedAt!))),
        _line(Icons.search_rounded, row('Cause', a.finding ?? 'Not recorded')),
        _line(
          Icons.checklist_rounded,
          row(
            'Steps done',
            '${a.stepsDone.length} of ${steps.length}'
                '${a.stepsDone.isEmpty ? '' : ' (${(a.stepsDone.toList()..sort()).map((i) => i + 1).join(', ')})'}',
          ),
        ),
        if (a.note.isNotEmpty) _line(Icons.notes_rounded, row('Note', a.note)),
        _line(
          Icons.fact_check_outlined,
          row('Verification', a.attempts.isEmpty ? 'not run yet' : '${a.attempts.length} attempt(s)'),
        ),
        for (final v in a.attempts)
          Padding(
            padding: const EdgeInsets.only(left: 26, top: 2),
            child: Text(
              '${fmtTime(v.at)} · ${v.result.label}${v.detail == null ? '' : ' - ${v.detail}'}',
              style: TextStyle(color: v.result == VerifyResult.verified ? EvacColors.go : EvacColors.muted),
            ),
          ),
        _line(
          stateIcon(a.state),
          row('Final state', a.active ? '${a.state.label} (still open)' : 'Resolved - verified by stable healthy data'),
          weight: FontWeight.w700,
        ),
      ],
    );
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

class MaintenanceHistoryScreen extends StatelessWidget {
  const MaintenanceHistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    if (!scope.auth.canViewMaintenanceHistory) {
      return Scaffold(
        appBar: AppBar(title: const Text('Restricted')),
        body: const Center(child: Text('Admin sign-in is required to view maintenance history.')),
      );
    }
    final store = scope.maintenance;
    return Scaffold(
      appBar: AppBar(title: const Text('Maintenance history')),
      body: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final list = store.history;
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
                children: [
                  const Text(
                    'Saved on this device only - it does not sync to other phones or computers.',
                    style: TextStyle(color: EvacColors.muted),
                  ),
                  if (store.skippedOnLoad > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        '${store.skippedOnLoad} damaged record(s) could not be read and were left out.',
                        style: const TextStyle(color: EvacColors.redDeep),
                      ),
                    ),
                  const SizedBox(height: 12),
                  if (list.isEmpty) const Text('No maintenance recorded yet.'),
                  for (final a in list)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Card(
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: a.active ? () => openActivity(context, a.id) : null,
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                ActivityRecord(a),
                                if (a.active)
                                  const Padding(
                                    padding: EdgeInsets.only(top: 8),
                                    child: Text(
                                      'Tap to continue',
                                      style: TextStyle(color: EvacColors.orangeDeep, fontWeight: FontWeight.w700),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Active activities + history link (Sensors mode and Profile).
class MaintenanceSummaryCard extends StatelessWidget {
  const MaintenanceSummaryCard({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    if (!scope.auth.canViewMaintenanceHistory) return const SizedBox.shrink();
    final store = scope.maintenance;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final active = store.history.where((a) => a.active).toList();
        final done = store.activities.length - active.length;
        return Panel(
          title: 'Maintenance',
          icon: Icons.build_circle_rounded,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (store.paused && active.isNotEmpty)
                const Padding(
                  padding: EdgeInsets.only(bottom: 6),
                  child: Text(
                    'Paused - hazard active. Progress is saved.',
                    style: TextStyle(color: EvacColors.redDeep, fontWeight: FontWeight.w800),
                  ),
                ),
              if (active.isEmpty) const Text('No open maintenance.', style: TextStyle(color: EvacColors.muted)),
              for (final a in active)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  minTileHeight: 52,
                  leading: Icon(stateIcon(a.state), color: stateColor(a.state)),
                  title: Text('${a.targetId} · ${a.targetName}'),
                  subtitle: Text(
                    '${a.state.label}${a.waitingForConnection ? ' · waiting for connection' : ''} · '
                    'started ${fmtTime(a.startedAt)}',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => openActivity(context, a.id),
                ),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: () => openHistory(context),
                  icon: const Icon(Icons.history_rounded),
                  label: Text('Maintenance history ($done resolved)'),
                ),
              ),
              const Text(
                'Saved on this device only (no sync).',
                style: TextStyle(color: EvacColors.muted, fontSize: 12),
              ),
            ],
          ),
        );
      },
    );
  }
}

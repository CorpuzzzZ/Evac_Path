import 'package:flutter/material.dart';

import '../data/maintenance_guides.dart';
import '../logic/health_view.dart';
import '../models/evac_models.dart';
import '../models/sensor_health.dart';
import '../theme.dart';
import 'common.dart';

enum LiveMode { evacuation, sensors }

enum SensorFilter { all, attention, healthy }

/// Top of the Live Map: icon + words, never colour alone.
class LiveStatusBanner extends StatelessWidget {
  final EvacStatus status;
  final HealthView health;
  final int secondsSinceUpdate;

  const LiveStatusBanner({super.key, required this.status, required this.health, required this.secondsSinceUpdate});

  @override
  Widget build(BuildContext context) {
    final snap = health.snap;
    late final Color bg;
    late final Color fg;
    late final IconData icon;
    late final String title;
    final lines = <String>[];
    String? footnote; // compact sensor warning under an evacuation

    if (snap.link != LinkState.connected) {
      bg = const Color(0xFF4A3B35);
      fg = Colors.white;
      icon = Icons.wifi_off_rounded;
      title = snap.link == LinkState.unknown ? 'Connecting…' : 'Connection lost';
      lines.add('Sensor status is unknown');
      lines.add(
        snap.link == LinkState.unknown
            ? 'No data received yet'
            : 'Last successful update ${ageText(secondsSinceUpdate < 0 ? null : secondsSinceUpdate)}',
      );
      if (status.haz) lines.add('Last known state: hazard active - follow the LED arrows and staff');
    } else if (status.haz) {
      bg = EvacColors.danger;
      fg = Colors.white;
      icon = Icons.warning_amber_rounded;
      title = 'Evacuate';
      lines
        ..add(
          status.trapped
              ? 'Follow the green LED arrows. Where the LEDs pulse red there is no safe way out: stay put and wait for help'
              : 'Follow the green LED arrows to the nearest open exit',
        )
        ..addAll(status.messages());
      if (!snap.monitoringComplete) footnote = 'Monitoring incomplete · ${health.incompleteDetail()}';
    } else if (snap.monitoringComplete) {
      bg = EvacColors.go;
      fg = Colors.white;
      icon = Icons.verified_user_rounded;
      title = 'All clear';
      lines.add('${snap.summary.online} of ${snap.summary.total} sensors online');
    } else {
      bg = EvacColors.yellow;
      fg = EvacColors.ink;
      icon = Icons.report_problem_rounded;
      title = 'No hazard detected';
      lines.add('Monitoring incomplete · ${health.incompleteDetail()}');
    }

    return Semantics(
      container: true,
      liveRegion: true,
      label: [title, ...lines, ?footnote].join('. '),
      child: ExcludeSemantics(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(18)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, color: fg, size: 30),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(color: fg, fontSize: 21, fontWeight: FontWeight.w900),
                    ),
                  ),
                ],
              ),
              for (var i = 0; i < lines.length; i++)
                Padding(
                  padding: EdgeInsets.only(top: i == 0 ? 6 : 3, left: 40),
                  child: Text(
                    lines[i],
                    style: TextStyle(
                      color: fg,
                      fontSize: i == 0 ? 15.5 : 14.5,
                      fontWeight: i == 0 ? FontWeight.w800 : FontWeight.w500,
                      height: 1.3,
                    ),
                  ),
                ),
              if (footnote != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(color: EvacColors.yellowSoft, borderRadius: BorderRadius.circular(10)),
                    child: Row(
                      children: [
                        const Icon(Icons.warning_rounded, size: 18, color: EvacColors.yellowDeep),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            footnote,
                            style: const TextStyle(color: EvacColors.ink, fontSize: 13, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// [ Evacuation ] [ Sensors 1 ] - two equal buttons; labels wrap at large text sizes.
class LiveModeSwitch extends StatelessWidget {
  final LiveMode mode;

  /// How many sensors / devices need attention (0 = hidden).
  final int attentionCount;
  final ValueChanged<LiveMode> onChanged;
  const LiveModeSwitch({super.key, required this.mode, required this.attentionCount, required this.onChanged});

  Widget _seg(LiveMode m, IconData icon, String text, String semantics, {int count = 0}) {
    final on = mode == m;
    return Expanded(
      child: Semantics(
        container: true,
        button: true,
        selected: on,
        inMutuallyExclusiveGroup: true,
        label: semantics,
        excludeSemantics: true,
        child: Material(
          color: on ? EvacColors.yellowSoft : Colors.white,
          child: InkWell(
            onTap: () => onChanged(m),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, size: 20, color: on ? EvacColors.ink : EvacColors.muted),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        text,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: on ? EvacColors.ink : EvacColors.muted,
                        ),
                      ),
                    ),
                    if (count > 0) ...[
                      const SizedBox(width: 6),
                      Container(
                        constraints: const BoxConstraints(minWidth: 22),
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(color: EvacColors.danger, borderRadius: BorderRadius.circular(11)),
                        child: Text(
                          '$count',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w900),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFD9C4B4)),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _seg(LiveMode.evacuation, Icons.directions_run_rounded, 'Evacuation', 'Evacuation mode'),
            const VerticalDivider(width: 1, color: Color(0xFFD9C4B4)),
            _seg(
              LiveMode.sensors,
              Icons.sensors_rounded,
              'Sensors',
              attentionCount > 0
                  ? 'Sensors, $attentionCount need${attentionCount == 1 ? 's' : ''} attention'
                  : 'Sensors',
              count: attentionCount,
            ),
          ],
        ),
      ),
    );
  }
}

/// Yellow / dark stripes = "cannot be verified".
class HatchSwatch extends StatelessWidget {
  final double size;
  const HatchSwatch({super.key, this.size = 16});

  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: CustomPaint(painter: _HatchPainter()),
  );
}

class _HatchPainter extends CustomPainter {
  @override
  void paint(Canvas c, Size s) {
    final r = Offset.zero & s;
    c.save();
    c.clipRRect(RRect.fromRectAndRadius(r, const Radius.circular(3)));
    c.drawRect(r, Paint()..color = EvacColors.yellow);
    final p = Paint()
      ..color = EvacColors.ink
      ..strokeWidth = 2;
    for (double x = -s.height; x < s.width; x += 5) {
      c.drawLine(Offset(x, s.height), Offset(x + s.height, 0), p);
    }
    c.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

Widget _legendItem(Widget icon, String text) => Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    icon,
    const SizedBox(width: 4),
    Flexible(
      child: Text(text, style: const TextStyle(fontSize: 12.5, color: Colors.black87)),
    ),
  ],
);

/// Legend for the Live Map. Sensor symbols in Sensors mode; hazard symbols otherwise.
class LiveLegend extends StatelessWidget {
  final bool sensorsMode;
  final bool showUnverified;
  const LiveLegend({super.key, required this.sensorsMode, required this.showUnverified});

  @override
  Widget build(BuildContext context) {
    Widget ic(IconData i, Color c) => Icon(i, size: 16, color: c);
    return Wrap(
      spacing: 14,
      runSpacing: 6,
      children: sensorsMode
          ? [
              for (final s in HealthStatus.values) _legendItem(ic(statusIcon(s), statusColor(s)), statusWord(s)),
              _legendItem(const HatchSwatch(), 'Cannot be verified'),
            ]
          : [
              _legendItem(ic(Icons.chevron_left_rounded, EvacColors.go), 'LED arrow: way out'),
              _legendItem(ic(Icons.circle, EvacColors.danger), 'LED red: blocked / no way'),
              _legendItem(ic(Icons.local_fire_department_rounded, EvacColors.fire), 'Fire'),
              _legendItem(ic(Icons.cloud_rounded, EvacColors.smoke), 'Smoke'),
              if (showUnverified) ...[_legendItem(const HatchSwatch(), 'Cannot be verified')],
            ],
    );
  }
}

/// "15 of 16 online", a progress bar and the counts.
class SensorHealthCard extends StatelessWidget {
  final HealthView health;
  final int secondsSinceUpdate;
  const SensorHealthCard({super.key, required this.health, required this.secondsSinceUpdate});

  @override
  Widget build(BuildContext context) {
    final s = health.snap.summary;
    final up = health.linkUp;
    final reported = health.snap.reported;
    final headline = !up
        ? 'Status unknown'
        : !reported
        ? 'Not reported'
        : '${s.online} of ${s.total} online';
    final value = up && reported && s.total > 0 ? s.online / s.total : 0.0;
    // green only when every sensor is confirmed healthy (an online sensor can still be a warning)
    final barColor = up && reported && s.healthy == s.total ? EvacColors.go : EvacColors.yellowDeep;
    final checked = !up
        ? 'Connection lost · last checked ${ageText(secondsSinceUpdate < 0 ? null : secondsSinceUpdate)}'
        : 'Connected · Last checked ${ageText(secondsSinceUpdate < 0 ? null : secondsSinceUpdate)}';
    return Panel(
      title: 'Sensors',
      icon: Icons.monitor_heart_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(headline, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: value,
              minHeight: 10,
              color: barColor,
              semanticsLabel: up && reported ? '${s.online} of ${s.total} sensors online' : 'Sensor status unknown',
            ),
          ),
          const SizedBox(height: 8),
          Text(
            up
                ? '${s.broken} broken · ${s.warning} warning${s.warning == 1 ? '' : 's'} · ${s.unknown} unknown'
                : 'Every sensor is unknown until the ESP32 answers again',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 2),
          Text(checked, style: const TextStyle(color: EvacColors.muted)),
        ],
      ),
    );
  }
}

/// TCA / PCA faults: system devices, not counted as sensors.
class DeviceFaultsCard extends StatelessWidget {
  final List<DeviceView> devices;
  final ValueChanged<String>? onTap;
  const DeviceFaultsCard({super.key, required this.devices, this.onTap});

  @override
  Widget build(BuildContext context) {
    return Panel(
      title: 'System devices',
      icon: Icons.device_hub_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final d in devices)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(statusIcon(d.status), color: statusColor(d.status)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${d.info.name} (${d.info.address}) · ${statusWord(d.status)}',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        if (d.lastKnown.message != null) Text(d.lastKnown.message!),
                        Text(
                          'Sensors behind it: ${d.info.sensors.join(', ')} (shown as unknown, not as broken)',
                          style: const TextStyle(color: EvacColors.muted),
                        ),
                        if (onTap != null)
                          TextButton.icon(
                            onPressed: () => onTap!(d.id),
                            icon: const Icon(Icons.info_outline_rounded),
                            label: Text('${d.id} details and maintenance'),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Status chip: icon + word.
class HealthChip extends StatelessWidget {
  final HealthStatus status;
  final String? text;
  const HealthChip({super.key, required this.status, this.text});

  @override
  Widget build(BuildContext context) =>
      InfoChip(label: text ?? statusWord(status), icon: statusIcon(status), color: statusColor(status));
}

/// One sensor that needs attention (or the selected sensor).
class SensorCard extends StatelessWidget {
  final SensorView sensor;
  final bool linkUp;
  final bool selected;
  final VoidCallback onLocate;
  final VoidCallback onMaintain;
  final VoidCallback? onDetails;
  final String maintainLabel;

  /// e.g. the maintenance state chip
  final Widget? extra;
  const SensorCard({
    super.key,
    required this.sensor,
    required this.linkUp,
    required this.selected,
    required this.onLocate,
    required this.onMaintain,
    this.onDetails,
    this.maintainLabel = 'Start maintenance',
    this.extra,
  });

  @override
  Widget build(BuildContext context) {
    final v = sensor;
    final h = v.lastKnown;
    final shown = linkUp ? v.status : HealthStatus.unknown;
    final chipText = linkUp || h.status == HealthStatus.unknown
        ? null
        : 'Unknown · last known ${statusWord(h.status).toLowerCase()}';
    Widget line(IconData i, String t, {Color color = EvacColors.ink}) => Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(i, size: 16, color: EvacColors.muted),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(t, style: TextStyle(color: color, height: 1.3)),
          ),
        ],
      ),
    );
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: selected ? EvacColors.orangeDeep : statusColor(shown), width: selected ? 2 : 1.2),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                Text(v.id, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                Text(v.info.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                HealthChip(status: shown, text: chipText),
                ?extra,
              ],
            ),
            const SizedBox(height: 4),
            line(Icons.memory_rounded, typeName[v.info.type] ?? v.info.type, color: EvacColors.muted),
            line(Icons.place_rounded, v.info.location),
            if (h.message != null && h.status != HealthStatus.healthy) line(Icons.info_outline_rounded, h.message!),
            if (h.impact != null && h.status != HealthStatus.healthy)
              line(Icons.report_rounded, h.impact!, color: EvacColors.redDeep),
            line(Icons.history_rounded, 'Last good reading: ${readingText(v)}'),
            if (h.consecutiveErrors > 0) line(Icons.error_outline_rounded, 'Errors in a row: ${h.consecutiveErrors}'),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: onLocate,
                  icon: const Icon(Icons.my_location_rounded),
                  label: const Text('Locate'),
                ),
                if (onDetails != null)
                  OutlinedButton.icon(
                    onPressed: onDetails,
                    icon: const Icon(Icons.info_outline_rounded),
                    label: const Text('Details'),
                  ),
                FilledButton.icon(
                  onPressed: onMaintain,
                  icon: const Icon(Icons.build_rounded),
                  label: Text(maintainLabel),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Compact preview under the map in Evacuation mode (route stays visible).
class SensorPreview extends StatelessWidget {
  final SensorView sensor;
  final bool linkUp;
  final VoidCallback? onOpen;
  final VoidCallback onClose;
  final String? note;
  const SensorPreview({
    super.key,
    required this.sensor,
    required this.linkUp,
    this.onOpen,
    required this.onClose,
    this.note,
  });

  @override
  Widget build(BuildContext context) {
    final st = linkUp ? sensor.status : HealthStatus.unknown;
    final h = sensor.lastKnown;
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(
        color: EvacColors.canvas,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: statusColor(st), width: 1.4),
      ),
      child: Row(
        children: [
          Icon(statusIcon(st), color: statusColor(st)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${sensor.id} · ${sensor.info.name} · ${statusWord(st)}',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                Text(
                  h.impact ?? h.message ?? sensor.info.location,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: EvacColors.muted),
                ),
                if (note != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      note!,
                      style: const TextStyle(color: EvacColors.ink, fontSize: 12.5, fontWeight: FontWeight.w700),
                    ),
                  ),
              ],
            ),
          ),
          if (onOpen != null) TextButton(onPressed: onOpen, child: const Text('Details')),
          IconButton(tooltip: 'Close', onPressed: onClose, icon: const Icon(Icons.close_rounded)),
        ],
      ),
    );
  }
}

/// Every sensor, grouped Distance / Smoke / Temperature / Movement.
class SensorGroupList extends StatelessWidget {
  final List<SensorView> sensors;
  final bool linkUp;
  final String? selected;
  final ValueChanged<String> onTap;
  const SensorGroupList({
    super.key,
    required this.sensors,
    required this.linkUp,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    for (final (type, name, icon) in sensorGroups) {
      final list = sensors.where((s) => s.info.type == type).toList();
      if (list.isEmpty) continue;
      children.add(
        Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 4),
          child: Row(
            children: [
              Icon(icon, size: 18, color: EvacColors.orangeDeep),
              const SizedBox(width: 6),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    '$name (${list.length})',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      for (final s in list) {
        final st = linkUp ? s.status : HealthStatus.unknown;
        children.add(
          Material(
            color: s.id == selected ? EvacColors.yellowSoft : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => onTap(s.id),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 52),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  child: Row(
                    children: [
                      Icon(statusIcon(st), color: statusColor(st), size: 22),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${s.id} · ${s.info.name}', style: const TextStyle(fontWeight: FontWeight.w700)),
                            Text(
                              '${statusWord(st)} · ${s.info.location}',
                              style: TextStyle(
                                color: st == HealthStatus.healthy ? const Color(0xFF116D32) : statusColor(st),
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.my_location_rounded, size: 18, color: EvacColors.muted),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      }
    }
    if (children.isEmpty) {
      children.add(
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: Text('No sensors in this view.', style: TextStyle(color: EvacColors.muted)),
        ),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
  }
}

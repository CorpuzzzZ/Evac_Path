import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../logic/health_view.dart';
import '../models/evac_models.dart';
import '../models/sensor_health.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/floor_map.dart';
import '../widgets/sensor_panels.dart';

/// The Live Map: a display of what the ESP32 reports. The virtual LEDs light
/// exactly like the miniature's LEDs; nothing here is worked out or simulated
/// by the app.
class LiveScreen extends StatefulWidget {
  final ValueChanged<String>? onOpenSensors;
  const LiveScreen({super.key, this.onOpenSensors});

  @override
  State<LiveScreen> createState() => _LiveScreenState();
}

class _LiveScreenState extends State<LiveScreen> {
  String? _selected;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([scope.source, scope.maintenance, scope.auth]),
      builder: (context, _) {
        final src = scope.source;
        final st = src.status;
        final hv = HealthView(src.health);
        final isAdmin = scope.auth.isAdmin;
        final selected = _selected == null ? null : hv.snap.sensor(_selected!);
        final age = src.secondsSinceUpdate;
        final selectedStatus = selected == null ? null : (hv.linkUp ? selected.status : HealthStatus.unknown);

        final map = Panel(
          padding: const EdgeInsets.fromLTRB(10, 12, 10, 10),
          title: 'Live Map',
          icon: Icons.map_rounded,
          trailing: ConnectionPill(source: src),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FloorMap(
                layout: src.layout,
                status: st,
                health: hv,
                sensorsMode: false,
                selectedSensor: _selected,
                onSensorTap: (id) => setState(() => _selected = id),
              ),
              const SizedBox(height: 8),
              LiveLegend(sensorsMode: false, showUnverified: hv.allUnverified || hv.unverifiedAreas.isNotEmpty),
              if (selected != null)
                SensorPreview(
                  sensor: selected,
                  linkUp: hv.linkUp,
                  onOpen: isAdmin && widget.onOpenSensors != null ? () => widget.onOpenSensors!(selected.id) : null,
                  note: !isAdmin && selectedStatus != HealthStatus.healthy ? 'Contact Admin for repair.' : null,
                  onClose: () => setState(() => _selected = null),
                ),
              if (!src.connected && src.error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    isAdmin
                        ? '${src.error}. Join the "EvacPath" Wi-Fi and run evac_sim.py, or check the address '
                              'under ESP32 connection in the account menu.'
                        : '${src.error}. Join the "EvacPath" Wi-Fi, or ask the Admin to check the ESP32.',
                    style: const TextStyle(color: EvacColors.danger, fontWeight: FontWeight.w600),
                  ),
                ),
            ],
          ),
        );

        final banner = LiveStatusBanner(status: st, health: hv, secondsSinceUpdate: age);

        final body = <Widget>[
          _WhatToDo(status: st, linkUp: hv.linkUp),
          if (isAdmin && scope.maintenance.activeCount > 0 && (st.haz || scope.maintenance.paused))
            _PausedNote(ids: [for (final a in scope.maintenance.history.where((a) => a.active)) a.targetId]),
        ];

        List<Widget> spaced(List<Widget> w) => [
          for (var i = 0; i < w.length; i++) ...[if (i > 0) const SizedBox(height: 12), w[i]],
        ];

        if (MediaQuery.sizeOf(context).width >= 980) {
          return Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: SingleChildScrollView(child: map)),
                const SizedBox(width: 16),
                SizedBox(width: 420, child: ListView(children: [banner, const SizedBox(height: 12), ...spaced(body)])),
              ],
            ),
          );
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
          children: [
            banner,
            const SizedBox(height: 12),
            ...spaced([map, ...body]),
          ],
        );
      },
    );
  }
}

/// Shown while a hazard pauses maintenance (Admin only).
class _PausedNote extends StatelessWidget {
  final List<String> ids;
  const _PausedNote({required this.ids});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: EvacColors.yellowSoft, borderRadius: BorderRadius.circular(14)),
    child: Row(
      children: [
        const Icon(Icons.pause_circle_rounded, color: EvacColors.yellowDeep),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            'Maintenance paused (${ids.join(', ')}) · progress saved. Continue after the all clear.',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );
}

/// How to read the LEDs. Fixed wording: the ESP32 decides which LEDs light.
class _WhatToDo extends StatelessWidget {
  final EvacStatus status;
  final bool linkUp;
  const _WhatToDo({required this.status, required this.linkUp});

  @override
  Widget build(BuildContext context) {
    if (!status.haz) {
      return Panel(
        title: 'Reading the map',
        icon: Icons.info_outline_rounded,
        child: Text(
          linkUp
              ? 'No hazard reported by the ESP32. When it detects one, the LEDs on this map light up '
                    'exactly like the LEDs in the building, and an alarm sounds.'
              : 'The last data received showed no hazard, but the current state cannot be confirmed. '
                    'Listen for the alarm and follow staff.',
          style: const TextStyle(fontSize: 14.5, height: 1.35),
        ),
      );
    }
    return Panel(
      title: 'Follow the LEDs',
      icon: Icons.directions_run_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Line(
            color: EvacColors.go,
            icon: Icons.chevron_left_rounded,
            text: 'Green arrows: walk the way they point, to the nearest open exit.',
          ),
          const _Line(
            color: EvacColors.danger,
            icon: Icons.block_rounded,
            text: 'Steady red: blocked - do not go there.',
          ),
          if (status.trapped)
            const _Line(
              color: EvacColors.danger,
              icon: Icons.shield_rounded,
              text: 'Pulsing red: no safe way out from there - stay put and wait for help.',
            ),
          if (!linkUp)
            const _Line(
              color: EvacColors.yellowDeep,
              icon: Icons.wifi_off_rounded,
              text: 'Connection lost: this is the last known state. Follow the real LEDs and staff.',
            ),
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  final Color color;
  final IconData icon;
  final String text;
  const _Line({required this.color, required this.icon, required this.text});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: 13,
          backgroundColor: color,
          child: Icon(icon, size: 17, color: Colors.white),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(text, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, height: 1.3)),
          ),
        ),
      ],
    ),
  );
}

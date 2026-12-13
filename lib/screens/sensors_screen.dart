import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../data/maintenance_guides.dart';
import '../logic/floor_plan.dart';
import '../logic/health_view.dart';
import '../models/sensor_health.dart';
import '../services/evac_source.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/floor_map.dart';
import '../widgets/maintenance_ui.dart';
import '../widgets/sensor_panels.dart';

/// Admin-only Sensors tab: health summary, 16-sensor identification map,
/// search/filters, and sensor/device inspection + maintenance.
class SensorsScreen extends StatefulWidget {
  final String? initialSelectedId;
  const SensorsScreen({super.key, this.initialSelectedId});

  @override
  State<SensorsScreen> createState() => _SensorsScreenState();
}

class _SensorsScreenState extends State<SensorsScreen> {
  late String? _selected = widget.initialSelectedId;
  SensorFilter _filter = SensorFilter.all;
  String? _detail;
  bool _wide = false;
  final _mapKey = GlobalKey();
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(SensorsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialSelectedId != null && widget.initialSelectedId != oldWidget.initialSelectedId) {
      _selected = widget.initialSelectedId;
      if (_wide) _detail = widget.initialSelectedId;
    }
  }

  void _locate(String id) {
    setState(() => _selected = id);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _mapKey.currentContext;
      if (c != null && c.mounted) {
        Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 300), alignment: 0.05);
      }
    });
  }

  void _openDetail(String id) {
    setState(() => _selected = id);
    if (_wide) {
      setState(() => _detail = id);
    } else {
      showSensorDetailSheet(context, id, onLocate: () => _locate(id));
    }
  }

  bool _matches(SensorView v) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return true;
    final group = switch (v.info.type) {
      'vl53l0x' => 'distance',
      'mq2' => 'smoke',
      'ds18b20' => 'temperature',
      'mpu6050' => 'movement',
      _ => '',
    };
    final hay = [
      v.id,
      v.info.name,
      v.info.type,
      typeName[v.info.type] ?? '',
      group,
      v.info.location,
      FloorPlan.areaName[v.info.area] ?? v.info.area,
    ].join(' ').toLowerCase();
    return hay.contains(q);
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    if (!scope.auth.canViewSensorsTab) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('Admin sign-in is required to view Sensors.', style: TextStyle(color: EvacColors.muted)),
        ),
      );
    }

    return ListenableBuilder(
      listenable: Listenable.merge([scope.source, scope.maintenance, scope.auth]),
      builder: (context, _) {
        final src = scope.source;
        final st = src.status;
        final hv = HealthView(src.health);
        final selected = _selected == null ? null : hv.snap.sensor(_selected!);
        final age = src.secondsSinceUpdate;
        final session = scope.auth.session;

        final summary = SensorHealthCard(health: hv, secondsSinceUpdate: age);
        final devicesCard = hv.faultyDevices.isEmpty
            ? null
            : DeviceFaultsCard(devices: hv.faultyDevices, onTap: _openDetail);

        final map = Panel(
          key: _mapKey,
          padding: const EdgeInsets.fromLTRB(10, 12, 10, 10),
          title: 'Sensor map',
          icon: Icons.sensors_rounded,
          trailing: ConnectionPill(source: src),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FloorMap(
                layout: src.layout,
                status: st,
                health: hv,
                sensorsMode: true,
                selectedSensor: _selected,
                onSensorTap: _openDetail,
              ),
              const SizedBox(height: 8),
              LiveLegend(sensorsMode: true, showUnverified: hv.allUnverified || hv.unverifiedAreas.isNotEmpty),
            ],
          ),
        );

        final roleNote = Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            session != null ? 'Signed in as ${session.username} (${session.role.label})' : 'Signed in as Admin',
            style: const TextStyle(color: EvacColors.muted, fontSize: 13, fontWeight: FontWeight.w600),
          ),
        );

        final searchAndList = _searchAndList(context, src, hv, selected);

        _wide = MediaQuery.sizeOf(context).width >= 980;
        if (_wide) {
          return Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [map, const SizedBox(height: 8), roleNote],
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                SizedBox(
                  width: 420,
                  child: ListView(
                    children: [
                      summary,
                      if (devicesCard != null) ...[const SizedBox(height: 12), devicesCard],
                      if (_detail != null) ...[
                        const SizedBox(height: 12),
                        Panel(
                          child: SensorDetail(
                            key: ValueKey(_detail),
                            targetId: _detail!,
                            onClose: () => setState(() => _detail = null),
                            onLocate: () => _locate(_detail!),
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      const MaintenanceSummaryCard(),
                      for (final w in searchAndList) ...[const SizedBox(height: 12), w],
                    ],
                  ),
                ),
              ],
            ),
          );
        }

        // Phone order: health summary -> identification map + legend -> search/filters -> sensor list.
        return ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
          children: [
            summary,
            if (devicesCard != null) ...[const SizedBox(height: 12), devicesCard],
            const SizedBox(height: 12),
            map,
            const SizedBox(height: 8),
            roleNote,
            const SizedBox(height: 12),
            const MaintenanceSummaryCard(),
            for (final w in searchAndList) ...[const SizedBox(height: 12), w],
          ],
        );
      },
    );
  }

  List<Widget> _searchAndList(BuildContext context, EvacSource src, HealthView hv, SensorView? selected) {
    final allAttention = hv.attention;
    final allHealthy = hv.linkUp
        ? hv.snap.sensors.where((s) => s.status == HealthStatus.healthy).toList()
        : const <SensorView>[];
    final attention = allAttention.where(_matches).toList();
    final healthy = allHealthy.where(_matches).toList();
    final allFiltered = hv.snap.sensors.where(_matches).toList();
    final store = AppScope.of(context).maintenance;

    SensorCard card(SensorView v) {
      final active = store.activeFor(v.id);
      return SensorCard(
        sensor: v,
        linkUp: hv.linkUp,
        selected: v.id == _selected,
        onLocate: () => _locate(v.id),
        onDetails: () => _openDetail(v.id),
        maintainLabel: active != null ? 'Continue maintenance' : 'Start maintenance',
        extra: active == null ? null : ActivityChip(active),
        onMaintain: () {
          final t = MaintTarget.of(hv.snap, v.id);
          if (t != null) openMaintenance(context, t);
        },
      );
    }

    final inAttention = selected != null && attention.any((v) => v.id == selected.id);
    return [
      if (selected != null && !(inAttention && _filter != SensorFilter.healthy))
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text('Selected sensor', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            ),
            card(selected),
          ],
        ),
      TextField(
        controller: _search,
        onChanged: (v) => setState(() => _query = v),
        decoration: InputDecoration(
          labelText: 'Search sensors',
          hintText: 'ID, name, type or location (e.g. V6, lobby, smoke)',
          prefixIcon: const Icon(Icons.search_rounded),
          filled: true,
          fillColor: Colors.white,
          border: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
          suffixIcon: _query.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear search',
                  onPressed: () {
                    _search.clear();
                    setState(() => _query = '');
                  },
                  icon: const Icon(Icons.close_rounded),
                ),
        ),
      ),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (f, label) in [
            (SensorFilter.all, 'All (${hv.snap.sensors.length})'),
            (SensorFilter.attention, 'Needs attention (${allAttention.length})'),
            (SensorFilter.healthy, 'Healthy (${allHealthy.length})'),
          ])
            ChoiceChip(
              label: Text(label),
              selected: _filter == f,
              materialTapTargetSize: MaterialTapTargetSize.padded,
              onSelected: (_) => setState(() => _filter = f),
            ),
        ],
      ),
      if (_filter != SensorFilter.healthy) ...[
        Semantics(
          header: true,
          child: Text(
            hv.linkUp ? 'Needs attention' : 'Needed attention when last heard from',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
        ),
        if (attention.isEmpty)
          Text(
            _query.trim().isEmpty ? 'Nothing needs attention.' : 'No attention sensors match "${_query.trim()}".',
            style: const TextStyle(color: EvacColors.muted),
          )
        else
          for (final v in attention) card(v),
      ],
      if (_filter != SensorFilter.attention)
        Panel(
          title: _filter == SensorFilter.healthy ? 'Healthy sensors' : 'All sensors',
          icon: Icons.sensors_rounded,
          child: hv.linkUp || _filter == SensorFilter.all
              ? (allFiltered.isEmpty || (_filter == SensorFilter.healthy && healthy.isEmpty)
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _query.trim().isEmpty ? 'No sensors in this view.' : 'No sensors match "${_query.trim()}".',
                            style: const TextStyle(color: EvacColors.muted),
                          ),
                          if (_query.trim().isNotEmpty) ...[
                            const SizedBox(height: 8),
                            OutlinedButton(
                              onPressed: () {
                                _search.clear();
                                setState(() => _query = '');
                              },
                              child: const Text('Clear search'),
                            ),
                          ],
                        ],
                      )
                    : SensorGroupList(
                        sensors: _filter == SensorFilter.healthy ? healthy : allFiltered,
                        linkUp: hv.linkUp,
                        selected: _selected,
                        onTap: _openDetail,
                      ))
              : const Text(
                  'No sensor can be confirmed healthy while the connection is lost.',
                  style: TextStyle(color: EvacColors.muted),
                ),
        ),
    ];
  }
}

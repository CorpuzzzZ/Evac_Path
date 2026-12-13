import 'package:flutter/material.dart';

import '../services/evac_source.dart';
import '../state/alarm.dart';
import '../theme.dart';

/// The only screen: EVACUATE + alarm while the ESP32 reports a hazard,
/// otherwise the all clear (only when the ESP32 confirms it) or the link state.
class EvacScreen extends StatelessWidget {
  final EvacSource source;
  final AlarmController alarm;
  const EvacScreen({super.key, required this.source, required this.alarm});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([source, alarm]),
      builder: (context, _) {
        final hazard = alarm.hazard;
        return Scaffold(
          backgroundColor: hazard ? EvacColors.danger : EvacColors.canvas,
          appBar: AppBar(
            backgroundColor: hazard ? EvacColors.redDeep : Colors.white,
            foregroundColor: hazard ? Colors.white : EvacColors.ink,
            surfaceTintColor: Colors.transparent,
            title: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.exit_to_app_rounded),
                SizedBox(width: 8),
                Text('EvacPath', style: TextStyle(fontWeight: FontWeight.w800)),
              ],
            ),
            actions: [
              _LinkPill(source: source, onRed: hazard),
              IconButton(
                tooltip: 'ESP32 connection',
                icon: const Icon(Icons.settings_rounded),
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => ConnectionDialog(source: source),
                ),
              ),
              const SizedBox(width: 4),
            ],
          ),
          body: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 620),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      hazard ? _Evacuate(source: source, alarm: alarm) : _NoHazard(source: source),
                      if (!alarm.soundAllowed && !alarm.soundBlocked) ...[
                        const SizedBox(height: 16),
                        _SoundPrompt(alarm: alarm, onRed: hazard),
                      ],
                      const SizedBox(height: 20),
                      Text(
                        'This page shows what the EvacPath system reports. In an emergency, always follow the LED '
                        'lights and the instructions of staff.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: hazard ? Colors.white : EvacColors.muted, fontSize: 14),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The hazard view: what to do, and the Silence button.
class _Evacuate extends StatelessWidget {
  final EvacSource source;
  final AlarmController alarm;
  const _Evacuate({required this.source, required this.alarm});

  @override
  Widget build(BuildContext context) {
    final lost = source.link == LinkState.connectionLost;
    return Semantics(
      container: true,
      liveRegion: true,
      child: Card(
        color: Colors.white,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
          child: Column(
            children: [
              const Icon(Icons.warning_rounded, color: EvacColors.danger, size: 72),
              const SizedBox(height: 8),
              const Text(
                'EVACUATE',
                textAlign: TextAlign.center,
                style: TextStyle(color: EvacColors.danger, fontSize: 44, fontWeight: FontWeight.w900, letterSpacing: 2),
              ),
              const SizedBox(height: 10),
              const Text(
                'Follow the LED lights to the nearest exit.',
                textAlign: TextAlign.center,
                style: TextStyle(color: EvacColors.ink, fontSize: 22, fontWeight: FontWeight.w700),
              ),
              if (lost) ...[
                const SizedBox(height: 12),
                Text(
                  'Connection to the ESP32 lost ${source.secondsSinceUpdate} s ago. This is its last report.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: EvacColors.redDeep, fontSize: 15, fontWeight: FontWeight.w600),
                ),
              ],
              const SizedBox(height: 22),
              if (alarm.soundBlocked)
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: EvacColors.danger),
                  onPressed: alarm.enableSound,
                  icon: const Icon(Icons.volume_up_rounded),
                  label: const Text('Turn on alarm sound'),
                )
              else if (alarm.sounding)
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: EvacColors.danger),
                  onPressed: alarm.silence,
                  icon: const Icon(Icons.volume_off_rounded),
                  label: const Text('Silence alarm'),
                )
              else
                const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.notifications_off_rounded, color: EvacColors.muted),
                    SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Alarm silenced · hazard still active',
                        style: TextStyle(color: EvacColors.muted, fontSize: 16, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// No hazard reported: green "All clear" only while the ESP32 confirms it.
class _NoHazard extends StatelessWidget {
  final EvacSource source;
  const _NoHazard({required this.source});

  @override
  Widget build(BuildContext context) {
    final (IconData icon, Color fg, Color bg, String title, String text) = switch (source.link) {
      LinkState.connected => (
        Icons.verified_rounded,
        const Color(0xFF14532D),
        const Color(0xFFDCFCE7),
        'All clear',
        'No hazard reported by the EvacPath system.',
      ),
      LinkState.connectionLost => (
        Icons.wifi_off_rounded,
        EvacColors.ink,
        EvacColors.yellowSoft,
        'Connection lost',
        'No report from the ESP32 for ${source.secondsSinceUpdate} s. The current state is unknown: if you hear '
            'the building alarm, follow the LED lights.',
      ),
      LinkState.unknown => (
        Icons.wifi_find_rounded,
        EvacColors.ink,
        Colors.white,
        'Connecting…',
        'Waiting for the ESP32. Join the "EvacPath" Wi-Fi. Until it answers, the state is unknown.',
      ),
    };
    return Semantics(
      container: true,
      liveRegion: true,
      child: Card(
        color: bg,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 28),
          child: Column(
            children: [
              Icon(icon, color: fg, size: 64),
              const SizedBox(height: 10),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(color: fg, fontSize: 32, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 8),
              Text(
                text,
                textAlign: TextAlign.center,
                style: TextStyle(color: fg, fontSize: 17),
              ),
              if (source.link != LinkState.connected && source.error != null) ...[
                const SizedBox(height: 10),
                Text(
                  source.error!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: EvacColors.muted, fontSize: 14),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Browsers only play sound after a click on the page: ask for one in advance.
class _SoundPrompt extends StatelessWidget {
  final AlarmController alarm;
  final bool onRed;
  const _SoundPrompt({required this.alarm, required this.onRed});

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      style: onRed
          ? OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              side: const BorderSide(color: Colors.white, width: 1.4),
            )
          : null,
      onPressed: alarm.enableSound,
      icon: const Icon(Icons.volume_up_rounded),
      label: const Text('Turn on alarm sound for this page'),
    );
  }
}

class _LinkPill extends StatelessWidget {
  final EvacSource source;
  final bool onRed;
  const _LinkPill({required this.source, required this.onRed});

  @override
  Widget build(BuildContext context) {
    final (String label, IconData icon, Color color) = switch (source.link) {
      LinkState.connected => ('LIVE', Icons.wifi_rounded, const Color(0xFF15803D)),
      LinkState.connectionLost => ('CONNECTION LOST', Icons.wifi_off_rounded, EvacColors.redDeep),
      LinkState.unknown => ('CONNECTING…', Icons.wifi_find_rounded, EvacColors.muted),
    };
    return Semantics(
      label: 'Connection: $label',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: color),
            if (MediaQuery.sizeOf(context).width >= 480) ...[
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w800),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Where the ESP32 is (default 192.168.4.1).
class ConnectionDialog extends StatefulWidget {
  final EvacSource source;
  const ConnectionDialog({super.key, required this.source});

  @override
  State<ConnectionDialog> createState() => _ConnectionDialogState();
}

class _ConnectionDialogState extends State<ConnectionDialog> {
  late final _ctl = TextEditingController(text: widget.source.address);
  String? _result;
  bool _testing = false;

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  Future<void> _testAndSave() async {
    setState(() {
      _testing = true;
      _result = null;
    });
    final r = await widget.source.testConnection(_ctl.text);
    await widget.source.setAddress(_ctl.text);
    if (!mounted) return;
    setState(() {
      _testing = false;
      _result = r;
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('ESP32 connection'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _ctl,
              decoration: const InputDecoration(
                labelText: 'ESP32 address',
                prefixText: 'http://',
                helperText: 'Join the "EvacPath" Wi-Fi first. Default ${EvacSource.defaultAddress}',
              ),
              onSubmitted: (_) => _testAndSave(),
            ),
            if (_result != null) ...[
              const SizedBox(height: 12),
              Text(_result!, style: const TextStyle(fontWeight: FontWeight.w600)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
        FilledButton(onPressed: _testing ? null : _testAndSave, child: Text(_testing ? 'Testing…' : 'Test & save')),
      ],
    );
  }
}

import 'package:flutter/material.dart';

import '../state/alarm.dart';
import '../theme.dart';

/// Red bar on top of every screen while the ESP32 reports a hazard, with the
/// Silence button for the web alarm sound.
class AlarmBar extends StatelessWidget {
  final AlarmController alarm;
  const AlarmBar({super.key, required this.alarm});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: alarm,
      builder: (context, _) {
        if (!alarm.hazard) return const SizedBox.shrink();
        final sounding = alarm.sounding;
        final white = FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: EvacColors.danger);
        return Semantics(
          container: true,
          liveRegion: true,
          child: Material(
            color: sounding ? EvacColors.danger : EvacColors.redDeep,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
              child: Wrap(
                spacing: 10,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        sounding ? Icons.notifications_active_rounded : Icons.notifications_off_rounded,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          sounding
                              ? (alarm.soundBlocked
                                    ? 'Hazard reported by the ESP32 · sound is off in this browser'
                                    : 'ALARM · Hazard reported by the ESP32')
                              : 'Alarm silenced · hazard still active',
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15),
                        ),
                      ),
                    ],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (alarm.soundBlocked) ...[
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: const BorderSide(color: Colors.white),
                          ),
                          onPressed: alarm.enableSound,
                          icon: const Icon(Icons.volume_up_rounded),
                          label: const Text('Turn on sound'),
                        ),
                        const SizedBox(width: 8),
                      ],
                      if (sounding)
                        FilledButton.icon(
                          style: white,
                          onPressed: alarm.silence,
                          icon: const Icon(Icons.volume_off_rounded),
                          label: const Text('Silence'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

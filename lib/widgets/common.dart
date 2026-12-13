import 'package:flutter/material.dart';

import '../services/evac_source.dart';
import '../theme.dart';

/// "LIVE · 1 s ago" / "CONNECTING…" / "Connection lost".
class ConnectionPill extends StatelessWidget {
  final EvacSource source;

  /// Short wording for the narrow app bar ("OFFLINE" instead of "CONNECTION LOST").
  final bool compact;
  const ConnectionPill({super.key, required this.source, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final ok = source.connected;
    final color = ok ? EvacColors.go : EvacColors.danger;
    final label = ok
        ? 'LIVE · ${source.secondsSinceUpdate < 1 ? 'now' : '${source.secondsSinceUpdate} s ago'}'
        : (source.lastOk == null ? 'CONNECTING…' : (compact ? 'OFFLINE' : 'CONNECTION LOST'));
    final fg = Color.lerp(color, Colors.black, 0.3)!; // text >= 4.5:1 on the tinted pill
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(ok ? Icons.wifi_rounded : Icons.wifi_off_rounded, size: 16, color: fg),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: fg, fontWeight: FontWeight.w800, fontSize: 12, letterSpacing: 0.4),
            ),
          ),
        ],
      ),
    );
  }
}

/// White rounded panel with an optional title.
class Panel extends StatelessWidget {
  final String? title;
  final IconData? icon;
  final Widget child;
  final Widget? trailing;
  final EdgeInsets padding;
  const Panel({
    super.key,
    this.title,
    this.icon,
    required this.child,
    this.trailing,
    this.padding = const EdgeInsets.all(16),
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null) ...[
              Row(
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(title!, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                    ),
                  ),
                  // large text: the trailing pill moves under the title instead of overflowing
                  if (trailing != null && !_bigText(context)) trailing!,
                ],
              ),
              if (trailing != null && _bigText(context)) ...[
                const SizedBox(height: 6),
                Align(alignment: Alignment.centerLeft, child: trailing),
              ],
              const SizedBox(height: 12),
            ],
            child,
          ],
        ),
      ),
    );
  }
}

bool _bigText(BuildContext context) => MediaQuery.textScalerOf(context).scale(10) > 14.5;

/// Small coloured label chip (hazard, exit, status).
class InfoChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  const InfoChip({super.key, required this.label, required this.icon, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 12.5),
            ),
          ),
        ],
      ),
    );
  }
}

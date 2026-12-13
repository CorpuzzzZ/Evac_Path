import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../logic/floor_plan.dart';
import '../logic/health_view.dart';
import '../models/evac_models.dart';
import '../models/sensor_health.dart';
import '../theme.dart';

/// Top-down live map of the miniature. Display only: every LED, hazard and
/// blockage drawn here is exactly what the ESP32 reported.
class FloorMap extends StatefulWidget {
  final EvacLayout layout;
  final EvacStatus status;

  /// Sensor health overlay (Live Map only). Null = no health drawing (drills).
  final HealthView? health;

  /// Sensors mode: every sensor marker. Evacuation mode: only faults.
  final bool sensorsMode;
  final String? selectedSensor;
  final ValueChanged<String>? onSensorTap;

  const FloorMap({
    super.key,
    required this.layout,
    required this.status,
    this.health,
    this.sensorsMode = false,
    this.selectedSensor,
    this.onSensorTap,
  });

  /// Sensor markers to draw, with their map position (cm).
  List<(SensorView, Offset)> markers() {
    final h = health;
    if (h == null) return const [];
    final out = <(SensorView, Offset)>[];
    for (final v in h.snap.sensors) {
      final p = FloorPlan.sensorPos(v.info);
      if (p == null) continue;
      final fault = v.status == HealthStatus.warning || v.status == HealthStatus.broken;
      if (sensorsMode || fault || v.id == selectedSensor) out.add((v, p));
    }
    return out;
  }

  @override
  State<FloorMap> createState() => _FloorMapState();
}

class _FloorMapState extends State<FloorMap> with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))
    ..repeat();

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: FloorPlan.view.width / FloorPlan.view.height,
      child: LayoutBuilder(
        builder: (context, box) {
          final s = box.maxWidth / FloorPlan.view.width;
          final h = widget.health;
          final bad = h?.unverifiedAreas.keys.map((a) => FloorPlan.areaName[a] ?? a).toList() ?? const <String>[];
          final map = Semantics(
            container: true,
            label:
                'Live floor map. ${widget.status.haz ? widget.status.messages().join('. ') : 'No hazard detected.'}'
                '${h != null && h.allUnverified ? ' Sensor status unknown: showing the last known state.' : ''}'
                '${bad.isNotEmpty ? ' Cannot be verified: ${bad.join(', ')}.' : ''}',
            child: AnimatedBuilder(
              animation: _anim,
              builder: (context, _) => CustomPaint(
                size: Size(box.maxWidth, box.maxWidth / FloorPlan.view.width * FloorPlan.view.height),
                painter: _MapPainter(widget, _anim.value),
              ),
            ),
          );
          final marks = widget.markers();
          if (marks.isEmpty) return map;
          // generous, invisible hit areas over the painted markers (the dot itself stays small)
          // 48 px tap boxes. Where boxes overlap (markers close together),
          // a tap goes to the NEAREST marker, not to whichever box is on top.
          const hit = 48.0;
          Offset px(Offset p) => Offset((p.dx - FloorPlan.view.left) * s, (p.dy - FloorPlan.view.top) * s);
          void pick(Offset at) {
            String? best;
            var bd = double.infinity;
            for (final (v, p) in marks) {
              final d = (px(p) - at).distance;
              if (d < bd) {
                bd = d;
                best = v.id;
              }
            }
            if (best != null) widget.onSensorTap?.call(best);
          }

          return Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(child: map),
              for (final (v, p) in marks)
                Positioned(
                  left: px(p).dx - hit / 2,
                  top: px(p).dy - hit / 2,
                  width: hit,
                  height: hit,
                  child: Semantics(
                    container: true,
                    button: true,
                    selected: v.id == widget.selectedSensor,
                    label:
                        '${v.id}, ${v.info.name}: ${statusWord(v.status)}'
                        '${v.lastKnown.message != null && v.status != HealthStatus.healthy ? '. ${v.lastKnown.message}' : ''}',
                    onTap: widget.onSensorTap == null ? null : () => widget.onSensorTap!(v.id),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      excludeFromSemantics: true,
                      onTapUp: widget.onSensorTap == null
                          ? null
                          : (d) => pick(px(p) - const Offset(hit / 2, hit / 2) + d.localPosition),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _MapPainter extends CustomPainter {
  final FloorMap w;
  final double t; // 0..1 animation phase
  _MapPainter(this.w, this.t);

  static final Map<int, int> _orderCache = {};
  static EvacLayout? _orderFor;

  /// Position of each LED along its piece, counted from the far end toward the exit.
  Map<int, int> _order() {
    if (identical(_orderFor, w.layout)) return _orderCache;
    _orderCache.clear();
    final byPiece = <String, List<LedInfo>>{};
    for (final l in w.layout.leds) {
      byPiece.putIfAbsent(l.piece, () => []).add(l);
    }
    byPiece.forEach((_, list) {
      list.sort((a, b) {
        final pa = FloorPlan.ledPos(a), pb = FloorPlan.ledPos(b);
        switch (a.way) {
          case 'LEFT':
            return pb.dx.compareTo(pa.dx);
          case 'RIGHT':
            return pa.dx.compareTo(pb.dx);
          case 'NORTH':
            return pb.dy.compareTo(pa.dy);
          default:
            return pa.dy.compareTo(pb.dy);
        }
      });
      for (var k = 0; k < list.length; k++) {
        _orderCache[list[k].n] = k;
      }
    });
    _orderFor = w.layout;
    return _orderCache;
  }

  void _text(
    Canvas c,
    String s,
    Offset at,
    double size,
    Color color, {
    FontWeight weight = FontWeight.w700,
    TextAlign align = TextAlign.center,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(fontSize: size, color: color, fontWeight: weight, height: 1),
      ),
      textDirection: TextDirection.ltr,
      textAlign: align,
    )..layout();
    final double dx = align == TextAlign.center ? tp.width / 2 : (align == TextAlign.right ? tp.width : 0.0);
    tp.paint(c, at - Offset(dx, tp.height / 2));
  }

  void _icon(Canvas c, IconData icon, Offset at, double size, Color color) {
    final tp = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontSize: size * _k,
          color: color,
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          height: 1,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    _paintLabel(c, tp, at); // laid out 10x larger, see _label
  }

  Paint _fill(Color c) => Paint()..color = c;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / FloorPlan.view.width;
    canvas.scale(s);
    canvas.translate(-FloorPlan.view.left, -FloorPlan.view.top);
    final st = w.status;
    final pulse = 0.5 + 0.5 * math.sin(t * 2 * math.pi);

    // ---- floor plan
    final board = RRect.fromRectAndRadius(const Rect.fromLTWH(0, 0, 60, 36), const Radius.circular(0.8));
    canvas.drawRRect(board, _fill(Colors.white));
    const wall = Color(0xFFCDB6A4);
    final wallPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.15
      ..color = wall;
    for (final r in [...FloorPlan.rooms.values, FloorPlan.roomQ, FloorPlan.roomR]) {
      canvas.drawRect(r, _fill(EvacColors.room));
      canvas.drawRect(r, wallPaint);
    }
    // hallways and the open end corridors (the exit legs run through them)
    for (final r in [FloorPlan.upperHall, FloorPlan.lowerHall, FloorPlan.westEnd, FloorPlan.eastEnd]) {
      canvas.drawRect(r, _fill(EvacColors.hall));
    }
    canvas.drawRect(FloorPlan.lobby, _fill(EvacColors.lobby));
    canvas.drawRect(FloorPlan.lobby, wallPaint);
    // doorways: a gap in the wall, drawn in the hallway colour with a darker edge
    for (final (x0, x1, y) in FloorPlan.doors) {
      canvas.drawRect(Rect.fromLTRB(x0, y - 0.3, x1, y + 0.3), _fill(EvacColors.hall));
      canvas.drawLine(
        Offset(x0, y),
        Offset(x1, y),
        Paint()
          ..strokeWidth = 0.35
          ..color = const Color(0xFFB79C88),
      );
    }
    canvas.drawRRect(
      board,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.3
        ..color = const Color(0xFFCDB6A4),
    );
    const muted = Color(0xFF9C887B);
    for (final MapEntry(key: name, value: r) in FloorPlan.rooms.entries) {
      _text(canvas, name, r.center, 2.0, muted, weight: FontWeight.w800);
    }
    _text(canvas, 'Q', FloorPlan.roomQ.center, 2.4, muted, weight: FontWeight.w800);
    _text(canvas, 'R', FloorPlan.roomR.center, 2.4, muted, weight: FontWeight.w800);
    _text(canvas, 'EL', FloorPlan.lobby.center + const Offset(0, -0.6), 1.5, EvacColors.yellowDeep);
    _text(canvas, 'LOBBY', FloorPlan.lobby.center + const Offset(0, 1.0), 0.8, EvacColors.yellowDeep);
    _text(canvas, 'ENTRANCE', const Offset(-3, 12.3), 0.85, muted, weight: FontWeight.w700);
    _text(canvas, 'BACK EXIT', const Offset(63, 12.3), 0.85, muted, weight: FontWeight.w700);
    _icon(canvas, Icons.navigation_rounded, const Offset(64.5, -1), 1.8, EvacColors.ink);
    _text(canvas, 'N', const Offset(64.5, 0.9), 1.0, EvacColors.ink);

    // ---- smoke / fire hallways
    for (final h in st.smoke) {
      final r = FloorPlan.hallRect(h);
      canvas.drawRect(r, _fill(EvacColors.smoke.withValues(alpha: 0.38)));
      _icon(canvas, Icons.cloud_rounded, Offset(17, r.center.dy), 2.4, const Color(0xFF44403C));
      _text(canvas, 'SMOKE', Offset(21.5, r.center.dy), 1.5, const Color(0xFF44403C));
    }
    for (final h in st.fire) {
      final r = FloorPlan.hallRect(h);
      canvas.drawRect(r, _fill(EvacColors.fire.withValues(alpha: 0.22 + 0.25 * pulse)));
      _icon(canvas, Icons.local_fire_department_rounded, Offset(40, r.center.dy), 2.6, const Color(0xFF9A3412));
      _text(canvas, 'FIRE', Offset(44, r.center.dy), 1.6, const Color(0xFF9A3412));
    }
    if (st.lobbyBlocked) {
      canvas.drawRect(FloorPlan.lobby, _fill(EvacColors.danger.withValues(alpha: 0.45)));
      _text(canvas, 'BLOCKED', FloorPlan.lobby.center + const Offset(0, -2.2), 1.2, const Color(0xFF7F1D1D));
    }

    // ---- areas a failed sensor should be watching: yellow / dark hatching
    final hv = w.health;
    final bad = hv?.unverifiedAreas ?? const <String, List<String>>{};
    final allBad = hv?.allUnverified ?? false;
    if (allBad) {
      _hatch(canvas, const Rect.fromLTWH(0, 0, 60, 36), 0.16);
      _tag(canvas, 'LAST KNOWN STATE · NOT LIVE', const Offset(30, 18 - 5.6), 1.0);
    } else {
      bad.forEach((area, ids) {
        final r = FloorPlan.areaRect(area)!;
        _hatch(canvas, r, 0.3);
        if (area == 'upper' || area == 'lower') {
          _tag(
            canvas,
            'UNVERIFIED · ${ids.join(', ')}',
            Offset(30, r.center.dy + (area == 'upper' ? -2.1 : 2.1)),
            0.95,
          );
        } else if (area == 'lobby') {
          _tag(canvas, 'UNVERIFIED', r.center + const Offset(0, -2.3), 0.85);
        }
      });
    }

    // ---- blockages measured by V8-V11
    st.span.forEach((hall, sp) {
      final r = FloorPlan.hallRect(hall);
      final box = Rect.fromLTRB(sp.start, r.top + 0.35, math.max(sp.end, sp.start + 0.8), r.bottom - 0.35);
      canvas.drawRRect(
        RRect.fromRectAndRadius(box, const Radius.circular(0.4)),
        _fill(EvacColors.danger.withValues(alpha: 0.88)),
      );
      _icon(canvas, Icons.block_rounded, box.center, 1.6, Colors.white);
      final label = 'BLOCKED ${_n(sp.start)}–${_n(sp.end)} cm';
      final y = hall == 'upper' ? r.top - 1.2 : r.bottom + 1.2;
      _text(canvas, label, Offset(box.center.dx, y), 1.15, EvacColors.danger);
    });

    // ---- distances seen by V8-V11
    const sens = {
      'V8': [2.6, 'upper', true],
      'V9': [57.4, 'upper', false],
      'V10': [2.6, 'lower', true],
      'V11': [57.4, 'lower', false],
    };
    st.cm.forEach((name, v) {
      final d = sens[name];
      if (d == null) return;
      final hall = d[1] as String;
      // beside the sensor's tag, in the gap between the hall's two strips
      final y = FloorPlan.hallMid(hall);
      _text(
        canvas,
        '$name ${_n(v)} cm',
        Offset(d[0] as double, y),
        0.85,
        EvacColors.muted,
        align: (d[2] as bool) ? TextAlign.left : TextAlign.right,
      );
    });

    // ---- LED strips: dark strip with numbered LEDs, like the real strips
    final pieces = <String, List<Offset>>{};
    for (final l in w.layout.leds) {
      pieces.putIfAbsent(l.piece, () => []).add(FloorPlan.ledPos(l));
    }
    const ledW = 1.45, ledH = 1.05, pad = 1.15;
    for (final ps in pieces.values) {
      final xs = ps.map((q) => q.dx), ys = ps.map((q) => q.dy);
      final x0 = xs.reduce(math.min), x1 = xs.reduce(math.max);
      final y0 = ys.reduce(math.min), y1 = ys.reduce(math.max);
      final vertical = x1 - x0 < 0.01 && y1 - y0 > 0.01;
      final bar = vertical
          ? Rect.fromLTRB(x0 - 0.65, y0 - pad, x0 + 0.65, y1 + pad)
          : Rect.fromLTRB(x0 - pad, y0 - 0.65, x1 + pad, y0 + 0.65);
      canvas.drawRRect(RRect.fromRectAndRadius(bar, const Radius.circular(0.3)), _fill(const Color(0xFF3A302A)));
    }
    // ---- sensors, drawn like the model drawing: distance sensors as square tags,
    // smoke / heat sensors as round tags. Over the strip, under the LED squares, so a tag never hides a lit LED.
    final px = size.width / FloorPlan.view.width; // screen px per cm
    final chipH = (14 / px).clamp(1.0, 1.8);
    for (final (v, p) in _allSensors()) {
      final fault = v.status == HealthStatus.warning || v.status == HealthStatus.broken;
      final coloured = w.sensorsMode || fault;
      final fill = coloured ? statusColor(v.status) : const Color(0xFF4A3F38).withValues(alpha: st.haz ? 0.45 : 0.85);
      _sensorChip(canvas, v, p, chipH, fill, Colors.white, badge: coloured);
    }

    final order = _order();
    final numbers = px * 0.62 >= 5.5; // LED numbers only where they are readable
    for (final l in w.layout.leds) {
      final p = FloorPlan.ledPos(l);
      final c = st.ledAt(l.n); // exactly what the ESP32 shows on this LED
      final box = RRect.fromRectAndRadius(
        Rect.fromCenter(center: p, width: ledW, height: ledH),
        const Radius.circular(0.22),
      );
      canvas.drawRRect(box, _fill(const Color(0xFF5A4C43)));
      if (c == 'G') {
        final k = order[l.n] ?? 0;
        final ph = (t - k * 0.07) % 1.0;
        final a = ph < 0.3 ? 0.3 + 0.7 * (ph / 0.3) : (ph < 0.6 ? 1 - 0.7 * ((ph - 0.3) / 0.3) : 0.3);
        // same colour as the real LED; unverified areas are shown by the hatching underneath
        canvas.drawRRect(box, _fill(EvacColors.go.withValues(alpha: 0.35 + 0.65 * a)));
        _chevron(canvas, p, l.way, Colors.white, scale: 0.42);
      } else if (c == 'B') {
        canvas.drawRRect(box, _fill(EvacColors.danger));
        if (numbers) _ledNumber(canvas, l.n, p, Colors.white);
      } else if (c == 'T') {
        canvas.drawRRect(box, _fill(EvacColors.danger.withValues(alpha: 0.55 + 0.45 * pulse)));
        if (numbers) _ledNumber(canvas, l.n, p, Colors.white);
      } else if (numbers) {
        _ledNumber(canvas, l.n, p, const Color(0xFFD9CCC0));
      }
    }

    // ---- exits
    for (final e in FloorPlan.exits) {
      final closed = st.closed.contains(e);
      final at = FloorPlan.exitLabel(e);
      final box = RRect.fromRectAndRadius(
        Rect.fromCenter(center: at, width: 4.6, height: 2.6),
        const Radius.circular(0.6),
      );
      final endLink = FloorPlan.exitIsWest(e) ? 'west_link' : 'east_link';
      final unsure = !closed && (allBad || bad.containsKey(e) || bad.containsKey(endLink));
      canvas.drawRRect(box, _fill(closed ? EvacColors.danger : (unsure ? EvacColors.yellow : EvacColors.go)));
      _text(canvas, e, at, 1.3, unsure ? EvacColors.ink : Colors.white);
      _text(
        canvas,
        closed ? 'CLOSED' : (unsure ? 'UNVERIFIED' : 'EXIT'),
        at + const Offset(0, 2.2),
        unsure ? 0.75 : 0.95,
        closed ? EvacColors.danger : (unsure ? EvacColors.yellowDeep : EvacColors.go),
      );
    }

    // ---- sensor attention rings and the selected sensor's label (on top of everything)
    final mr = chipH * 0.75;
    final font = (11 / px).clamp(0.85, 1.7);
    for (final (v, p) in w.markers()) {
      final sel = v.id == w.selectedSensor;
      if (v.status == HealthStatus.broken && w.sensorsMode && !st.haz) {
        // restrained pulse, only when nothing urgent is happening
        canvas.drawCircle(
          p,
          mr + 0.3 + 0.9 * pulse,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.22
            ..color = EvacColors.danger.withValues(alpha: 0.55 * (1 - pulse)),
        );
      }
      if (sel) {
        canvas.drawCircle(p, mr + 0.75, _fill(EvacColors.orange.withValues(alpha: 0.22)));
        canvas.drawCircle(
          p,
          mr + 0.55,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.3
            ..color = EvacColors.orangeDeep,
        );
      }
      if (sel) {
        final label = '${v.id} · ${statusWord(v.status)}';
        final above = p.dy > 6;
        _tag(
          canvas,
          label,
          p + Offset(0, above ? -(mr + font * 0.95) : mr + font * 0.95),
          font,
          color: statusColor(v.status),
        );
      }
    }
  }

  void _hatch(Canvas c, Rect r, double alpha) {
    c.save();
    c.clipRect(r);
    c.drawRect(r, _fill(EvacColors.yellow.withValues(alpha: alpha)));
    final line = Paint()
      ..strokeWidth = 0.28
      ..color = EvacColors.ink.withValues(alpha: alpha * 1.3);
    for (double x = r.left - r.height; x < r.right; x += 1.1) {
      c.drawLine(Offset(x, r.bottom), Offset(x + r.height, r.top), line);
    }
    c.restore();
    c.drawRect(
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.18
        ..color = EvacColors.yellowDeep,
    );
  }

  /// Small label on a white pill (readable over hatching).
  void _tag(Canvas c, String s, Offset at, double size, {Color color = EvacColors.ink}) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(fontSize: size, color: color, fontWeight: FontWeight.w800, height: 1),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final box = Rect.fromCenter(center: at, width: tp.width + size * 0.9, height: tp.height + size * 0.5);
    c.drawRRect(RRect.fromRectAndRadius(box, Radius.circular(size * 0.5)), _fill(Colors.white.withValues(alpha: 0.94)));
    tp.paint(c, at - Offset(tp.width / 2, tp.height / 2));
  }

  void _chevron(Canvas c, Offset p, String way, Color color, {double scale = 1}) {
    final a = 0.85 * scale, b = 0.55 * scale;
    final pts = switch (way) {
      'LEFT' => [Offset(a, -a), Offset(-b, 0), Offset(a, a)],
      'RIGHT' => [Offset(-a, -a), Offset(b, 0), Offset(-a, a)],
      'NORTH' => [Offset(-a, a), Offset(0, -b), Offset(a, a)],
      _ => [Offset(-a, -a), Offset(0, b), Offset(a, -a)],
    };
    final path = Path()..addPolygon(pts.map((q) => p + q).toList(), false);
    c.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.5 * math.max(scale, 0.6)
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = color,
    );
  }

  /// Every sensor with a place on the map (not only the tappable ones).
  List<(SensorView, Offset)> _allSensors() {
    final h = w.health;
    if (h == null) return const [];
    return [
      for (final v in h.snap.sensors)
        if (FloorPlan.sensorPos(v.info) case final p?) (v, p),
    ];
  }

  /// Small text (LED numbers, sensor ids). Laid out 10x larger and scaled down: the
  /// web renderer places glyphs badly at sub-1-unit font sizes.
  static const _k = 10.0;

  TextPainter _label(String s, double size, Color color) => TextPainter(
    text: TextSpan(
      text: s,
      style: TextStyle(fontSize: size * _k, color: color, fontWeight: FontWeight.w700, height: 1),
    ),
    textDirection: TextDirection.ltr,
  )..layout();

  void _paintLabel(Canvas c, TextPainter tp, Offset center) {
    c.save();
    c.translate(center.dx, center.dy);
    c.scale(1 / _k);
    tp.paint(c, Offset(-tp.width / 2, -tp.height / 2));
    c.restore();
  }

  void _ledNumber(Canvas c, int n, Offset p, Color color) => _paintLabel(c, _label('$n', 0.62, color), p);

  /// A sensor tag: square for distance / motion sensors, round for smoke / heat.
  /// [badge] adds the status icon so the state never depends on colour alone.
  void _sensorChip(Canvas c, SensorView v, Offset p, double h, Color fill, Color ink, {required bool badge}) {
    final tp = _label(v.id, h * 0.56, ink);
    final tw = tp.width / _k;
    final round = v.info.type == 'mq2' || v.info.type == 'ds18b20';
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = h * 0.09
      ..color = Colors.white;
    Rect body;
    if (round) {
      final r = math.max(h * 0.62, tw / 2 + h * 0.1);
      body = Rect.fromCircle(center: p, radius: r);
      c.drawCircle(p, r, _fill(fill));
      c.drawCircle(p, r, edge);
    } else {
      body = Rect.fromCenter(center: p, width: math.max(h * 1.3, tw + h * 0.5), height: h);
      final rr = RRect.fromRectAndRadius(body, Radius.circular(h * 0.22));
      c.drawRRect(rr, _fill(fill));
      c.drawRRect(rr, edge);
    }
    _paintLabel(c, tp, p);
    if (badge) {
      // just outside the top-right corner, so it never covers the id
      final br = h * 0.34;
      final b = body.topRight + Offset(br * 0.55, -br * 0.35);
      c.drawCircle(b, br, _fill(Colors.white));
      _icon(c, statusIcon(v.status), b, br * 1.7, statusColor(v.status));
    }
  }

  static String _n(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  @override
  bool shouldRepaint(covariant _MapPainter old) => true;
}

// The command wheel: two rings opened by one of the round buttons at the right thumb, or by tapping a building. The
// inner ring is the current level, its first choice already open where startOpen says so; picking one fans its choices around the same angle on the outer ring; picking a choice that
// opens further moves it inwards. Tap through it, or press the button and slide without lifting (release on a choice).
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'game_state.dart';
import 'wheel_tree.dart';

class WheelGeometry {
  WheelGeometry(Size size)
      : r3 = math.min(size.height * 0.46, 200.0),
        center = Offset(size.width - math.min(size.height * 0.46, 200.0) - 14, size.height / 2) {
    r0 = r3 * 0.24;
    r1 = r3 * 0.6;
    r2 = r1 + 5;
  }

  final double r3;
  final Offset center;
  late final double r0, r1, r2;

  /// Degrees, 0 up, clockwise.
  double angleOf(Offset p) {
    final d = p - center;
    final a = math.atan2(d.dx, -d.dy) * 180 / math.pi;
    return a < 0 ? a + 360 : a;
  }

  Offset at(double r, double deg) => center + Offset(r * math.sin(deg * math.pi / 180), -r * math.cos(deg * math.pi / 180));

  /// The outer ring's sectors for n choices fanned around the parent's angle.
  List<(double, double)> outer(int n, double around) {
    if (n == 0) return const [];
    final step = math.min(n > 8 ? 360.0 / n : 44.0, 360.0 / n);
    final start = around - n * step / 2;
    return [for (var i = 0; i < n; i++) (start + i * step, start + (i + 1) * step)];
  }
}

sealed class WheelHit {}

class HitCenter extends WheelHit {}

class HitOutside extends WheelHit {}

class HitInner extends WheelHit {
  HitInner(this.index);
  final int index;
}

class HitOuter extends WheelHit {
  HitOuter(this.index);
  final int index;
}

class CommandWheel extends StatefulWidget {
  const CommandWheel({super.key, required this.root, required this.icons, required this.onClose, this.slide, this.startOpen});

  /// The inner ring's choices, rebuilt from the game's state on every update.
  final List<WheelNode> root;
  final IconCache icons;
  final VoidCallback onClose;

  /// The choice whose own choices show from the start, so the first tap already picks one.
  final int? startOpen;

  /// Moves and the release of the finger that opened the wheel from the button, still down (slide mode). They are
  /// delivered to the button, where the finger went down, which forwards them here.
  final ValueNotifier<PointerEvent?>? slide;

  @override
  State<CommandWheel> createState() => _CommandWheelState();
}

class _CommandWheelState extends State<CommandWheel> with SingleTickerProviderStateMixin {
  final List<int> _path = []; // indices drilled into, from the root
  late int? _open = widget.startOpen; // index on the current (inner) level whose choices show outside
  WheelHit? _hover;
  bool _sliding = false;
  bool _slid = false;
  WheelGeometry? _g;
  late final AnimationController _in = AnimationController(vsync: this, duration: const Duration(milliseconds: 160))..forward();

  @override
  void initState() {
    super.initState();
    _sliding = widget.slide != null;
    widget.slide?.addListener(_onSlide);
  }

  @override
  void dispose() {
    widget.slide?.removeListener(_onSlide);
    _in.dispose();
    super.dispose();
  }

  void _onSlide() {
    final e = widget.slide!.value, g = _g, box = context.findRenderObject() as RenderBox?;
    if (e == null || g == null || box == null || !_sliding) return;
    final p = box.globalToLocal(e.position);
    final h = _hit(p, g);
    if (e is PointerMoveEvent) {
      if ((p - g.center).distance > g.r0) _slid = true;
      if (h is HitInner && _level[h.index].children != null && _level[h.index].enabled && _open != h.index) {
        HapticFeedback.selectionClick();
        _open = h.index;
      }
      setState(() => _hover = h);
    } else if (e is PointerUpEvent || e is PointerCancelEvent) {
      _sliding = false;
      setState(() => _hover = null);
      if (!_slid || e is PointerCancelEvent) return; // a plain tap on the button: the wheel stays open for tapping
      if (h is HitOuter) _pick(h, fromSlide: true);
      if (h is HitCenter || h is HitOutside) widget.onClose();
    }
  }

  List<WheelNode> get _level {
    var nodes = widget.root;
    for (final i in _path) {
      if (i >= nodes.length || nodes[i].children == null) return widget.root;
      nodes = nodes[i].children!();
    }
    return nodes;
  }

  List<WheelNode> get _outerNodes {
    final level = _level;
    final o = _open;
    if (o == null || o >= level.length || level[o].children == null || !level[o].enabled) return const [];
    return level[o].children!();
  }

  double _innerAngle(int i, int n) => i * 360 / n;

  WheelHit _hit(Offset p, WheelGeometry g) {
    final r = (p - g.center).distance;
    if (r < g.r0) return HitCenter();
    final a = g.angleOf(p);
    final level = _level;
    if (r <= g.r1 + 2 && level.isNotEmpty) {
      final seg = 360 / level.length;
      return HitInner(((a + seg / 2) % 360 ~/ seg).clamp(0, level.length - 1));
    }
    if (r >= g.r2 - 2 && r <= g.r3 + 10 && _open != null) {
      final sectors = g.outer(_outerNodes.length, _innerAngle(_open!, level.length));
      for (var i = 0; i < sectors.length; i++) {
        var aa = a;
        while (aa < sectors[i].$1) {
          aa += 360;
        }
        while (aa >= sectors[i].$1 + 360) {
          aa -= 360;
        }
        if (aa < sectors[i].$2) return HitOuter(i);
      }
    }
    return HitOutside();
  }

  void _pick(WheelHit h, {required bool fromSlide}) {
    final level = _level;
    switch (h) {
      case HitCenter():
        if (fromSlide) return widget.onClose();
        if (_open != null && _path.isEmpty && widget.startOpen == null) {
          setState(() => _open = null);
        } else if (_path.isNotEmpty) {
          setState(() => _open = _path.removeLast());
        } else {
          widget.onClose();
        }
      case HitOutside():
        if (_in.isCompleted) widget.onClose(); // not the second tap of a double tap on the building that opened it
      case HitInner(:final index):
        final n = level[index];
        if (!n.enabled) return _refuse(n);
        if (n.children != null) {
          HapticFeedback.selectionClick();
          setState(() => _open = index);
        } else {
          _act(n);
        }
      case HitOuter(:final index):
        final outer = _outerNodes;
        if (index >= outer.length) return;
        final n = outer[index];
        if (!n.enabled) return _refuse(n);
        if (n.children != null) {
          HapticFeedback.selectionClick();
          setState(() {
            _path.add(_open!);
            _open = index;
          });
        } else {
          _act(n);
        }
    }
  }

  void _act(WheelNode n) {
    HapticFeedback.lightImpact();
    n.action?.call();
    if (!n.keepOpen) widget.onClose();
  }

  void _refuse(WheelNode n) {
    HapticFeedback.heavyImpact();
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
      content: Text('${n.label}: ${n.lock ?? 'unavailable'}'),
      duration: const Duration(milliseconds: 1400),
      behavior: SnackBarBehavior.floating,
      width: 320,
    ));
  }

  void _hold(WheelHit h) {
    final n = switch (h) {
      HitInner(:final index) => index < _level.length ? _level[index] : null,
      HitOuter(:final index) => index < _outerNodes.length ? _outerNodes[index] : null,
      _ => null,
    };
    if (n?.onHold != null) {
      HapticFeedback.mediumImpact();
      n!.onHold!();
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final g = WheelGeometry(box.biggest);
      _g = g;
      return Listener(
        behavior: HitTestBehavior.opaque,
        onPointerMove: (e) {
          final h = _hit(e.localPosition, g);
          if (_index(h) != _index(_hover)) setState(() => _hover = h);
        },
        onPointerUp: (_) => setState(() => _hover = null),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => _pick(_hit(d.localPosition, g), fromSlide: false),
          onLongPressStart: (d) => _hold(_hit(d.localPosition, g)),
          child: AnimatedBuilder(
            animation: Listenable.merge([_in, widget.icons]),
            builder: (context, _) => CustomPaint(
              size: box.biggest,
              painter: _WheelPainter(
                g: g, level: _level, open: _open, outer: _outerNodes, hover: _hover, icons: widget.icons,
                t: Curves.easeOutCubic.transform(_in.value), canGoBack: _path.isNotEmpty || (_open != null && widget.startOpen == null),
              ),
            ),
          ),
        ),
      );
    });
  }

  int? _index(WheelHit? h) => switch (h) { HitInner(:final index) => index, HitOuter(:final index) => 100 + index, _ => null };
}

class _WheelPainter extends CustomPainter {
  _WheelPainter({required this.g, required this.level, required this.open, required this.outer, required this.hover,
      required this.icons, required this.t, required this.canGoBack});

  final WheelGeometry g;
  final List<WheelNode> level, outer;
  final int? open;
  final WheelHit? hover;
  final IconCache icons;
  final double t;
  final bool canGoBack;

  static const _dark = Color(0xFF1B2117);
  static const _ink = Color(0xFFF3EFE2);

  Path _sector(double r0, double r1, double a0, double a1) {
    final rad = math.pi / 180;
    return Path()
      ..addArc(Rect.fromCircle(center: g.center, radius: r1), (a0 - 90) * rad, (a1 - a0) * rad)
      ..arcTo(Rect.fromCircle(center: g.center, radius: r0), (a1 - 90) * rad, -(a1 - a0) * rad, false)
      ..close();
  }

  TextPainter _layout(String s, {double size = 13, Color color = _ink, FontWeight w = FontWeight.w700, double max = 80, int lines = 2}) => TextPainter(
        text: TextSpan(text: s, style: TextStyle(color: color, fontSize: size, fontWeight: w, height: 1.05)),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
        maxLines: lines,
        ellipsis: '…',
      )..layout(maxWidth: max);

  void _text(Canvas c, String s, Offset at, {double size = 13, Color color = _ink, FontWeight w = FontWeight.w700, double max = 80}) {
    final tp = _layout(s, size: size, color: color, w: w, max: max);
    tp.paint(c, at - Offset(tp.width / 2, tp.height / 2));
  }

  /// Picture, name and note stacked in the room the sector really has: a sector at the side of the ring is narrow and
  /// tall, one at the top or bottom wide and flat. The note gives up its second line before anything overlaps.
  void _stack(Canvas c, WheelNode n, Offset at, double w, double h, Color textColor, Color subColor, bool locked) {
    final img = n.icon == null ? null : icons[n.icon!];
    final label = _layout(n.label, size: img == null ? 12.5 : 11, color: textColor, max: w);
    final note = n.lock ?? n.sub;
    TextPainter? sub;
    final minImage = img == null ? 0.0 : 18.0;
    for (final lines in const [2, 1]) {
      if (note == null) break;
      sub = _layout(note, size: 10, color: subColor, w: FontWeight.w500, max: w, lines: lines);
      if (label.height + sub.height + minImage + 4 <= h) break;
    }
    final text = label.height + (sub == null ? 0 : sub.height + 2);
    final ih = img == null ? 0.0 : math.min(math.min(h - text - 2, 30.0), w * img.height / img.width).clamp(12.0, 30.0);
    var y = at.dy - (ih + (img == null ? 0 : 2) + text) / 2;
    if (img != null) {
      final iw = ih * img.width / img.height;
      paintImage(canvas: c, rect: Rect.fromLTWH(at.dx - iw / 2, y, iw, ih), image: img, opacity: locked ? .45 : 1, filterQuality: FilterQuality.medium);
      y += ih + 2;
    }
    label.paint(c, Offset(at.dx - label.width / 2, y));
    sub?.paint(c, Offset(at.dx - sub.width / 2, y + label.height + 2));
  }

  void _node(Canvas c, WheelNode n, double r0, double r1, double a0, double a1, bool isOpen, bool hovered, {required bool inner}) {
    final locked = !n.enabled;
    final fill = Paint()
      ..color = isOpen ? n.color : (hovered && !locked ? Color.lerp(_dark, n.color, .55)! : _dark).withValues(alpha: locked ? .72 : .92);
    final path = _sector(r0, r1, a0 + 1, a1 - 1);
    c.drawPath(path, fill);
    c.drawPath(path, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = hovered ? 3 : (n.highlight ? 2.5 : 1.4)
      ..color = locked ? const Color(0xFF4B5741) : (n.highlight ? const Color(0xFFFFD27A) : n.color));
    if (n.progress != null) {
      final rad = math.pi / 180;
      c.drawArc(Rect.fromCircle(center: g.center, radius: r1 - 3), (a0 + 2 - 90) * rad, (a1 - a0 - 4) * n.progress!.clamp(0, 1) * rad, false,
          Paint()..style = PaintingStyle.stroke..strokeWidth = 4..color = const Color(0xFFD9A441));
    }
    final mid = (a0 + a1) / 2, rm = (r0 + r1) / 2;
    final textColor = isOpen ? const Color(0xFF111111) : (locked ? const Color(0xFF8F977F) : _ink);
    final subColor = n.lock != null ? const Color(0xFFD98A7A) : (isOpen ? const Color(0xFF222222) : const Color(0xFFD9C58A));
    final arc = (a1 - a0) * math.pi / 180 * rm;
    if (inner) {
      final width = math.min((r1 - r0) * 1.25, arc * .92);
      final sub = n.lock ?? n.sub;
      _text(c, n.label, g.at(rm, mid) - Offset(0, sub != null ? 6 : 0), size: 13.5, color: textColor, max: width);
      if (sub != null) _text(c, sub, g.at(rm, mid) + const Offset(0, 11), size: 10.5, w: FontWeight.w500, color: subColor, max: width);
    } else {
      final s = math.sin(mid * math.pi / 180), side = s * s, thick = r1 - r0 - 6;
      // A diagonal sector's corners cut into an upright box, so give it a little less width.
      final width = (thick * side + arc * .88 * (1 - side)) * (1 - .6 * side * (1 - side));
      _stack(c, n, g.at(rm, mid), width, arc * .88 * side + thick * (1 - side), textColor, subColor, locked);
    }
    if (n.badge > 0) {
      final b = g.at(r1 - 11, a1 - 5); // in the rim's corner, clear of the name
      c.drawCircle(b, 9, Paint()..color = const Color(0xFFD9A441));
      _text(c, '${n.badge}', b, size: 11, color: const Color(0xFF111111));
    }
  }

  @override
  void paint(Canvas c, Size size) {
    c.drawRect(Offset.zero & size, Paint()..color = Color.fromRGBO(0, 0, 0, .3 * t));
    c.save();
    c.translate(g.center.dx, g.center.dy);
    c.scale(.85 + .15 * t);
    c.translate(-g.center.dx, -g.center.dy);
    c.drawCircle(g.center, g.r1 + 5, Paint()..color = const Color(0x990B0F0A));
    final n = level.length;
    for (var i = 0; i < n; i++) {
      final seg = 360 / n;
      _node(c, level[i], g.r0, g.r1, i * seg - seg / 2, i * seg + seg / 2, open == i,
          hover is HitInner && (hover as HitInner).index == i, inner: true);
    }
    if (open != null && n > 0) {
      final sectors = g.outer(outer.length, open! * 360 / n);
      for (var i = 0; i < outer.length; i++) {
        _node(c, outer[i], g.r2, g.r3, sectors[i].$1, sectors[i].$2, false, hover is HitOuter && (hover as HitOuter).index == i, inner: false);
      }
    }
    c.drawCircle(g.center, g.r0 - 4, Paint()..color = const Color(0xFFCF3A24));
    c.drawCircle(g.center, g.r0 - 4, Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = const Color(0xFFE9E2CF));
    _text(c, canGoBack ? 'Back' : 'Close', g.center, size: 13);
    c.restore();
  }

  @override
  bool shouldRepaint(covariant _WheelPainter old) => true;
}

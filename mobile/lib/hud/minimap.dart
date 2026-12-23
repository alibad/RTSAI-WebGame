// The minimap at the top right: the radar picture the page sends (assets/bridge.js, at most once a second) with the
// camera's frame drawn over it. Touch it or drag across it to move the camera; hold it with units selected to send
// them there. Without a working radar building it stays dark, as in the desktop game. The arrow under it folds it away.
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'game_state.dart';
import 'wheel_tree.dart' show Run;

/// The latest radar picture from the page, decoded once for painting.
class MinimapPicture extends ChangeNotifier {
  ui.Image? image;
  double aspect = 1;

  Future<void> add(String base64, double aspect) async {
    try {
      final codec = await ui.instantiateImageCodec(Uint8List.fromList(base64Decode(base64)));
      final next = (await codec.getNextFrame()).image;
      image?.dispose();
      image = next;
      this.aspect = aspect > 0 ? aspect : 1;
      notifyListeners();
    } catch (_) {/* a broken picture: keep the last one */}
  }
}

/// Fits a picture of [aspect] (width / height) inside a [side] x [side] square.
Size minimapSize(double aspect, double side) => aspect >= 1 ? Size(side, side / aspect) : Size(side * aspect, side);

class Minimap extends StatefulWidget {
  const Minimap({super.key, required this.state, required this.picture, required this.run, this.side = 136});

  final GameState state;
  final MinimapPicture picture;
  final Run run;
  final double side;

  @override
  State<Minimap> createState() => _MinimapState();
}

class _MinimapState extends State<Minimap> {
  bool _folded = false;

  void _at(Offset local, Size size, String what) {
    if (!widget.state.radar) return;
    local -= const Offset(3, 3);
    final x = (local.dx / size.width).clamp(0.0, 1.0), y = (local.dy / size.height).clamp(0.0, 1.0);
    widget.run({'do': what, 'x': x, 'y': y});
  }

  @override
  Widget build(BuildContext context) {
    final fold = GestureDetector(
      onTap: () => setState(() => _folded = !_folded),
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: 44,
        height: 26,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: const Color(0x88000000), borderRadius: BorderRadius.circular(13)),
        child: Icon(_folded ? Icons.map_outlined : Icons.expand_less, color: const Color(0xFFE9E2CF), size: 18),
      ),
    );
    if (_folded) return fold;
    return ListenableBuilder(
      listenable: widget.picture,
      builder: (context, _) {
        final size = minimapSize(widget.picture.aspect, widget.side);
        return Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
          GestureDetector(
            onPanDown: (d) => _at(d.localPosition, size, 'lookAt'),
            onPanUpdate: (d) => _at(d.localPosition, size, 'lookAt'),
            onLongPressStart: widget.state.selected > 0
                ? (d) {
                    HapticFeedback.mediumImpact();
                    _at(d.localPosition, size, 'orderAt');
                  }
                : null,
            child: Container(
              width: size.width + 6,
              height: size.height + 6,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: const Color(0xCC020302),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0x66E9E2CF)),
              ),
              child: widget.state.radar && widget.picture.image != null
                  ? CustomPaint(size: size, painter: MinimapPainter(widget.picture.image!, widget.state.view))
                  : const _Offline(),
            ),
          ),
          const SizedBox(height: 4),
          fold,
        ]);
      },
    );
  }
}

class _Offline extends StatelessWidget {
  const _Offline();

  @override
  Widget build(BuildContext context) => const Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.radar, color: Color(0x88E9E2CF), size: 28),
          SizedBox(height: 4),
          Text('Radar offline', style: TextStyle(color: Color(0xAAE9E2CF), fontSize: 11)),
        ]),
      );
}

class MinimapPainter extends CustomPainter {
  MinimapPainter(this.image, this.view);
  final ui.Image image;
  final ui.Rect? view;

  @override
  void paint(Canvas c, Size size) {
    final src = Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());
    c.drawImageRect(image, src, Offset.zero & size, Paint()..filterQuality = FilterQuality.none);
    final v = view;
    if (v == null) return;
    final r = Rect.fromLTRB(v.left * size.width, v.top * size.height, v.right * size.width, v.bottom * size.height);
    c.save();
    c.clipRect(Offset.zero & size);
    c.drawRect(r, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.5..color = const Color(0xF2F1D28B));
    c.restore();
  }

  @override
  bool shouldRepaint(covariant MinimapPainter old) => old.image != image || old.view != view;
}

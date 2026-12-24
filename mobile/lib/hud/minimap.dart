// The minimap at the top right: the radar picture the page sends (assets/bridge.js, at most once a second) with the
// camera's frame drawn over it. Touch it or drag across it to move the camera; hold it with units selected to send
// them there. Without a working radar building it stays dark, as in the desktop game.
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
  const Minimap({super.key, required this.state, required this.picture, required this.run, this.side = 132});

  final GameState state;
  final MinimapPicture picture;
  final Run run;
  final double side;

  @override
  State<Minimap> createState() => _MinimapState();
}

class _MinimapState extends State<Minimap> {
  void _at(Offset local, Size box, Size map, String what) {
    if (!widget.state.radar) return;
    // The picture sits centred in the square frame: measure from its own corner.
    final o = Offset((box.width - map.width) / 2, (box.height - map.height) / 2);
    final p = local - o;
    final x = (p.dx / map.width).clamp(0.0, 1.0), y = (p.dy / map.height).clamp(0.0, 1.0);
    widget.run({'do': what, 'x': x, 'y': y});
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.picture,
      builder: (context, _) {
        final map = minimapSize(widget.picture.aspect, widget.side);
        final online = widget.state.radar && widget.picture.image != null;
        // The frame takes the map's own shape, so there are no empty bands; without radar it is a plain square.
        final frame = widget.state.radar ? map : Size(widget.side, widget.side * .75);
        return GestureDetector(
          onPanDown: (d) => _at(d.localPosition - const Offset(3, 3), frame, map, 'lookAt'),
          onPanUpdate: (d) => _at(d.localPosition - const Offset(3, 3), frame, map, 'lookAt'),
          onLongPressStart: widget.state.selected > 0
              ? (d) {
                  HapticFeedback.mediumImpact();
                  _at(d.localPosition - const Offset(3, 3), frame, map, 'orderAt');
                }
              : null,
          child: Container(
            width: frame.width + 6,
            height: frame.height + 6,
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: const Color(0xE6050807),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0x66E9E2CF), width: 1),
              boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 8)],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: online ? CustomPaint(size: map, painter: MinimapPainter(widget.picture.image!, widget.state.view)) : const _Offline(),
            ),
          ),
        );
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

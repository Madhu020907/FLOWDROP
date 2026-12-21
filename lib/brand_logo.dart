import 'package:flutter/material.dart';

/// FlowDrop's original two-arrow mark. No external image or brand asset.
class FlowDropMark extends StatelessWidget {
  const FlowDropMark({super.key, this.size = 38});
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: const _FlowDropPainter(),
  );
}

class _FlowDropPainter extends CustomPainter {
  const _FlowDropPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 100, size.height / 100);
    final background = Paint()..color = const Color(0xff087369);
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(0, 0, 100, 100), const Radius.circular(23)),
      background,
    );
    final stroke = Paint()
      ..color = Colors.white
      ..strokeWidth = 8.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    final arrows = Path()
      ..moveTo(26, 35)..lineTo(74, 35)
      ..moveTo(61, 23)..lineTo(74, 35)..lineTo(61, 47)
      ..moveTo(74, 65)..lineTo(26, 65)
      ..moveTo(39, 53)..lineTo(26, 65)..lineTo(39, 77);
    canvas.drawPath(arrows, stroke);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _FlowDropPainter oldDelegate) => false;
}

import 'package:flutter/material.dart';
import 'waveform_layout.dart';
import 'waveform_viewport.dart';

abstract class WaveformOverlay {
  void paint(
    Canvas canvas,
    Size size,
    WaveformViewport viewport,
    WaveformLayout layout,
  );
  bool shouldRepaint(covariant WaveformOverlay oldDelegate);
}

class TrimBreakOverlay extends WaveformOverlay {
  final List<Map<String, double>> rangeMap;
  final double heightFraction; // fraction of upper rect height for marker
  final Color color;
  final double gapPx;
  final Color backgroundColor;
  final double fillPaddingPx;

  TrimBreakOverlay({
    required this.rangeMap,
    this.heightFraction = 0.5,
    this.color = const Color(0xFF374151),
    this.gapPx = 8.0,
    this.backgroundColor = const Color(0xFFF8FAFC),
    this.fillPaddingPx = 2.0,
  });

  @override
  void paint(Canvas canvas, Size size, WaveformViewport viewport, WaveformLayout layout) {
    if (rangeMap.length <= 1) return;
    final upperRect = layout.upperRect(size.width);
    final markerHeight = upperRect.height * heightFraction;
    final top = upperRect.center.dy - markerHeight / 2;
    final bottom = top + markerHeight;

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;

    // draw marker at each boundary between entries
    for (int i = 0; i < rangeMap.length - 1; i++) {
      final boundaryTime = rangeMap[i]['outEnd']!;
      final x = viewport.timeToPx(boundaryTime);
      if (x < -20 || x > size.width + 20) continue;

      // draw two small zigzag lines centered at x, separated by gapPx
      final leftX = x - gapPx / 2;
      final rightX = x + gapPx / 2;
      final leftPts = _zigzagPoints(Offset(leftX, top), Offset(leftX, bottom));
      final rightPts = _zigzagPoints(Offset(rightX, top), Offset(rightX, bottom));

      // fill the area between left and right zigzags to obscure waveform beneath
      final fillPaint = Paint()
        ..color = backgroundColor
        ..style = PaintingStyle.fill;
      final fillPath = Path();
      if (leftPts.isNotEmpty) {
        // start slightly above top to ensure full cover
        fillPath.moveTo(leftPts.first.dx, leftPts.first.dy - fillPaddingPx);
        for (final p in leftPts) {
          fillPath.lineTo(p.dx, p.dy - fillPaddingPx);
        }
        // connect to right bottom
        if (rightPts.isNotEmpty) {
          fillPath.lineTo(rightPts.last.dx, rightPts.last.dy + fillPaddingPx);
          // go up right points in reverse
          for (int ri = rightPts.length - 1; ri >= 0; ri--) {
            final p = rightPts[ri];
            fillPath.lineTo(p.dx, p.dy + fillPaddingPx);
          }
        }
        fillPath.close();
        canvas.drawPath(fillPath, fillPaint);
      }

      // stroke the zigzag outlines
      final leftPath = Path();
      for (int i = 0; i < leftPts.length; i++) {
        final p = leftPts[i];
        if (i == 0) {
          leftPath.moveTo(p.dx, p.dy);
        } else {
          leftPath.lineTo(p.dx, p.dy);
        }
      }
      final rightPath = Path();
      for (int i = 0; i < rightPts.length; i++) {
        final p = rightPts[i];
        if (i == 0) {
          rightPath.moveTo(p.dx, p.dy);
        } else {
          rightPath.lineTo(p.dx, p.dy);
        }
      }
      canvas.drawPath(leftPath, paint);
      canvas.drawPath(rightPath, paint);
    }
  }

  List<Offset> _zigzagPoints(Offset a, Offset b, {int segments = 6, double amp = 3.0}) {
    final pts = <Offset>[];
    for (int i = 0; i <= segments; i++) {
      final t = i / segments;
      final y = a.dy + (b.dy - a.dy) * t;
      final dx = ((i % 2) == 0) ? -amp : amp;
      final px = a.dx + dx;
      pts.add(Offset(px, y));
    }
    return pts;
  }

  @override
  bool shouldRepaint(covariant TrimBreakOverlay oldDelegate) {
    return oldDelegate.rangeMap != rangeMap ||
        oldDelegate.heightFraction != heightFraction ||
        oldDelegate.color != color ||
        oldDelegate.gapPx != gapPx ||
        oldDelegate.backgroundColor != backgroundColor ||
        oldDelegate.fillPaddingPx != fillPaddingPx;
  }
}

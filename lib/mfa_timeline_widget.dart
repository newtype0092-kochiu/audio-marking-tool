// mfa_timeline_widget.dart
import 'package:flutter/material.dart';
import 'mfa_model.dart'; // 导入上面的模型
import 'components/waveform_core/waveform_layout.dart';
import 'components/waveform_core/waveform_overlays.dart';
import 'components/waveform_core/waveform_viewport.dart';

/// Represents a highlight region on the timeline
class HighlightWindow {
  final double start;
  final double end;

  /// 0=Default(Red), 1=Phoneme(Green), 2=Stress(Purple), 3=Rhythm(Orange), 4=Other(Blue)
  final int type;

  const HighlightWindow(this.start, this.end, {this.type = 0});

  double get duration => end - start;
}

class MfaTimeline extends StatefulWidget {
  final List<MfaWord> words;
  final double totalDuration; // 音频总时长 (秒)
  final double pixelsPerSecond; // 缩放比例: 1秒对应多少像素 (比如 100.0)
  final double height;
  final List<double> waveformData;
  final List<HighlightWindow> highlightWindows;
  final List<Map<String, double>> rangeMap;
  final ScrollController? controller;
  final bool scrollable;

  const MfaTimeline({
    super.key,
    required this.words,
    required this.totalDuration,
    this.pixelsPerSecond = 150.0, // 默认放大一点以便看清音素
    this.height = 140.0,
    this.waveformData = const [],
    this.highlightWindows = const [],
    this.rangeMap = const [],
    this.controller,
    this.scrollable = true,
  });

  @override
  State<MfaTimeline> createState() => _MfaTimelineState();
}

class _MfaTimelineState extends State<MfaTimeline> {
  // Use passed controller or fallback to internal temporary one if none provided
  // (Though in our usage we will always pass one)
  late ScrollController _scrollController;

  @override
  void initState() {
    super.initState();
    _scrollController = widget.controller ?? ScrollController();
  }

  @override
  void didUpdateWidget(MfaTimeline oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) {
      if (widget.controller != null) {
        _scrollController = widget.controller!;
      }
    }
  }

  // Internal auto-scroll logic removed - now handled by parent

  @override
  void dispose() {
    // Only dispose if we created it internally
    if (widget.controller == null) {
      _scrollController.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 计算画布总宽度
    final double totalWidth = widget.totalDuration * widget.pixelsPerSecond;
    final waveform = CustomPaint(
      size: Size(totalWidth, widget.height),
      painter: _MfaTimelinePainter(
        words: widget.words,
        pixelsPerSecond: widget.pixelsPerSecond,
        waveformData: widget.waveformData,
        totalDuration: widget.totalDuration,
        breakFractions: widget.rangeMap.length > 1
            ? List<double>.from(
                widget.rangeMap
                    .take(widget.rangeMap.length - 1)
                    .map((entry) => entry['outEnd']! / widget.totalDuration),
              )
            : const [],
        rangeMap: widget.rangeMap,
      ),
    );
    final timelineContent = SizedBox(
      width: totalWidth,
      height: widget.height,
      child: Stack(
        children: [
          waveform,
          if (widget.rangeMap.length > 1)
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _TrimBreakOverlayPainter(
                    rangeMap: widget.rangeMap,
                    pixelsPerSecond: widget.pixelsPerSecond,
                    height: widget.height,
                  ),
                ),
              ),
            ),
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _MfaHighlightPainter(
                  highlightWindows: widget.highlightWindows,
                  pixelsPerSecond: widget.pixelsPerSecond,
                ),
              ),
            ),
          ),
        ],
      ),
    );

    return Listener(
      onPointerSignal: (event) {
        // Prevent browser back/forward gestures on trackpad
      },
      child: Container(
        height: widget.height,
        color: Colors.transparent,
        child: widget.scrollable
            ? SingleChildScrollView(
                controller: _scrollController,
                scrollDirection: Axis.horizontal,
                physics: const ClampingScrollPhysics(), // Prevent overscroll bounce
                child: timelineContent,
              )
            : timelineContent,
      ),
    );
  }
}

class _TrimBreakOverlayPainter extends CustomPainter {
  final List<Map<String, double>> rangeMap;
  final double pixelsPerSecond;
  final double height;
  static const double _timeScaleHeight = 20.0;

  _TrimBreakOverlayPainter({
    required this.rangeMap,
    required this.pixelsPerSecond,
    required this.height,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final waveformHeight = (size.height - _timeScaleHeight).clamp(1.0, size.height);
    final shiftedSize = Size(size.width, waveformHeight);
    final viewport = WaveformViewport(
      duration: size.width / pixelsPerSecond,
      pixelsPerSecond: pixelsPerSecond,
      height: waveformHeight,
    );
    final layout = WaveformLayout(
      upperHeight: waveformHeight,
      lowerHeight: 0,
      gap: 0.0,
    );
    canvas.save();
    canvas.translate(0, _timeScaleHeight);
    TrimBreakOverlay(
      rangeMap: rangeMap,
      heightFraction: 1.0,
      gapPx: 12.0,
      backgroundColor: const Color(0xFFF8FAFC),
    ).paint(canvas, shiftedSize, viewport, layout);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _TrimBreakOverlayPainter oldDelegate) {
    return oldDelegate.rangeMap != rangeMap ||
        oldDelegate.pixelsPerSecond != pixelsPerSecond ||
        oldDelegate.height != height;
  }
}

class _MfaTimelinePainter extends CustomPainter {
  final List<MfaWord> words;
  final double pixelsPerSecond;
  final List<double> waveformData;
  final double totalDuration;
  final List<double> breakFractions;
  final List<Map<String, double>> rangeMap;

  _MfaTimelinePainter({
    required this.words,
    required this.pixelsPerSecond,
    required this.waveformData,
    required this.totalDuration,
    required this.breakFractions,
    required this.rangeMap,
  });

  // --- Styles ---
  // Word paint style constants
  static const double _wordBorderWidth = 3.0;
  static const double _wordRadius = 6.0;

  final Paint _wordBgPaint = Paint()
    ..color = Colors
        .grey
        .shade100 // Light grey background for words to distinguish from phonemes
    ..style = PaintingStyle.fill;

  final Paint _wordBorderPaint = Paint()
    ..color = Colors
        .grey
        .shade400 // Darker grey border
    ..style = PaintingStyle.stroke
    ..strokeWidth = _wordBorderWidth;

  // Phoneme paint style constants
  static const double _phonemeBorderWidth = 2.0;
  static const double _phonemeRadius = 3.0;

  // Waveform paint styles
  final Paint _waveformPaint = Paint()
    ..color = Colors.blue.withValues(alpha: 0.6)
    ..style = PaintingStyle.fill;

  final Paint _waveformStrokePaint = Paint()
    ..color = Colors.blue.shade700
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.0;

  // Grid and axis paint styles
  final Paint _majorGridPaint = Paint()
    ..color = Colors
        .grey
        .shade600 // Dark line for 0.5s intervals
    ..strokeWidth = 1.5;

  final Paint _minorGridPaint = Paint()
    ..color = Colors.grey
        .withValues(alpha: 0.3) // Light line for 0.1s intervals
    ..strokeWidth = 0.5;

  // Indicator paint styles
  static const double _indicatorLineWidth = 2.0;

  final Paint _wordIndicatorPaint = Paint()
    ..color = Colors.grey.shade600
    ..strokeWidth = _indicatorLineWidth
    ..style = PaintingStyle.stroke;

  // Text styles
  final TextStyle _wordStyle = const TextStyle(
    color: Colors.black87,
    fontSize: 13,
    fontWeight: FontWeight.w600,
  );

  final TextStyle _phoneStyle = const TextStyle(
    color: Colors.black87, // Darker color for better visibility
    fontSize: 12, // Slightly larger font
    fontWeight: FontWeight.w600, // Bolder weight
  );

  final TextStyle _timeScaleStyle = const TextStyle(
    color: Colors.black87,
    fontSize: 10,
    fontWeight: FontWeight.w500,
  );

  // Get color based on stress level
  Color _getPhonemeColor(int? stress) {
    if (stress == 1) {
      return const Color(0xFFFFE0B2); // Primary - Yellow/Beige
    } else if (stress == 2) {
      return const Color(0xFFFFF9C4); // Secondary - Orange
    } else if (stress == 0) {
      return Colors.grey.shade200; // Unstressed - Grey
    } else {
      return Colors.white; // Consonant - White (same as word)
    }
  }

  Color _getPhonemeBorderColor(int? stress) {
    if (stress == 1) {
      return Colors.brown.shade700;
    } else if (stress == 2) {
      return Colors.orange.shade800;
    } else if (stress == 0) {
      return Colors.grey.shade700;
    } else {
      return Colors.grey.shade300; // Consonant - Grey border (same as word)
    }
  }

  // Helper methods for creating phoneme paints
  Paint _createPhonemeBgPaint(int? stress) {
    return Paint()
      ..color = _getPhonemeColor(stress)
      ..style = PaintingStyle.fill;
  }

  Paint _createPhonemeBorderPaint(int? stress) {
    return Paint()
      ..color = _getPhonemeBorderColor(stress)
      ..style = PaintingStyle.stroke
      ..strokeWidth = _phonemeBorderWidth;
  }



  @override
  void paint(Canvas canvas, Size size) {
    // Layout Constants
    const double timeScaleHeight = 20.0;
    const double lineHeight = 200.0; // Increased space for the waveform
    const double gapAfterWaveform = 12.0; // Gap between waveform and words
    const double wordHeight = 40.0; // Increased height for words
    const double phoneHeight = 32.0; // Increased height for phonemes

    const double lineY = timeScaleHeight + lineHeight / 2; // Center of waveform
    const double wordY = timeScaleHeight + lineHeight + gapAfterWaveform;
    const double phoneY =
        wordY + wordHeight + 24.0; // Doubled gap between word and phoneme rows

    // 1. Draw Time Scale and Grid
    _drawTimeScaleAndGrid(canvas, size, timeScaleHeight);

    // 2. Draw Waveform
    if (waveformData.isNotEmpty) {
      _drawWaveform(canvas, size, timeScaleHeight, lineHeight);
    } else {
      // Fallback line if no waveform
      canvas.drawLine(
        Offset(0, lineY),
        Offset(size.width, lineY),
        _waveformStrokePaint,
      );
    }



    // 3. Draw Words and Phonemes
    for (var word in words) {
      double wordX = word.start * pixelsPerSecond;
      double wordW = word.duration * pixelsPerSecond;

      // A. Word Block
      final Rect paddedWordRect = Rect.fromLTWH(
        wordX + 1,
        wordY,
        wordW - 2,
        wordHeight,
      );
      final RRect wordRRect = RRect.fromRectAndRadius(
        paddedWordRect,
        const Radius.circular(_wordRadius),
      );

      canvas.drawRRect(wordRRect, _wordBgPaint);
      canvas.drawRRect(wordRRect, _wordBorderPaint);

      if (wordW > 20) {
        _drawText(canvas, word.label, paddedWordRect, _wordStyle);
      }

      // C. Draw H-shaped indicator line between word and phonemes
      final double gapBetween =
          phoneY - (wordY + wordHeight); // Total gap between word and phoneme
      final double indicatorY =
          wordY +
          wordHeight +
          (gapBetween / 2); // Middle point between word and phonemes
      final double leftX = wordX + 3; // Shortened by 2 pixels
      final double rightX = wordX + wordW - 3; // Shortened by 2 pixels
      final double verticalLineHeight =
          gapBetween /
          4; // Half of the gap height (one quarter above and below)

      // Draw H-shape: left vertical line | horizontal line — | right vertical line
      // Left vertical line (half height)
      canvas.drawLine(
        Offset(leftX, indicatorY - verticalLineHeight),
        Offset(leftX, indicatorY + verticalLineHeight),
        _wordIndicatorPaint,
      );
      // Horizontal line
      canvas.drawLine(
        Offset(leftX, indicatorY),
        Offset(rightX, indicatorY),
        _wordIndicatorPaint,
      );
      // Right vertical line (half height)
      canvas.drawLine(
        Offset(rightX, indicatorY - verticalLineHeight),
        Offset(rightX, indicatorY + verticalLineHeight),
        _wordIndicatorPaint,
      );

      // B. Phoneme Blocks (Below Word)
      for (var phone in word.phonemes) {
        double phoneX = phone.start * pixelsPerSecond;
        double phoneW = phone.duration * pixelsPerSecond;

        final Rect paddedPhoneRect = Rect.fromLTWH(
          phoneX + 1,
          phoneY,
          phoneW - 2,
          phoneHeight,
        );
        final RRect phoneRRect = RRect.fromRectAndRadius(
          paddedPhoneRect,
          const Radius.circular(_phonemeRadius),
        );

        // Use different colors based on stress level
        final phoneBgPaint = _createPhonemeBgPaint(phone.stress);
        final phoneBorderPaint = _createPhonemeBorderPaint(phone.stress);

        canvas.drawRRect(phoneRRect, phoneBgPaint);
        canvas.drawRRect(phoneRRect, phoneBorderPaint);

        if (phoneW > 15) {
          _drawText(canvas, phone.rawLabel, paddedPhoneRect, _phoneStyle);
        }
      }
    }
  }

  void _drawTimeScaleAndGrid(Canvas canvas, Size size, double height) {
    final double maxOrigSeconds = rangeMap.isNotEmpty
        ? rangeMap.last['origEnd']!
        : totalDuration;

    final double gridStartY = height; // Start below the time scale area
    final double gridEndY =
        height + 200.0; // End at the bottom of waveform (lineHeight = 200.0)

    // Draw minor grid lines (0.1s interval)
    final int minorTicks = (maxOrigSeconds * 10).round();
    for (int i = 0; i <= minorTicks; i++) {
      final double tOrig = i / 10.0;
      double? tDisp;
      if (rangeMap.isEmpty) {
        tDisp = tOrig;
      } else {
        for (final entry in rangeMap) {
          if (tOrig >= entry['origStart']! && tOrig <= entry['origEnd']!) {
            tDisp = entry['outStart']! + (tOrig - entry['origStart']!);
            break;
          }
        }
      }
      if (tDisp == null) {
        continue;
      }

      final double x = tDisp * pixelsPerSecond;
      if (x > size.width) {
        break;
      }
      if (_isInsideBreakGap(x, size.width)) {
        continue;
      }

      // Skip if this is a major grid line position (0.5s interval)
      if (i % 5 == 0) {
        continue;
      }

      // Draw light vertical line only in waveform area
      canvas.drawLine(
        Offset(x, gridStartY),
        Offset(x, gridEndY),
        _minorGridPaint,
      );
    }

    // Draw major grid lines (0.5s interval) with time labels
    final int majorTicks = (maxOrigSeconds * 2).round();
    for (int i = 0; i <= majorTicks; i++) {
      final double tOrig = i / 2.0;
      double? tDisp;
      if (rangeMap.isEmpty) {
        tDisp = tOrig;
      } else {
        for (final entry in rangeMap) {
          if (tOrig >= entry['origStart']! && tOrig <= entry['origEnd']!) {
            tDisp = entry['outStart']! + (tOrig - entry['origStart']!);
            break;
          }
        }
      }
      if (tDisp == null) {
        continue;
      }

      final double x = tDisp * pixelsPerSecond;
      if (x > size.width) {
        break;
      }
      if (_isInsideBreakGap(x, size.width)) {
        continue;
      }

      // Draw dark vertical line only in waveform area
      canvas.drawLine(
        Offset(x, gridStartY),
        Offset(x, gridEndY),
        _majorGridPaint,
      );

      // Draw time label above the waveform area
      final String timeLabel = tOrig.toStringAsFixed(1);
      final TextSpan textSpan = TextSpan(
        text: timeLabel,
        style: _timeScaleStyle,
      );
      final TextPainter textPainter = TextPainter(
        text: textSpan,
        textDirection: TextDirection.ltr,
      );
      textPainter.layout();

      // Position label in the time scale area, centered above the grid line
      final Offset labelOffset = Offset(
        x - textPainter.width / 2,
        (height - textPainter.height) /
            2, // Center vertically in time scale area
      );
      textPainter.paint(canvas, labelOffset);
    }
  }

  bool _isInsideBreakGap(double x, double width) {
    if (breakFractions.isEmpty) return false;
    const breakHalfWidth = 6.0;

    for (final frac in breakFractions) {
      final breakX = frac * width;
      if ((x - breakX).abs() <= breakHalfWidth) {
        return true;
      }
    }

    return false;
  }

  void _drawWaveform(Canvas canvas, Size size, double y, double height) {
    if (waveformData.isEmpty) return;

    final double centerY = y + height / 2;
    final double amplitude = height / 2 * 0.9; // 99% height

    // Calculate 99th percentile to exclude outliers
    final sortedData = List<double>.from(waveformData.map((v) => v.abs()))
      ..sort();
    final percentile99Index = (sortedData.length * 0.99).floor();
    final maxValue = sortedData[percentile99Index].clamp(
      0.01,
      1.0,
    ); // Ensure non-zero and reasonable

    final Path path = Path();
    path.moveTo(0, centerY);

    int totalSamples = waveformData.length;

    // Upper part
    for (int i = 0; i < totalSamples; i++) {
      double x = (i / totalSamples) * (totalDuration * pixelsPerSecond);
      if (x > size.width) break;
      // Normalize by the 99th percentile value to exclude outliers
      double val = (waveformData[i].abs() / maxValue).clamp(0.0, 1.0);
      path.lineTo(x, centerY - val * amplitude);
    }
    // Lower part (backwards)
    for (int i = totalSamples - 1; i >= 0; i--) {
      double x = (i / totalSamples) * (totalDuration * pixelsPerSecond);
      if (x > size.width) continue;
      // Normalize by the 99th percentile value to exclude outliers
      double val = (waveformData[i].abs() / maxValue).clamp(0.0, 1.0);
      path.lineTo(x, centerY + val * amplitude);
    }
    path.close();

    canvas.drawPath(path, _waveformPaint);
    canvas.drawPath(path, _waveformStrokePaint);
  }

  void _drawText(Canvas canvas, String text, Rect rect, TextStyle style) {
    final TextSpan textSpan = TextSpan(text: text, style: style);
    final TextPainter textPainter = TextPainter(
      text: textSpan,
      textDirection: TextDirection.ltr,
    );
    textPainter.layout(minWidth: 0, maxWidth: rect.width);

    if (textPainter.width > rect.width) return;

    final Offset offset = Offset(
      rect.left + (rect.width - textPainter.width) / 2,
      rect.top + (rect.height - textPainter.height) / 2,
    );
    textPainter.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) {
    return true;
  }
}

class _MfaHighlightPainter extends CustomPainter {
  final List<HighlightWindow> highlightWindows;
  final double pixelsPerSecond;

  _MfaHighlightPainter({
    required this.highlightWindows,
    required this.pixelsPerSecond,
  });

  Color _getHighlightColor(int type, bool isBorder) {
    switch (type) {
      case 1: // Phoneme (Yellow)
        return isBorder
            ? Colors.yellow.shade700
            : Colors.yellow.withValues(alpha: 0.3);
      case 2: // Stress (Purple)
        return isBorder
            ? Colors.purple.shade700
            : Colors.purple.withValues(alpha: 0.3);
      case 3: // Rhythm (Deep Orange)
        return isBorder
            ? Colors.orange.shade700
            : Colors.orange.withValues(alpha: 0.3);
      case 4: // Other (BlueGrey)
        return isBorder
            ? Colors.blueGrey.shade700
            : Colors.blueGrey.withValues(alpha: 0.3);
      case 0: // Default (Red)
        return isBorder ? Colors.red.shade700 : Colors.red.withValues(alpha: 0.3);
      default:
        return isBorder ? Colors.red.shade700 : Colors.red.withValues(alpha: 0.3);
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    const double timeScaleHeight = 20.0;
    const double lineHeight = 200.0;

    for (int i = 0; i < highlightWindows.length; i++) {
      final window = highlightWindows[i];
      if (window.end <= window.start) {
        continue;
      }

      double start = window.start;
      double end = window.end;
      double x = start * pixelsPerSecond;
      double w = (end - start) * pixelsPerSecond;

      final Rect highlightRect = Rect.fromLTWH(
        x,
        timeScaleHeight,
        w,
        lineHeight,
      );
      final RRect highlightRRect = RRect.fromRectAndRadius(
        highlightRect,
        const Radius.circular(6.0),
      );

      final Paint highlightPaint = Paint()
        ..color = _getHighlightColor(window.type, false)
        ..style = PaintingStyle.fill;

      canvas.drawRRect(highlightRRect, highlightPaint);

      final Paint highlightBorderPaint = Paint()
        ..color = _getHighlightColor(window.type, true)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5;

      canvas.drawRRect(highlightRRect, highlightBorderPaint);

      final String label = "${i + 1}";
      final Color textColor = _getHighlightColor(
        window.type,
        true,
      );

      final TextSpan textSpan = TextSpan(
        text: label,
        style: TextStyle(
          color: textColor,
          fontSize: 12,
          fontWeight: FontWeight.bold,
        ),
      );
      final TextPainter textPainter = TextPainter(
        text: textSpan,
        textDirection: TextDirection.ltr,
      );
      textPainter.layout();

      final double labelX = x + w - textPainter.width - 4;
      final double labelY = timeScaleHeight + 4;

      final double adjustedLabelX = labelX < x
          ? x + (w - textPainter.width) / 2
          : labelX;

      textPainter.paint(canvas, Offset(adjustedLabelX, labelY));
    }
  }

  @override
  bool shouldRepaint(covariant _MfaHighlightPainter oldDelegate) {
    return oldDelegate.highlightWindows != highlightWindows ||
        oldDelegate.pixelsPerSecond != pixelsPerSecond;
  }
}

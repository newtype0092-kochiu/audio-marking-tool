import 'package:flutter/material.dart';

class WaveformLayout {
  final double upperHeight;
  final double lowerHeight;
  final double gap;

  const WaveformLayout({
    required this.upperHeight,
    required this.lowerHeight,
    required this.gap,
  });

  double get totalHeight =>
      upperHeight + (lowerHeight > 0 ? gap : 0.0) + lowerHeight;

  double get lowerTop => upperHeight + (lowerHeight > 0 ? gap : 0.0);

  Rect upperRect(double width) => Rect.fromLTWH(0, 0, width, upperHeight);

  Rect lowerRect(double width) =>
      Rect.fromLTWH(0, lowerTop, width, lowerHeight);

  @override
  bool operator ==(Object other) {
    return other is WaveformLayout &&
        other.upperHeight == upperHeight &&
        other.lowerHeight == lowerHeight &&
        other.gap == gap;
  }

  @override
  int get hashCode => Object.hash(upperHeight, lowerHeight, gap);
}

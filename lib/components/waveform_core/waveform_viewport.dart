class WaveformViewport {
  final double duration;
  final double pixelsPerSecond;
  final double height;

  const WaveformViewport({
    required this.duration,
    required this.pixelsPerSecond,
    required this.height,
  });

  double get width => duration * pixelsPerSecond;

  double timeToPx(double time) => time.clamp(0.0, duration) * pixelsPerSecond;

  double pxToTime(double px) {
    if (pixelsPerSecond == 0) return 0.0;
    final time = px / pixelsPerSecond;
    return time.clamp(0.0, duration);
  }
}

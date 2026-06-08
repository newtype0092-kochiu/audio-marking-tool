import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../utils/compare_utils.dart';
import 'waveform_models/waveform_annotation.dart';
import 'waveform_core/waveform_viewport.dart';

/// 新的注解卡片面板组件，显示单词和音素标注
class AnnotationCardPanel extends StatelessWidget {
  final AnnotationDoc annotations;
  final AnnotationDoc? nativeAnnotations; // 用于对比的原生注解
  final WaveformViewport viewport;
  final double pixelsPerSecond;
  final double annotationTopPadding;
  final double annotationBottomPadding;
  final double annotationInnerGap;
  final double wordCardHeight;
  final double phonemeCardHeight;
  final double wordCardMinWidth;
  final double phonemeCardMinWidth;
  final double wordCardRadius;
  final double phonemeCardRadius;
  final double wordFontSize;
  final double phonemeFontSize;
  final int? selectedWordIndex;
  final void Function(int wordIndex)? onPhonemeTap;
  final bool showPhonemes;

  const AnnotationCardPanel({
    super.key,
    required this.annotations,
    this.nativeAnnotations,
    required this.viewport,
    this.pixelsPerSecond = 640.0,
    this.annotationTopPadding = 16,
    this.annotationBottomPadding = 16,
    this.annotationInnerGap = 12,
    this.wordCardHeight = 54,
    this.phonemeCardHeight = 40,
    this.wordCardMinWidth = 48,
    this.phonemeCardMinWidth = 30,
    this.wordCardRadius = 14,
    this.phonemeCardRadius = 12,
    this.wordFontSize = 18,
    this.phonemeFontSize = 16,
    this.selectedWordIndex,
    this.onPhonemeTap,
    this.showPhonemes = true,
  });

  @override
  Widget build(BuildContext context) {
    final panelHeight = showPhonemes
        ? (annotationTopPadding +
            wordCardHeight +
            annotationInnerGap +
            phonemeCardHeight +
            annotationBottomPadding)
        : (annotationTopPadding + wordCardHeight + annotationBottomPadding);

    return Container(
      height: panelHeight,
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0x05FFFFFF),
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
          for (final entry in annotations.words.asMap().entries) ...[
            TimedCard(
              left: viewport.timeToPx(entry.value.start),
              width: math.max(
                (entry.value.end - entry.value.start) * pixelsPerSecond,
                wordCardMinWidth,
              ),
              top: annotationTopPadding,
              height: wordCardHeight,
              borderColor: Colors.transparent,
              fillColor: Colors.transparent,
              text: entry.value.text,
              textStyle: TextStyle(
                color: const Color(0xFF0F172A),
                fontSize: wordFontSize,
                fontWeight: FontWeight.w800,
              ),
              radius: wordCardRadius,
              shadowColor: Colors.transparent,
            ),
            if (showPhonemes)
              _buildWordPhonemeGroupCard(entry.value, entry.key),
          ],
        ],
      ),
    );
  }

  /// 为一个单词的所有音素构建一个卡片
  Widget _buildWordPhonemeGroupCard(WordSpan word, int wordIndex) {
    if (word.phonemes.isEmpty) {
      return const SizedBox.shrink();
    }

    // 计算卡片范围：从第一个音素的start到最后一个音素的end
    final firstPhoneme = word.phonemes.first;
    final lastPhoneme = word.phonemes.last;
    final cardStart = firstPhoneme.start;
    final cardEnd = lastPhoneme.end;
    final nativeWord = nativeAnnotations != null && wordIndex < nativeAnnotations!.words.length
      ? nativeAnnotations!.words[wordIndex]
      : null;
    final comparison = nativeWord == null
      ? null
      : CompareUtils.compareWord(word, nativeWord);

    final left = viewport.timeToPx(cardStart);
    final width = math.max(
      (cardEnd - cardStart) * pixelsPerSecond,
      phonemeCardMinWidth,
    );

    // 构建富文本spans，每个音素和重音可以有不同的颜色
    final textSpans = <InlineSpan>[];
    for (var phonemeIndex = 0; phonemeIndex < word.phonemes.length; phonemeIndex++) {
      final phoneme = word.phonemes[phonemeIndex];
      final alignment = comparison?.phoneAlignmentBySrcIndex[phonemeIndex];
      final stressAlignment = comparison?.stressAlignmentBySrcIndex[phonemeIndex];
      final rhythmAlignment = comparison?.lnsAlignmentBySrcIndex[phonemeIndex];
      final isPhonemeError = alignment != null && alignment.op != 'equal';
      final isStressError = stressAlignment != null && stressAlignment.op == 'mismatch';
      final isRhythmError = rhythmAlignment != null && rhythmAlignment.op != 'equal';

      // 确定颜色
      Color stressColor = const Color(0xFF0F172A);
      Color phonemeColor = const Color(0xFF0F172A);

      if (isPhonemeError) {
        // 音素错误：仅音素本体变红
        phonemeColor = const Color(0xFFEF4444);
      }
      if (isStressError) {
        // 重音错误：重音标记始终橙色
        stressColor = const Color(0xFFF97316);
      }
      if (isRhythmError) {
        // 节奏错误不影响音素/重音标记颜色
      }

      // 添加重音记号
      final marker = switch (phoneme.stress) {
        1 => 'ˈ',
        2 => 'ˌ',
        _ => '',
      };

      if (marker.isNotEmpty) {
        textSpans.add(
          TextSpan(
            text: marker,
            style: TextStyle(
              color: stressColor,
              fontSize: phonemeFontSize,
              fontWeight: FontWeight.w600,
            ),
          ),
        );
      }

      // 添加音素IPA
      textSpans.add(
        TextSpan(
          text: phoneme.ipa,
          style: TextStyle(
            color: phonemeColor,
            fontSize: phonemeFontSize,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
    }

    final isSelected = selectedWordIndex == wordIndex;

    return Positioned(
      left: left,
      top: annotationTopPadding + wordCardHeight + annotationInnerGap,
      width: width,
      height: phonemeCardHeight,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPhonemeTap == null
            ? null
            : () {
                onPhonemeTap!(wordIndex);
              },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          decoration: BoxDecoration(
            color: isSelected
                ? const Color(0xFFE2E8F0)
                : const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(phonemeCardRadius),
            border: Border.all(
              color: isSelected ? const Color(0xFF94A3B8) : const Color(0xFFE2E8F0),
              width: isSelected ? 1.4 : 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: isSelected
                    ? const Color(0x140F172A)
                    : const Color(0x0A0F172A),
                blurRadius: isSelected ? 12 : 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: RichText(
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                text: TextSpan(
                  children: textSpans,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 单个时间标注卡片组件
class TimedCard extends StatelessWidget {
  final double left;
  final double width;
  final double top;
  final double height;
  final Color borderColor;
  final Color fillColor;
  final String text;
  final TextStyle textStyle;
  final double radius;
  final Color shadowColor;

  const TimedCard({
    super.key,
    required this.left,
    required this.width,
    required this.top,
    required this.height,
    required this.borderColor,
    required this.fillColor,
    required this.text,
    required this.textStyle,
    required this.radius,
    required this.shadowColor,
  });

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: left,
      top: top,
      width: width,
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: fillColor,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: borderColor, width: 1.2),
          boxShadow: [
            BoxShadow(
              color: shadowColor,
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: textStyle,
            ),
          ),
        ),
      ),
    );
  }
}

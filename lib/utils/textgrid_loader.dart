import 'dart:math' as math;

class TextGridInterval {
  final int idx;
  final String text;
  final double xmin;
  final double xmax;

  const TextGridInterval({
    required this.idx,
    required this.text,
    required this.xmin,
    required this.xmax,
  });

  double get duration => xmax - xmin;
}

class TextGridLoader {
  const TextGridLoader();

  static Map<String, dynamic> buildDocument(
    String textgridText, {
    String uttId = '',
    String textgridPath = '',
    String wordTier = 'words',
    String phoneTier = 'phones',
    List<List<double>> camHighlights = const [],
  }) {
    final words = extractTierIntervals(textgridText, wordTier);
    final phones = extractTierIntervals(textgridText, phoneTier);

    final wordItems = <Map<String, dynamic>>[];
    for (final word in words) {
      wordItems.add(
        _buildWordItem(word, phones, camHighlights),
      );
    }

    return {
      'utt_id': uttId,
      'textgrid_path': textgridPath,
      'word_tier': wordTier,
      'phone_tier': phoneTier,
      'meta': {
        'word_count': wordItems.length,
        'phone_count': wordItems.fold<int>(0, (sum, item) => sum + (item['phone_count'] as int)),
        'has_cam_highlights': camHighlights.isNotEmpty,
      },
      'words': wordItems,
    };
  }

  static Map<String, dynamic> _buildWordItem(
    TextGridInterval word,
    List<TextGridInterval> phones,
    List<List<double>> camHighlights,
  ) {
    final wordPhones = phones
        .where((phone) => overlaps(phone.xmin, phone.xmax, word.xmin, word.xmax))
        .toList();
    final wordDuration = word.duration;

    final phoneItems = <Map<String, dynamic>>[];
    for (final phone in wordPhones) {
      final phoneDuration = phone.duration;
      final ratio = wordDuration > 0 ? phoneDuration / wordDuration : null;
      final camOverlap = camHighlights.any(
        (span) => span.length >= 2 && overlaps(phone.xmin, phone.xmax, span[0], span[1]),
      );
      final basePhone = phone.text.replaceAll(RegExp(r'[0-2]$'), '');
      final stressMatch = RegExp(r'([0-2])$').firstMatch(phone.text);

      phoneItems.add(
        {
          'phone': basePhone,
          'stress': stressMatch?.group(1) ?? 'none',
          'start': double.parse(phone.xmin.toStringAsFixed(6)),
          'end': double.parse(phone.xmax.toStringAsFixed(6)),
          'dur_ms': double.parse((phoneDuration * 1000.0).toStringAsFixed(3)),
          'dur_ratio': ratio == null ? null : double.parse(ratio.toStringAsFixed(4)),
          'cam_overlap': camOverlap,
        },
      );
    }

    return {
      'word_idx': word.idx,
      'text': word.text,
      'text_norm': normalizeText(word.text),
      'start': double.parse(word.xmin.toStringAsFixed(6)),
      'end': double.parse(word.xmax.toStringAsFixed(6)),
      'dur_ms': double.parse((wordDuration * 1000.0).toStringAsFixed(3)),
      'phone_count': phoneItems.length,
      'phone_seq': phoneItems.map((item) => item['phone']).join(' '),
      'phones': phoneItems,
    };
  }

  static List<TextGridInterval> extractTierIntervals(
    String textgridText,
    String tierName,
  ) {
    final lines = textgridText.split('\n');

    var inTier = false;
    var inInterval = false;
    double? intervalXmin;
    double? intervalXmax;
    String? intervalText;
    final raw = <TextGridInterval>[];

    for (final line in lines) {
      final s = line.trim();

      if (s.startsWith('item [')) {
        if (inTier &&
            inInterval &&
            intervalXmin != null &&
            intervalXmax != null &&
            intervalText != null) {
          raw.add(
            TextGridInterval(
              idx: -1,
              text: intervalText,
              xmin: intervalXmin,
              xmax: intervalXmax,
            ),
          );
        }
        inTier = false;
        inInterval = false;
        intervalXmin = null;
        intervalXmax = null;
        intervalText = null;
        continue;
      }

      if (s == 'name = "$tierName"') {
        inTier = true;
        continue;
      }

      if (!inTier) {
        continue;
      }

      if (s.startsWith('intervals [')) {
        if (inInterval &&
            intervalXmin != null &&
            intervalXmax != null &&
            intervalText != null) {
          raw.add(
            TextGridInterval(
              idx: -1,
              text: intervalText,
              xmin: intervalXmin,
              xmax: intervalXmax,
            ),
          );
        }
        inInterval = true;
        intervalXmin = null;
        intervalXmax = null;
        intervalText = null;
        continue;
      }

      if (!inInterval) {
        continue;
      }

      final xminMatch = RegExp(r'^xmin\s*=\s*([0-9.]+)$').firstMatch(s);
      if (xminMatch != null) {
        intervalXmin = double.tryParse(xminMatch.group(1) ?? '');
        continue;
      }

      final xmaxMatch = RegExp(r'^xmax\s*=\s*([0-9.]+)$').firstMatch(s);
      if (xmaxMatch != null) {
        intervalXmax = double.tryParse(xmaxMatch.group(1) ?? '');
        continue;
      }

      final textMatch = RegExp(r'^text\s*=\s*"(.*)"$').firstMatch(s);
      if (textMatch != null) {
        intervalText = textMatch.group(1);
      }
    }

    if (inTier &&
        inInterval &&
        intervalXmin != null &&
        intervalXmax != null &&
        intervalText != null) {
      raw.add(
        TextGridInterval(
          idx: -1,
          text: intervalText,
          xmin: intervalXmin,
          xmax: intervalXmax,
        ),
      );
    }

    final items = <TextGridInterval>[];
    var idx = 0;
    for (final interval in raw) {
      final text = interval.text.trim();
      if (text.isEmpty) {
        continue;
      }
      items.add(
        TextGridInterval(
          idx: idx,
          text: text,
          xmin: interval.xmin,
          xmax: interval.xmax,
        ),
      );
      idx += 1;
    }

    return items;
  }

  static String normalizeText(Object? value) {
    if (value is! String) {
      return '';
    }
    return value.toLowerCase().trim().split(RegExp(r'\s+')).join(' ');
  }

  static String normalizeStress(Object? value) {
    final sValue = value.toString().toLowerCase().trim();
    if (sValue == '*' || sValue == '0') {
      return '0';
    }
    if (sValue == '1' || sValue == 'ˈ') {
      return '1';
    }
    if (sValue == '2' || sValue == 'ˌ') {
      return '2';
    }
    return 'none';
  }

  static List<String> classifyLns(
    Iterable<Object?> durRatios, {
    double threshold = 0.1,
  }) {
    final values = <double>[];
    for (final value in durRatios) {
      if (value is bool) {
        continue;
      }
      final parsed = value is num ? value.toDouble() : double.tryParse('$value');
      if (parsed != null) {
        values.add(parsed);
      }
    }

    if (values.isEmpty) {
      return const [];
    }

    final maxValue = values.reduce(math.max);
    final minValue = values.reduce(math.min);
    if ((maxValue - minValue) < threshold) {
      return List<String>.filled(values.length, 'N');
    }

    final labels = <String>[];
    for (final value in values) {
      if ((value - maxValue).abs() <= 1e-9) {
        labels.add('L');
      } else if ((value - minValue).abs() <= 1e-9) {
        labels.add('S');
      } else {
        labels.add('N');
      }
    }
    return labels;
  }

  static bool overlaps(
    double aStart,
    double aEnd,
    double bStart,
    double bEnd,
  ) {
    return (aStart < bEnd) && (bStart < aEnd);
  }
}

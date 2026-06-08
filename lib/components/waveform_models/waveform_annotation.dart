import 'dart:convert';
import '../../mfa_model.dart';

class AnnotationDoc {
  final double duration;
  final List<WordSpan> words;

  const AnnotationDoc({required this.duration, required this.words});

  Map<String, dynamic> toJson() {
    return {
      'version': 1,
      'duration': duration,
      'words': words.map((word) => word.toJson()).toList(),
    };
  }

  String toJsonString({bool pretty = false}) {
    if (!pretty) {
      return jsonEncode(toJson());
    }
    return const JsonEncoder.withIndent('  ').convert(toJson());
  }

  static AnnotationDoc fromJson(Map<String, dynamic> json) {
    final words = (json['words'] as List<dynamic>? ?? [])
        .map((entry) => WordSpan.fromJson(entry as Map<String, dynamic>))
        .toList();
    final duration = (json['duration'] as num?)?.toDouble() ?? _maxEnd(words);
    return AnnotationDoc(duration: duration, words: words);
  }

  static AnnotationDoc fromJsonString(String jsonString) {
    final decoded = jsonDecode(jsonString) as Map<String, dynamic>;
    return AnnotationDoc.fromJson(decoded);
  }

  static AnnotationDoc fromTextGrid(String content, {double? duration}) {
    final sentence = MfaSentence.fromTextGrid(content);
    final words = sentence.words.map((word) {
      return WordSpan(
        text: word.label,
        start: word.start,
        end: word.end,
        phonemes: word.phonemes.map((phoneme) {
          return PhonemeSpan(
            text: phoneme.rawLabel,
            start: phoneme.start,
            end: phoneme.end,
            stress: phoneme.stress,
          );
        }).toList(),
      );
    }).toList();

    final resolvedDuration = duration ?? _maxEnd(words);
    return AnnotationDoc(
      duration: resolvedDuration,
      words: _clampWords(words, resolvedDuration),
    );
  }

  AnnotationDoc clampToDuration(double duration) {
    return AnnotationDoc(
      duration: duration,
      words: _clampWords(words, duration),
    );
  }

  static List<WordSpan> _clampWords(List<WordSpan> input, double duration) {
    return input.map((word) => word.clampTo(duration)).toList();
  }

  static double _maxEnd(List<WordSpan> words) {
    double maxEnd = 0.0;
    for (final word in words) {
      if (word.end > maxEnd) maxEnd = word.end;
      for (final phoneme in word.phonemes) {
        if (phoneme.end > maxEnd) maxEnd = phoneme.end;
      }
    }
    return maxEnd;
  }
}

class WordSpan {
  final String text;
  final double start;
  final double end;
  final List<PhonemeSpan> phonemes;

  const WordSpan({
    required this.text,
    required this.start,
    required this.end,
    this.phonemes = const [],
  });

  double get duration => end - start;

  Map<String, dynamic> toJson() {
    return {
      'text': text,
      'start': start,
      'end': end,
      'phonemes': phonemes.map((phoneme) => phoneme.toJson()).toList(),
    };
  }

  static WordSpan fromJson(Map<String, dynamic> json) {
    return WordSpan(
      text: json['text'] as String? ?? '',
      start: (json['start'] as num?)?.toDouble() ?? 0.0,
      end: (json['end'] as num?)?.toDouble() ?? 0.0,
      phonemes: (json['phonemes'] as List<dynamic>? ?? [])
          .map((entry) => PhonemeSpan.fromJson(entry as Map<String, dynamic>))
          .toList(),
    );
  }

  WordSpan clampTo(double duration) {
    return WordSpan(
      text: text,
      start: start.clamp(0.0, duration),
      end: end.clamp(0.0, duration),
      phonemes: phonemes.map((phoneme) => phoneme.clampTo(duration)).toList(),
    );
  }
}

class PhonemeSpan {
  final String text;
  final double start;
  final double end;
  final int? stress;
  final bool isPhonemeError; // 音素本身错误
  final bool isStressError;  // 重音错误

  const PhonemeSpan({
    required this.text,
    required this.start,
    required this.end,
    this.stress,
    this.isPhonemeError = false,
    this.isStressError = false,
  });

  double get duration => end - start;

  /// Get IPA representation of this phoneme
  String get ipa => arpabetToIpa(text);

  /// Get ARPAbet representation (original text without stress number)
  String get arpabet => text.replaceAll(RegExp(r'[0-2]$'), '');

  Map<String, dynamic> toJson() {
    return {
      'text': text,
      'start': start,
      'end': end,
      if (stress != null) 'stress': stress,
      'isPhonemeError': isPhonemeError,
      'isStressError': isStressError,
    };
  }

  static PhonemeSpan fromJson(Map<String, dynamic> json) {
    return PhonemeSpan(
      text: json['text'] as String? ?? '',
      start: (json['start'] as num?)?.toDouble() ?? 0.0,
      end: (json['end'] as num?)?.toDouble() ?? 0.0,
      stress: json['stress'] as int?,
      isPhonemeError: json['isPhonemeError'] as bool? ?? false,
      isStressError: json['isStressError'] as bool? ?? false,
    );
  }

  PhonemeSpan clampTo(double duration) {
    return PhonemeSpan(
      text: text,
      start: start.clamp(0.0, duration),
      end: end.clamp(0.0, duration),
      stress: stress,
      isPhonemeError: isPhonemeError,
      isStressError: isStressError,
    );
  }

  /// Convert ARPAbet phoneme to IPA
  /// Reference: https://github.com/chorusai/arpa2ipa
  static String arpabetToIpa(String arpabet) {
    // Extract stress marker (0, 1, 2) at the end
    final stressMatch = RegExp(r'([0-2])$').firstMatch(arpabet);
    final stressValue = stressMatch?.group(1);
    final base = arpabet.replaceAll(RegExp(r'[0-2]$'), '').toUpperCase();

    // Special case: AH0 -> schwa (ə), AH1/AH2 -> ʌ
    if (base == 'AH' && stressValue == '0') {
      return 'ə';
    }

    return _arpabetToIpaMap[base] ?? arpabet;
  }

  /// ARPAbet to IPA mapping table
  /// Based on: https://github.com/chorusai/arpa2ipa (Apache License 2.0)
  static const Map<String, String> _arpabetToIpaMap = {
    // Monophthong Vowels
    'AO': 'ɔ', // off, fall, frost
    'AA': 'ɑ', // father, cot
    'IY': 'i', // bee, she
    'UW': 'u', // you, new, food
    'EH': 'ɛ', // red, men
    'IH': 'ɪ', // big, win
    'UH': 'ʊ', // should, could
    'AH': 'ʌ', // but, sun (AH0 -> ə handled separately)
    'AX': 'ə', // discus (schwa)
    'AE': 'æ', // at, fast
    // Diphthong Vowels
    'EY': 'eɪ', // say, eight
    'AY': 'aɪ', // my, why, ride
    'OW': 'oʊ', // show, coat
    'AW': 'aʊ', // how, now
    'OY': 'ɔɪ', // boy, toy
    // R-colored Vowels
    'ER': 'ɝ', // her, bird, hurt, nurse
    'AXR': 'ɚ', // father, coward
    // Stops
    'P': 'p', // pay
    'B': 'b', // buy
    'T': 't', // take
    'D': 'd', // day
    'K': 'k', // key
    'G': 'ɡ', // go
    // Affricates
    'CH': 'tʃ', // chair
    'JH': 'dʒ', // just, gym
    // Fricatives
    'F': 'f', // for
    'V': 'v', // very
    'TH': 'θ', // thanks, Thursday
    'DH': 'ð', // that, the, them
    'S': 's', // say
    'Z': 'z', // zoo
    'SH': 'ʃ', // show
    'ZH': 'ʒ', // measure, pleasure
    'HH': 'h', // house
    // Nasals
    'M': 'm', // man
    'EM': 'm̩', // keep 'em (syllabic m)
    'N': 'n', // no
    'EN': 'n̩', // button (syllabic n)
    'NG': 'ŋ', // sing
    'ENG': 'ŋ̍', // Washington (syllabic ng)
    // Liquids
    'L': 'l', // late, fail
    'EL': 'ɫ̩', // bottle (syllabic l)
    'R': 'ɹ', // run
    'DX': 'ɾ', // wetter (flap)
    'NX': 'ɾ̃', // wintergreen (nasal flap)
    // Semivowels
    'Y': 'j', // yes
    'W': 'w', // way
    'Q': 'ʔ', // uh-oh (glottal stop)
    'WH': 'ʍ', // when (in some dialects)
    // Special/Silence
    'SIL': '', // silence
    'SP': '', // short pause
    'SPN': '', // spoken noise
  };
}

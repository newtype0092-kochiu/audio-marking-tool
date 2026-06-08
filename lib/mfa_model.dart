import 'utils/textgrid_loader.dart';

// mfa_model.dart
class MfaPhoneme {
  final String rawLabel; // e.g., "AH1", "T"
  final String baseLabel; // e.g., "AH", "T"
  final double start;
  final double end;
  final int?
  stress; // 1 (Primary), 2 (Secondary), 0 (No Stress), null (Consonant)

  double get duration => end - start;

  MfaPhoneme({required this.rawLabel, required this.start, required this.end})
    : baseLabel = rawLabel.replaceAll(RegExp(r'[0-9]'), ''),
      stress = RegExp(r'[0-9]').hasMatch(rawLabel)
          ? int.parse(RegExp(r'[0-9]').stringMatch(rawLabel)!)
          : null;
}

class MfaWord {
  final String label;
  final double start;
  final double end;
  final List<MfaPhoneme> phonemes;

  double get duration => end - start;

  MfaWord({
    required this.label,
    required this.start,
    required this.end,
    required this.phonemes,
  });
}

class MfaSentence {
  final List<MfaWord> words;

  MfaSentence({required this.words});

  factory MfaSentence.fromTextGrid(String content) {
    final wordIntervals = TextGridLoader.extractTierIntervals(content, 'words');
    final phoneIntervals = TextGridLoader.extractTierIntervals(content, 'phones');

    // 将 phones 分配给 words
    List<MfaWord> words = [];
    for (var w in wordIntervals) {
      // 找到在这个单词时间范围内的所有音素
      // 容差 0.01s
      List<MfaPhoneme> wordPhones = [];
      for (var p in phoneIntervals) {
        // 判断音素的中点是否在单词范围内
        double pMid = (p.xmin + p.xmax) / 2;
        if (pMid >= w.xmin - 0.001 && pMid <= w.xmax + 0.001) {
          wordPhones.add(
            MfaPhoneme(rawLabel: p.text, start: p.xmin, end: p.xmax),
          );
        }
      }

      words.add(
        MfaWord(
          label: w.text,
          start: w.xmin,
          end: w.xmax,
          phonemes: wordPhones,
        ),
      );
    }

    return MfaSentence(words: words);
  }
}

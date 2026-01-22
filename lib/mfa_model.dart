// mfa_model.dart
class MfaPhoneme {
  final String rawLabel; // e.g., "AH1", "T"
  final String baseLabel; // e.g., "AH", "T"
  final double start;
  final double end;
  final int? stress; // 1 (Primary), 2 (Secondary), 0 (No Stress), null (Consonant)

  double get duration => end - start;

  MfaPhoneme({
    required this.rawLabel,
    required this.start,
    required this.end,
  })  : baseLabel = rawLabel.replaceAll(RegExp(r'[0-9]'), ''),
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
    final lines = content.split('\n');
    List<_Interval> wordIntervals = [];
    List<_Interval> phoneIntervals = [];

    String currentTier = "";
    List<_Interval> currentIntervals = [];
    
    // 简单的状态机解析
    for (int i = 0; i < lines.length; i++) {
      String line = lines[i].trim();
      
      if (line.startsWith('name = "words"')) {
        currentTier = "words";
        currentIntervals = wordIntervals;
      } else if (line.startsWith('name = "phones"')) {
        currentTier = "phones";
        currentIntervals = phoneIntervals;
      } else if (line.startsWith('intervals [') && line.endsWith(']:')) {
        // 读取接下来的3行: xmin, xmax, text
        if (i + 3 < lines.length) {
           double xmin = _parseValue(lines[i+1]);
           double xmax = _parseValue(lines[i+2]);
           String text = _parseText(lines[i+3]);
           
           if (text.isNotEmpty && text != '"sp"') { // 过滤掉空字符串和 sp
             currentIntervals.add(_Interval(text, xmin, xmax));
           }
        }
      }
    }

    // 将 phones 分配给 words
    List<MfaWord> words = [];
    for (var w in wordIntervals) {
      // 找到在这个单词时间范围内的所有音素
      // 容差 0.01s
      List<MfaPhoneme> wordPhones = [];
      for (var p in phoneIntervals) {
        // 判断音素的中点是否在单词范围内
        double pMid = (p.start + p.end) / 2;
        if (pMid >= w.start - 0.001 && pMid <= w.end + 0.001) {
          wordPhones.add(MfaPhoneme(
            rawLabel: p.label,
            start: p.start,
            end: p.end,
          ));
        }
      }
      
      words.add(MfaWord(
        label: w.label,
        start: w.start,
        end: w.end,
        phonemes: wordPhones,
      ));
    }

    return MfaSentence(words: words);
  }

  static double _parseValue(String line) {
    // xmin = 0.5
    return double.tryParse(line.split('=').last.trim()) ?? 0.0;
  }

  static String _parseText(String line) {
    // text = "these"
    String val = line.split('=').last.trim();
    return val.replaceAll('"', '');
  }
}

class _Interval {
  final String label;
  final double start;
  final double end;
  _Interval(this.label, this.start, this.end);
}
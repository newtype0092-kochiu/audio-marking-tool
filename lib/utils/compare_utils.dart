import 'dart:math' as math;

import '../components/waveform_models/waveform_annotation.dart';
import 'textgrid_loader.dart';

class AlignmentItem {
  final String op;
  final String? src;
  final String? tts;
  final int srcIndex;
  final int ttsIndex;

  const AlignmentItem({
    required this.op,
    required this.src,
    required this.tts,
    required this.srcIndex,
    required this.ttsIndex,
  });

  Map<String, dynamic> toJson() {
    return {
      'op': op,
      'src': src,
      'tts': tts,
      'src_index': srcIndex,
      'tts_index': ttsIndex,
    };
  }
}

class WordComparisonResult {
  final int wordIndex;
  final String wordTextSrc;
  final String wordTextTts;
  final bool wordTextMatch;
  final String? status;
  final String phoneSeqSrc;
  final String phoneSeqTts;
  final String stressSeqSrc;
  final String stressSeqTts;
  final String lnsSeqSrc;
  final String lnsSeqTts;
  final String alignedPhoneSeqSrc;
  final String alignedPhoneSeqTts;
  final List<AlignmentItem> phoneAlignment;
  final Map<int, AlignmentItem> phoneAlignmentBySrcIndex;
  final List<AlignmentItem> stressAlignment;
  final Map<int, AlignmentItem> stressAlignmentBySrcIndex;
  final List<AlignmentItem> lnsAlignment;
  final Map<int, AlignmentItem> lnsAlignmentBySrcIndex;
  final int phoneEqualCount;
  final int phoneSubstituteCount;
  final int phoneDeleteCount;
  final int phoneInsertCount;
  final int stressEqualCount;
  final int stressMismatchCount;
  final int stressDeleteCount;
  final int stressInsertCount;
  final int lnsEqualCount;
  final int lnsMismatchCount;
  final int lnsDeleteCount;
  final int lnsInsertCount;

  const WordComparisonResult({
    required this.wordIndex,
    required this.wordTextSrc,
    required this.wordTextTts,
    required this.wordTextMatch,
    required this.status,
    required this.phoneSeqSrc,
    required this.phoneSeqTts,
    required this.stressSeqSrc,
    required this.stressSeqTts,
    required this.lnsSeqSrc,
    required this.lnsSeqTts,
    required this.alignedPhoneSeqSrc,
    required this.alignedPhoneSeqTts,
    required this.phoneAlignment,
    required this.phoneAlignmentBySrcIndex,
    required this.stressAlignment,
    required this.stressAlignmentBySrcIndex,
    required this.lnsAlignment,
    required this.lnsAlignmentBySrcIndex,
    required this.phoneEqualCount,
    required this.phoneSubstituteCount,
    required this.phoneDeleteCount,
    required this.phoneInsertCount,
    required this.stressEqualCount,
    required this.stressMismatchCount,
    required this.stressDeleteCount,
    required this.stressInsertCount,
    required this.lnsEqualCount,
    required this.lnsMismatchCount,
    required this.lnsDeleteCount,
    required this.lnsInsertCount,
  });

  factory WordComparisonResult.missing({
    required int wordIndex,
    required String wordTextSrc,
    required String wordTextTts,
    required String status,
  }) {
    return WordComparisonResult(
      wordIndex: wordIndex,
      wordTextSrc: wordTextSrc,
      wordTextTts: wordTextTts,
      wordTextMatch: false,
      status: status,
      phoneSeqSrc: '',
      phoneSeqTts: '',
      stressSeqSrc: '',
      stressSeqTts: '',
      lnsSeqSrc: '',
      lnsSeqTts: '',
      alignedPhoneSeqSrc: '',
      alignedPhoneSeqTts: '',
      phoneAlignment: const [],
      phoneAlignmentBySrcIndex: const {},
      stressAlignment: const [],
      stressAlignmentBySrcIndex: const {},
      lnsAlignment: const [],
      lnsAlignmentBySrcIndex: const {},
      phoneEqualCount: 0,
      phoneSubstituteCount: 0,
      phoneDeleteCount: 0,
      phoneInsertCount: 0,
      stressEqualCount: 0,
      stressMismatchCount: 0,
      stressDeleteCount: 0,
      stressInsertCount: 0,
      lnsEqualCount: 0,
      lnsMismatchCount: 0,
      lnsDeleteCount: 0,
      lnsInsertCount: 0,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'word_idx': wordIndex,
      'word_text_src': wordTextSrc,
      'word_text_tts': wordTextTts,
      'word_text_match': wordTextMatch,
      if (status != null) 'status': status,
      'phone_seq_src': phoneSeqSrc,
      'phone_seq_tts': phoneSeqTts,
      'stress_seq_src': stressSeqSrc,
      'stress_seq_tts': stressSeqTts,
      'lns_seq_src': lnsSeqSrc,
      'lns_seq_tts': lnsSeqTts,
      'aligned_phone_seq_src': alignedPhoneSeqSrc,
      'aligned_phone_seq_tts': alignedPhoneSeqTts,
      'phone_alignment': phoneAlignment.map((item) => item.toJson()).toList(),
      'phone_equal_count': phoneEqualCount,
      'phone_substitute_count': phoneSubstituteCount,
      'phone_delete_count': phoneDeleteCount,
      'phone_insert_count': phoneInsertCount,
      'phone_mismatch_count': phoneSubstituteCount + phoneDeleteCount + phoneInsertCount,
      'stress_alignment': stressAlignment.map((item) => item.toJson()).toList(),
      'stress_equal_count': stressEqualCount,
      'stress_mismatch_count': stressMismatchCount,
      'stress_delete_count': stressDeleteCount,
      'stress_insert_count': stressInsertCount,
      'lns_alignment': lnsAlignment.map((item) => item.toJson()).toList(),
      'lns_equal_count': lnsEqualCount,
      'lns_mismatch_count': lnsMismatchCount,
      'lns_delete_count': lnsDeleteCount,
      'lns_insert_count': lnsInsertCount,
    };
  }
}

class CompareUtils {
  static String normalizeText(Object? value) => TextGridLoader.normalizeText(value);

  static String normalizeStress(Object? value) => TextGridLoader.normalizeStress(value);

  static List<String> classifyLns(
    Iterable<Object?> durRatios, {
    double threshold = 0.1,
  }) {
    return TextGridLoader.classifyLns(durRatios, threshold: threshold);
  }

  static List<AlignmentItem> alignSequences(
    List<Object?> srcSeq,
    List<Object?> ttsSeq,
  ) {
    final src = srcSeq.map((item) => '$item').toList();
    final tts = ttsSeq.map((item) => '$item').toList();
    final n = src.length;
    final m = tts.length;

    final dp = List.generate(n + 1, (_) => List<int>.filled(m + 1, 0));
    final back = List.generate(
      n + 1,
      (_) => List<({String op, int srcIndex, int ttsIndex})?>.filled(m + 1, null),
    );

    for (var i = 1; i <= n; i++) {
      dp[i][0] = i;
      back[i][0] = (op: 'delete', srcIndex: i - 1, ttsIndex: -1);
    }
    for (var j = 1; j <= m; j++) {
      dp[0][j] = j;
      back[0][j] = (op: 'insert', srcIndex: -1, ttsIndex: j - 1);
    }

    for (var i = 1; i <= n; i++) {
      for (var j = 1; j <= m; j++) {
        final cost = src[i - 1] == tts[j - 1] ? 0 : 1;
        final deleteCost = dp[i - 1][j] + 1;
        final insertCost = dp[i][j - 1] + 1;
        final subCost = dp[i - 1][j - 1] + cost;

        var bestCost = subCost;
        var bestStep = (
          op: cost == 0 ? 'equal' : 'substitute',
          srcIndex: i - 1,
          ttsIndex: j - 1,
        );

        if (deleteCost < bestCost) {
          bestCost = deleteCost;
          bestStep = (op: 'delete', srcIndex: i - 1, ttsIndex: -1);
        }
        if (insertCost < bestCost) {
          bestCost = insertCost;
          bestStep = (op: 'insert', srcIndex: -1, ttsIndex: j - 1);
        }

        dp[i][j] = bestCost;
        back[i][j] = bestStep;
      }
    }

    final aligned = <AlignmentItem>[];
    var i = n;
    var j = m;
    while (i > 0 || j > 0) {
      final step = back[i][j];
      if (step == null) {
        break;
      }
      aligned.add(
        AlignmentItem(
          op: step.op,
          src: step.srcIndex >= 0 ? src[step.srcIndex] : null,
          tts: step.ttsIndex >= 0 ? tts[step.ttsIndex] : null,
          srcIndex: step.srcIndex,
          ttsIndex: step.ttsIndex,
        ),
      );
      if (step.op == 'equal' || step.op == 'substitute') {
        i -= 1;
        j -= 1;
      } else if (step.op == 'delete') {
        i -= 1;
      } else {
        j -= 1;
      }
    }

    return aligned.reversed.toList();
  }

  static WordComparisonResult compareWord(
    WordSpan srcWord,
    WordSpan ttsWord, {
    int wordIndex = 0,
    double lnsThreshold = 0.1,
  }) {
    final srcPhones = srcWord.phonemes
        .map((phoneme) => phoneme.arpabet)
        .toList();
    final ttsPhones = ttsWord.phonemes
        .map((phoneme) => phoneme.arpabet)
        .toList();
    final srcStresses = srcWord.phonemes
        .map((phoneme) => normalizeStress(phoneme.stress))
        .toList();
    final ttsStresses = ttsWord.phonemes
        .map((phoneme) => normalizeStress(phoneme.stress))
        .toList();
    final srcDurRatios = srcWord.phonemes
      .map((phoneme) => srcWord.duration > 0 ? phoneme.duration / srcWord.duration : 0.0)
        .toList();
    final ttsDurRatios = ttsWord.phonemes
      .map((phoneme) => ttsWord.duration > 0 ? phoneme.duration / ttsWord.duration : 0.0)
        .toList();

    final srcLnsLabels = classifyLns(srcDurRatios, threshold: lnsThreshold);
    final ttsLnsLabels = classifyLns(ttsDurRatios, threshold: lnsThreshold);

    final phoneAlignment = alignSequences(srcPhones, ttsPhones);
    final alignedPhoneSrc = phoneAlignment
        .map((item) => item.src ?? '-')
        .join(' ');
    final alignedPhoneTts = phoneAlignment
        .map((item) => item.tts ?? '-')
        .join(' ');

    final stressAlignment = <AlignmentItem>[];
    final stressAlignmentBySrcIndex = <int, AlignmentItem>{};
    final lnsAlignment = <AlignmentItem>[];
    final lnsAlignmentBySrcIndex = <int, AlignmentItem>{};
    final phoneAlignmentBySrcIndex = <int, AlignmentItem>{};

    for (final item in phoneAlignment) {
      if (item.srcIndex >= 0) {
        phoneAlignmentBySrcIndex[item.srcIndex] = item;
      }

      final srcIndex = item.srcIndex;
      final ttsIndex = item.ttsIndex;

      final srcStress = srcIndex >= 0 && srcIndex < srcStresses.length
          ? srcStresses[srcIndex]
          : null;
      final ttsStress = ttsIndex >= 0 && ttsIndex < ttsStresses.length
          ? ttsStresses[ttsIndex]
          : null;
      var stressOp = 'equal';
      if (srcStress == null) {
        stressOp = 'insert';
      } else if (ttsStress == null) {
        stressOp = 'delete';
      } else if (srcStress != ttsStress) {
        stressOp = 'mismatch';
      }

      final srcLns = srcIndex >= 0 && srcIndex < srcLnsLabels.length
          ? srcLnsLabels[srcIndex]
          : null;
      final ttsLns = ttsIndex >= 0 && ttsIndex < ttsLnsLabels.length
          ? ttsLnsLabels[ttsIndex]
          : null;
      var lnsOp = 'equal';
      if (srcLns == null) {
        lnsOp = 'insert';
      } else if (ttsLns == null) {
        lnsOp = 'delete';
      } else if (srcLns != ttsLns) {
        lnsOp = 'mismatch';
      }

      final stressItem = AlignmentItem(
        op: stressOp,
        src: srcStress,
        tts: ttsStress,
        srcIndex: srcIndex,
        ttsIndex: ttsIndex,
      );
      final lnsItem = AlignmentItem(
        op: lnsOp,
        src: srcLns,
        tts: ttsLns,
        srcIndex: srcIndex,
        ttsIndex: ttsIndex,
      );

      stressAlignment.add(stressItem);
      lnsAlignment.add(lnsItem);
      if (srcIndex >= 0) {
        stressAlignmentBySrcIndex[srcIndex] = stressItem;
        lnsAlignmentBySrcIndex[srcIndex] = lnsItem;
      }
    }

    final phoneEqual = phoneAlignment.where((item) => item.op == 'equal').length;
    final phoneSubstitute = phoneAlignment.where((item) => item.op == 'substitute').length;
    final phoneDelete = phoneAlignment.where((item) => item.op == 'delete').length;
    final phoneInsert = phoneAlignment.where((item) => item.op == 'insert').length;

    final stressEqual = stressAlignment.where((item) => item.op == 'equal').length;
    final stressMismatch = stressAlignment.where((item) => item.op == 'mismatch').length;
    final stressDelete = stressAlignment.where((item) => item.op == 'delete').length;
    final stressInsert = stressAlignment.where((item) => item.op == 'insert').length;

    final lnsEqual = lnsAlignment.where((item) => item.op == 'equal').length;
    final lnsMismatch = lnsAlignment.where((item) => item.op == 'mismatch').length;
    final lnsDelete = lnsAlignment.where((item) => item.op == 'delete').length;
    final lnsInsert = lnsAlignment.where((item) => item.op == 'insert').length;

    return WordComparisonResult(
      wordIndex: wordIndex,
      wordTextSrc: srcWord.text,
      wordTextTts: ttsWord.text,
      wordTextMatch: normalizeText(srcWord.text) == normalizeText(ttsWord.text),
      status: null,
      phoneSeqSrc: srcPhones.join(' '),
      phoneSeqTts: ttsPhones.join(' '),
      stressSeqSrc: srcStresses.join(''),
      stressSeqTts: ttsStresses.join(''),
      lnsSeqSrc: srcLnsLabels.join(''),
      lnsSeqTts: ttsLnsLabels.join(''),
      alignedPhoneSeqSrc: alignedPhoneSrc,
      alignedPhoneSeqTts: alignedPhoneTts,
      phoneAlignment: phoneAlignment,
      phoneAlignmentBySrcIndex: phoneAlignmentBySrcIndex,
      stressAlignment: stressAlignment,
      stressAlignmentBySrcIndex: stressAlignmentBySrcIndex,
      lnsAlignment: lnsAlignment,
      lnsAlignmentBySrcIndex: lnsAlignmentBySrcIndex,
      phoneEqualCount: phoneEqual,
      phoneSubstituteCount: phoneSubstitute,
      phoneDeleteCount: phoneDelete,
      phoneInsertCount: phoneInsert,
      stressEqualCount: stressEqual,
      stressMismatchCount: stressMismatch,
      stressDeleteCount: stressDelete,
      stressInsertCount: stressInsert,
      lnsEqualCount: lnsEqual,
      lnsMismatchCount: lnsMismatch,
      lnsDeleteCount: lnsDelete,
      lnsInsertCount: lnsInsert,
    );
  }

  static List<WordComparisonResult> compareDocuments(
    AnnotationDoc srcDoc,
    AnnotationDoc ttsDoc, {
    double lnsThreshold = 0.1,
  }) {
    final srcWords = srcDoc.words;
    final ttsWords = ttsDoc.words;
    final results = <WordComparisonResult>[];
    final maxLen = math.max(srcWords.length, ttsWords.length);

    for (var idx = 0; idx < maxLen; idx++) {
      final srcWord = idx < srcWords.length ? srcWords[idx] : null;
      final ttsWord = idx < ttsWords.length ? ttsWords[idx] : null;

      if (srcWord == null || ttsWord == null) {
        results.add(
          WordComparisonResult.missing(
            wordIndex: idx,
            wordTextSrc: srcWord?.text ?? '',
            wordTextTts: ttsWord?.text ?? '',
            status: srcWord == null ? 'missing_src' : 'missing_tts',
          ),
        );
        continue;
      }

      results.add(
        compareWord(
          srcWord,
          ttsWord,
          wordIndex: idx,
          lnsThreshold: lnsThreshold,
        ),
      );
    }

    return results;
  }
}

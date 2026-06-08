import 'dart:convert';
import 'dart:html' as html;
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle, AssetManifest;
import 'components/annotation_card_widget.dart';
import 'mfa_timeline_widget.dart';
import 'components/waveform_core/waveform_viewport.dart';
import 'components/waveform_models/waveform_annotation.dart';
import 'mfa_model.dart';
import 'audio_data_processor.dart';
import 'package:audioplayers/audioplayers.dart';

class MarkItem {
  double start;
  double end;
  int type; // 1=Phoneme, 2=Stress, 3=Rhythm, 4=Other
  String description;
  String suggestion;

  MarkItem({
    required this.start,
    required this.end,
    this.type = 4, // Default to Other
    this.description = '',
    this.suggestion = '',
  });

  Map<String, dynamic> toJson() => {
    'start': start,
    'end': end,
    'duration': end - start,
    'type': type,
    'description': description,
    'suggestion': suggestion,
  };
}

class MarkingTask {
  final int id;
  final String baseName;
  final String audioPath;
  final String textGridPath;
  final String labPath;
  String text;
  AnnotationDoc? annotations;
  List<MfaWord> words;
  List<Map<String, double>> rangeMap;
  List<MarkItem> marks;

  bool get isMarked => marks.isNotEmpty;

  MarkingTask({
    required this.id,
    required this.baseName,
    required this.audioPath,
    required this.textGridPath,
    required this.labPath,
    required this.text,
    this.annotations,
    List<MfaWord>? words,
     List<Map<String, double>>? rangeMap,
    List<MarkItem>? marks,
  }) : words = words ?? [],
       rangeMap = rangeMap ?? const [],
       marks = marks ?? [];
}

class MarkingPage extends StatefulWidget {
  const MarkingPage({super.key});

  @override
  State<MarkingPage> createState() => _MarkingPageState();
}

class AudioCacheEntry {
  final List<double> waveformData;
  final double totalDuration;
  final Uint8List audioBytes;
  final List<Map<String, double>> rangeMap;

  AudioCacheEntry({
    required this.waveformData,
    required this.totalDuration,
    required this.audioBytes,
    required this.rangeMap,
  });
}

class _MarkingPageState extends State<MarkingPage> {
  // Waveform Data
  List<double> _waveformData = [];
  double _totalDuration = 0.0;
  bool _isLoading = false;
  String? _errorMessage;
  Source? _audioSource;
  Timer? _stopTimer;

  // Marking State
  bool _isMarkingMode = false;
  List<MarkItem> _highlightWindows = [];

  // Multi-Sentence State
  List<MarkingTask> _tasks = [];
  int _currentIndex = -1; // Start at -1 (Instructions)
  // String? _loadedAudioPath; (removed - not used)

  // Audio Cache
  final Map<String, AudioCacheEntry> _audioCache = {};

  // Marking Options
  bool _hasLinguisticsBackground = false;

  // Selection State (Transient)
  double? _dragStartSeconds;
  double? _currentDragSeconds;

  // Audio Player
  final AudioPlayer _player = AudioPlayer();

  // Scroll Controller
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _textController = TextEditingController();

  // Constants
  static const double _pixelsPerSecond = 400.0;
  static const double _annotationPanelHeight = 86.0;
  static const double _waveformHeight = 200.0;

  void _logTiming(String stage, Stopwatch sw, {String? detail}) {
    final suffix = detail == null || detail.isEmpty ? '' : ' | $detail';
    debugPrint(
      '[TIMING][MarkingPage] $stage: ${sw.elapsedMilliseconds} ms$suffix',
    );
  }

  MarkingTask? get _currentTask {
    if (_currentIndex < 0 || _currentIndex >= _tasks.length) {
      return null;
    }
    return _tasks[_currentIndex];
  }

  @override
  void initState() {
    super.initState();
    _initTasks();
  }

  Future<void> _initTasks() async {
    try {
      final AssetManifest manifest = await AssetManifest.loadFromAssetBundle(
        rootBundle,
      );
      final List<String> assets = manifest.listAssets();

      final Set<String> baseNames = {};
      for (final path in assets) {
        if (path.startsWith('assets/compare/') && path.endsWith('__src.wav')) {
          final filename = path.split('/').last;
          final baseName = filename.substring(
            0,
            filename.length - '__src.wav'.length,
          );
          baseNames.add(baseName);
        }
      }

      final sortedNames = baseNames.toList()..sort();
      final tasks = <MarkingTask>[];
      for (var index = 0; index < sortedNames.length; index++) {
        final baseName = sortedNames[index];
        final basePath = 'assets/compare/$baseName';
        tasks.add(
          MarkingTask(
            id: index + 1,
            baseName: baseName,
            audioPath: '${basePath}__src.wav',
            textGridPath: '${basePath}__src.TextGrid',
            labPath: '${basePath}__src.lab',
            text: 'Loading text...',
          ),
        );
      }

      if (!mounted) return;
      setState(() {
        _tasks = tasks;
      });

      await _loadTask(-1);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Failed to load compare assets: $e';
      });
    }
  }

  @override
  void dispose() {
    _player.dispose();
    _scrollController.dispose();
    _textController.dispose();
    _stopTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadTask(int index) async {
    // Valid range is now [-1, _tasks.length]
    if (index < -1 || index >= _tasks.length) return;

    // 1. Save current marks to current task (if we are switching FROM a task)
    if (_currentIndex >= 0 && _currentIndex < _tasks.length) {
      _tasks[_currentIndex].marks = List.from(_highlightWindows);
    }

    // Stop playback if playing
    await _player.stop();
    _stopTimer?.cancel();

    setState(() {
      _currentIndex = index;
      _isLoading = false; // Default false
      _errorMessage = null;
    });

    // If Instruction Page (-1)
    if (index == -1) {
      setState(() {
        _highlightWindows = [];
        _waveformData = [];
        _textController.text = "";
      });
      return;
    }

    // Normal Task Page
    setState(() {
      _isLoading = true;
      // Restore marks
      _highlightWindows = List.from(_tasks[index].marks);
      _textController.text = _tasks[index].text;
    });

    try {
      final loadTaskSw = Stopwatch()..start();
      final task = _tasks[index];
      final String assetPath = task.audioPath;
      final String labPath = task.labPath;
      final String textGridPath = task.textGridPath;

      print('[DEBUG] _loadTask($index): requesting $assetPath');

      final textLoadSw = Stopwatch()..start();
      final String textContent = await rootBundle.loadString(labPath);
      _logTiming(
        '_loadTask.rootBundle.loadString(lab)',
        textLoadSw,
        detail: 'task=${task.baseName}',
      );

      final textGridLoadSw = Stopwatch()..start();
      final String textGridContent = await rootBundle.loadString(textGridPath);
      _logTiming(
        '_loadTask.rootBundle.loadString(textGrid)',
        textGridLoadSw,
        detail: 'task=${task.baseName}',
      );

      final originalAnnotations = AnnotationDoc.fromTextGrid(textGridContent);
      final keepRanges = originalAnnotations.words
          .map((word) => <String, double>{'start': word.start, 'end': word.end})
          .toList();

      // Audio Loading with Cache
      AudioCacheEntry? entry = _audioCache[assetPath];
      Future<AudioCacheEntry>? audioFuture;

      if (entry != null) {
        print('[DEBUG] _loadTask($index): Cache HIT for $assetPath');
        debugPrint(
          '[TIMING][MarkingPage] _loadTask.audioCache: HIT | task=${task.baseName}',
        );
      } else {
        print('[DEBUG] _loadTask($index): Cache MISS. Loading from asset...');
        audioFuture = () async {
          final wavReadSw = Stopwatch()..start();
          final data = await rootBundle.load(assetPath);
          _logTiming(
            '_loadTask.rootBundle.load(wav)',
            wavReadSw,
            detail: 'task=${task.baseName}, bytes=${data.lengthInBytes}',
          );

          final bytes = data.buffer.asUint8List();
          final computeSw = Stopwatch()..start();
          final computed = await _computeAudioData(
            bytes,
            keepRanges: keepRanges,
          );
          _logTiming(
            '_loadTask._computeAudioData',
            computeSw,
            detail:
                'task=${task.baseName}, samples=${computed.waveformData.length}, trimmed=${computed.totalDuration.toStringAsFixed(3)}s',
          );
          _audioCache[assetPath] = computed;
          return computed;
        }();
      }

      final cacheWaitSw = Stopwatch()..start();
      entry ??= await audioFuture!;
      _logTiming(
        '_loadTask.awaitAudioEntry',
        cacheWaitSw,
        detail: 'task=${task.baseName}',
      );

      final mapSw = Stopwatch()..start();
      final annotations = _mapAnnotationDoc(originalAnnotations, entry.rangeMap);
      final words = annotations.words
          .map(
            (word) => MfaWord(
              label: word.text,
              start: word.start,
              end: word.end,
              phonemes: word.phonemes
                  .map(
                    (phoneme) => MfaPhoneme(
                      rawLabel: phoneme.text,
                      start: phoneme.start,
                      end: phoneme.end,
                    ),
                  )
                  .toList(),
            ),
          )
          .toList();
      _logTiming(
        '_loadTask._mapAnnotationDoc+words',
        mapSw,
        detail: 'task=${task.baseName}, words=${words.length}',
      );

      task.text = textContent.trim();
      task.annotations = annotations;
      task.rangeMap = entry.rangeMap;
      task.words = words;

      if (_currentIndex == index) {
        setState(() => _textController.text = task.text);
      }

      // Apply Data
      if (_currentIndex == index) {
        // Ensure we are still on the same task
        setState(() {
          _waveformData = entry!.waveformData;
          _totalDuration = entry.totalDuration;
          _isLoading = false;
        });

        // Setup Player
        String playerPath = assetPath;
        if (playerPath.startsWith('assets/')) {
          playerPath = playerPath.substring(7);
        }
        _audioSource = AssetSource(playerPath);
        final setSourceSw = Stopwatch()..start();
        await _player.setSource(_audioSource!);
        _logTiming(
          '_loadTask._player.setSource',
          setSourceSw,
          detail: 'task=${task.baseName}',
        );
        print('[DEBUG] _loadTask($index): Audio ready.');
      }

      _logTiming(
        '_loadTask.total',
        loadTaskSw,
        detail: 'task=${task.baseName}',
      );
    } catch (e, stackTrace) {
      print('[ERROR] Error loading task audio: $e\n$stackTrace');
      setState(() => _errorMessage = 'Error loading audio: $e');
    } finally {
      if (mounted && _currentIndex == index) {
        setState(() => _isLoading = false);
      }
    }
  }

  // Refactored to return data instead of setting state directly
  Future<AudioCacheEntry> _computeAudioData(
    Uint8List bytes, {
    List<Map<String, double>>? keepRanges,
  }) async {
    final computeDataSw = Stopwatch()..start();
    // 1. Get Duration
    final metadataSw = Stopwatch()..start();
    final metadata = AudioDataProcessor.getAudioMetadata(bytes);
    _logTiming(
      '_computeAudioData.getAudioMetadata',
      metadataSw,
      detail: 'bytes=${bytes.length}',
    );
    double duration = 0.0;

    if (metadata != null) {
      final sampleRate = metadata['sampleRate'] as int;
      final numChannels = metadata['numChannels'] as int;
      final bitsPerSample = metadata['bitsPerSample'] as int;
      final dataOffset = metadata['dataOffset'] as int;
      final dataSize = bytes.length - dataOffset;
      final bytesPerSample = bitsPerSample ~/ 8;
      duration = dataSize / (bytesPerSample * numChannels * sampleRate);
    } else {
      // Fallback for WAV metadata failure or if we want to rely on player?
      // For now keep existing logic.
      duration = 5.0;
    }

    // 2. Compute Waveform
    debugPrint('[TIMING] _computeAudioData START: bytes=${bytes.length}, estimated duration=${duration.toStringAsFixed(3)}s');
    final processorSw = Stopwatch()..start();
    final result = await AudioDataProcessor.processAudioFileStreamWithRanges(
      bytes,
      keepRanges: keepRanges,
      targetLength: 2000,
    );
    _logTiming(
      '_computeAudioData.processAudioFileStreamWithRanges',
      processorSw,
      detail: 'keepRanges=${keepRanges?.length ?? 0}',
    );
    final waveform = (result['samples'] as List).cast<double>();
    final rangeMap = (result['rangeMap'] as List).cast<Map<String, double>>();
    final trimmedDuration = rangeMap.isNotEmpty ? rangeMap.last['outEnd']! : duration;
    _logTiming(
      '_computeAudioData.total',
      computeDataSw,
      detail:
          'samples=${waveform.length}, rangeMap=${rangeMap.length}, trimmed=${trimmedDuration.toStringAsFixed(3)}s',
    );

    return AudioCacheEntry(
      waveformData: waveform,
      totalDuration: trimmedDuration,
      audioBytes: bytes,
      rangeMap: rangeMap,
    );
  }

  AnnotationDoc _mapAnnotationDoc(
    AnnotationDoc doc,
    List<Map<String, double>> rangeMap,
  ) {
    if (rangeMap.isEmpty) {
      return doc;
    }

    double mapTime(double time) {
      for (final entry in rangeMap) {
        final origStart = entry['origStart']!;
        final origEnd = entry['origEnd']!;
        final outStart = entry['outStart']!;
        if (time >= origStart && time <= origEnd) {
          return outStart + (time - origStart);
        }
      }
      if (time < rangeMap.first['origStart']!) {
        return 0.0;
      }
      return rangeMap.last['outEnd']!;
    }

    final mappedWords = doc.words.map((word) {
      final mappedPhonemes = word.phonemes.map((phoneme) {
        return PhonemeSpan(
          text: phoneme.text,
          start: mapTime(phoneme.start),
          end: mapTime(phoneme.end),
          stress: phoneme.stress,
          isPhonemeError: phoneme.isPhonemeError,
          isStressError: phoneme.isStressError,
        );
      }).toList();

      return WordSpan(
        text: word.text,
        start: mapTime(word.start),
        end: mapTime(word.end),
        phonemes: mappedPhonemes,
      );
    }).toList();

    final newDuration = rangeMap.last['outEnd']!;
    return AnnotationDoc(duration: newDuration, words: mappedWords);
  }

  double _mapDisplayToOriginalTime(
    double time,
    List<Map<String, double>> rangeMap,
  ) {
    if (rangeMap.isEmpty) {
      return time;
    }

    for (final entry in rangeMap) {
      final outStart = entry['outStart']!;
      final outEnd = entry['outEnd']!;
      if (time >= outStart && time <= outEnd) {
        return entry['origStart']! + (time - outStart);
      }
    }

    if (time < rangeMap.first['outStart']!) {
      return rangeMap.first['origStart']!;
    }
    return rangeMap.last['origEnd']!;
  }

  double _mapOriginalToDisplayTime(
    double time,
    List<Map<String, double>> rangeMap,
  ) {
    if (rangeMap.isEmpty) {
      return time;
    }

    for (final entry in rangeMap) {
      final origStart = entry['origStart']!;
      final origEnd = entry['origEnd']!;
      final outStart = entry['outStart']!;
      if (time >= origStart && time <= origEnd) {
        return outStart + (time - origStart);
      }
    }

    if (time < rangeMap.first['origStart']!) {
      return 0.0;
    }
    return rangeMap.last['outEnd']!;
  }

  List<HighlightWindow> _mapMarksToDisplay(
    List<MarkItem> marks,
    List<Map<String, double>> rangeMap,
  ) {
    return marks
        .map(
          (mark) => HighlightWindow(
            _mapOriginalToDisplayTime(mark.start, rangeMap),
            _mapOriginalToDisplayTime(mark.end, rangeMap),
            type: mark.type,
          ),
        )
        .toList();
  }

  // Keeping the old _processAudio signature for compatibility if needed elsewhere?
  // users might have called _processAudio in _pickAudioFile.
  // I should update _pickAudioFile too.

  // Note: _processAudio was removed since audio processing is done via _computeAudioData

  // --- 2. Marking Logic ---

  void _toggleMarkingMode() {
    setState(() {
      _isMarkingMode = !_isMarkingMode;
      // Reset drag state when toggling
      _dragStartSeconds = null;
      _currentDragSeconds = null;
    });
  }

  void _onDragStart(DragStartDetails details) {
    if (!_isMarkingMode) return;

    final double time = _pixelsToSeconds(details.localPosition.dx);
    setState(() {
      _dragStartSeconds = time;
      _currentDragSeconds = time;
    });
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (!_isMarkingMode || _dragStartSeconds == null) return;

    final double time = _pixelsToSeconds(details.localPosition.dx);
    setState(() {
      _currentDragSeconds = time.clamp(0.0, _totalDuration);
    });
  }

  void _onDragEnd(DragEndDetails details) {
    if (!_isMarkingMode ||
        _dragStartSeconds == null ||
        _currentDragSeconds == null) {
      return;
    }

    final double start = _dragStartSeconds!;
    final double end = _currentDragSeconds!;

    // Create new window (ensure start < end)
    final double actualStart = start < end ? start : end;
    final double actualEnd = start < end ? end : start;

    // Only add if duration is non-trivial (e.g. > 0.01s)
    if ((actualEnd - actualStart) > 0.01) {
      final task = _currentTask;
      final rangeMap = task?.rangeMap ?? const [];
      final originalStart = _mapDisplayToOriginalTime(actualStart, rangeMap);
      final originalEnd = _mapDisplayToOriginalTime(actualEnd, rangeMap);
      setState(() {
        _highlightWindows.add(
          MarkItem(start: originalStart, end: originalEnd, type: 0),
        );
        // Optional: Exit marking mode after adding one?
        // _isMarkingMode = false;
      });
    }

    setState(() {
      _dragStartSeconds = null;
      _currentDragSeconds = null;
      _isMarkingMode = false; // As requested: "拖选完成后退出拖选模式"
    });
  }

  double _pixelsToSeconds(double dx) {
    // Current scroll offset + touch x
    // Note: Since the gesture detector is wrapping the *scrolling* content,
    // if we put GestureDetector OUTSIDE, we need to add scroll offset.
    // IF we put it INSIDE the scroll view (e.g. on the big container), we don't need scroll offset.
    // However, MfaTimeline handles its own scrolling internally? No, it takes a controller.
    // Let's look at MfaTimeline structure. It has a SingleChildScrollView inside.
    // So we should probably overlay the gesture detector ON TOP of the waveform inside the scroll view,
    // OR wrap the MfaTimeline and catch gestures, but MfaTimeline consumes drag for scroll.

    // STRATEGY:
    // MfaTimeline has `SingleChildScrollView`. If we want to support custom drag,
    // we might need to block the scroll view when in marking mode.
    // Or we place a customized GestureDetector stack OVER the MfaTimeline *inside* a custom scroll view?
    //
    // Actually, `MfaTimeline` takes a `controller`. If we want to disable scrolling while marking,
    // we can use `NeverScrollableScrollPhysics` when `_isMarkingMode` is true?
    // But `MfaTimeline` hardcodes `physics: const ClampingScrollPhysics()`.
    //
    // Better approach:
    // Place a `GestureDetector` *over* the `MfaTimeline`.
    // When in Marking Mode, the GestureDetector absorbs the drag events, so the scroll view won't receive them.
    //
    // To make coordinates correct:
    // The `GestureDetector` will be screen-relative (or parent-relative).
    // We need to add `_scrollController.offset` to `details.localPosition.dx`.

    if (!_scrollController.hasClients) {
      return 0.0;
    }
    final double totalPixels = _scrollController.offset + dx;
    return totalPixels / _pixelsPerSecond;
  }

  void _deleteLastMark() {
    if (_highlightWindows.isNotEmpty) {
      setState(() {
        _highlightWindows.removeLast();
      });
    }
  }

  void _clearAllMarks() {
    setState(() {
      _highlightWindows.clear();
    });
  }

  // _exportMarks removed because it was not referenced; export functionality can be re-added if needed.

  Future<void> _playSegment(double start, double end) async {
    if (_audioSource == null) return;
    try {
      _stopTimer?.cancel(); // Cancel any existing stop timer

      await _player.seek(Duration(milliseconds: (start * 1000).toInt()));
      await _player.resume();

      // Stop after duration
      final duration = (end - start) * 1000;
      _stopTimer = Timer(Duration(milliseconds: duration.toInt()), () async {
        await _player.pause(); // Reset to pause state to avoid macOS timeouts
      });
    } catch (e) {
      print('[ERROR] Error playing segment: $e');
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error playing segment: $e')));
      }
    }
  }

  Future<void> _playFullAudio() async {
    if (_audioSource == null) return;
    try {
      print('source=$_audioSource');
      print('state=${_player.state}');

      _stopTimer?.cancel();

      await _player.seek(Duration.zero);

      await _player.resume();
    } catch (e) {
      print('[ERROR] Error playing full audio: $e');
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error playing audio: $e')));
      }
    }
  }

  void _showSubmitDialog() {
    // 1. Sync current state first
    if (_tasks.isNotEmpty &&
        _currentIndex >= 0 &&
        _currentIndex < _tasks.length) {
      _tasks[_currentIndex].marks = List.from(_highlightWindows);
    }

    // 2. Prepare JSON
    List<Map<String, dynamic>> allTasksJson = _tasks.map((task) {
      return {
        'id': task.id,
        'baseName': task.baseName,
        'text': task.text,
        'marks': task.marks.map((m) => m.toJson()).toList(),
      };
    }).toList();

    // Wrap in top-level object with metadata
    Map<String, dynamic> finalJson = {
      'meta': {
        'hasLinguisticsBackground': _hasLinguisticsBackground,
        'timestamp': DateTime.now().toIso8601String(),
      },
      'tasks': allTasksJson,
    };

    String jsonString = jsonEncode(finalJson);

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Submit Marks"),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text("JSON Data to be sent:"),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(8),
                color: Colors.grey.shade100,
                constraints: const BoxConstraints(maxHeight: 200),
                child: SelectableText(
                  jsonString,
                  style: const TextStyle(fontFamily: 'Courier', fontSize: 12),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text("Cancel"),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(context);
              try {
                final bytes = utf8.encode(jsonString);
                final blob = html.Blob([bytes], 'application/json');
                final url = html.Url.createObjectUrlFromBlob(blob);
                final filename = "audio_marking_results_${DateTime.now().millisecondsSinceEpoch}.json";
                html.AnchorElement(href: url)
                  ..setAttribute("download", filename)
                  ..click();
                html.Url.revokeObjectUrl(url);

                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      "Successfully downloaded $filename locally!",
                    ),
                  ),
                );
              } catch (e) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      "Download failed: $e",
                    ),
                  ),
                );
              }
              print(jsonString);
            },
            child: const Text("Submit"),
          ),
        ],
      ),
    );
  }

  Widget _buildInstructionPage() {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
      child: SelectionArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Instructions',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
            ),
            SizedBox(height: 16),
            Text(
              'Thank you for participating in this pronunciation annotation task.\n\n'
              'You will listen to recordings of English learners (native language: Japanese) reading English sentences.\n'
              'Your task is to identify differences between the learner’s pronunciation and natural native English pronunciation, and mark any parts that sound unnatural or incorrect.',
              style: TextStyle(fontSize: 16, height: 1.5),
            ),
            SizedBox(height: 24),
            Text(
              'Please focus on the following aspects:',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            SizedBox(height: 8),
            _BulletPoint(
              text:
                  'Phoneme: incorrect or unclear sounds (e.g. vowels, consonants)',
            ),
            _BulletPoint(
              text: 'Stress: unnatural word stress or sentence stress',
            ),
            _BulletPoint(
              text: 'Rhythm: timing, syllable length, or overall flow',
            ),
            _BulletPoint(text: 'Other: anything else that affects naturalness'),
            SizedBox(height: 24),
            Text(
              'How to annotate',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            SizedBox(height: 24),
            _BulletPoint(text: 'Play the audio and observe the waveform.'),
            _BulletPoint(text: 'Click the "Add Mark" button.'),
            _BulletPoint(
              text:
                  'Drag on the waveform to select the region containing the issue.',
            ),
            _BulletPoint(
              text: 'Choose the type of issue and add a short description.',
            ),
            SizedBox(height: 16),
            Text(
              'If possible, briefly explain:',
              style: TextStyle(fontSize: 16),
            ),
            Padding(
              padding: EdgeInsets.only(left: 16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _BulletPoint(
                    text: 'How a native speaker would pronounce it differently',
                  ),
                  _BulletPoint(
                    text:
                        'What the learner could focus on to improve (especially if you have a background in linguistics or language education)',
                  ),
                  SizedBox(height: 12),
                  // Checkbox for linguistics background
                  InkWell(
                    onTap: () => setState(
                      () => _hasLinguisticsBackground =
                          !_hasLinguisticsBackground,
                    ),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.only(right: 12),
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.grey.shade300),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Checkbox(
                            value: _hasLinguisticsBackground,
                            onChanged: (val) => setState(
                              () => _hasLinguisticsBackground = val ?? false,
                            ),
                          ),
                          const Text(
                            "I have a background in linguistics or language education",
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(height: 24),
            Text(
              'Please annotate as many issues as you notice, but do not worry about marking everything perfectly.\n'
              'Your intuitive judgment as a native speaker is highly valuable.',
              style: TextStyle(
                fontSize: 16,
                height: 1.5,
                fontWeight: FontWeight.w500,
              ),
            ),
            SizedBox(height: 48), // Bottom padding
          ],
        ),
      ),
    );
  }

  Widget _buildPagination() {
    return Container(
      height: 60,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      color: Colors.grey.shade50,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IconButton(
            onPressed: _currentIndex > -1
                ? () => _loadTask(_currentIndex - 1)
                : null,
            icon: const Icon(Icons.arrow_back),
            tooltip: "Previous",
          ),
          const SizedBox(width: 8),
          // Page Numbers
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Instructions Button
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4.0),
                      child: InkWell(
                        onTap: () => _loadTask(-1),
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: _currentIndex == -1
                                ? Colors.blue
                                : Colors.white,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: _currentIndex == -1
                                  ? Colors.blue
                                  : Colors.grey.shade300,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            Icons.info_outline,
                            size: 20,
                            color: _currentIndex == -1
                                ? Colors.white
                                : Colors.black87,
                          ),
                        ),
                      ),
                    ),

                    // Task Buttons
                    ...List.generate(_tasks.length, (index) {
                      final bool isCurrent = index == _currentIndex;
                      final bool isMarked = _tasks[index].isMarked;
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4.0),
                        child: InkWell(
                          onTap: () => _loadTask(index),
                          child: Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: isCurrent
                                  ? Colors.blue
                                  : (isMarked
                                        ? Colors.green.shade100
                                        : Colors.white),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: isCurrent
                                    ? Colors.blue
                                    : (isMarked
                                          ? Colors.green
                                          : Colors.grey.shade300),
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              '${index + 1}',
                              style: TextStyle(
                                color: isCurrent
                                    ? Colors.white
                                    : (isMarked
                                          ? Colors.green.shade900
                                          : Colors.black87),
                                fontWeight: (isCurrent || isMarked)
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            onPressed: _currentIndex < _tasks.length - 1
                ? () => _loadTask(_currentIndex + 1)
                : null,
            icon: const Icon(Icons.arrow_forward),
            tooltip: "Next",
          ),
          const SizedBox(width: 16),
          FilledButton.icon(
            onPressed: () => _showSubmitDialog(),
            icon: const Icon(Icons.assignment_turned_in),
            label: const Text("Submit"),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final task = _currentTask;
    final rangeMap = task?.rangeMap ?? const [];
    // Determine effective highlights to show (saved + current drag)
    final List<HighlightWindow> displayHighlights = _mapMarksToDisplay(
      _highlightWindows,
      rangeMap,
    );

    if (_dragStartSeconds != null && _currentDragSeconds != null) {
      final double s = _dragStartSeconds!;
      final double e = _currentDragSeconds!;
      displayHighlights.add(
        HighlightWindow(s < e ? s : e, s < e ? e : s, type: 0),
      ); // Transient selection
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _currentIndex == -1
              ? 'Instructions'
              : 'Sentence ${_currentIndex + 1} / ${_tasks.length}',
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Clear Current Marks',
            onPressed: _highlightWindows.isEmpty ? null : _clearAllMarks,
          ),
        ],
      ),
      body: Column(
        children: [
          // Pagination Bar (Top)
          _buildPagination(),
          const Divider(height: 1),

          Expanded(
            child: _tasks.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : _currentIndex == -1
                ? _buildInstructionPage()
                : Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32.0),
                    child: Column(
                      children: [
                        // Waveform Area
                        Container(
                          height:
                              _annotationPanelHeight + _waveformHeight + 28,
                          color: const Color(0xFFF8FAFC),
                          child: _waveformData.isEmpty
                              ? const Center(child: Text("Loading audio..."))
                              : Stack(
                                  children: [
                                    SingleChildScrollView(
                                      controller: _scrollController,
                                      scrollDirection: Axis.horizontal,
                                      physics: const ClampingScrollPhysics(),
                                      child: SizedBox(
                                        width: _totalDuration * _pixelsPerSecond,
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            if (_currentIndex >= 0 &&
                                                _currentIndex < _tasks.length &&
                                                _tasks[_currentIndex]
                                                        .annotations !=
                                                    null)
                                              AnnotationCardPanel(
                                                annotations:
                                                    _tasks[_currentIndex]
                                                        .annotations!,
                                                viewport: WaveformViewport(
                                                  duration: _totalDuration,
                                                  pixelsPerSecond:
                                                      _pixelsPerSecond,
                                                  height:
                                                      _annotationPanelHeight,
                                                ),
                                                pixelsPerSecond:
                                                    _pixelsPerSecond,
                                                onPhonemeTap: null,
                                                showPhonemes: false,
                                              ),
                                            MfaTimeline(
                                              words: const [],
                                              totalDuration: _totalDuration,
                                              pixelsPerSecond:
                                                  _pixelsPerSecond,
                                              height: _waveformHeight,
                                              waveformData: _waveformData,
                                              highlightWindows:
                                                  displayHighlights,
                                                rangeMap: rangeMap,
                                              controller: _scrollController,
                                              scrollable: false,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),

                                    if (_isMarkingMode)
                                      Positioned.fill(
                                        child: GestureDetector(
                                          behavior: HitTestBehavior
                                              .translucent, // Capture checks
                                          onHorizontalDragStart: _onDragStart,
                                          onHorizontalDragUpdate: _onDragUpdate,
                                          onHorizontalDragEnd: _onDragEnd,
                                          onTap: () {},
                                          child: Container(
                                            color: Colors
                                                .transparent, // Invisible overlay
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                        ),

                        if (_isLoading)
                          const LinearProgressIndicator(minHeight: 2),

                        const Divider(height: 1),

                        // Top Controls (Add Mark etc)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16.0),
                          child: Row(
                            children: [
                              FilledButton.icon(
                                onPressed: _waveformData.isEmpty
                                    ? null
                                    : _toggleMarkingMode,
                                icon: Icon(
                                  _isMarkingMode
                                      ? Icons.check
                                      : Icons.add_comment,
                                ),
                                label: Text(
                                  _isMarkingMode ? 'Done Marking' : 'Add Mark',
                                ),
                                style: FilledButton.styleFrom(
                                  backgroundColor: _isMarkingMode
                                      ? Theme.of(
                                          context,
                                        ).colorScheme.primaryContainer
                                      : null,
                                  foregroundColor: _isMarkingMode
                                      ? Theme.of(
                                          context,
                                        ).colorScheme.onPrimaryContainer
                                      : null,
                                ),
                              ),
                              const SizedBox(width: 12),
                              OutlinedButton.icon(
                                onPressed: _highlightWindows.isEmpty
                                    ? null
                                    : _deleteLastMark,
                                icon: const Icon(Icons.undo),
                                label: const Text('Delete Last'),
                              ),
                              const SizedBox(width: 8),
                              TextButton(
                                onPressed: _highlightWindows.isEmpty
                                    ? null
                                    : _clearAllMarks,
                                child: const Text('Clear All'),
                              ),
                              const SizedBox(width: 12),
                              IconButton.filledTonal(
                                onPressed: _waveformData.isEmpty
                                    ? null
                                    : _playFullAudio,
                                icon: const Icon(Icons.play_circle_fill),
                                tooltip: 'Play Full Audio',
                              ),
                            ],
                          ),
                        ),

                        if (_errorMessage != null)
                          Padding(
                            padding: const EdgeInsets.all(8.0),
                            child: Text(
                              _errorMessage!,
                              style: const TextStyle(color: Colors.red),
                            ),
                          ),

                        const Divider(height: 1),

                        // Marks List Area
                        Expanded(
                          child: _highlightWindows.isEmpty
                              ? const Center(
                                  child: Text(
                                    'No marks added yet.\nClick "Add Mark" to start marking.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(color: Colors.grey),
                                  ),
                                )
                              : ListView.separated(
                                  padding: const EdgeInsets.only(bottom: 32),
                                  itemCount: _highlightWindows.length,
                                  separatorBuilder: (context, index) =>
                                      const Divider(),
                                  itemBuilder: (context, index) {
                                    final window = _highlightWindows[index];
                                    // Ensure robust access if list changed
                                    if (index >= _highlightWindows.length) {
                                      return const SizedBox.shrink();
                                    }

                                    return _MarkListItem(
                                      key: ValueKey(
                                        'mark_$index',
                                      ), // Key to maintain state when list changes
                                      index: index,
                                      item: window,
                                      onDelete: () {
                                        setState(() {
                                          _highlightWindows.removeAt(index);
                                        });
                                      },
                                      onUpdate: (newStart, newEnd) {
                                        setState(() {
                                          _highlightWindows[index].start =
                                              newStart;
                                          _highlightWindows[index].end = newEnd;
                                        });
                                      },
                                      onUpdateContent:
                                          (newType, newDesc, newSugg) {
                                            setState(() {
                                              _highlightWindows[index].type =
                                                  newType;
                                              _highlightWindows[index]
                                                      .description =
                                                  newDesc;
                                              _highlightWindows[index]
                                                      .suggestion =
                                                  newSugg;
                                            });
                                          },
                                      onPlay: () => _playSegment(
                                        window.start,
                                        window.end,
                                      ),
                                    );
                                  },
                                ),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _BulletPoint extends StatelessWidget {
  final String text;
  const _BulletPoint({required this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            "• ",
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 16))),
        ],
      ),
    );
  }
}

class _MarkListItem extends StatefulWidget {
  final int index;
  final MarkItem item;
  final VoidCallback onDelete;
  final VoidCallback onPlay;
  final Function(double start, double end) onUpdate;
  final Function(int type, String description, String suggestion)
  onUpdateContent;

  const _MarkListItem({
    super.key,
    required this.index,
    required this.item,
    required this.onDelete,
    required this.onPlay,
    required this.onUpdate,
    required this.onUpdateContent,
  });

  @override
  State<_MarkListItem> createState() => _MarkListItemState();
}

class _MarkListItemState extends State<_MarkListItem> {
  late TextEditingController _startController;
  late TextEditingController _endController;
  late TextEditingController _descController;
  late TextEditingController _suggController;
  late FocusNode _startFocus;
  late FocusNode _endFocus;
  late FocusNode _descFocus;
  late FocusNode _suggFocus;

  // Type options map
  final Map<int, String> _typeLabels = {
    1: 'Phoneme',
    2: 'Stress',
    3: 'Rhythm',
    4: 'Other',
  };

  // Type Colors map
  final Map<int, Color> _typeColors = {
    1: Colors.yellow.shade800,
    2: Colors.purple.shade700,
    3: Colors.deepOrange.shade900,
    4: Colors.blueGrey.shade700,
  };

  @override
  void initState() {
    super.initState();
    _startController = TextEditingController(
      text: widget.item.start.toStringAsFixed(3),
    );
    _endController = TextEditingController(
      text: widget.item.end.toStringAsFixed(3),
    );
    _descController = TextEditingController(text: widget.item.description);
    _suggController = TextEditingController(text: widget.item.suggestion);

    _startFocus = FocusNode()..addListener(_onTimeFocusChange);
    _endFocus = FocusNode()..addListener(_onTimeFocusChange);
    _descFocus = FocusNode()..addListener(_onContentFocusChange);
    _suggFocus = FocusNode()..addListener(_onContentFocusChange);
  }

  @override
  void didUpdateWidget(_MarkListItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Only update text if the value changed significantly and we don't have focus
    if ((widget.item.start - oldWidget.item.start).abs() > 0.001 &&
        !_startFocus.hasFocus) {
      _startController.text = widget.item.start.toStringAsFixed(3);
    }
    if ((widget.item.end - oldWidget.item.end).abs() > 0.001 &&
        !_endFocus.hasFocus) {
      _endController.text = widget.item.end.toStringAsFixed(3);
    }
    if (widget.item.description != oldWidget.item.description &&
        !_descFocus.hasFocus) {
      _descController.text = widget.item.description;
    }
    if (widget.item.suggestion != oldWidget.item.suggestion &&
        !_suggFocus.hasFocus) {
      _suggController.text = widget.item.suggestion;
    }
  }

  void _onTimeFocusChange() {
    if (!_startFocus.hasFocus && !_endFocus.hasFocus) {
      _commitTimeChanges();
    }
  }

  void _onContentFocusChange() {
    if (!_descFocus.hasFocus && !_suggFocus.hasFocus) {
      _commitContentChanges();
    }
  }

  void _commitTimeChanges() {
    final s = double.tryParse(_startController.text) ?? widget.item.start;
    final e = double.tryParse(_endController.text) ?? widget.item.end;
    if ((s - widget.item.start).abs() > 0.001 ||
        (e - widget.item.end).abs() > 0.001) {
      widget.onUpdate(s, e);
    }
  }

  void _commitContentChanges() {
    if (_descController.text != widget.item.description ||
        _suggController.text != widget.item.suggestion) {
      widget.onUpdateContent(
        widget.item.type,
        _descController.text,
        _suggController.text,
      );
    }
  }

  void _updateType(int? newType) {
    if (newType != null && newType != widget.item.type) {
      widget.onUpdateContent(
        newType,
        widget.item.description,
        widget.item.suggestion,
      );
    }
  }

  @override
  void dispose() {
    _startController.dispose();
    _endController.dispose();
    _descController.dispose();
    _suggController.dispose();
    _startFocus.dispose();
    _endFocus.dispose();
    _descFocus.dispose();
    _suggFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4.0),
      child: Padding(
        padding: const EdgeInsets.all(8.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Row 1: Index, Play, Time Inputs, Delete
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  width: 28,
                  height: 28,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.grey.shade400),
                  ),
                  child: Text(
                    '${widget.index + 1}',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Colors.black87,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  icon: const Icon(Icons.play_arrow),
                  onPressed: widget.onPlay,
                  tooltip: 'Play Segment',
                  iconSize: 20,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 80,
                  child: TextField(
                    controller: _startController,
                    focusNode: _startFocus,
                    decoration: const InputDecoration(
                      labelText: 'Start',
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 8,
                      ),
                      border: OutlineInputBorder(),
                    ),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onSubmitted: (_) => _commitTimeChanges(),
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 80,
                  child: TextField(
                    controller: _endController,
                    focusNode: _endFocus,
                    decoration: const InputDecoration(
                      labelText: 'End',
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 8,
                      ),
                      border: OutlineInputBorder(),
                    ),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onSubmitted: (_) => _commitTimeChanges(),
                    textAlign: TextAlign.center,
                  ),
                ),
                const Spacer(), // Push delete to right
                IconButton(
                  icon: const Icon(Icons.delete),
                  onPressed: widget.onDelete,
                  tooltip: 'Delete Mark',
                  iconSize: 20,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                ),
              ],
            ),

            const SizedBox(height: 8),

            // Row 2: Problem Type Choice Chips
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: _typeLabels.entries.map((entry) {
                  final bool isSelected = widget.item.type == entry.key;
                  final Color typeColor = _typeColors[entry.key]!;
                  final Color unselectedColor = typeColor.withValues(alpha: 0.15);
                  final Color textColor = isSelected
                      ? Colors.white
                      : typeColor.withValues(alpha: 0.8);

                  return Padding(
                    padding: const EdgeInsets.only(right: 8.0),
                    child: ChoiceChip(
                      label: Text(
                        entry.value,
                        style: TextStyle(
                          color: textColor,
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                      selected: isSelected,
                      onSelected: (bool selected) {
                        if (selected) {
                          _updateType(entry.key);
                        }
                      },
                      selectedColor: typeColor,
                      backgroundColor: unselectedColor,
                      checkmarkColor: Colors.white,
                      labelPadding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      visualDensity: VisualDensity.compact,
                      side: BorderSide
                          .none, // Remove border for cleaner look with background
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                      ),
                      padding: EdgeInsets.zero,
                    ),
                  );
                }).toList(),
              ),
            ),

            const SizedBox(height: 8),

            // Row 3: Description and Suggestion Text Fields
            Column(
              children: [
                TextField(
                  controller: _descController,
                  focusNode: _descFocus,
                  decoration: const InputDecoration(
                    labelText: 'Pronunciation Problem',
                    hintText: 'Describe the issue (e.g. replaced /l/ with /r/)',
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 8,
                    ),
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => _commitContentChanges(),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _suggController,
                  focusNode: _suggFocus,
                  decoration: const InputDecoration(
                    labelText: 'Improvement Suggestion',
                    hintText: 'How can the learner improve?',
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 8,
                    ),
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => _commitContentChanges(),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

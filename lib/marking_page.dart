import 'dart:convert';
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'mfa_timeline_widget.dart';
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
  final String audioPath; 
  final String text;      
  List<MarkItem> marks;
  
  bool get isMarked => marks.isNotEmpty; 
  
  MarkingTask({
    required this.id, 
    required this.audioPath, 
    required this.text, 
    List<MarkItem>? marks
  }) : marks = marks ?? [];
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
  
  AudioCacheEntry({
    required this.waveformData,
    required this.totalDuration,
    required this.audioBytes,
  });
}

class _MarkingPageState extends State<MarkingPage> {
  // Waveform Data
  List<double> _waveformData = [];
  double _totalDuration = 0.0;
  bool _isLoading = false;
  String? _errorMessage;
  Uint8List? _audioBytes;
  Source? _audioSource;
  Timer? _stopTimer;
  
  // Marking State
  bool _isMarkingMode = false;
  List<MarkItem> _highlightWindows = [];
  
  // Multi-Sentence State
  List<MarkingTask> _tasks = [];
  int _currentIndex = -1; // Start at -1 (Instructions)
  String? _loadedAudioPath;
  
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
  static const double _waveformHeight = 200.0;

  @override
  void initState() {
    super.initState();
    _initTasks();
  }

  void _initTasks() {
    // Generate 12 real tasks from assets/samples
    _tasks = List.generate(12, (index) {
      final int id = index + 1;
      return MarkingTask(
        id: id,
        audioPath: 'assets/samples/s$id.wav',
        text: 'Loading text...', // Will be loaded in _loadTask
      );
    });
    
    // Start at instructions
    _loadTask(-1);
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
      final String assetPath = _tasks[index].audioPath;
      final int id = _tasks[index].id;
      final String labPath = 'assets/samples/s$id.lab';

      print('[DEBUG] _loadTask($index): requesting $assetPath');

      // Load Text
      // ... (Text loading code remains same, omitted for brevity if possible, but replace tool needs context)
      // I will reissue the text loading part to be safe or just focus on audio part if I can match unique context
      // But _loadTask is one big block. I should rewrite the audio part.
      
      // Let's assume text loading is fine. I'll include it to be safe.
      try {
        final String textContent = await rootBundle.loadString(labPath);
        _tasks[index] = MarkingTask(
          id: id, 
          audioPath: assetPath, 
          text: textContent.trim(), 
          marks: _tasks[index].marks
        );
        if (_currentIndex == index) {
          setState(() => _textController.text = _tasks[index].text);
        }
      } catch (e) {
         // Fallback
      }

      // Audio Loading with Cache
      AudioCacheEntry? entry = _audioCache[assetPath];
      
      if (entry != null) {
        print('[DEBUG] _loadTask($index): Cache HIT for $assetPath');
      } else {
        print('[DEBUG] _loadTask($index): Cache MISS. Loading from asset...');
        final data = await rootBundle.load(assetPath);
        final bytes = data.buffer.asUint8List();
        entry = await _computeAudioData(bytes);
        _audioCache[assetPath] = entry;
      }

      // Apply Data
      if (_currentIndex == index) { // Ensure we are still on the same task
        setState(() {
          _waveformData = entry!.waveformData;
          _audioBytes = entry.audioBytes;
          _totalDuration = entry.totalDuration;
          _loadedAudioPath = assetPath;
          _isLoading = false;
        });
        
        // Setup Player
        String playerPath = assetPath;
        if (playerPath.startsWith('assets/')) {
           playerPath = playerPath.substring(7);
        }
        _audioSource = AssetSource(playerPath);
        await _player.setSource(_audioSource!);
        print('[DEBUG] _loadTask($index): Audio ready.');
      }
      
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
  Future<AudioCacheEntry> _computeAudioData(Uint8List bytes) async {
    // 1. Get Duration
    final metadata = AudioDataProcessor.getAudioMetadata(bytes);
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
    final waveform = await AudioDataProcessor.processAudioFileStream(
      bytes, 
      targetLength: 2000 
    );

    return AudioCacheEntry(
      waveformData: waveform,
      totalDuration: duration,
      audioBytes: bytes,
    );
  }

  // Keeping the old _processAudio signature for compatibility if needed elsewhere? 
  // users might have called _processAudio in _pickAudioFile.
  // I should update _pickAudioFile too.
  
  Future<void> _processAudio(Uint8List bytes, String name, {bool resetMarks = true}) async {
      final entry = await _computeAudioData(bytes);
      setState(() {
        _waveformData = entry.waveformData;
        _audioBytes = entry.audioBytes;
        _totalDuration = entry.totalDuration;
        if (resetMarks) {
          _highlightWindows = [];
        }
        _errorMessage = null;
      });
  }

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
    if (!_isMarkingMode || _dragStartSeconds == null || _currentDragSeconds == null) return;

    final double start = _dragStartSeconds!;
    final double end = _currentDragSeconds!;
    
    // Create new window (ensure start < end)
    final double actualStart = start < end ? start : end;
    final double actualEnd = start < end ? end : start;

    // Only add if duration is non-trivial (e.g. > 0.01s)
    if ((actualEnd - actualStart) > 0.01) {
      setState(() {
        _highlightWindows.add(MarkItem(start: actualStart, end: actualEnd, type: 0));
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
    
    if (!_scrollController.hasClients) return 0.0;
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

  Future<void> _exportMarks() async {
    if (_highlightWindows.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No marks to export')),
      );
      return;
    }

    try {
      // 1. Convert to JSON List
      // Structure: [ { "start": 1.2, "end": 2.5, "duration": 1.3, "type": 1, "description": "..." }, ... ]
      final List<Map<String, dynamic>> jsonList = _highlightWindows.map((window) {
        return window.toJson();
      }).toList();

      final String jsonString = jsonEncode(jsonList);

      // 2. Save File
      if (kIsWeb) {
         // TODO: Implement web download if needed, for now print
         print('Export JSON (Web):\n$jsonString');
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('JSON printed to console (Web)')),
          );
      }
    } catch (e) {
      print('[ERROR] Export failed: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Export failed: $e')),
      );
    }
  }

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
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error playing segment: $e')));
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
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error playing audio: $e')));
    }
  }


  void _showSubmitDialog() {
    // 1. Sync current state first
    if (_tasks.isNotEmpty && _currentIndex >= 0 && _currentIndex < _tasks.length) {
      _tasks[_currentIndex].marks = List.from(_highlightWindows);
    }
    
    // 2. Prepare JSON
    List<Map<String, dynamic>> allTasksJson = _tasks.map((task) {
      return {
        'id': task.id,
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
                child: SelectableText(jsonString, style: const TextStyle(fontFamily: 'Courier', fontSize: 12)),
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
              // TODO: Actual API call
              Navigator.pop(context);
              ScaffoldMessenger.of(context).showSnackBar(
                 const SnackBar(content: Text("Submission Simulated (Check Console for JSON)")),
              );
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
          _BulletPoint(text: 'Phoneme: incorrect or unclear sounds (e.g. vowels, consonants)'),
          _BulletPoint(text: 'Stress: unnatural word stress or sentence stress'),
          _BulletPoint(text: 'Rhythm: timing, syllable length, or overall flow'),
          _BulletPoint(text: 'Other: anything else that affects naturalness'),
          SizedBox(height: 24),
          Text(
            'How to annotate',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          SizedBox(height: 24),
          _BulletPoint(text: 'Play the audio and observe the waveform.'),
          _BulletPoint(text: 'Click the "Add Mark" button.'),
          _BulletPoint(text: 'Drag on the waveform to select the region containing the issue.'),
          _BulletPoint(text: 'Choose the type of issue and add a short description.'),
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
                _BulletPoint(text: 'How a native speaker would pronounce it differently'),
                _BulletPoint(text: 'What the learner could focus on to improve (especially if you have a background in linguistics or language education)'),
                SizedBox(height: 12),
                // Checkbox for linguistics background
                InkWell(
                  onTap: () => setState(() => _hasLinguisticsBackground = !_hasLinguisticsBackground),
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
                          onChanged: (val) => setState(() => _hasLinguisticsBackground = val ?? false),
                        ),
                        const Text("I have a background in linguistics or language education"),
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
            style: TextStyle(fontSize: 16, height: 1.5, fontWeight: FontWeight.w500),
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
              onPressed: _currentIndex > -1 ? () => _loadTask(_currentIndex - 1) : null,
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
                              color: _currentIndex == -1 ? Colors.blue : Colors.white,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: _currentIndex == -1 ? Colors.blue : Colors.grey.shade300,
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              Icons.info_outline,
                              size: 20,
                              color: _currentIndex == -1 ? Colors.white : Colors.black87,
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
                              color: isCurrent ? Colors.blue : (isMarked ? Colors.green.shade100 : Colors.white),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: isCurrent ? Colors.blue : (isMarked ? Colors.green : Colors.grey.shade300),
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              '${index + 1}',
                              style: TextStyle(
                                color: isCurrent ? Colors.white : (isMarked ? Colors.green.shade900 : Colors.black87),
                                fontWeight: (isCurrent || isMarked) ? FontWeight.bold : FontWeight.normal,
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
              onPressed: _currentIndex < _tasks.length - 1 ? () => _loadTask(_currentIndex + 1) : null,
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
    // Determine effective highlights to show (saved + current drag)
    final List<HighlightWindow> displayHighlights = _highlightWindows.map((m) => 
      HighlightWindow(m.start, m.end, type: m.type)
    ).toList();
    
    if (_dragStartSeconds != null && _currentDragSeconds != null) {
      final double s = _dragStartSeconds!;
      final double e = _currentDragSeconds!;
      displayHighlights.add(HighlightWindow(s < e ? s : e, s < e ? e : s, type: 0)); // Transient selection
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(_currentIndex == -1 
          ? 'Instructions' 
          : 'Sentence ${_currentIndex + 1} / ${_tasks.length}'),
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
            child: _currentIndex == -1 
               ? _buildInstructionPage()
               : Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32.0),
                  child: Column(
                    children: [
                      // Text Display Area
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8.0),
                        child: TextField(
                      controller: _textController,
                      decoration: const InputDecoration(
                        labelText: 'Audio Text',
                        border: OutlineInputBorder(),
                        hintText: 'Enter text here...',
                      ),
                      maxLines: null,
                      readOnly: true, // Make text readonly for now as it comes from task
                    ),
                  ),

                  // Waveform Area
                  Container(
                    height: _waveformHeight + 20, // Add some padding
                    color: Colors.grey.shade100,
                    child: _waveformData.isEmpty 
                      ? const Center(child: Text("Loading audio..."))
                      : Stack(
                          children: [
                            Positioned.fill(
                              child: MfaTimeline(
                                words: const [], // No words textgrid for mock
                                totalDuration: _totalDuration,
                                pixelsPerSecond: _pixelsPerSecond,
                                height: _waveformHeight,
                                waveformData: _waveformData,
                                highlightWindows: displayHighlights,
                                controller: _scrollController,
                              ),
                            ),
                            
                            if (_isMarkingMode)
                              Positioned.fill(
                                child: GestureDetector(
                                  behavior: HitTestBehavior.translucent, // Capture checks
                                  onHorizontalDragStart: _onDragStart,
                                  onHorizontalDragUpdate: _onDragUpdate,
                                  onHorizontalDragEnd: _onDragEnd,
                                  onTap: () {}, 
                                  child: Container(
                                    color: Colors.transparent, // Invisible overlay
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
                          onPressed: _waveformData.isEmpty ? null : _toggleMarkingMode,
                          icon: Icon(_isMarkingMode ? Icons.check : Icons.add_comment),
                          label: Text(_isMarkingMode ? 'Done Marking' : 'Add Mark'),
                          style: FilledButton.styleFrom(
                            backgroundColor: _isMarkingMode ? Theme.of(context).colorScheme.primaryContainer : null,
                            foregroundColor: _isMarkingMode ? Theme.of(context).colorScheme.onPrimaryContainer : null,
                          ),
                        ),
                        const SizedBox(width: 12),
                        OutlinedButton.icon(
                          onPressed: _highlightWindows.isEmpty ? null : _deleteLastMark,
                          icon: const Icon(Icons.undo),
                          label: const Text('Delete Last'),
                        ),
                        const SizedBox(width: 8),
                        TextButton(
                          onPressed: _highlightWindows.isEmpty ? null : _clearAllMarks,
                          child: const Text('Clear All'),
                        ),
                        const SizedBox(width: 12),
                        IconButton.filledTonal(
                          onPressed: _waveformData.isEmpty ? null : _playFullAudio,
                          icon: const Icon(Icons.play_circle_fill),
                          tooltip: 'Play Full Audio',
                        ),
                      ],
                    ),
                  ),
                  


                  if (_errorMessage != null)
                     Padding(
                       padding: const EdgeInsets.all(8.0),
                       child: Text(_errorMessage!, style: const TextStyle(color: Colors.red)),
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
                            separatorBuilder: (context, index) => const Divider(),
                            itemBuilder: (context, index) {
                              final window = _highlightWindows[index];
                              // Ensure robust access if list changed
                              if (index >= _highlightWindows.length) return const SizedBox.shrink();

                              return _MarkListItem(
                                key: ValueKey('mark_$index'), // Key to maintain state when list changes
                                index: index,
                                item: window,
                                onDelete: () {
                                  setState(() {
                                    _highlightWindows.removeAt(index);
                                  });
                                },
                                onUpdate: (newStart, newEnd) {
                                  setState(() {
                                    _highlightWindows[index].start = newStart;
                                    _highlightWindows[index].end = newEnd;
                                  });
                                },
                                onUpdateContent: (newType, newDesc, newSugg) {
                                   setState(() {
                                     _highlightWindows[index].type = newType;
                                     _highlightWindows[index].description = newDesc;
                                     _highlightWindows[index].suggestion = newSugg;
                                   });
                                },
                                onPlay: () => _playSegment(window.start, window.end),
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
          const Text("• ", style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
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
  final Function(int type, String description, String suggestion) onUpdateContent;

  const _MarkListItem({
    Key? key,
    required this.index,
    required this.item,
    required this.onDelete,
    required this.onPlay,
    required this.onUpdate,
    required this.onUpdateContent,
  }) : super(key: key);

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
    _startController = TextEditingController(text: widget.item.start.toStringAsFixed(3));
    _endController = TextEditingController(text: widget.item.end.toStringAsFixed(3));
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
    if ((widget.item.start - oldWidget.item.start).abs() > 0.001 && !_startFocus.hasFocus) {
       _startController.text = widget.item.start.toStringAsFixed(3);
    }
    if ((widget.item.end - oldWidget.item.end).abs() > 0.001 && !_endFocus.hasFocus) {
       _endController.text = widget.item.end.toStringAsFixed(3);
    }
    if (widget.item.description != oldWidget.item.description && !_descFocus.hasFocus) {
       _descController.text = widget.item.description;
    }
    if (widget.item.suggestion != oldWidget.item.suggestion && !_suggFocus.hasFocus) {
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
    if ((s - widget.item.start).abs() > 0.001 || (e - widget.item.end).abs() > 0.001) {
      widget.onUpdate(s, e);
    }
  }
  
  void _commitContentChanges() {
    if (_descController.text != widget.item.description || _suggController.text != widget.item.suggestion) {
      widget.onUpdateContent(widget.item.type, _descController.text, _suggController.text);
    }
  }
  
  void _updateType(int? newType) {
    if (newType != null && newType != widget.item.type) {
      widget.onUpdateContent(newType, widget.item.description, widget.item.suggestion);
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
                  child: Text('${widget.index + 1}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.black87)),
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
                      contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                      border: OutlineInputBorder(),
                    ),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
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
                      contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                      border: OutlineInputBorder(),
                    ),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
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
                  final Color unselectedColor = typeColor.withOpacity(0.15);
                  final Color textColor = isSelected ? Colors.white : typeColor.withOpacity(0.8);
                  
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
                      labelPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      visualDensity: VisualDensity.compact,
                      side: BorderSide.none, // Remove border for cleaner look with background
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
                    contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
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
                    contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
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

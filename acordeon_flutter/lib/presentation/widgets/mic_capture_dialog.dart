import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import '../../core/audio/acordeon_engine_ffi.dart';
import '../../core/theme/app_palette.dart';
import '../controllers/accordion_controller.dart';

enum _MicCaptureMode { melody, chord }

class _CapturedMicEvent {
  final int timeMs;
  final int durationMs;
  final int midi;
  final String noteName;
  final String chordSymbol;
  final String chordName;

  const _CapturedMicEvent({
    required this.timeMs,
    required this.durationMs,
    required this.midi,
    required this.noteName,
    required this.chordSymbol,
    required this.chordName,
  });

  _CapturedMicEvent copyWith({int? durationMs}) {
    return _CapturedMicEvent(
      timeMs: timeMs,
      durationMs: durationMs ?? this.durationMs,
      midi: midi,
      noteName: noteName,
      chordSymbol: chordSymbol,
      chordName: chordName,
    );
  }
}

class MicCaptureDialog extends ConsumerStatefulWidget {
  final bool embedded;

  const MicCaptureDialog({super.key, this.embedded = false});

  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (_) => const MicCaptureDialog(),
    );
  }

  @override
  ConsumerState<MicCaptureDialog> createState() => _MicCaptureDialogState();
}

class _RawMicFrame {
  final int timeMs;
  final double level;
  final int? midi;
  final String? noteName;
  final String? chordSymbol;
  final String chordName;

  const _RawMicFrame({
    required this.timeMs,
    required this.level,
    required this.midi,
    required this.noteName,
    required this.chordSymbol,
    required this.chordName,
  });
}

class _MicCaptureDialogState extends ConsumerState<MicCaptureDialog> {
  bool _isRecording = false;
  bool _isAnalyzing = false;
  bool _isPlayingAudio = false;
  bool _isPlayingPreview = false;
  Process? _audioProcess;
  File? _recordedWavFile;
  _MicCaptureMode _captureMode = _MicCaptureMode.melody;
  int _countdownPresetSec = 3;
  int _countdownRemainingSec = 0;
  Timer? _countdownTimer;
  Timer? _pollTimer;
  Timer? _previewTimer;
  double _level = 0.0;
  String? _liveNote;
  String? _liveChord;
  final Stopwatch _stopwatch = Stopwatch();
  final List<_RawMicFrame> _rawFrames = [];
  final List<_CapturedMicEvent> _events = [];
  int? _previewIndex;
  bool _hadSilenceSinceLastNote = true;
  List<File> _savedPlaylist = [];
  String? _playingPlaylistPath;

  @override
  void initState() {
    super.initState();
    _loadSavedPlaylist();
  }

  void _loadSavedPlaylist() {
    try {
      final dir = Directory(_getExportDirectory());
      if (!dir.existsSync()) return;
      final files = dir
          .listSync()
          .whereType<File>()
          .where((f) {
            final name = f.uri.pathSegments.last.toLowerCase();
            return name.startsWith('acordeon_captura_') &&
                (name.endsWith('.wav') || name.endsWith('.mid'));
          })
          .toList()
        ..sort(
          (a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()),
        );
      if (mounted) {
        setState(() => _savedPlaylist = files);
      }
    } catch (_) {}
  }

  Future<void> _togglePlayPlaylistFile(File file) async {
    if (_playingPlaylistPath == file.path && _isPlayingAudio) {
      _audioProcess?.kill();
      _audioProcess = null;
      if (mounted) {
        setState(() {
          _isPlayingAudio = false;
          _playingPlaylistPath = null;
        });
      }
      return;
    }
    if (!file.path.toLowerCase().endsWith('.wav')) return;
    _audioProcess?.kill();
    _stopPreview();
    setState(() {
      _isPlayingAudio = true;
      _playingPlaylistPath = file.path;
    });
    try {
      final path = file.path.replaceAll("'", "''");
      final proc = await Process.start('powershell', [
        '-NoProfile',
        '-Command',
        "(New-Object Media.SoundPlayer '$path').PlaySync()",
      ]);
      _audioProcess = proc;
      await proc.exitCode;
    } catch (_) {
    } finally {
      _audioProcess = null;
      if (mounted) {
        setState(() {
          _isPlayingAudio = false;
          _playingPlaylistPath = null;
        });
      }
    }
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _pollTimer?.cancel();
    _previewTimer?.cancel();
    _audioProcess?.kill();
    if (_isRecording) {
      AcordeonEngineFFI.instance.stopMicCapture();
    }
    super.dispose();
  }

  void _toggleRecording() {
    if (_isAnalyzing) return;

    if (_countdownRemainingSec > 0) {
      _countdownTimer?.cancel();
      _countdownTimer = null;
      setState(() => _countdownRemainingSec = 0);
      return;
    }

    if (_isRecording) {
      _pollTimer?.cancel();
      _pollTimer = null;
      _stopwatch.stop();
      AcordeonEngineFFI.instance.stopMicCapture();
      setState(() {
        _isRecording = false;
        _isAnalyzing = true;
        _level = 0.0;
      });
      Future.microtask(_analyzeRecordedFrames);
      return;
    }

    _stopPreview();
    if (_countdownPresetSec > 0) {
      setState(() => _countdownRemainingSec = _countdownPresetSec);
      _countdownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) {
          t.cancel();
          return;
        }
        if (_countdownRemainingSec <= 1) {
          t.cancel();
          _countdownTimer = null;
          setState(() => _countdownRemainingSec = 0);
          _beginMicCapture();
        } else {
          setState(() => _countdownRemainingSec--);
        }
      });
    } else {
      _beginMicCapture();
    }
  }

  void _beginMicCapture() {
    final started = AcordeonEngineFFI.instance.startMicCapture();
    if (!started) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'No se pudo iniciar el micrófono (requiere Windows y acordeon_engine.dll).',
            ),
            duration: Duration(seconds: 3),
          ),
        );
      }
      return;
    }

    _rawFrames.clear();
    _events.clear();
    _hadSilenceSinceLastNote = true;
    _stopwatch.reset();
    _stopwatch.start();
    setState(() {
      _isRecording = true;
      _liveNote = null;
      _liveChord = null;
    });

    _pollTimer = Timer.periodic(const Duration(milliseconds: 90), (_) {
      final raw = AcordeonEngineFFI.instance.pollMicDetectionJson();
      if (raw == null || !mounted) return;
      try {
        final map = jsonDecode(raw) as Map<String, dynamic>;
        final lvl = (map['level'] as num?)?.toDouble() ?? 0.0;
        final midi = (map['midi'] as num?)?.toInt();
        final noteName = map['noteName'] as String?;
        final chordSymbol = map['chordSymbol'] as String?;
        final chordName = map['chordName'] as String? ?? '';
        final elapsed = _stopwatch.elapsedMilliseconds;

        _rawFrames.add(
          _RawMicFrame(
            timeMs: elapsed,
            level: lvl.clamp(0.0, 1.0),
            midi: midi,
            noteName: noteName,
            chordSymbol: chordSymbol,
            chordName: chordName,
          ),
        );

        setState(() {
          _level = lvl.clamp(0.0, 1.0);
        });
      } catch (_) {}
    });
  }

  void _analyzeRecordedFrames() {
    final analyzed = <_CapturedMicEvent>[];
    _hadSilenceSinceLastNote = true;

    for (final f in _rawFrames) {
      final hasSignal = f.level >= 0.012;
      final validEvent = _captureMode == _MicCaptureMode.chord
          ? (hasSignal &&
              f.chordSymbol != null &&
              f.chordSymbol!.isNotEmpty &&
              f.midi != null)
          : (hasSignal && f.midi != null && f.noteName != null);

      if (validEvent) {
        final last = analyzed.isNotEmpty ? analyzed.last : null;
        final isDifferent = _captureMode == _MicCaptureMode.chord
            ? (last == null || last.chordSymbol != f.chordSymbol)
            : (last == null || last.midi != f.midi);

        if (isDifferent || _hadSilenceSinceLastNote) {
          if (last != null) {
            final dur = (f.timeMs - last.timeMs).clamp(90, 10000);
            analyzed[analyzed.length - 1] = last.copyWith(durationMs: dur);
          }
          analyzed.add(
            _CapturedMicEvent(
              timeMs: f.timeMs,
              durationMs: 120,
              midi: f.midi!,
              noteName: f.noteName ?? f.chordSymbol ?? '',
              chordSymbol: f.chordSymbol ?? '',
              chordName: f.chordName,
            ),
          );
          _hadSilenceSinceLastNote = false;
        } else {
          final dur = (f.timeMs - last.timeMs).clamp(120, 10000);
          analyzed[analyzed.length - 1] = last.copyWith(durationMs: dur);
        }
      } else {
        _hadSilenceSinceLastNote = true;
      }
    }

    if (analyzed.isNotEmpty) {
      final last = analyzed.last;
      final totalMs = _stopwatch.elapsedMilliseconds;
      final dur = (totalMs - last.timeMs).clamp(120, 10000);
      analyzed[analyzed.length - 1] = last.copyWith(durationMs: dur);
    }

    if (!mounted) return;
    setState(() {
      _events
        ..clear()
        ..addAll(analyzed);
      _liveNote = analyzed.isNotEmpty ? analyzed.last.noteName : null;
      _liveChord = analyzed.isNotEmpty && analyzed.last.chordSymbol.isNotEmpty
          ? analyzed.last.chordSymbol
          : null;
      _isAnalyzing = false;
    });
    if (analyzed.isNotEmpty) {
      _prepareRecordedTrackWav();
    }
  }

  Future<void> _prepareRecordedTrackWav() async {
    final ts = DateTime.now().millisecondsSinceEpoch;
    final file = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}acordeon_pista_$ts.wav',
    );
    final savedRaw = AcordeonEngineFFI.instance.saveMicWav(file.path);
    if (!savedRaw) {
      final bytes = _buildWavBytes();
      if (bytes == null) return;
      await file.writeAsBytes(bytes);
    }
    if (mounted) {
      setState(() => _recordedWavFile = file);
    }
  }

  Future<void> _togglePlayRecordedAudio() async {
    if (_isPlayingAudio) {
      _audioProcess?.kill();
      _audioProcess = null;
      if (mounted) setState(() => _isPlayingAudio = false);
      return;
    }
    if (_recordedWavFile == null || !_recordedWavFile!.existsSync()) {
      await _prepareRecordedTrackWav();
    }
    final file = _recordedWavFile;
    if (file == null || !file.existsSync()) return;

    _stopPreview();
    setState(() => _isPlayingAudio = true);
    try {
      final path = file.path.replaceAll("'", "''");
      final proc = await Process.start('powershell', [
        '-NoProfile',
        '-Command',
        "(New-Object Media.SoundPlayer '$path').PlaySync()",
      ]);
      _audioProcess = proc;
      await proc.exitCode;
    } catch (_) {
    } finally {
      _audioProcess = null;
      if (mounted) setState(() => _isPlayingAudio = false);
    }
  }

  void _stopPreview() {
    _previewTimer?.cancel();
    _previewTimer = null;
    if (mounted) {
      setState(() {
        _isPlayingPreview = false;
        _previewIndex = null;
      });
    }
  }

  void _playPreviewOnDiapason() {
    if (_events.isEmpty || _isPlayingPreview) return;
    final notifier = ref.read(accordionSimulatorProvider.notifier);
    setState(() {
      _isPlayingPreview = true;
      _previewIndex = 0;
    });

    var idx = 0;
    void step() {
      if (!mounted || !_isPlayingPreview || idx >= _events.length) {
        _stopPreview();
        return;
      }
      final ev = _events[idx];
      setState(() => _previewIndex = idx);
      if (_captureMode == _MicCaptureMode.chord && ev.chordSymbol.isNotEmpty) {
        notifier.setFreeChordRoot(ev.midi % 12);
        notifier.setFreeChordType(_inferChordType(ev.chordSymbol));
        notifier.playFreeChord();
      } else {
        notifier.previewScaleNote(ev.midi, idx);
      }
      final int delayMs;
      if (idx + 1 < _events.length) {
        delayMs = (_events[idx + 1].timeMs - ev.timeMs).clamp(60, 4000);
      } else {
        delayMs = ev.durationMs.clamp(180, 2000);
      }
      idx++;
      _previewTimer = Timer(Duration(milliseconds: delayMs), step);
    }

    final initialDelayMs = _events.first.timeMs.clamp(0, 600);
    if (initialDelayMs > 40) {
      _previewTimer = Timer(Duration(milliseconds: initialDelayMs), step);
    } else {
      step();
    }
  }

  void _deleteEventAt(int index) {
    if (_isRecording || _isAnalyzing || _isPlayingPreview) return;
    setState(() => _events.removeAt(index));
  }

  void _clearAllEvents() {
    if (_isRecording || _isAnalyzing || _isPlayingPreview) return;
    setState(() {
      _rawFrames.clear();
      _events.clear();
      _liveNote = null;
      _liveChord = null;
    });
  }

  Future<void> _importAudioOrMidi() async {
    final res = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['mid', 'midi', 'mp3', 'wav'],
    );
    final path = res.isNotEmpty ? res.first.path : null;
    if (path == null) return;
    final file = File(path);
    if (!file.existsSync()) return;

    final lower = path.toLowerCase();
    if (lower.endsWith('.wav') || lower.endsWith('.mp3')) {
      setState(() {
        if (!_savedPlaylist.any((f) => f.path == file.path)) {
          _savedPlaylist.insert(0, file);
        }
        if (lower.endsWith('.wav')) {
          _recordedWavFile = file;
        }
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Archivo importado: ${file.uri.pathSegments.last}')),
        );
      }
    } else if (lower.endsWith('.mid') || lower.endsWith('.midi')) {
      final bytes = await file.readAsBytes();
      final imported = _parseSimpleMidi(bytes);
      if (mounted) {
        setState(() {
          _events
            ..clear()
            ..addAll(imported);
          if (!_savedPlaylist.any((f) => f.path == file.path)) {
            _savedPlaylist.insert(0, file);
          }
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'MIDI importado (${imported.length} notas): ${file.uri.pathSegments.last}',
            ),
          ),
        );
      }
    }
  }

  List<_CapturedMicEvent> _parseSimpleMidi(Uint8List bytes) {
    final result = <_CapturedMicEvent>[];
    if (bytes.length < 14) return result;
    const noteNames = [
      'Do', 'Do♯', 'Re', 'Mi♭', 'Mi', 'Fa',
      'Fa♯', 'Sol', 'Sol♯', 'La', 'Si♭', 'Si',
    ];
    // Escaneo ligero de eventos Note On (0x90..0x9F) para vista previa en diapasón
    var timeMs = 0;
    for (var i = 14; i + 2 < bytes.length; i++) {
      final status = bytes[i];
      if ((status & 0xF0) == 0x90 && bytes[i + 2] > 0) {
        final midi = bytes[i + 1].clamp(0, 127);
        final name = '${noteNames[midi % 12]}${(midi ~/ 12) - 1}';
        result.add(
          _CapturedMicEvent(
            timeMs: timeMs,
            durationMs: 280,
            midi: midi,
            noteName: name,
            chordSymbol: '',
            chordName: '',
          ),
        );
        timeMs += 280;
        i += 2;
      }
    }
    return result;
  }

  String _getExportDirectory() {
    final home = Platform.environment['USERPROFILE'] ??
        Platform.environment['HOME'] ??
        Directory.current.path;
    final downloads = Directory('$home${Platform.pathSeparator}Downloads');
    return downloads.existsSync() ? downloads.path : Directory.current.path;
  }

  Future<void> _exportMidi() async {
    if (_events.isEmpty) return;
    final track = BytesBuilder();
    // Set Tempo: 120 BPM = 500,000 us/beat (0x07A120), PPQ = 500 -> 1 tick = 1 ms
    track.add([0x00, 0xFF, 0x51, 0x03, 0x07, 0xA1, 0x20]);

    final midiEvents = <({int tick, List<int> data})>[];
    for (final ev in _events) {
      final start = ev.timeMs.clamp(0, 600000);
      final end = (start + ev.durationMs.clamp(80, 10000));
      final note = ev.midi.clamp(0, 127);
      midiEvents.add((tick: start, data: [0x90, note, 100]));
      midiEvents.add((tick: end, data: [0x80, note, 0]));
    }
    midiEvents.sort((a, b) => a.tick.compareTo(b.tick));

    var lastTick = 0;
    for (final me in midiEvents) {
      final delta = (me.tick - lastTick).clamp(0, 0x0FFFFFFF);
      lastTick = me.tick;
      _writeVarLen(track, delta);
      track.add(me.data);
    }
    // End of track
    track.add([0x00, 0xFF, 0x2F, 0x00]);

    final trackBytes = track.toBytes();
    final header = BytesBuilder()
      ..add(ascii.encode('MThd'))
      ..add([0x00, 0x00, 0x00, 0x06]) // header length
      ..add([0x00, 0x00]) // format 0
      ..add([0x00, 0x01]) // 1 track
      ..add([0x01, 0xF4]) // 500 PPQ (1 tick = 1 ms at 120 BPM)
      ..add(ascii.encode('MTrk'))
      ..add([
        (trackBytes.length >> 24) & 0xFF,
        (trackBytes.length >> 16) & 0xFF,
        (trackBytes.length >> 8) & 0xFF,
        trackBytes.length & 0xFF,
      ])
      ..add(trackBytes);

    final dir = _getExportDirectory();
    final ts = DateTime.now().millisecondsSinceEpoch;
    final file = File('$dir${Platform.pathSeparator}acordeon_captura_$ts.mid');
    await file.writeAsBytes(header.toBytes());
    _loadSavedPlaylist();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('MIDI guardado en: ${file.path}')),
      );
    }
  }

  void _writeVarLen(BytesBuilder out, int value) {
    var buffer = value & 0x7F;
    while ((value >>= 7) > 0) {
      buffer <<= 8;
      buffer |= (value & 0x7F) | 0x80;
    }
    while (true) {
      out.addByte(buffer & 0xFF);
      if ((buffer & 0x80) != 0) {
        buffer >>= 8;
      } else {
        break;
      }
    }
  }

  Uint8List? _buildWavBytes() {
    if (_events.isEmpty) return null;
    const sampleRate = 44100;
    final totalMs = _events
        .map((e) => e.timeMs + e.durationMs)
        .reduce((a, b) => a > b ? a : b) + 250;
    final totalSamples = ((totalMs * sampleRate) / 1000).ceil();
    final mix = Float64List(totalSamples);

    for (final ev in _events) {
      final freq = 440.0 * math.pow(2.0, (ev.midi - 69) / 12.0);
      final startSample = ((ev.timeMs * sampleRate) / 1000).round();
      final durSamples = ((ev.durationMs * sampleRate) / 1000).round();
      for (var i = 0; i < durSamples; i++) {
        final idx = startSample + i;
        if (idx >= totalSamples) break;
        final t = i / sampleRate;
        final attack = (i / (0.015 * sampleRate)).clamp(0.0, 1.0);
        final release = ((durSamples - i) / (0.04 * sampleRate)).clamp(0.0, 1.0);
        final env = attack * release;
        // Timbre rico tipo acordeón (fundamental + armónicos 2x y 3x)
        final sample = 0.65 * math.sin(2 * math.pi * freq * t) +
            0.25 * math.sin(2 * math.pi * freq * 2 * t) +
            0.10 * math.sin(2 * math.pi * freq * 3 * t);
        mix[idx] += sample * env * 0.45;
      }
    }

    final pcm = BytesBuilder();
    for (var i = 0; i < totalSamples; i++) {
      final v = (mix[i].clamp(-1.0, 1.0) * 32767).round();
      pcm.addByte(v & 0xFF);
      pcm.addByte((v >> 8) & 0xFF);
    }
    final pcmBytes = pcm.toBytes();
    final dataSize = pcmBytes.length;
    final fileSize = 36 + dataSize;
    final wav = BytesBuilder()
      ..add(ascii.encode('RIFF'))
      ..add([
        fileSize & 0xFF,
        (fileSize >> 8) & 0xFF,
        (fileSize >> 16) & 0xFF,
        (fileSize >> 24) & 0xFF,
      ])
      ..add(ascii.encode('WAVEfmt '))
      ..add([16, 0, 0, 0, 1, 0, 1, 0]) // PCM, mono
      ..add([
        sampleRate & 0xFF,
        (sampleRate >> 8) & 0xFF,
        (sampleRate >> 16) & 0xFF,
        (sampleRate >> 24) & 0xFF,
      ])
      ..add([
        (sampleRate * 2) & 0xFF,
        ((sampleRate * 2) >> 8) & 0xFF,
        ((sampleRate * 2) >> 16) & 0xFF,
        ((sampleRate * 2) >> 24) & 0xFF,
      ])
      ..add([2, 0, 16, 0]) // block align 2, 16-bit
      ..add(ascii.encode('data'))
      ..add([
        dataSize & 0xFF,
        (dataSize >> 8) & 0xFF,
        (dataSize >> 16) & 0xFF,
        (dataSize >> 24) & 0xFF,
      ])
      ..add(pcmBytes);

    return wav.toBytes();
  }

  Future<void> _exportWav() async {
    final dir = _getExportDirectory();
    final ts = DateTime.now().millisecondsSinceEpoch;
    final file = File('$dir${Platform.pathSeparator}acordeon_captura_$ts.wav');
    final savedRaw = AcordeonEngineFFI.instance.saveMicWav(file.path);
    if (!savedRaw) {
      final bytes = _buildWavBytes();
      if (bytes == null) return;
      await file.writeAsBytes(bytes);
    }
    _loadSavedPlaylist();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Audio WAV guardado en: ${file.path}')),
      );
    }
  }

  String _inferChordType(String symbol) {
    final s = symbol.trim();
    if (s.endsWith('maj7')) return 'maj7';
    if (s.endsWith('m7')) return 'm7';
    if (s.endsWith('dim')) return 'dim';
    if (s.endsWith('aug')) return 'aug';
    if (s.endsWith('7')) return '7';
    if (s.endsWith('m') && !s.endsWith('dim')) return 'minor';
    return 'major';
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    final content = ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 500),
        child: Column(
          children: [
            // Cabecera (oculta cuando está embebido en Centro de Audio)
            if (!widget.embedded)
              Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
              decoration: BoxDecoration(
                color: palette.surfaceMuted,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(14),
                ),
                border: Border(bottom: BorderSide(color: palette.borderSubtle)),
              ),
              child: Row(
                children: [
                  FaIcon(
                    FontAwesomeIcons.microphone,
                    size: 16,
                    color: _isRecording
                        ? const Color(0xFFDC2626)
                        : palette.tintBlueText,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Captura de Acordeón Real (IA + Rust DSP)',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w900,
                        color: palette.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: FaIcon(
                      FontAwesomeIcons.xmark,
                      size: 14,
                      color: palette.textMuted,
                    ),
                  ),
                ],
              ),
            ),

            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Barra superior: Melodía, Acorde y Grabar (cuadrados)
                  Row(
                    children: [
                      _ModeSquareBtn(
                        label: 'Melodía',
                        icon: FontAwesomeIcons.music,
                        selected: _captureMode == _MicCaptureMode.melody,
                        enabled: !_isRecording && !_isAnalyzing && !_isPlayingPreview,
                        onTap: () {
                          setState(() => _captureMode = _MicCaptureMode.melody);
                          if (_rawFrames.isNotEmpty) _analyzeRecordedFrames();
                        },
                      ),
                      const SizedBox(width: 8),
                      _ModeSquareBtn(
                        label: 'Acorde',
                        icon: FontAwesomeIcons.layerGroup,
                        selected: _captureMode == _MicCaptureMode.chord,
                        enabled: !_isRecording && !_isAnalyzing && !_isPlayingPreview,
                        onTap: () {
                          setState(() => _captureMode = _MicCaptureMode.chord);
                          if (_rawFrames.isNotEmpty) _analyzeRecordedFrames();
                        },
                      ),
                      const Spacer(),
                      InkWell(
                        key: const ValueKey('mic_modal_record_btn'),
                        onTap: _isAnalyzing ? null : _toggleRecording,
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          width: 64,
                          height: 56,
                          decoration: BoxDecoration(
                            color: const Color(0xFFDC2626),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: const Color(0xFF991B1B),
                              width: 1.2,
                            ),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              FaIcon(
                                _isRecording
                                    ? FontAwesomeIcons.stop
                                    : (_countdownRemainingSec > 0
                                        ? FontAwesomeIcons.xmark
                                        : FontAwesomeIcons.microphone),
                                size: 15,
                                color: Colors.white,
                              ),
                              const SizedBox(height: 3),
                              Text(
                                _isAnalyzing
                                    ? 'Analiz...'
                                    : (_countdownRemainingSec > 0
                                        ? '${_countdownRemainingSec}s'
                                        : (_isRecording ? 'Detener' : 'Grabar')),
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  // Temporizador previo a grabar (personalizable)
                  Row(
                    children: [
                      Text(
                        'Temporizador:',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: palette.textSecondary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      for (final sec in const [0, 3, 5, 10])
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(
                              sec == 0 ? '0s' : '${sec}s',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: _countdownPresetSec == sec
                                    ? palette.tintBlueText
                                    : palette.textPrimary,
                              ),
                            ),
                            selected: _countdownPresetSec == sec,
                            onSelected: (_isRecording ||
                                    _isAnalyzing ||
                                    _countdownRemainingSec > 0)
                                ? null
                                : (_) => setState(
                                    () => _countdownPresetSec = sec,
                                  ),
                            visualDensity: VisualDensity.compact,
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  // Controles de grabación y nivel
                  Row(
                    children: [
                      ElevatedButton.icon(
                        key: const ValueKey('mic_modal_record_btn'),
                        onPressed: _isAnalyzing ? null : _toggleRecording,
                        icon: FaIcon(
                          _isRecording
                              ? FontAwesomeIcons.stop
                              : (_countdownRemainingSec > 0
                                  ? FontAwesomeIcons.xmark
                                  : FontAwesomeIcons.microphone),
                          size: 12,
                        ),
                        label: Text(
                          _isAnalyzing
                              ? 'Analizando...'
                              : (_countdownRemainingSec > 0
                                  ? 'Cancelar ($_countdownRemainingSec s)'
                                  : (_isRecording ? 'Detener' : 'Grabar')),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _isRecording
                              ? const Color(0xFFDC2626)
                              : const Color(0xFF0284C7),
                          foregroundColor: palette.onSolidAccent,
                        ),
                      ),
                      const SizedBox(width: 10),
                      ElevatedButton.icon(
                        key: const ValueKey('mic_modal_preview_btn'),
                        onPressed: _events.isEmpty || _isRecording
                            ? null
                            : (_isPlayingPreview
                                ? _stopPreview
                                : _playPreviewOnDiapason),
                        icon: FaIcon(
                          _isPlayingPreview
                              ? FontAwesomeIcons.stop
                              : FontAwesomeIcons.play,
                          size: 11,
                        ),
                        label: Text(
                          _isPlayingPreview
                              ? 'Detener vista'
                              : 'Reproducir en Diapasón',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF16A34A),
                          foregroundColor: palette.onSolidAccent,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // Medidor de nivel + lectura en vivo
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: palette.surfaceMuted,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: palette.borderSubtle),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        LinearProgressIndicator(
                          value: (_level * 4.0).clamp(0.0, 1.0),
                          minHeight: 6,
                          backgroundColor: palette.surfaceSunken,
                          color: _isRecording
                              ? const Color(0xFF16A34A)
                              : palette.border,
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Nota: ${_liveNote ?? '—'}',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w900,
                                color: palette.textPrimary,
                              ),
                            ),
                            Text(
                              'Acorde (IA): ${_liveChord ?? '—'}',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w900,
                                color: palette.tintBlueText,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // Vista previa de la secuencia capturada
            Expanded(
              child: _events.isEmpty
                  ? Center(
                      child: Text(
                        'Presiona Grabar y toca tu acordeón real.\nLas notas y acordes aparecerán aquí para reproducirlos en el diapasón.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: palette.textMuted,
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                      itemCount: _events.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 4),
                      itemBuilder: (context, idx) {
                        final ev = _events[idx];
                        final isPlaying = _previewIndex == idx;
                        return InkWell(
                          onTap: () => ref
                              .read(accordionSimulatorProvider.notifier)
                              .previewScaleNote(ev.midi, idx),
                          borderRadius: BorderRadius.circular(7),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: isPlaying
                                  ? palette.tintGreen
                                  : palette.surfaceMuted,
                              borderRadius: BorderRadius.circular(7),
                              border: Border.all(
                                color: isPlaying
                                    ? palette.tintGreenBorder
                                    : palette.borderSubtle,
                              ),
                            ),
                            child: Row(
                              children: [
                                Text(
                                  '${(ev.timeMs / 1000.0).toStringAsFixed(2)}s',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontFamily: 'monospace',
                                    color: palette.textMuted,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  ev.noteName,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w900,
                                    color: palette.textPrimary,
                                  ),
                                ),
                                const Spacer(),
                                if (ev.chordSymbol.isNotEmpty)
                                  Text(
                                    '${ev.chordSymbol} (${ev.chordName})',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: palette.tintBlueText,
                                    ),
                                  ),
                                const SizedBox(width: 6),
                                InkWell(
                                  onTap: () => _deleteEventAt(idx),
                                  child: Padding(
                                    padding: const EdgeInsets.all(2),
                                    child: FaIcon(
                                      FontAwesomeIcons.trashCan,
                                      size: 11,
                                      color: palette.textMuted,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
            if (_savedPlaylist.isNotEmpty)
              Container(
                height: 112,
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
                decoration: BoxDecoration(
                  color: palette.surfaceMuted.withValues(alpha: 0.55),
                  border: Border(top: BorderSide(color: palette.borderSubtle)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Audios guardados (Playlist · ${_savedPlaylist.length})',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: palette.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Expanded(
                      child: ListView.separated(
                        itemCount: _savedPlaylist.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 3),
                        itemBuilder: (context, idx) {
                          final file = _savedPlaylist[idx];
                          final name = file.uri.pathSegments.last;
                          final isWav = name.toLowerCase().endsWith('.wav');
                          final isPlaying =
                              _playingPlaylistPath == file.path &&
                                  _isPlayingAudio;
                          return Row(
                            children: [
                              FaIcon(
                                isWav
                                    ? FontAwesomeIcons.waveSquare
                                    : FontAwesomeIcons.fileAudio,
                                size: 11,
                                color: palette.tintBlueText,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  name,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: isPlaying
                                        ? FontWeight.w800
                                        : FontWeight.w500,
                                    color: isPlaying
                                        ? palette.tintBlueText
                                        : palette.textPrimary,
                                  ),
                                ),
                              ),
                              if (isWav)
                                InkWell(
                                  onTap: () => _togglePlayPlaylistFile(file),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    child: FaIcon(
                                      isPlaying
                                          ? FontAwesomeIcons.stop
                                          : FontAwesomeIcons.play,
                                      size: 11,
                                      color: isPlaying
                                          ? const Color(0xFFDC2626)
                                          : palette.tintBlueText,
                                    ),
                                  ),
                                ),
                              InkWell(
                                onTap: () {
                                  try {
                                    file.deleteSync();
                                    _loadSavedPlaylist();
                                  } catch (_) {}
                                },
                                child: Padding(
                                  padding: const EdgeInsets.all(2),
                                  child: FaIcon(
                                    FontAwesomeIcons.trashCan,
                                    size: 11,
                                    color: palette.textMuted,
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            // Barra inferior de edición y exportación
            Container(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
              decoration: BoxDecoration(
                color: palette.surfaceMuted,
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(14),
                ),
                border: Border(top: BorderSide(color: palette.borderSubtle)),
              ),
              child: Row(
                children: [
                  TextButton.icon(
                    onPressed: _events.isEmpty ? null : _clearAllEvents,
                    icon: const FaIcon(FontAwesomeIcons.eraser, size: 11),
                    label: const Text('Limpiar', style: TextStyle(fontSize: 11)),
                  ),
                  const SizedBox(width: 4),
                  OutlinedButton.icon(
                    onPressed: (_isRecording || _isAnalyzing)
                        ? null
                        : _importAudioOrMidi,
                    icon: const FaIcon(FontAwesomeIcons.fileImport, size: 11),
                    label: const Text('Importar', style: TextStyle(fontSize: 11)),
                  ),
                  const Spacer(),
                  ElevatedButton.icon(
                    onPressed: _events.isEmpty ? null : _togglePlayRecordedAudio,
                    icon: FaIcon(
                      _isPlayingAudio
                          ? FontAwesomeIcons.stop
                          : FontAwesomeIcons.headphones,
                      size: 11,
                    ),
                    label: Text(
                      _isPlayingAudio ? 'Detener audio' : 'Escuchar pista',
                      style: const TextStyle(fontSize: 11),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _isPlayingAudio
                          ? const Color(0xFFDC2626)
                          : const Color(0xFF0284C7),
                      foregroundColor: palette.onSolidAccent,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton.icon(
                    onPressed: _events.isEmpty ? null : _exportMidi,
                    icon: const FaIcon(FontAwesomeIcons.fileAudio, size: 11),
                    label: const Text('MIDI', style: TextStyle(fontSize: 11)),
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton.icon(
                    onPressed: _events.isEmpty ? null : _exportWav,
                    icon: const FaIcon(FontAwesomeIcons.waveSquare, size: 11),
                    label: const Text('WAV', style: TextStyle(fontSize: 11)),
                  ),
                ],
              ),
            ),
          ],
        ),
    );
    if (widget.embedded) return content;
    return Dialog(
      backgroundColor: palette.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: content,
    );
  }
}

class _ModeChip extends StatelessWidget {
  final String label;
  final FaIconData icon;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  const _ModeChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? palette.tintBlue : palette.surfaceMuted,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? palette.tintBlueBorder : palette.border,
            width: selected ? 1.4 : 1.0,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            FaIcon(
              icon,
              size: 12,
              color: selected ? palette.tintBlueText : palette.textSecondary,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  color: selected ? palette.tintBlueText : palette.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const StickCutStudioApp());
}

class StickCutStudioApp extends StatelessWidget {
  const StickCutStudioApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'StickCut Studio v5.1',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0B0D14),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFFFF3366),
          secondary: Color(0xFF00D4FF),
          surface: Color(0xFF141824),
        ),
      ),
      home: const StudioHomePage(),
    );
  }
}

class DirectorCue {
  final double start;
  final double end;
  final String mood;
  final String body;
  const DirectorCue({
    required this.start,
    required this.end,
    required this.mood,
    required this.body,
  });
}

class StageOverlayItem {
  String id;
  String type; // 'text' | 'sticker' | 'photo'
  String content;
  ui.Image? image;
  double x; // 0..1
  double y; // 0..1
  double size;
  Color color;
  StageOverlayItem({
    required this.id,
    required this.type,
    required this.content,
    this.image,
    this.x = 0.5,
    this.y = 0.16,
    this.size = 28,
    this.color = Colors.white,
  });
}

class StudioHomePage extends StatefulWidget {
  const StudioHomePage({super.key});

  @override
  State<StudioHomePage> createState() => _StudioHomePageState();
}

class _StudioHomePageState extends State<StudioHomePage> {
  static const MethodChannel _bgChannel = MethodChannel('stickcut.studio/bg_export');

  // Bundled & Custom Images
  ui.Image? _animeBossImg;
  ui.Image? _origBossImg;
  ui.Image? _customCharImg;
  ui.Image? _bgPhotoImg;

  // Scene & Background Controls (Restored BG Blur, Dim, Zoom, Filters!)
  String _charMode = 'anime_boss'; // anime_boss | boss | stick | custom
  String _mood = 'normal';
  String _aspectRatioKey = '16:9';
  String _bgPreset = 'studio_dark';
  String _cameraMotion = 'static';
  double _bgBlur = 0.0; // 0..20 px
  double _bgDim = 0.0; // 0..0.85
  double _bgZoom = 1.0; // 1.0..2.0
  String _colorFilter = 'none'; // none | cinema | warm | cool | bw | vivid
  double _vignette = 0.22;

  // Character Controls
  double _charX = 0.5;
  double _charY = 0.56;
  double _charScale = 0.80;
  bool _naturalMotion = true;
  bool _charFlip = false;

  // Dual-Track Audio Mixer
  final AudioPlayer _voicePlayer = AudioPlayer();
  final AudioPlayer _songPlayer = AudioPlayer();
  Uint8List? _voiceBytes;
  String _voiceName = '';
  double _voiceTrimStart = 0.0;
  Uint8List? _songBytes;
  String _songName = '';
  double _voiceVol = 1.0;
  double _songVol = 0.24;
  bool _songLoop = true;
  bool _songAutoDuck = true;
  bool _voiceMuted = false;
  bool _songMuted = false;

  // Playback & Timeline
  bool _isPlaying = false;
  bool _isDemoPlaying = false;
  double _currentTime = 0.0;
  double _duration = 15.0;
  double _playbackSpeed = 1.0;
  Timer? _loopTimer;
  DateTime _lastTick = DateTime.now();

  // Live Lip-Sync
  String _viseme = 'closed';
  double _intensity = 0.0;

  // AI Director
  final TextEditingController _groqKeyCtrl = TextEditingController();
  final TextEditingController _storyScriptCtrl = TextEditingController();
  final TextEditingController _signalCtrl = TextEditingController(
    text: '0-3 | happy | lean_in\n'
        '3-6 | thinking | neutral\n'
        '6-9.5 | normal | lean_in\n'
        '9.5-12.5 | angry | lean_forward\n'
        '12.5-15 | surprised | lean_back',
  );
  List<DirectorCue> _cues = [];
  bool _isAiLoading = false;
  String _aiStatus = 'Ready — Upload MP3 or tap 15s Acting Demo.';

  // Overlays (Text, Stickers, PIP Photos)
  final List<StageOverlayItem> _overlays = [];
  String? _selectedOverlayId;
  final TextEditingController _newTextCtrl = TextEditingController();
  Color _newTextColor = Colors.white;

  // 6 Tool Tabs: 0 AI Dir, 1 Templates, 2 BG, 3 Char, 4 Audio, 5 FX/PIP
  int _activeTab = 2; // Open BG tab by default so Blur/Dim/Zoom are immediately visible

  // Export State (Real Hardware Surface MP4 + Lock-Screen Notification)
  int _exportQuality = 720;
  int _exportFps = 24;
  bool _isExporting = false;
  bool _exportCancelled = false;
  int _exportPct = 0;
  String _exportStatus = '';
  String _exportSavedPath = '';
  String _exportEta = '--';
  bool _bgServiceActiveBadge = false;

  bool get _isAndroid => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  void initState() {
    super.initState();
    _loadBundledAssets();
    _setupAudioListeners();
  }

  Future<void> _loadBundledAssets() async {
    try {
      final animeData = await rootBundle.load('assets/anime_boss.png');
      final animeCodec = await ui.instantiateImageCodec(animeData.buffer.asUint8List());
      final animeFrame = await animeCodec.getNextFrame();
      final bossData = await rootBundle.load('assets/boss_character.png');
      final bossCodec = await ui.instantiateImageCodec(bossData.buffer.asUint8List());
      final bossFrame = await bossCodec.getNextFrame();
      if (mounted) {
        setState(() {
          _animeBossImg = animeFrame.image;
          _origBossImg = bossFrame.image;
        });
      }
    } catch (_) {}
  }

  void _setupAudioListeners() {
    _voicePlayer.onDurationChanged.listen((d) {
      if (d.inMilliseconds > 500 && mounted) {
        setState(() => _duration = d.inMilliseconds / 1000.0);
      }
    });
    _voicePlayer.onPositionChanged.listen((pos) {
      if (_isPlaying && _voiceBytes != null && mounted) {
        _currentTime = math.max(0.0, pos.inMilliseconds / 1000.0 - _voiceTrimStart);
      }
    });
    _voicePlayer.onPlayerComplete.listen((_) {
      if (mounted) _pausePlayback();
    });
  }

  @override
  void dispose() {
    _loopTimer?.cancel();
    _voicePlayer.dispose();
    _songPlayer.dispose();
    _groqKeyCtrl.dispose();
    _storyScriptCtrl.dispose();
    _signalCtrl.dispose();
    _newTextCtrl.dispose();
    super.dispose();
  }

  void _showToast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(fontWeight: FontWeight.w600)),
        backgroundColor: const Color(0xFF1D2336),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  // ---- TEMPLATES ----
  void _applyTemplate(String id) {
    setState(() {
      _overlays.clear();
      _bgPhotoImg = null;
      _bgBlur = 0;
      _bgDim = 0;
      _bgZoom = 1.0;
      _colorFilter = 'none';
      if (id == 'yt_story') {
        _aspectRatioKey = '16:9';
        _bgPreset = 'studio_dark';
        _vignette = 0.25;
        _cameraMotion = 'zoom';
        _overlays.add(StageOverlayItem(id: 'tpl1', type: 'text', content: 'STORY TIME', y: 0.12, size: 28, color: const Color(0xFFFFD166)));
      } else if (id == 'reels') {
        _aspectRatioKey = '9:16';
        _bgPreset = 'neon';
        _vignette = 0.20;
        _cameraMotion = 'float';
        _overlays.add(StageOverlayItem(id: 'tpl2', type: 'text', content: 'WAIT FOR THE END!', y: 0.14, size: 26, color: const Color(0xFFFF3366)));
      } else if (id == 'podcast') {
        _aspectRatioKey = '16:9';
        _bgPreset = 'podcast';
        _vignette = 0.42;
        _colorFilter = 'warm';
        _cameraMotion = 'static';
      } else if (id == 'news') {
        _aspectRatioKey = '16:9';
        _bgPreset = 'studio_dark';
        _colorFilter = 'cool';
        _overlays.add(StageOverlayItem(id: 'tpl3', type: 'text', content: 'BREAKING STORY', y: 0.88, size: 24, color: Colors.redAccent));
      } else if (id == 'square') {
        _aspectRatioKey = '1:1';
        _bgPreset = 'neon';
        _vignette = 0.22;
      } else if (id == 'green') {
        _aspectRatioKey = '16:9';
        _bgPreset = 'green';
        _vignette = 0.0;
      }
    });
    _showToast('Template applied!');
  }

  // ---- PLAYBACK ----
  Future<void> _startPlayback({bool demo = false}) async {
    if (_isExporting) return;
    if (_currentTime >= _duration - 0.05) _currentTime = 0;

    setState(() {
      _isPlaying = true;
      _isDemoPlaying = demo || _voiceBytes == null;
    });

    if (!demo && _voiceBytes != null) {
      await _voicePlayer.setVolume(_voiceMuted ? 0 : _voiceVol.clamp(0, 1));
      await _voicePlayer.setPlaybackRate(_playbackSpeed);
      await _voicePlayer.play(
        BytesSource(_voiceBytes!),
        position: Duration(milliseconds: ((_voiceTrimStart + _currentTime) * 1000).round()),
      );
    }

    if (_songBytes != null) {
      await _songPlayer.setReleaseMode(_songLoop ? ReleaseMode.loop : ReleaseMode.stop);
      await _songPlayer.setVolume(_songMuted ? 0 : _songVol);
      await _songPlayer.play(
        BytesSource(_songBytes!),
        position: Duration(milliseconds: (_currentTime * 1000).round()),
      );
    }

    _lastTick = DateTime.now();
    _loopTimer?.cancel();
    _loopTimer = Timer.periodic(const Duration(milliseconds: 33), (_) {
      if (!mounted || !_isPlaying) return;
      final now = DateTime.now();
      final dt = (now.difference(_lastTick).inMilliseconds / 1000.0).clamp(0.0, 0.1);
      _lastTick = now;

      if (_isDemoPlaying || _voiceBytes == null) {
        _currentTime += dt * _playbackSpeed;
      }
      if (_currentTime >= _duration) {
        _currentTime = _duration;
        _pausePlayback();
        return;
      }

      final t = _currentTime;
      final phraseGate = math.sin(t * 2.15) > -0.45 ? 1.0 : 0.0;
      final syllable = (math.sin(t * 11.5) * 0.55 + math.sin(t * 19.2) * 0.3 + 0.85) / 1.7;
      final activeEnergy = (phraseGate * syllable).clamp(0.0, 1.0);
      final visList = ['closed', 'soft', 'ee', 'oo', 'aah', 'sf'];
      final vIdx = activeEnergy < 0.14 ? 0 : 1 + ((t * 8.5).floor() % 5);

      if (_songBytes != null && !_songMuted) {
        final targetSongVol = (_songAutoDuck && activeEnergy > 0.16) ? (_songVol * 0.52) : _songVol;
        _songPlayer.setVolume(targetSongVol.clamp(0.0, 1.0));
      }

      setState(() {
        _intensity = activeEnergy;
        _viseme = visList[vIdx];
      });
    });
  }

  Future<void> _pausePlayback() async {
    _loopTimer?.cancel();
    await _voicePlayer.pause();
    await _songPlayer.pause();
    if (!mounted) return;
    setState(() {
      _isPlaying = false;
      _isDemoPlaying = false;
      _intensity = 0;
      _viseme = 'closed';
    });
  }

  Future<void> _seekTo(double sec) async {
    final target = sec.clamp(0.0, _duration);
    setState(() => _currentTime = target);
    if (_voiceBytes != null) {
      await _voicePlayer.seek(Duration(milliseconds: ((_voiceTrimStart + target) * 1000).round()));
    }
    if (_songBytes != null) {
      await _songPlayer.seek(Duration(milliseconds: (target * 1000).round()));
    }
  }

  // ---- FILE PICKERS ----
  Future<void> _pickVoiceAudio() async {
    try {
      final PlatformFile? file = await FilePicker.pickFile(type: FileType.audio);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      await _pausePlayback();
      await _voicePlayer.setSource(BytesSource(bytes));
      final dur = await _voicePlayer.getDuration();
      setState(() {
        _voiceBytes = bytes;
        _voiceName = file.name;
        _voiceTrimStart = 0;
        _currentTime = 0;
        if (dur != null && dur.inMilliseconds > 500) {
          _duration = dur.inMilliseconds / 1000.0;
        }
      });
      _showToast('Voice loaded: ${file.name}');
    } catch (e) {
      _showToast('Audio error: $e');
    }
  }

  Future<void> _pickSongAudio() async {
    try {
      final PlatformFile? file = await FilePicker.pickFile(type: FileType.audio);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      setState(() {
        _songBytes = bytes;
        _songName = file.name;
      });
      _showToast('Background Song added!');
    } catch (e) {
      _showToast('Song error: $e');
    }
  }

  Future<void> _pickBgPhoto() async {
    try {
      final PlatformFile? file = await FilePicker.pickFile(type: FileType.image);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      setState(() => _bgPhotoImg = frame.image);
      _showToast('BG Photo added — ab Blur/Dim/Zoom adjust karo!');
    } catch (e) {
      _showToast('Image error: $e');
    }
  }

  Future<void> _pickPipPhoto() async {
    try {
      final PlatformFile? file = await FilePicker.pickFile(type: FileType.image);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final item = StageOverlayItem(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        type: 'photo',
        content: file.name,
        image: frame.image,
        x: 0.78,
        y: 0.28,
        size: 150,
      );
      setState(() {
        _overlays.add(item);
        _selectedOverlayId = item.id;
      });
      _showToast('PIP Photo added — drag karke set karo!');
    } catch (e) {
      _showToast('PIP error: $e');
    }
  }

  Future<void> _pickCustomCharacter() async {
    try {
      final PlatformFile? file = await FilePicker.pickFile(type: FileType.image);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      setState(() {
        _customCharImg = frame.image;
        _charMode = 'custom';
      });
      _showToast('Custom Character loaded!');
    } catch (e) {
      _showToast('Image error: $e');
    }
  }

  // ---- AI DIRECTOR ----
  void _applySignalCues({bool silent = false}) {
    final lines = _signalCtrl.text.split('\n');
    final parsed = <DirectorCue>[];
    for (final raw in lines) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      final parts = line.split('|').map((s) => s.trim()).toList();
      if (parts.length < 2) continue;
      final range = parts[0].split('-');
      if (range.length != 2) continue;
      final s = double.tryParse(range[0].trim());
      final e = double.tryParse(range[1].trim());
      if (s == null || e == null || e <= s) continue;
      parsed.add(DirectorCue(
        start: s,
        end: e,
        mood: parts[1].toLowerCase(),
        body: parts.length >= 3 ? parts[2].toLowerCase() : 'neutral',
      ));
    }
    setState(() {
      _cues = parsed;
      _aiStatus = '${parsed.length} AI/Signal cues active.';
    });
    if (!silent) _showToast('${parsed.length} cues applied!');
  }

  Future<void> _runGroqAutoDirector() async {
    final key = _groqKeyCtrl.text.trim();
    if (key.isEmpty) {
      _showToast('Pehle Groq API Key daalo!');
      return;
    }
    if (_voiceBytes == null) {
      _showToast('Pehle Audio tab mein Voice MP3 upload karo!');
      return;
    }
    setState(() {
      _isAiLoading = true;
      _aiStatus = 'Step 1/2: Groq Whisper transcribing...';
    });

    try {
      final req = http.MultipartRequest(
        'POST',
        Uri.parse('https://api.groq.com/openai/v1/audio/transcriptions'),
      );
      req.headers['Authorization'] = 'Bearer $key';
      req.fields['model'] = 'whisper-large-v3-turbo';
      req.fields['response_format'] = 'verbose_json';
      req.files.add(http.MultipartFile.fromBytes(
        'file',
        _voiceBytes!,
        filename: _voiceName.isEmpty ? 'voice.mp3' : _voiceName,
      ));

      final wStream = await req.send();
      final wBody = await wStream.stream.bytesToString();
      if (wStream.statusCode != 200) throw Exception('Whisper (${wStream.statusCode})');
      final wJson = jsonDecode(wBody) as Map<String, dynamic>;
      final segments = (wJson['segments'] as List<dynamic>? ?? [])
          .map((s) => '${(s['start'] as num).toStringAsFixed(1)}-${(s['end'] as num).toStringAsFixed(1)}: ${s['text']}')
          .join('\n');

      setState(() => _aiStatus = 'Step 2/2: Llama 3.3 generating cues...');
      final chatRes = await http.post(
        Uri.parse('https://api.groq.com/openai/v1/chat/completions'),
        headers: {'Authorization': 'Bearer $key', 'Content-Type': 'application/json'},
        body: jsonEncode({
          'model': 'llama-3.3-70b-versatile',
          'response_format': {'type': 'json_object'},
          'messages': [
            {
              'role': 'system',
              'content': 'Return JSON {"cues":[{"start":0.0,"end":3.0,"mood":"happy","body":"lean_in"}]}. '
                  'mood: normal,happy,angry,sad,surprised,thinking,cool. body: neutral,lean_in,lean_forward,lean_back.'
            },
            {'role': 'user', 'content': 'Transcript:\n$segments\nScript:\n${_storyScriptCtrl.text}'}
          ]
        }),
      );
      if (chatRes.statusCode != 200) throw Exception('Llama (${chatRes.statusCode})');
      final cJson = jsonDecode(chatRes.body) as Map<String, dynamic>;
      final parsedObj = jsonDecode(cJson['choices'][0]['message']['content'] as String) as Map<String, dynamic>;
      final lines = <String>[];
      for (final item in (parsedObj['cues'] as List<dynamic>? ?? [])) {
        lines.add('${(item['start'] as num).toDouble().toStringAsFixed(1)}-${(item['end'] as num).toDouble().toStringAsFixed(1)} | ${item['mood'] ?? 'normal'} | ${item['body'] ?? 'neutral'}');
      }
      _signalCtrl.text = lines.join('\n');
      _applySignalCues(silent: true);
      _showToast('Groq AI ne ${lines.length} cues bana diye!');
    } catch (e) {
      setState(() => _aiStatus = 'Groq Error: $e');
    } finally {
      if (mounted) setState(() => _isAiLoading = false);
    }
  }

  DirectorCue? _activeCueAt(double t) {
    for (final c in _cues) {
      if (t >= c.start && t <= c.end) return c;
    }
    return null;
  }

  // ---- REAL HARDWARE SURFACE MP4 EXPORT + LOCK-SCREEN NOTIFICATION ----
  (int, int) _exportDimensions() {
    final base = _exportQuality;
    switch (_aspectRatioKey) {
      case '9:16':
        return (base, (base * 16 ~/ 9));
      case '1:1':
        return (base, base);
      case '4:5':
        return (base, (base * 5 ~/ 4));
      case '4:3':
        return ((base * 4 ~/ 3), base);
      default:
        return ((base * 16 ~/ 9), base);
    }
  }

  Future<void> _startRealMp4Export(StateSetter setModalState) async {
    if (_isExporting) return;
    await _pausePlayback();

    final (w, h) = _exportDimensions();
    final fps = _exportFps;
    final totalFrames = math.max(1, (_duration * fps).round());
    final fileName = 'StickCut_${DateTime.now().millisecondsSinceEpoch}_${_exportQuality}p_${fps}fps.mp4';
    final bitrate = ((_exportQuality >= 1080 ? 5500000 : 3200000) * (fps >= 60 ? 1.4 : 1.0)).round();

    setState(() {
      _isExporting = true;
      _exportCancelled = false;
      _exportPct = 1;
      _exportSavedPath = '';
      _exportStatus = 'Mixing Voice + Song (MP3 -> AAC)...';
      _exportEta = '--';
      _bgServiceActiveBadge = false;
    });
    setModalState(() {});

    bool androidServiceActive = false;

    try {
      if (!_isAndroid) {
        throw Exception('Direct hardware MP4 saving abhi Android APK mein active hai. Laptop par export ke liye HTML Studio (Chrome) use karo.');
      }

      // 1. Start Android Lock-Screen Foreground Service + WakeLock
      await _bgChannel.invokeMethod('startBgService', {
        'title': 'StickCut Studio — 1%',
        'text': 'Exporting ${w}x$h @ $fps FPS (Lock-screen safe)',
      });
      androidServiceActive = true;
      setState(() => _bgServiceActiveBadge = true);
      setModalState(() {});

      // 2. Initialize Universal Hardware Surface H.264 MediaCodec + Real Audio Muxer
      // (NEVER silently swallow errors — if anything fails, show real error!)
      await _bgChannel.invokeMethod('initMp4Encoder', {
        'width': w,
        'height': h,
        'fps': fps,
        'bitrate': bitrate,
        'fileName': fileName,
        'audioBytes': _voiceBytes,
        'songBytes': _songBytes,
        'voiceVol': _voiceMuted ? 0.0 : _voiceVol,
        'songVol': _songMuted ? 0.0 : _songVol,
        'songLoop': _songLoop,
        'autoDuck': _songAutoDuck,
        'durationSec': _duration,
      });

      final t0 = DateTime.now();
      int lastNotifiedPct = 1;

      for (int f = 0; f < totalFrames; f++) {
        if (_exportCancelled) throw Exception('Export cancelled by user');
        final tSec = f / fps;
        final cue = _activeCueAt(tSec);

        final phraseGate = math.sin(tSec * 2.15) > -0.45 ? 1.0 : 0.0;
        final syllable = (math.sin(tSec * 11.5) * 0.55 + math.sin(tSec * 19.2) * 0.3 + 0.85) / 1.7;
        final energy = (phraseGate * syllable).clamp(0.0, 1.0);
        final visList = ['closed', 'soft', 'ee', 'oo', 'aah', 'sf'];
        final vis = energy < 0.14 ? 'closed' : visList[1 + ((tSec * 8.5).floor() % 5)];

        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()));
        final painter = StudioStagePainter(
          animeBossImg: _animeBossImg,
          origBossImg: _origBossImg,
          customCharImg: _customCharImg,
          bgPhotoImg: _bgPhotoImg,
          charMode: _charMode,
          bgPreset: _bgPreset,
          cameraMotion: _cameraMotion,
          bgBlur: _bgBlur,
          bgDim: _bgDim,
          bgZoom: _bgZoom,
          colorFilter: _colorFilter,
          mood: cue?.mood ?? _mood,
          bodyMode: cue?.body ?? 'neutral',
          viseme: vis,
          intensity: energy,
          timeSec: tSec,
          charX: _charX,
          charY: _charY,
          charScale: _charScale,
          charFlip: _charFlip,
          naturalMotion: _naturalMotion,
          vignette: _vignette,
          overlays: _overlays,
        );
        painter.paint(canvas, Size(w.toDouble(), h.toDouble()));
        final pic = recorder.endRecording();
        final img = await pic.toImage(w, h);
        final byteData = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
        img.dispose();
        pic.dispose();

        if (byteData != null) {
          await _bgChannel.invokeMethod('pushVideoFrame', {
            'rgba': byteData.buffer.asUint8List(),
          });
        }

        // Smooth monotonic 1% -> 100% progress + Live Lock-Screen Notification update
        final pct = (1 + ((f + 1) / totalFrames) * 98).round().clamp(1, 99);
        if (pct != lastNotifiedPct || f % (fps >= 60 ? 15 : 8) == 0) {
          final elapsed = DateTime.now().difference(t0).inMilliseconds / 1000.0;
          final speed = elapsed > 0.2 ? (tSec / elapsed) : 0.0;
          final eta = speed > 0.05 ? math.max(0.0, (_duration - tSec) / speed) : 0.0;
          _exportPct = pct;
          _exportStatus = 'Exporting MP4 ($fps FPS)...';
          _exportEta = _fmtTime(eta);
          if (mounted) {
            setState(() {});
            setModalState(() {});
          }
          if (pct != lastNotifiedPct) {
            lastNotifiedPct = pct;
            _bgChannel.invokeMethod('updateBgProgress', {
              'progress': pct,
              'text': 'ETA $_exportEta • $fps FPS',
            }).catchError((_) {});
          }
          await Future<void>.delayed(Duration.zero);
        }
      }

      final savedPath = await _bgChannel.invokeMethod<String>('finishMp4Encoder') ?? 'Movies/StickCutStudio/$fileName';
      await _bgChannel.invokeMethod('finishBgService', {'text': 'Saved in Gallery: $savedPath'});

      if (mounted) {
        setState(() {
          _exportPct = 100;
          _exportSavedPath = savedPath;
          _exportStatus = 'Saved in Gallery!';
          _exportEta = '00:00';
        });
        setModalState(() {});
        _showToast('MP4 Gallery mein save ho gaya: $savedPath');
      }
    } catch (e) {
      if (androidServiceActive) {
        _bgChannel.invokeMethod('stopBgService').catchError((_) {});
      }
      if (mounted) {
        setState(() {
          _exportStatus = 'Error: $e';
          _bgServiceActiveBadge = false;
        });
        setModalState(() {});
      }
    } finally {
      if (mounted) {
        setState(() => _isExporting = false);
        setModalState(() {});
      }
    }
  }

  void _openExportModal() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF141824),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final (w, h) = _exportDimensions();
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 26),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Export Real MP4 (Gallery)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                          SizedBox(height: 2),
                          Text('Hardware H.264 + Lock-Screen Notification', style: TextStyle(fontSize: 11, color: Color(0xFF34D399))),
                        ],
                      ),
                      IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close, color: Colors.white70)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _dropdownTile<int>(
                          label: 'Quality',
                          value: _exportQuality,
                          items: const [
                            DropdownMenuItem(value: 720, child: Text('720p HD')),
                            DropdownMenuItem(value: 1080, child: Text('1080p FHD')),
                          ],
                          onChanged: (v) {
                            if (v == null) return;
                            setState(() => _exportQuality = v);
                            setModalState(() {});
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _dropdownTile<int>(
                          label: 'Speed / FPS',
                          value: _exportFps,
                          items: const [
                            DropdownMenuItem(value: 15, child: Text('15 FPS (Fast)')),
                            DropdownMenuItem(value: 24, child: Text('24 FPS (Cinema)')),
                            DropdownMenuItem(value: 30, child: Text('30 FPS (Smooth)')),
                            DropdownMenuItem(value: 60, child: Text('60 FPS (Ultra)')),
                          ],
                          onChanged: (v) {
                            if (v == null) return;
                            setState(() => _exportFps = v);
                            setModalState(() {});
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0E111A),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white12),
                    ),
                    child: Column(
                      children: [
                        _kvRow('Resolution', '$w × $h', const Color(0xFF00D4FF)),
                        const SizedBox(height: 4),
                        _kvRow('Duration', _fmtTime(_duration), Colors.white),
                        const SizedBox(height: 4),
                        _kvRow('Save Location', 'Gallery → Movies/StickCutStudio', const Color(0xFF34D399)),
                        if (_bgServiceActiveBadge) ...[
                          const SizedBox(height: 4),
                          _kvRow('Background Service', 'ACTIVE (Notification + Lock-Screen)', Colors.amberAccent),
                        ],
                      ],
                    ),
                  ),
                  if (_isExporting || _exportPct > 0 || _exportStatus.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            _exportStatus,
                            style: TextStyle(
                              fontSize: 12,
                              color: _exportStatus.startsWith('Error') ? Colors.redAccent : const Color(0xFF00D4FF),
                              fontWeight: FontWeight.w700,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Text('$_exportPct%', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        value: _exportPct / 100.0,
                        minHeight: 10,
                        backgroundColor: const Color(0xFF0E111A),
                        valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFFFF3366)),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        if (_exportSavedPath.isNotEmpty)
                          Expanded(
                            child: Text('✅ $_exportSavedPath', style: const TextStyle(fontSize: 10, color: Color(0xFF34D399)), overflow: TextOverflow.ellipsis),
                          )
                        else
                          const SizedBox.shrink(),
                        Text('ETA: $_exportEta', style: const TextStyle(fontSize: 11, color: Colors.white54)),
                      ],
                    ),
                  ],
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: _isExporting ? null : () => _startRealMp4Export(setModalState),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFFF3366),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          icon: const Icon(Icons.bolt),
                          label: Text(_isExporting ? 'Exporting ($_exportPct%)...' : 'Start Real MP4 Export', style: const TextStyle(fontWeight: FontWeight.w800)),
                        ),
                      ),
                      if (_isExporting) ...[
                        const SizedBox(width: 10),
                        ElevatedButton(
                          onPressed: () {
                            _exportCancelled = true;
                            setModalState(() {});
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.redAccent.shade700,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          child: const Text('Cancel', style: TextStyle(fontWeight: FontWeight.w700)),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _kvRow(String k, String v, Color c) => Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(k, style: const TextStyle(fontSize: 11, color: Colors.white60)),
          Text(v, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: c)),
        ],
      );

  Widget _dropdownTile<T>({
    required String label,
    required T value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
  }) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 10, color: Colors.white60)),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: const Color(0xFF0E111A),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.white12),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<T>(value: value, isExpanded: true, dropdownColor: const Color(0xFF1B2030), items: items, onChanged: onChanged),
            ),
          ),
        ],
      );

  String _fmtTime(double sec) {
    final s = math.max(0.0, sec);
    final m = (s ~/ 60).toString().padLeft(2, '0');
    final rem = (s % 60).toStringAsFixed(1).padLeft(4, '0');
    return '$m:$rem';
  }

  double _ratioValue() {
    switch (_aspectRatioKey) {
      case '9:16':
        return 9 / 16;
      case '1:1':
        return 1.0;
      case '4:5':
        return 4 / 5;
      case '4:3':
        return 4 / 3;
      default:
        return 16 / 9;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.of(context).size.width >= 900;
    final activeCue = _activeCueAt(_currentTime);

    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF141824),
        elevation: 0,
        titleSpacing: 12,
        title: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [Color(0xFFFF3366), Color(0xFFFF6B6B)]),
                borderRadius: BorderRadius.circular(9),
              ),
              child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 22),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('StickCut Studio v5.1', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
                Text('$_aspectRatioKey • ${_exportQuality}p • $_exportFps FPS', style: const TextStyle(fontSize: 10, color: Colors.white54)),
              ],
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 10, top: 8, bottom: 8),
            child: ElevatedButton.icon(
              onPressed: _openExportModal,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFFF3366),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                padding: const EdgeInsets.symmetric(horizontal: 14),
              ),
              icon: const Icon(Icons.download_rounded, size: 17),
              label: const Text('Export', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
            ),
          ),
        ],
      ),
      body: isWide
          ? Row(
              children: [
                Expanded(child: _buildStageAndTimeline(activeCue, isWide: true)),
                Container(
                  width: 395,
                  decoration: const BoxDecoration(color: Color(0xFF141824), border: Border(left: BorderSide(color: Colors.white10))),
                  child: _buildInspectorPanel(),
                ),
              ],
            )
          : Column(
              children: [
                Expanded(flex: 5, child: _buildStageAndTimeline(activeCue, isWide: false)),
                Expanded(
                  flex: 6,
                  child: Container(
                    decoration: const BoxDecoration(color: Color(0xFF141824), border: Border(top: BorderSide(color: Colors.white10))),
                    child: _buildInspectorPanel(),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildStageAndTimeline(DirectorCue? activeCue, {required bool isWide}) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(10),
      child: Column(
        children: [
          Container(
            constraints: BoxConstraints(maxHeight: isWide ? 430 : 210),
            width: double.infinity,
            decoration: BoxDecoration(
              color: const Color(0xFF0E111A),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white12),
            ),
            child: Center(
              child: AspectRatio(
                aspectRatio: _ratioValue(),
                child: GestureDetector(
                  onPanUpdate: (d) {
                    setState(() {
                      if (_selectedOverlayId != null) {
                        final ov = _overlays.where((o) => o.id == _selectedOverlayId).firstOrNull;
                        if (ov != null) {
                          ov.x = (ov.x + d.delta.dx / 280).clamp(0.05, 0.95);
                          ov.y = (ov.y + d.delta.dy / 220).clamp(0.05, 0.95);
                          return;
                        }
                      }
                      _charX = (_charX + d.delta.dx / 300).clamp(0.1, 0.9);
                      _charY = (_charY + d.delta.dy / 300).clamp(0.15, 0.9);
                    });
                  },
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: CustomPaint(
                      painter: StudioStagePainter(
                        animeBossImg: _animeBossImg,
                        origBossImg: _origBossImg,
                        customCharImg: _customCharImg,
                        bgPhotoImg: _bgPhotoImg,
                        charMode: _charMode,
                        bgPreset: _bgPreset,
                        cameraMotion: _cameraMotion,
                        bgBlur: _bgBlur,
                        bgDim: _bgDim,
                        bgZoom: _bgZoom,
                        colorFilter: _colorFilter,
                        mood: activeCue?.mood ?? _mood,
                        bodyMode: activeCue?.body ?? 'neutral',
                        viseme: _viseme,
                        intensity: _intensity,
                        timeSec: _currentTime,
                        charX: _charX,
                        charY: _charY,
                        charScale: _charScale,
                        charFlip: _charFlip,
                        naturalMotion: _naturalMotion,
                        vignette: _vignette,
                        overlays: _overlays,
                      ),
                      size: Size.infinite,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: ['normal', 'happy', 'angry', 'sad', 'surprised', 'thinking', 'cool'].map((m) {
                final active = _mood == m;
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(m[0].toUpperCase() + m.substring(1), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: active ? Colors.white : Colors.white70)),
                    selected: active,
                    selectedColor: const Color(0xFFFF3366),
                    backgroundColor: const Color(0xFF1B2030),
                    onSelected: (_) => setState(() => _mood = m),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(color: const Color(0xFF141824), borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.white10)),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              runSpacing: 6,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    InkWell(
                      onTap: () => _isPlaying ? _pausePlayback() : _startPlayback(),
                      borderRadius: BorderRadius.circular(99),
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: const BoxDecoration(color: Color(0xFFFF3366), shape: BoxShape.circle),
                        child: Icon(_isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded, color: Colors.white),
                      ),
                    ),
                    const SizedBox(width: 6),
                    _miniBtn('-5s', () => _seekTo(_currentTime - 5)),
                    const SizedBox(width: 4),
                    _miniBtn('+5s', () => _seekTo(_currentTime + 5)),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                      decoration: BoxDecoration(color: const Color(0xFF0E111A), borderRadius: BorderRadius.circular(8)),
                      child: Text('${_fmtTime(_currentTime)} / ${_fmtTime(_duration)}', style: const TextStyle(fontSize: 11, fontFamily: 'monospace', color: Color(0xFF00D4FF))),
                    ),
                    const SizedBox(width: 6),
                    _miniBtn('${_playbackSpeed}x', () {
                      const speeds = [0.75, 1.0, 1.25, 1.5];
                      final next = speeds[(speeds.indexOf(_playbackSpeed) + 1) % speeds.length];
                      setState(() => _playbackSpeed = next);
                      _voicePlayer.setPlaybackRate(next);
                    }),
                  ],
                ),
                OutlinedButton(
                  onPressed: () {
                    _applySignalCues(silent: true);
                    _startPlayback(demo: true);
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.amberAccent,
                    side: const BorderSide(color: Colors.amberAccent),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    minimumSize: Size.zero,
                  ),
                  child: const Text('Demo Voice', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
            decoration: BoxDecoration(color: const Color(0xFF141824), borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.white10)),
            child: Column(
              children: [
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 4,
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                    activeTrackColor: const Color(0xFF00D4FF),
                    inactiveTrackColor: Colors.white12,
                    thumbColor: const Color(0xFF00D4FF),
                  ),
                  child: Slider(value: _currentTime.clamp(0.0, _duration), min: 0, max: math.max(1.0, _duration), onChanged: (v) => _seekTo(v)),
                ),
                _trackChip('BG', _bgPhotoImg != null ? 'Custom Photo (Blur ${_bgBlur.round()}px)' : _bgPreset.toUpperCase(), Colors.indigoAccent),
                const SizedBox(height: 4),
                _trackChip('CHAR', _charMode == 'anime_boss' ? 'Anime Boss (Realistic)' : _charMode.toUpperCase(), const Color(0xFFFF3366)),
                const SizedBox(height: 4),
                _trackChip('VOICE', _voiceName.isEmpty ? 'No voice uploaded' : _voiceName, const Color(0xFF10B981)),
                const SizedBox(height: 4),
                _trackChip('SONG', _songName.isEmpty ? 'No background song' : '$_songName (${_songLoop ? "LOOP" : "1x"})', const Color(0xFFF59E0B)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _miniBtn(String label, VoidCallback onTap) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(7),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
          decoration: BoxDecoration(color: const Color(0xFF1B2030), borderRadius: BorderRadius.circular(7), border: Border.all(color: Colors.white12)),
          child: Text(label, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Colors.white70)),
        ),
      );

  Widget _trackChip(String tag, String label, Color c) => Row(
        children: [
          SizedBox(width: 42, child: Text(tag, style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: Colors.white54))),
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(color: c.withValues(alpha: 0.22), borderRadius: BorderRadius.circular(6), border: Border.all(color: c.withValues(alpha: 0.45))),
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600)),
            ),
          ),
        ],
      );

  Widget _buildInspectorPanel() {
    const tabs = [
      (Icons.auto_awesome, 'AI Dir'),
      (Icons.dashboard, 'Tmpl'),
      (Icons.wallpaper, 'BG'),
      (Icons.person, 'Char'),
      (Icons.music_note, 'Audio'),
      (Icons.layers, 'FX/PIP'),
    ];
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.all(5),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Colors.white10))),
          child: Row(
            children: List.generate(tabs.length, (i) {
              final active = _activeTab == i;
              return Expanded(
                child: InkWell(
                  onTap: () => setState(() => _activeTab = i),
                  borderRadius: BorderRadius.circular(9),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    decoration: BoxDecoration(
                      color: active ? const Color(0xFFFF3366).withValues(alpha: 0.22) : Colors.transparent,
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(color: active ? const Color(0xFFFF3366) : Colors.transparent),
                    ),
                    child: Column(
                      children: [
                        Icon(tabs[i].$1, size: 16, color: active ? const Color(0xFFFF3366) : Colors.white60),
                        const SizedBox(height: 2),
                        Text(tabs[i].$2, style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: active ? Colors.white : Colors.white60)),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(padding: const EdgeInsets.all(12), child: _buildActiveTabBody()),
        ),
      ],
    );
  }

  Widget _buildActiveTabBody() {
    switch (_activeTab) {
      case 0:
        return _buildAiDirectorTab();
      case 1:
        return _buildTemplatesTab();
      case 2:
        return _buildBgTab();
      case 3:
        return _buildCharacterTab();
      case 4:
        return _buildAudioTab();
      default:
        return _buildFxPipTab();
    }
  }

  Widget _buildTemplatesTab() {
    const items = [
      ('yt_story', 'YouTube Story', '16:9 • Zoom + Title'),
      ('reels', 'Reels / Shorts', '9:16 • Neon + Hook'),
      ('podcast', 'Podcast Studio', '16:9 • Warm Moody'),
      ('news', 'Breaking News', '16:9 • Cool + Ticker'),
      ('square', 'Motivation 1:1', '1:1 • Square Post'),
      ('green', 'Chroma Green', '16:9 • Green Screen'),
    ];
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisSpacing: 8,
      mainAxisSpacing: 8,
      childAspectRatio: 1.85,
      children: items.map((t) {
        return InkWell(
          onTap: () => _applyTemplate(t.$1),
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: const Color(0xFF1B2030), borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.white12)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(t.$2, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                const SizedBox(height: 3),
                Text(t.$3, style: const TextStyle(fontSize: 10, color: Colors.white54)),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildAiDirectorTab() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ElevatedButton.icon(
            onPressed: () {
              _applySignalCues(silent: true);
              _startPlayback(demo: true);
            },
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFFF3366), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 12), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
            icon: const Icon(Icons.play_circle_fill),
            label: const Text('Play 15s Acting Demo (No API Key)', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
          const SizedBox(height: 12),
          const Text('Groq API Auto-Director', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF00D4FF))),
          const SizedBox(height: 6),
          TextField(controller: _groqKeyCtrl, obscureText: true, decoration: _inputDeco('Groq API Key (gsk_...)')),
          const SizedBox(height: 8),
          TextField(controller: _storyScriptCtrl, maxLines: 3, decoration: _inputDeco('Optional Story Script')),
          const SizedBox(height: 8),
          ElevatedButton.icon(
            onPressed: _isAiLoading ? null : _runGroqAutoDirector,
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF00D4FF), foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(vertical: 12), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
            icon: _isAiLoading ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black)) : const Icon(Icons.bolt),
            label: Text(_isAiLoading ? 'Analyzing...' : 'Auto-Direct Uploaded MP3 (Groq AI)', style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
          const SizedBox(height: 6),
          Text(_aiStatus, style: const TextStyle(fontSize: 11, color: Colors.white60)),
          const SizedBox(height: 12),
          const Text('Script Signal Format (Offline)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          TextField(controller: _signalCtrl, maxLines: 5, style: const TextStyle(fontSize: 11, fontFamily: 'monospace'), decoration: _inputDeco('start-end | mood | body')),
          const SizedBox(height: 8),
          OutlinedButton(onPressed: _applySignalCues, child: const Text('Apply Signal Cues')),
        ],
      );

  Widget _buildBgTab() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Aspect Ratio', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            children: ['16:9', '9:16', '1:1', '4:5', '4:3'].map((r) => ChoiceChip(
                  label: Text(r, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                  selected: _aspectRatioKey == r,
                  selectedColor: const Color(0xFFFF3366),
                  onSelected: (_) => setState(() => _aspectRatioKey = r),
                )).toList(),
          ),
          const SizedBox(height: 10),
          ElevatedButton.icon(onPressed: _pickBgPhoto, icon: const Icon(Icons.image), label: const Text('Upload Custom BG Photo')),
          if (_bgPhotoImg != null)
            TextButton(onPressed: () => setState(() => _bgPhotoImg = null), child: const Text('Clear BG Photo', style: TextStyle(color: Colors.redAccent))),
          const SizedBox(height: 8),
          // RESTORED BG BLUR, BG DIM & BG ZOOM SLIDERS!
          Text('Background Blur (${_bgBlur.toStringAsFixed(0)} px)', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF00D4FF))),
          Slider(value: _bgBlur, min: 0, max: 20, onChanged: (v) => setState(() => _bgBlur = v)),
          Text('Background Dim (${(_bgDim * 100).round()}%)', style: const TextStyle(fontSize: 11)),
          Slider(value: _bgDim, min: 0, max: 0.85, onChanged: (v) => setState(() => _bgDim = v)),
          Text('Background Zoom (${_bgZoom.toStringAsFixed(2)}x)', style: const TextStyle(fontSize: 11)),
          Slider(value: _bgZoom, min: 1.0, max: 2.0, onChanged: (v) => setState(() => _bgZoom = v)),
          const SizedBox(height: 6),
          const Text('Studio Presets', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            children: ['studio_dark', 'podcast', 'neon', 'green', 'white'].map((p) => ChoiceChip(
                  label: Text(p.toUpperCase(), style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700)),
                  selected: _bgPreset == p && _bgPhotoImg == null,
                  selectedColor: const Color(0xFF00D4FF),
                  onSelected: (_) => setState(() {
                    _bgPhotoImg = null;
                    _bgPreset = p;
                  }),
                )).toList(),
          ),
          const SizedBox(height: 10),
          const Text('Cinematic Camera Motion', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF00D4FF))),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            children: ['static', 'zoom', 'float', 'pan'].map((c) => ChoiceChip(
                  label: Text(c.toUpperCase(), style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700)),
                  selected: _cameraMotion == c,
                  selectedColor: const Color(0xFF00D4FF),
                  onSelected: (_) => setState(() => _cameraMotion = c),
                )).toList(),
          ),
        ],
      );

  Widget _buildCharacterTab() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Character Mode', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(label: const Text('Anime Boss (Realistic)'), selected: _charMode == 'anime_boss', selectedColor: const Color(0xFFFF3366), onSelected: (_) => setState(() { _selectedOverlayId = null; _charMode = 'anime_boss'; })),
              ChoiceChip(label: const Text('Original Boss Chair'), selected: _charMode == 'boss', selectedColor: const Color(0xFFFF3366), onSelected: (_) => setState(() { _selectedOverlayId = null; _charMode = 'boss'; })),
              ChoiceChip(label: const Text('Stick Boss'), selected: _charMode == 'stick', selectedColor: const Color(0xFFFF3366), onSelected: (_) => setState(() { _selectedOverlayId = null; _charMode = 'stick'; })),
            ],
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(onPressed: _pickCustomCharacter, icon: const Icon(Icons.add_a_photo), label: const Text('Upload Custom Character Photo')),
          const SizedBox(height: 12),
          Text('Character Size (${(_charScale * 100).round()}%)', style: const TextStyle(fontSize: 11)),
          Slider(value: _charScale, min: 0.35, max: 1.25, onChanged: (v) => setState(() => _charScale = v)),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Natural Breathing & Sway', style: TextStyle(fontSize: 12)), value: _naturalMotion, onChanged: (v) => setState(() => _naturalMotion = v)),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Flip Character Horizontally', style: TextStyle(fontSize: 12)), value: _charFlip, onChanged: (v) => setState(() => _charFlip = v)),
        ],
      );

  Widget _buildAudioTab() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('1. Main Voice Audio (Lip-Sync + MP4 Audio)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF34D399))),
          const SizedBox(height: 6),
          ElevatedButton.icon(
            onPressed: _pickVoiceAudio,
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF10B981), foregroundColor: Colors.black),
            icon: const Icon(Icons.mic),
            label: Text(_voiceName.isEmpty ? 'Upload Voice (MP3 / M4A / WAV)' : _voiceName, overflow: TextOverflow.ellipsis),
          ),
          Row(
            children: [
              Expanded(child: Slider(value: _voiceVol, min: 0, max: 1.5, onChanged: (v) { setState(() => _voiceVol = v); _voicePlayer.setVolume(_voiceMuted ? 0 : v.clamp(0, 1)); })),
              TextButton(onPressed: () { setState(() => _voiceMuted = !_voiceMuted); _voicePlayer.setVolume(_voiceMuted ? 0 : _voiceVol.clamp(0, 1)); }, child: Text(_voiceMuted ? 'MUTE' : 'ON', style: TextStyle(color: _voiceMuted ? Colors.redAccent : Colors.greenAccent))),
            ],
          ),
          const Divider(color: Colors.white12, height: 20),
          const Text('2. Background Song / BGM', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Colors.amberAccent)),
          const SizedBox(height: 6),
          ElevatedButton.icon(
            onPressed: _pickSongAudio,
            style: ElevatedButton.styleFrom(backgroundColor: Colors.amber, foregroundColor: Colors.black),
            icon: const Icon(Icons.music_note),
            label: Text(_songName.isEmpty ? 'Add Background Song' : _songName, overflow: TextOverflow.ellipsis),
          ),
          Row(
            children: [
              Expanded(child: Slider(value: _songVol, min: 0, max: 1.0, onChanged: (v) { setState(() => _songVol = v); _songPlayer.setVolume(_songMuted ? 0 : v); })),
              TextButton(onPressed: () { setState(() => _songMuted = !_songMuted); _songPlayer.setVolume(_songMuted ? 0 : _songVol); }, child: Text(_songMuted ? 'MUTE' : 'ON', style: TextStyle(color: _songMuted ? Colors.redAccent : Colors.amberAccent))),
            ],
          ),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Loop Background Song', style: TextStyle(fontSize: 12)), value: _songLoop, onChanged: (v) => setState(() => _songLoop = v)),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Smart Voice Auto-Ducking', style: TextStyle(fontSize: 12, color: Color(0xFF00D4FF))), value: _songAutoDuck, onChanged: (v) => setState(() => _songAutoDuck = v)),
        ],
      );

  Widget _buildFxPipTab() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ElevatedButton.icon(onPressed: _pickPipPhoto, icon: const Icon(Icons.add_photo_alternate), label: const Text('+ Add PIP Photo Overlay')),
          const SizedBox(height: 10),
          const Text('Add Title / Caption Text', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(child: TextField(controller: _newTextCtrl, decoration: _inputDeco('Story title or caption...'))),
              const SizedBox(width: 8),
              ElevatedButton(
                onPressed: () {
                  final txt = _newTextCtrl.text.trim();
                  if (txt.isEmpty) return;
                  final item = StageOverlayItem(id: DateTime.now().millisecondsSinceEpoch.toString(), type: 'text', content: txt, color: _newTextColor);
                  setState(() {
                    _overlays.add(item);
                    _selectedOverlayId = item.id;
                    _newTextCtrl.clear();
                  });
                },
                child: const Text('Add'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text('Quick Stickers', style: TextStyle(fontSize: 11, color: Colors.white60)),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            children: ['🔥', '💯', '😱', '❤️', '😂', '⚡', '👑', '🎙️', '📌'].map((em) => ActionChip(
                  label: Text(em, style: const TextStyle(fontSize: 16)),
                  onPressed: () {
                    final item = StageOverlayItem(id: DateTime.now().millisecondsSinceEpoch.toString(), type: 'sticker', content: em, x: 0.2, y: 0.25, size: 48);
                    setState(() {
                      _overlays.add(item);
                      _selectedOverlayId = item.id;
                    });
                  },
                )).toList(),
          ),
          if (_overlays.isNotEmpty) ...[
            const SizedBox(height: 10),
            const Text('Active Overlays (Tap to drag on screen)', style: TextStyle(fontSize: 11, color: Color(0xFF00D4FF))),
            ..._overlays.map((ov) => ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  selected: _selectedOverlayId == ov.id,
                  onTap: () => setState(() => _selectedOverlayId = ov.id),
                  title: Text('${ov.type.toUpperCase()}: ${ov.content}', style: const TextStyle(fontSize: 11), overflow: TextOverflow.ellipsis),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 18),
                    onPressed: () => setState(() {
                      _overlays.remove(ov);
                      if (_selectedOverlayId == ov.id) _selectedOverlayId = null;
                    }),
                  ),
                )),
          ],
          const Divider(color: Colors.white12, height: 22),
          const Text('Color Filter', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            children: ['none', 'cinema', 'warm', 'cool', 'bw', 'vivid'].map((f) => ChoiceChip(
                  label: Text(f.toUpperCase(), style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700)),
                  selected: _colorFilter == f,
                  selectedColor: const Color(0xFFFF3366),
                  onSelected: (_) => setState(() => _colorFilter = f),
                )).toList(),
          ),
          const SizedBox(height: 8),
          Text('Cinema Vignette (${(_vignette * 100).round()}%)', style: const TextStyle(fontSize: 11)),
          Slider(value: _vignette, min: 0, max: 0.75, onChanged: (v) => setState(() => _vignette = v)),
        ],
      );

  InputDecoration _inputDeco(String hint) => InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(fontSize: 11, color: Colors.white38),
        filled: true,
        fillColor: const Color(0xFF0E111A),
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Colors.white12)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Colors.white12)),
      );
}

// =========================================================================
// UNIFIED STUDIO STAGE PAINTER (BG BLUR/DIM/ZOOM + FILTERS + PIP + ANIME BOSS)
// =========================================================================
class StudioStagePainter extends CustomPainter {
  final ui.Image? animeBossImg;
  final ui.Image? origBossImg;
  final ui.Image? customCharImg;
  final ui.Image? bgPhotoImg;
  final String charMode;
  final String bgPreset;
  final String cameraMotion;
  final double bgBlur;
  final double bgDim;
  final double bgZoom;
  final String colorFilter;
  final String mood;
  final String bodyMode;
  final String viseme;
  final double intensity;
  final double timeSec;
  final double charX;
  final double charY;
  final double charScale;
  final bool charFlip;
  final bool naturalMotion;
  final double vignette;
  final List<StageOverlayItem> overlays;

  StudioStagePainter({
    required this.animeBossImg,
    required this.origBossImg,
    required this.customCharImg,
    required this.bgPhotoImg,
    required this.charMode,
    required this.bgPreset,
    required this.cameraMotion,
    required this.bgBlur,
    required this.bgDim,
    required this.bgZoom,
    required this.colorFilter,
    required this.mood,
    required this.bodyMode,
    required this.viseme,
    required this.intensity,
    required this.timeSec,
    required this.charX,
    required this.charY,
    required this.charScale,
    required this.charFlip,
    required this.naturalMotion,
    required this.vignette,
    required this.overlays,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final W = size.width;
    final H = size.height;

    canvas.save();
    if (cameraMotion != 'static') {
      double z = 1.0, ox = 0.0, oy = 0.0;
      if (cameraMotion == 'zoom') {
        z = 1.0 + 0.055 * (0.5 - 0.5 * math.cos(timeSec * 0.25));
      } else if (cameraMotion == 'float') {
        z = 1.03;
        ox = math.sin(timeSec * 0.65) * W * 0.01;
        oy = math.cos(timeSec * 0.52) * H * 0.008;
      } else if (cameraMotion == 'pan') {
        z = 1.05;
        ox = math.sin(timeSec * 0.35) * W * 0.018;
      }
      canvas.translate(W / 2 + ox, H / 2 + oy);
      canvas.scale(z, z);
      canvas.translate(-W / 2, -H / 2);
    }

    _drawBackground(canvas, W, H);
    _drawCharacter(canvas, W, H);
    canvas.restore();

    // Draw Overlays (PIP Photos, Text, Stickers)
    for (final ov in overlays) {
      if (ov.type == 'photo' && ov.image != null) {
        final sz = ov.size * (H / 500);
        final aspect = ov.image!.width / ov.image!.height;
        final rw = sz * aspect;
        final rh = sz;
        final r = Rect.fromCenter(center: Offset(W * ov.x, H * ov.y), width: rw, height: rh);
        canvas.save();
        canvas.clipRRect(RRect.fromRectAndRadius(r, Radius.circular(12 * (H / 720))));
        paintImage(canvas: canvas, rect: r, image: ov.image!, fit: BoxFit.cover);
        canvas.restore();
      } else {
        final tp = TextPainter(
          text: TextSpan(
            text: ov.content,
            style: TextStyle(
              color: ov.color,
              fontSize: ov.size * (H / 720),
              fontWeight: FontWeight.w800,
              shadows: const [Shadow(color: Colors.black87, blurRadius: 8, offset: Offset(0, 2))],
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: W * 0.9);
        tp.paint(canvas, Offset(W * ov.x - tp.width / 2, H * ov.y - tp.height / 2));
      }
    }

    // Subtle Color Filter Wash
    if (colorFilter == 'warm') {
      canvas.drawRect(Rect.fromLTWH(0, 0, W, H), Paint()..color = const Color(0x22FF8833));
    } else if (colorFilter == 'cool') {
      canvas.drawRect(Rect.fromLTWH(0, 0, W, H), Paint()..color = const Color(0x2200AACC));
    } else if (colorFilter == 'cinema') {
      canvas.drawRect(Rect.fromLTWH(0, 0, W, H), Paint()..color = const Color(0x1E0D2B3E));
    } else if (colorFilter == 'bw') {
      canvas.drawRect(
        Rect.fromLTWH(0, 0, W, H),
        Paint()
          ..color = Colors.grey
          ..blendMode = BlendMode.saturation,
      );
    }

    if (vignette > 0.01) {
      final vigPaint = Paint()
        ..shader = ui.Gradient.radial(
          Offset(W / 2, H / 2),
          math.max(W, H) * 0.68,
          [Colors.transparent, Colors.black.withValues(alpha: vignette)],
          [0.52, 1.0],
        );
      canvas.drawRect(Rect.fromLTWH(0, 0, W, H), vigPaint);
    }
  }

  void _drawBackground(Canvas canvas, double W, double H) {
    final rect = Rect.fromLTWH(0, 0, W, H);
    canvas.save();
    if (bgBlur > 0.2) {
      canvas.saveLayer(rect, Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: bgBlur, sigmaY: bgBlur));
    }

    if (bgZoom > 1.01) {
      canvas.translate(W / 2, H / 2);
      canvas.scale(bgZoom, bgZoom);
      canvas.translate(-W / 2, -H / 2);
    }

    if (bgPhotoImg != null) {
      paintImage(canvas: canvas, rect: rect, image: bgPhotoImg!, fit: BoxFit.cover);
    } else if (bgPreset == 'green') {
      canvas.drawRect(rect, Paint()..color = const Color(0xFF00B140));
    } else if (bgPreset == 'white') {
      canvas.drawRect(rect, Paint()..color = Colors.white);
    } else if (bgPreset == 'podcast') {
      canvas.drawRect(rect, Paint()..shader = ui.Gradient.radial(Offset(W * 0.5, H * 0.4), W * 0.75, [const Color(0xFF3B2314), const Color(0xFF0F0A07)]));
    } else if (bgPreset == 'neon') {
      canvas.drawRect(rect, Paint()..shader = ui.Gradient.linear(Offset.zero, Offset(W, H), [const Color(0xFF1A0B2E), const Color(0xFF083344)]));
    } else {
      canvas.drawRect(rect, Paint()..shader = ui.Gradient.radial(Offset(W * 0.5, H * 0.35), W * 0.8, [const Color(0xFF222B45), const Color(0xFF0B0F1A)]));
    }

    if (bgBlur > 0.2) {
      canvas.restore();
    }
    canvas.restore();

    if (bgDim > 0.01) {
      canvas.drawRect(rect, Paint()..color = Colors.black.withValues(alpha: bgDim));
    }
  }

  void _drawCharacter(Canvas canvas, double W, double H) {
    final h = H * charScale;
    final w = h;
    final cx = W * charX;
    final cy = H * charY;

    final leanScale = bodyMode == 'lean_forward' ? 1.04 : bodyMode == 'lean_in' ? 1.025 : bodyMode == 'lean_back' ? 0.98 : 1.0;
    final breatheY = naturalMotion ? (1.0 + math.sin(timeSec * 1.9) * 0.0055) : 1.0;
    final breatheX = naturalMotion ? (1.0 - math.sin(timeSec * 1.9) * 0.002) : 1.0;
    final swayX = naturalMotion ? (math.sin(timeSec * 1.05) * w * 0.004) : 0.0;
    final tilt = naturalMotion ? (math.sin(timeSec * 0.9) * 0.006 + (intensity > 0.1 ? math.sin(timeSec * 3.1) * intensity * 0.012 : 0)) : 0.0;

    canvas.save();
    canvas.translate(cx + swayX, cy + h / 2);
    canvas.rotate(tilt);
    canvas.scale((charFlip ? -1.0 : 1.0) * leanScale * breatheX, leanScale * breatheY);
    canvas.translate(0, -h / 2);

    if (charMode == 'anime_boss' && animeBossImg != null) {
      canvas.drawImageRect(animeBossImg!, Rect.fromLTWH(0, 0, animeBossImg!.width.toDouble(), animeBossImg!.height.toDouble()), Rect.fromLTWH(-w / 2, -h / 2, w, h), Paint()..filterQuality = FilterQuality.high);
      _drawAnimeFaceSync(canvas, w, h);
    } else if (charMode == 'boss' && origBossImg != null) {
      canvas.drawImageRect(origBossImg!, Rect.fromLTWH(0, 0, origBossImg!.width.toDouble(), origBossImg!.height.toDouble()), Rect.fromLTWH(-w / 2, -h / 2, w, h), Paint()..filterQuality = FilterQuality.high);
      _drawSimpleBossMouth(canvas, w, h);
    } else if (charMode == 'custom' && customCharImg != null) {
      canvas.drawImageRect(customCharImg!, Rect.fromLTWH(0, 0, customCharImg!.width.toDouble(), customCharImg!.height.toDouble()), Rect.fromLTWH(-w / 2, -h / 2, w, h), Paint()..filterQuality = FilterQuality.high);
    } else {
      final s = h / 400;
      canvas.drawCircle(Offset(0, -100 * s), 52 * s, Paint()..color = Colors.white);
      canvas.drawCircle(Offset(0, -100 * s), 52 * s, Paint()..color = const Color(0xFF1E293B)..style = PaintingStyle.stroke..strokeWidth = 5 * s);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(-56 * s, -42 * s, 112 * s, 140 * s), Radius.circular(18 * s)), Paint()..color = const Color(0xFF1F2937));
      _drawSimpleBossMouth(canvas, w, h);
    }
    canvas.restore();
  }

  void _drawAnimeFaceSync(Canvas canvas, double w, double h) {
    final s = h / 768.0;
    final lx = (-0.5 + 0.449) * w;
    final rx = (-0.5 + 0.551) * w;
    final eyeY = (-0.5 + 0.258) * h;
    final eyeW = 0.058 * w;
    final eyeH = 0.030 * h;
    final my = (-0.5 + 0.346) * h;

    final blinkCycle = timeSec % 3.6;
    double blinkAmt = 0;
    if (blinkCycle > 3.36 && blinkCycle < 3.53) {
      blinkAmt = math.sin(((blinkCycle - 3.36) / 0.17) * math.pi);
    }
    if (blinkAmt > 0.05) {
      final lidH = eyeH * 1.22 * blinkAmt;
      for (final ex in [lx, rx]) {
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(ex - eyeW * 0.56, eyeY - eyeH * 0.60, eyeW * 1.12, lidH), Radius.circular(5 * s)), Paint()..color = const Color(0xFFDDA87C));
        canvas.drawLine(Offset(ex - eyeW * 0.46, eyeY - eyeH * 0.56 + lidH), Offset(ex + eyeW * 0.46, eyeY - eyeH * 0.56 + lidH), Paint()..color = const Color(0xFF2B1B14)..strokeWidth = 3.0 * s..strokeCap = StrokeCap.round);
      }
    }

    final talking = viseme != 'closed' && intensity > 0.07;
    if (!talking && mood != 'angry' && mood != 'sad') return;

    final maskPaint = Paint()
      ..shader = ui.Gradient.radial(
        Offset(0, my + 1.5 * s),
        34 * s,
        [const Color(0xFFDDA87C), const Color(0xFFDDA87C).withValues(alpha: 0.95), const Color(0xFFDDA87C).withValues(alpha: 0.0)],
        [0.0, 0.65, 1.0],
      );
    canvas.drawOval(Rect.fromCenter(center: Offset(0, my + 1.5 * s), width: 66 * s, height: 26 * s), maskPaint);

    if (!talking) {
      final p = Path()..moveTo(-16 * s, my + 3 * s)..quadraticBezierTo(0, my - 3 * s, 16 * s, my + 3 * s);
      canvas.drawPath(p, Paint()..color = const Color(0xFF3C2219)..style = PaintingStyle.stroke..strokeWidth = 2.2 * s..strokeCap = StrokeCap.round);
      return;
    }

    double mwFactor = 0.88, mhFactor = 0.35;
    bool rounded = false;
    if (viseme == 'aah') {
      mwFactor = 1.02;
      mhFactor = 0.80;
    } else if (viseme == 'oo') {
      mwFactor = 0.56;
      mhFactor = 0.62;
      rounded = true;
    } else if (viseme == 'ee') {
      mwFactor = 1.14;
      mhFactor = 0.32;
    } else if (viseme == 'sf') {
      mwFactor = 0.94;
      mhFactor = 0.18;
    }

    final mw = 19.0 * mwFactor * s;
    final mh = math.max(2.8 * s, 14.0 * mhFactor * (0.55 + intensity * 0.5) * s);
    final mouthPath = Path();
    if (rounded) {
      mouthPath.addOval(Rect.fromCenter(center: Offset(0, my + mh * 0.25), width: mw * 1.5, height: mh * 1.15));
    } else {
      mouthPath.moveTo(-mw, my);
      mouthPath.quadraticBezierTo(0, my - 1.6 * s, mw, my);
      mouthPath.cubicTo(mw * 0.72, my + mh * 0.92, mw * 0.30, my + mh, 0, my + mh);
      mouthPath.cubicTo(-mw * 0.30, my + mh, -mw * 0.72, my + mh * 0.92, -mw, my);
      mouthPath.close();
    }

    canvas.drawPath(mouthPath, Paint()..color = const Color(0xFFB67058).withValues(alpha: 0.4)..style = PaintingStyle.stroke..strokeWidth = 3.8 * s);
    canvas.save();
    canvas.clipPath(mouthPath);
    canvas.drawPath(mouthPath, Paint()..color = const Color(0xFF5D1D24));
    if (mh > 4.2 * s && !rounded) {
      canvas.drawOval(Rect.fromCenter(center: Offset(0, my - 0.5 * s), width: mw * 1.45, height: math.min(mh * 0.55, 5.5 * s)), Paint()..color = const Color(0xFFF4EAE2).withValues(alpha: 0.88));
    }
    if (mh > 7.5 * s) {
      canvas.drawOval(Rect.fromCenter(center: Offset(0, my + mh * 0.9), width: mw * 1.2, height: mh * 0.7), Paint()..color = const Color(0xFFB85A62));
    }
    canvas.restore();
    canvas.drawPath(mouthPath, Paint()..color = const Color(0xFF3C2219)..style = PaintingStyle.stroke..strokeWidth = 1.9 * s);
  }

  void _drawSimpleBossMouth(Canvas canvas, double w, double h) {
    final s = h / 720.0;
    final my = (-0.5 + 0.23) * h;
    final mh = viseme == 'closed' ? 2.5 * s : (5.0 + intensity * 14.0) * s;
    canvas.drawOval(Rect.fromCenter(center: Offset(0, my), width: 28 * s, height: mh), Paint()..color = const Color(0xFF1E293B));
  }

  @override
  bool shouldRepaint(covariant StudioStagePainter oldDelegate) => true;
}

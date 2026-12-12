import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

void main() {
  runApp(const StickCutApp());
}

class StickCutApp extends StatelessWidget {
  const StickCutApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'StickCut Studio Pro',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true).copyWith(
        scaffoldBackgroundColor: const Color(0xFF0B0D14),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFFFF3366),
          secondary: Color(0xFF00D4FF),
          surface: Color(0xFF141824),
        ),
      ),
      home: const StudioHomeScreen(),
    );
  }
}

enum CharMood { normal, happy, angry, sad, surprised, thinking, cool }

enum MouthViseme { closed, soft, oo, ee, sf, aah }

enum CharMode { boss, maker, customPhoto }

enum OverlayKind { photo, sticker, text }

class MakerConfig {
  String headShape = 'round'; // round, oval, square, chibi
  String hairStyle = 'spiky'; // none, spiky, side, curly, cap, headphones
  String outfit = 'suit'; // suit, hoodie, tshirt, stickman
  String prop = 'boss_chair'; // boss_chair, gaming_chair, desk_mic, none
  String accessory = 'none'; // none, glasses, shades, beard, mustache
  Color skinColor = Colors.white;
  Color outfitColor = const Color(0xFF243046);
  Color hairColor = const Color(0xFF1E293B);
}

class StageOverlay {
  final String id;
  final OverlayKind kind;
  String name;
  Offset pos; // normalized 0..1
  double size; // 10..90 (% of stage width)
  double rotationDeg;
  double opacity; // 0.1..1.0
  double radius;
  double startSec;
  double endSec;
  bool isTemplate;

  // Content fields
  Uint8List? imageBytes;
  String text;
  Color textColor;
  Color bgColor;
  bool bgOn;
  bool isEmoji;

  StageOverlay({
    required this.id,
    required this.kind,
    required this.name,
    this.pos = const Offset(0.5, 0.25),
    this.size = 30,
    this.rotationDeg = 0,
    this.opacity = 1.0,
    this.radius = 10,
    this.startSec = 0,
    this.endSec = 15,
    this.isTemplate = false,
    this.imageBytes,
    this.text = '',
    this.textColor = Colors.white,
    this.bgColor = const Color(0xFFFF3366),
    this.bgOn = true,
    this.isEmoji = false,
  });
}

class StudioHomeScreen extends StatefulWidget {
  const StudioHomeScreen({super.key});

  @override
  State<StudioHomeScreen> createState() => _StudioHomeScreenState();
}

class _StudioHomeScreenState extends State<StudioHomeScreen> {
  // Top / Canvas settings
  String _aspectRatio = '16:9';
  String _quality = '1080p';
  int _fps = 24;
  int _selectedToolTab = 0;
  bool _cleanStageMode = false;

  // Background settings
  String _bgPreset = 'Studio Dark';
  Uint8List? _bgPhotoBytes;
  String _bgPhotoName = '';
  double _bgZoom = 1.0;
  double _bgDim = 0.0;

  final Map<String, List<Color>> _bgGradients = const {
    'Studio Dark': [Color(0xFF222B45), Color(0xFF0B0F1A)],
    'Studio Light': [Color(0xFFF8FAFC), Color(0xFFE0E7FF)],
    'Podcast': [Color(0xFF3B2314), Color(0xFF0F0A07)],
    'Cyber Neon': [Color(0xFF1A0B2E), Color(0xFF083344)],
    'Green Screen': [Color(0xFF00B140), Color(0xFF00B140)],
    'Pure White': [Color(0xFFFFFFFF), Color(0xFFFFFFFF)],
  };

  // Character settings
  CharMode _charMode = CharMode.boss;
  Uint8List? _customCharBytes;
  Offset _charPos = const Offset(0.5, 0.54);
  double _charScale = 0.85;
  bool _charFlip = false;
  double _faceRelX = 0.50;
  double _faceRelY = 0.203;
  double _faceRelScale = 1.0;
  bool _faceMask = true;
  CharMood _mood = CharMood.normal;
  CharMood _activeMood = CharMood.normal;
  double _sensitivity = 1.4;
  bool _naturalMotion = true;
  bool _autoEmotion = true;
  final MakerConfig _maker = MakerConfig();

  // Live Animation values
  MouthViseme _viseme = MouthViseme.closed;
  double _intensity = 0.0;
  double _headTiltDeg = 0.0;
  bool _isBlinking = false;

  // Audio Players (Voice + BGM Song)
  final AudioPlayer _voicePlayer = AudioPlayer();
  final AudioPlayer _songPlayer = AudioPlayer();
  String? _voicePath;
  Uint8List? _voiceBytes;
  String _voiceName = '';
  double _voiceVol = 1.0;

  String? _songPath;
  Uint8List? _songBytes;
  String _songName = '';
  double _songVol = 0.25;
  bool _songLoop = true;

  // Timeline / Playback
  bool _isPlaying = false;
  bool _isDemoMode = false;
  double _currentTime = 0.0;
  double _duration = 15.0;
  Timer? _animTimer;

  // Overlays (PIP Photos, Stickers, Text)
  final List<StageOverlay> _overlays = [];
  String _selectedId = 'character';
  int _nextOvId = 1;
  final TextEditingController _textCtrl = TextEditingController(text: 'SUBSCRIBE NOW!');
  Color _newTextColor = Colors.white;
  Color _newTextBg = const Color(0xFFFF3366);
  bool _newTextBgOn = true;

  // Global Color Filters
  String _filterPreset = 'Original';
  double _vignette = 0.0;

  double get _ratioValue {
    switch (_aspectRatio) {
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
  void initState() {
    super.initState();
    _voicePlayer.onDurationChanged.listen((d) {
      if (!mounted) return;
      final sec = d.inMilliseconds / 1000.0;
      if (sec > 0.5) {
        setState(() {
          _duration = sec;
          for (final ov in _overlays) {
            if (ov.isTemplate) ov.endSec = sec;
          }
        });
      }
    });
    _voicePlayer.onPositionChanged.listen((p) {
      if (!mounted || !_isPlaying || _isDemoMode) return;
      setState(() {
        _currentTime = (p.inMilliseconds / 1000.0).clamp(0.0, _duration);
      });
    });
    _voicePlayer.onPlayerComplete.listen((_) {
      if (!mounted) return;
      _pausePlayback();
      setState(() => _currentTime = _duration);
    });
  }

  @override
  void dispose() {
    _animTimer?.cancel();
    _voicePlayer.dispose();
    _songPlayer.dispose();
    _textCtrl.dispose();
    super.dispose();
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  String _fmt(double sec) {
    final s = math.max(0.0, sec);
    final m = (s ~/ 60).toString().padLeft(2, '0');
    final rem = (s.floor() % 60).toString().padLeft(2, '0');
    final dec = ((s % 1) * 10).floor();
    return '$m:$rem.$dec';
  }

  // =========================================================
  // PLAYBACK & LIGHTWEIGHT ZERO-LAG LIP-SYNC LOOP
  // =========================================================
  Future<void> _startPlayback({bool demo = false}) async {
    if (_currentTime >= _duration - 0.05) _currentTime = 0.0;
    setState(() {
      _isPlaying = true;
      _isDemoMode = demo || (_voicePath == null && _voiceBytes == null);
    });

    if (!_isDemoMode) {
      try {
        await _voicePlayer.setVolume(_voiceVol);
        if (!kIsWeb && _voicePath != null) {
          await _voicePlayer.play(
            DeviceFileSource(_voicePath!),
            position: Duration(milliseconds: (_currentTime * 1000).round()),
          );
        } else if (_voiceBytes != null) {
          await _voicePlayer.play(BytesSource(_voiceBytes!));
        }
      } catch (_) {}
    }

    if (_songPath != null || _songBytes != null) {
      try {
        await _songPlayer.setReleaseMode(_songLoop ? ReleaseMode.loop : ReleaseMode.stop);
        await _songPlayer.setVolume(_songVol);
        if (!kIsWeb && _songPath != null) {
          await _songPlayer.play(DeviceFileSource(_songPath!));
        } else if (_songBytes != null) {
          await _songPlayer.play(BytesSource(_songBytes!));
        }
      } catch (_) {}
    }

    _animTimer?.cancel();
    const stepMs = 42; // ~24 FPS smooth & low battery/CPU
    _animTimer = Timer.periodic(const Duration(milliseconds: stepMs), (_) {
      if (!mounted || !_isPlaying) return;
      double t = _currentTime;
      if (_isDemoMode) {
        t += stepMs / 1000.0;
        if (t >= _duration) {
          _pausePlayback();
          setState(() => _currentTime = _duration);
          return;
        }
      }

      // Expressive organic speech cadence driven by sensitivity
      final syllable = (math.sin(t * 14.5) + math.sin(t * 23.0) * 0.55 + 1.55) / 3.1;
      final phraseGate = math.sin(t * 2.3) > -0.58;
      final energy = phraseGate ? (syllable * _sensitivity * 0.65).clamp(0.0, 1.0) : 0.0;

      MouthViseme v = MouthViseme.closed;
      if (energy > 0.1) {
        final idx = 1 + ((t * 10.5).floor() % (MouthViseme.values.length - 1));
        v = energy > 0.72 ? MouthViseme.aah : MouthViseme.values[idx];
      }

      CharMood m = _mood;
      if (_autoEmotion && energy > 0.2) {
        if (energy > 0.82) {
          m = CharMood.surprised;
        } else if (energy > 0.62 && math.sin(t * 1.4) > 0.3) {
          m = CharMood.happy;
        }
      }

      setState(() {
        if (_isDemoMode) _currentTime = t;
        _intensity = energy;
        _viseme = v;
        _activeMood = m;
        _isBlinking = (t % 3.8) > 3.66;
        _headTiltDeg = _naturalMotion ? math.sin(t * 2.6) * (1.2 + energy * 3.8) : 0.0;
      });
    });
  }

  Future<void> _pausePlayback() async {
    _animTimer?.cancel();
    try {
      await _voicePlayer.pause();
      await _songPlayer.pause();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _isPlaying = false;
      _viseme = MouthViseme.closed;
      _intensity = 0.0;
      _headTiltDeg = 0.0;
      _activeMood = _mood;
    });
  }

  Future<void> _seekTo(double sec) async {
    final target = sec.clamp(0.0, _duration);
    setState(() => _currentTime = target);
    if (!_isDemoMode && (_voicePath != null || _voiceBytes != null)) {
      try {
        await _voicePlayer.seek(Duration(milliseconds: (target * 1000).round()));
      } catch (_) {}
    }
  }

  // =========================================================
  // FILE PICKERS (VOICE, SONG, BG PHOTO, CHAR PHOTO, PIP PHOTO)
  // =========================================================
  Future<void> _pickVoiceAudio() async {
    final res = await FilePicker.platform.pickFiles(type: FileType.audio, withData: kIsWeb);
    if (res == null || res.files.isEmpty) return;
    await _pausePlayback();
    final f = res.files.single;
    setState(() {
      _voicePath = f.path;
      _voiceBytes = f.bytes;
      _voiceName = f.name;
      _currentTime = 0.0;
    });
    if (!kIsWeb && f.path != null) {
      try {
        await _voicePlayer.setSource(DeviceFileSource(f.path!));
      } catch (_) {}
    }
    _toast('Voice loaded: ${f.name}');
  }

  Future<void> _pickSongAudio() async {
    final res = await FilePicker.platform.pickFiles(type: FileType.audio, withData: kIsWeb);
    if (res == null || res.files.isEmpty) return;
    final f = res.files.single;
    setState(() {
      _songPath = f.path;
      _songBytes = f.bytes;
      _songName = f.name;
    });
    _toast('Song / BGM added: ${f.name}');
  }

  Future<void> _pickBgPhoto() async {
    final res = await FilePicker.platform.pickFiles(type: FileType.image, withData: true);
    if (res == null || res.files.isEmpty || res.files.single.bytes == null) return;
    setState(() {
      _bgPhotoBytes = res.files.single.bytes;
      _bgPhotoName = res.files.single.name;
    });
    _toast('Background photo set!');
  }

  Future<void> _pickCustomCharPhoto() async {
    final res = await FilePicker.platform.pickFiles(type: FileType.image, withData: true);
    if (res == null || res.files.isEmpty || res.files.single.bytes == null) return;
    setState(() {
      _customCharBytes = res.files.single.bytes;
      _charMode = CharMode.customPhoto;
    });
    _toast('Custom character photo loaded!');
  }

  Future<void> _pickPipPhoto({bool asSticker = false}) async {
    final res = await FilePicker.platform.pickFiles(type: FileType.image, withData: true);
    if (res == null || res.files.isEmpty || res.files.single.bytes == null) return;
    final f = res.files.single;
    _addOverlay(
      StageOverlay(
        id: 'ov_${_nextOvId++}',
        kind: OverlayKind.photo,
        name: '${asSticker ? '⭐' : '🖼️'} ${f.name}',
        imageBytes: f.bytes,
        pos: Offset(asSticker ? 0.78 : 0.25, 0.30),
        size: asSticker ? 22 : 32,
        radius: asSticker ? 0 : 10,
        startSec: 0,
        endSec: _duration,
      ),
    );
    _toast(asSticker ? 'Custom sticker added!' : 'Photo overlay added — screen par drag karo');
  }

  void _addOverlay(StageOverlay ov) {
    setState(() {
      _overlays.add(ov);
      _selectedId = ov.id;
    });
  }

  StageOverlay? get _selectedOverlay {
    for (final o in _overlays) {
      if (o.id == _selectedId) return o;
    }
    return null;
  }

  // =========================================================
  // 1-TAP STUDIO TEMPLATES
  // =========================================================
  void _applyTemplate(String tpl) {
    setState(() {
      _overlays.removeWhere((o) => o.isTemplate);
      _bgPhotoBytes = null;
      _bgDim = 0.0;
      _vignette = 0.0;
      _filterPreset = 'Original';

      if (tpl == 'yt') {
        _aspectRatio = '16:9';
        _bgPreset = 'Studio Dark';
        _charPos = const Offset(0.5, 0.56);
        _charScale = 0.86;
        _mood = CharMood.normal;
        _overlays.add(StageOverlay(
          id: 'ov_${_nextOvId++}',
          kind: OverlayKind.text,
          name: 'YouTube Banner',
          text: 'TOP 5 SECRETS EXPLAINED',
          pos: const Offset(0.5, 0.13),
          size: 32,
          bgColor: const Color(0xFFFF3366),
          endSec: _duration,
          isTemplate: true,
        ));
      } else if (tpl == 'reels') {
        _aspectRatio = '9:16';
        _bgPreset = 'Cyber Neon';
        _charPos = const Offset(0.5, 0.60);
        _charScale = 0.68;
        _mood = CharMood.happy;
        _filterPreset = 'Vivid';
        _overlays.add(StageOverlay(
          id: 'ov_${_nextOvId++}',
          kind: OverlayKind.text,
          name: 'Viral Hook',
          text: 'WAIT FOR THE END! 🔥',
          pos: const Offset(0.5, 0.16),
          size: 34,
          textColor: Colors.black,
          bgColor: const Color(0xFFFACC15),
          endSec: _duration,
          isTemplate: true,
        ));
      } else if (tpl == 'podcast') {
        _aspectRatio = '16:9';
        _bgPreset = 'Podcast';
        _charPos = const Offset(0.5, 0.55);
        _charScale = 0.88;
        _mood = CharMood.thinking;
        _vignette = 0.45;
        _filterPreset = 'Warm';
        _overlays.add(StageOverlay(
          id: 'ov_${_nextOvId++}',
          kind: OverlayKind.sticker,
          name: '🎙️ LIVE PODCAST',
          text: '🎙️ LIVE PODCAST',
          pos: const Offset(0.20, 0.13),
          size: 24,
          bgColor: const Color(0xFFD97706),
          endSec: _duration,
          isTemplate: true,
        ));
      } else if (tpl == 'news') {
        _aspectRatio = '16:9';
        _bgPreset = 'Studio Dark';
        _charPos = const Offset(0.5, 0.50);
        _charScale = 0.80;
        _mood = CharMood.surprised;
        _overlays.add(StageOverlay(
          id: 'ov_${_nextOvId++}',
          kind: OverlayKind.text,
          name: 'Breaking Ticker',
          text: 'BREAKING NEWS • LIVE UPDATE',
          pos: const Offset(0.5, 0.88),
          size: 36,
          bgColor: const Color(0xFFDC2626),
          endSec: _duration,
          isTemplate: true,
        ));
      } else if (tpl == 'square') {
        _aspectRatio = '1:1';
        _bgPreset = 'Studio Light';
        _charPos = const Offset(0.5, 0.56);
        _charScale = 0.82;
        _mood = CharMood.happy;
        _overlays.add(StageOverlay(
          id: 'ov_${_nextOvId++}',
          kind: OverlayKind.text,
          name: 'Fact Header',
          text: 'DID YOU KNOW?',
          pos: const Offset(0.5, 0.13),
          size: 32,
          bgColor: const Color(0xFF0F172A),
          endSec: _duration,
          isTemplate: true,
        ));
      } else if (tpl == 'green') {
        _aspectRatio = '16:9';
        _bgPreset = 'Green Screen';
        _charPos = const Offset(0.5, 0.54);
        _charScale = 0.86;
        _mood = CharMood.normal;
      }
      _activeMood = _mood;
    });
    _toast('Template apply ho gaya!');
  }

  // =========================================================
  // GLOBAL COLOR MATRIX FILTER
  // =========================================================
  ColorFilter? _buildColorFilter() {
    switch (_filterPreset) {
      case 'Warm':
        return const ColorFilter.matrix([
          1.12, 0.05, 0, 0, 8,
          0, 1.04, 0, 0, 2,
          0, 0, 0.88, 0, 0,
          0, 0, 0, 1, 0,
        ]);
      case 'Cool':
        return const ColorFilter.matrix([
          0.90, 0, 0, 0, 0,
          0, 1.02, 0, 0, 4,
          0, 0, 1.16, 0, 10,
          0, 0, 0, 1, 0,
        ]);
      case 'Cinema':
        return const ColorFilter.matrix([
          1.15, -0.05, -0.05, 0, -10,
          -0.05, 1.10, -0.05, 0, -8,
          -0.05, -0.05, 1.05, 0, -4,
          0, 0, 0, 1, 0,
        ]);
      case 'Vivid':
        return const ColorFilter.matrix([
          1.25, -0.10, -0.10, 0, 0,
          -0.10, 1.25, -0.10, 0, 0,
          -0.10, -0.10, 1.25, 0, 0,
          0, 0, 0, 1, 0,
        ]);
      case 'B&W':
        return const ColorFilter.matrix([
          0.33, 0.33, 0.33, 0, 0,
          0.33, 0.33, 0.33, 0, 0,
          0.33, 0.33, 0.33, 0, 0,
          0, 0, 0, 1, 0,
        ]);
      default:
        return null;
    }
  }

  // =========================================================
  // EXPORT MODAL
  // =========================================================
  void _openExportSheet() {
    _pausePlayback();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF141824),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Export Studio Video', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text(
                    'Duration: ${_fmt(_duration)} • $_aspectRatio • $_quality • $_fps FPS',
                    style: const TextStyle(fontSize: 12, color: Color(0xFF00D4FF)),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: _quality,
                          decoration: const InputDecoration(labelText: 'Quality'),
                          items: const ['480p', '720p', '1080p', '1440p', '2160p']
                              .map((q) => DropdownMenuItem(value: q, child: Text(q)))
                              .toList(),
                          onChanged: (v) {
                            if (v == null) return;
                            setModalState(() => _quality = v);
                            setState(() => _quality = v);
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          value: _fps,
                          decoration: const InputDecoration(labelText: 'Speed / FPS'),
                          items: const [15, 24, 30]
                              .map((f) => DropdownMenuItem(value: f, child: Text('$f FPS')))
                              .toList(),
                          onChanged: (v) {
                            if (v == null) return;
                            setModalState(() => _fps = v);
                            setState(() => _fps = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        setState(() {
                          _cleanStageMode = true;
                          _currentTime = 0;
                        });
                        _startPlayback();
                        _toast('Clean Fullscreen Stage ON — tap anywhere to exit');
                      },
                      icon: const Icon(Icons.fullscreen_rounded),
                      label: const Text('Clean Fullscreen Playback (60 FPS Capture)'),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  // =========================================================
  // STAGE WIDGET
  // =========================================================
  Widget _buildPreviewStage() {
    final bgColors = _bgGradients[_bgPreset]!;
    final colorFilter = _buildColorFilter();

    Widget stageContent = AspectRatio(
      aspectRatio: _ratioValue,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth;
          final h = constraints.maxHeight;
          final charH = h * _charScale;
          final charW = charH;
          final left = w * _charPos.dx - charW / 2;
          final top = h * _charPos.dy - charH / 2;

          return ClipRRect(
            borderRadius: BorderRadius.circular(_cleanStageMode ? 0 : 14),
            child: Stack(
              fit: StackFit.expand,
              children: [
                // 1. Background Layer
                if (_bgPhotoBytes != null)
                  Transform.scale(
                    scale: _bgZoom,
                    child: Image.memory(_bgPhotoBytes!, fit: BoxFit.cover),
                  )
                else
                  Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: bgColors,
                      ),
                    ),
                  ),

                // 2. Background Dim Overlay
                if (_bgDim > 0)
                  Container(color: Color.fromRGBO(0, 0, 0, _bgDim)),

                // 3. Draggable Character Layer
                Positioned(
                  left: left,
                  top: top,
                  width: charW,
                  height: charH,
                  child: GestureDetector(
                    onTap: () => setState(() => _selectedId = 'character'),
                    onPanUpdate: (d) {
                      setState(() {
                        _selectedId = 'character';
                        _charPos = Offset(
                          (_charPos.dx + d.delta.dx / w).clamp(0.05, 0.95),
                          (_charPos.dy + d.delta.dy / h).clamp(0.05, 0.95),
                        );
                      });
                    },
                    child: Transform.flip(
                      flipX: _charFlip,
                      child: _buildCharacterVisual(),
                    ),
                  ),
                ),

                // 4. Draggable Overlays (PIP Photos, Stickers, Text)
                for (final ov in _overlays)
                  if (_currentTime >= ov.startSec && _currentTime <= ov.endSec)
                    _buildOverlayWidget(ov, w, h),

                // 5. Cinema Vignette
                if (_vignette > 0)
                  IgnorePointer(
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          radius: 0.85,
                          colors: [
                            Colors.transparent,
                            Color.fromRGBO(0, 0, 0, _vignette),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );

    if (colorFilter != null) {
      stageContent = ColorFiltered(colorFilter: colorFilter, child: stageContent);
    }

    return RepaintBoundary(child: stageContent);
  }

  Widget _buildCharacterVisual() {
    if (_charMode == CharMode.maker) {
      return CustomPaint(
        painter: BuiltCharacterPainter(
          maker: _maker,
          mood: _activeMood,
          viseme: _viseme,
          intensity: _intensity,
          blinking: _isBlinking,
          headTiltDeg: _headTiltDeg,
        ),
      );
    }

    final Widget bodyImg = (_charMode == CharMode.customPhoto && _customCharBytes != null)
        ? Image.memory(_customCharBytes!, fit: BoxFit.contain)
        : Image.asset('assets/boss_character.png', fit: BoxFit.contain);

    return Stack(
      fit: StackFit.expand,
      children: [
        bodyImg,
        CustomPaint(
          painter: CharacterFacePainter(
            mood: _activeMood,
            viseme: _viseme,
            intensity: _intensity,
            blinking: _isBlinking,
            headTiltDeg: _headTiltDeg,
            relX: _charMode == CharMode.customPhoto ? _faceRelX : 0.50,
            relY: _charMode == CharMode.customPhoto ? _faceRelY : 0.203,
            relScale: _charMode == CharMode.customPhoto ? _faceRelScale : 1.0,
            withMask: _charMode == CharMode.customPhoto ? _faceMask : true,
          ),
        ),
      ],
    );
  }

  Widget _buildOverlayWidget(StageOverlay ov, double stageW, double stageH) {
    final selected = !_cleanStageMode && _selectedId == ov.id;
    final boxW = stageW * (ov.size / 100.0);

    Widget content;
    if (ov.kind == OverlayKind.photo && ov.imageBytes != null) {
      content = ClipRRect(
        borderRadius: BorderRadius.circular(ov.radius),
        child: Image.memory(ov.imageBytes!, width: boxW, fit: BoxFit.contain),
      );
    } else if (ov.kind == OverlayKind.sticker && ov.isEmoji) {
      content = Text(ov.text, style: TextStyle(fontSize: boxW * 0.6));
    } else {
      content = Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: ov.bgOn ? ov.bgColor : Colors.transparent,
          borderRadius: BorderRadius.circular(ov.radius),
        ),
        child: Text(
          ov.text,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: ov.textColor,
            fontSize: math.max(12, boxW * 0.14),
            fontWeight: FontWeight.w800,
            shadows: const [Shadow(color: Colors.black54, blurRadius: 6)],
          ),
        ),
      );
    }

    return Positioned(
      left: (stageW * ov.pos.dx - boxW / 2).clamp(-boxW * 0.4, stageW - 20),
      top: (stageH * ov.pos.dy - 24).clamp(0.0, stageH - 20),
      child: GestureDetector(
        onTap: () => setState(() => _selectedId = ov.id),
        onPanUpdate: (d) {
          setState(() {
            _selectedId = ov.id;
            ov.pos = Offset(
              (ov.pos.dx + d.delta.dx / stageW).clamp(0.04, 0.96),
              (ov.pos.dy + d.delta.dy / stageH).clamp(0.04, 0.96),
            );
          });
        },
        child: Opacity(
          opacity: ov.opacity.clamp(0.1, 1.0),
          child: Transform.rotate(
            angle: ov.rotationDeg * math.pi / 180.0,
            child: Container(
              decoration: selected
                  ? BoxDecoration(
                      border: Border.all(color: const Color(0xFF00D4FF), width: 1.5),
                      borderRadius: BorderRadius.circular(8),
                    )
                  : null,
              child: content,
            ),
          ),
        ),
      ),
    );
  }

  // =========================================================
  // MAIN BUILD
  // =========================================================
  @override
  Widget build(BuildContext context) {
    if (_cleanStageMode) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: GestureDetector(
          onTap: () {
            _pausePlayback();
            setState(() => _cleanStageMode = false);
          },
          child: Center(child: _buildPreviewStage()),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF121622),
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('StickCut Studio', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
            Text('$_aspectRatio • $_quality • $_fps FPS', style: const TextStyle(fontSize: 11, color: Colors.white54)),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              const ratios = ['16:9', '9:16', '1:1', '4:5', '4:3'];
              setState(() => _aspectRatio = ratios[(ratios.indexOf(_aspectRatio) + 1) % ratios.length]);
            },
            child: Text(_aspectRatio, style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
          IconButton(
            tooltip: 'Reset Stage',
            onPressed: () {
              setState(() {
                _charPos = const Offset(0.5, 0.54);
                _charScale = 0.85;
                _charFlip = false;
                _overlays.clear();
                _selectedId = 'character';
              });
              _toast('Stage reset!');
            },
            icon: const Icon(Icons.refresh_rounded, size: 20),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: FilledButton.icon(
              onPressed: _openExportSheet,
              icon: const Icon(Icons.file_download_outlined, size: 16),
              label: const Text('Export'),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          // 1. PREVIEW STAGE
          Expanded(
            flex: 4,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 10, 4),
                child: _buildPreviewStage(),
              ),
            ),
          ),

          // 2. QUICK 7 EXPRESSIONS BAR
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              children: CharMood.values.map((m) {
                final active = m == _mood;
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(
                      m.name[0].toUpperCase() + m.name.substring(1),
                      style: TextStyle(fontSize: 11, color: active ? Colors.white : Colors.white70),
                    ),
                    selected: active,
                    selectedColor: const Color(0xFFFF3366),
                    backgroundColor: const Color(0xFF1B2030),
                    onSelected: (_) => setState(() {
                      _mood = m;
                      _activeMood = m;
                    }),
                  ),
                );
              }).toList(),
            ),
          ),

          // 3. COMPACT TRANSPORT + 5-TRACK TIMELINE
          Container(
            margin: const EdgeInsets.fromLTRB(10, 6, 10, 4),
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
            decoration: BoxDecoration(
              color: const Color(0xFF141824),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white10),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    SizedBox(
                      width: 34,
                      height: 34,
                      child: IconButton.filled(
                        padding: EdgeInsets.zero,
                        onPressed: () => _isPlaying ? _pausePlayback() : _startPlayback(),
                        icon: Icon(_isPlaying ? Icons.pause : Icons.play_arrow, size: 20),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${_fmt(_currentTime)} / ${_fmt(_duration)}',
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 11, color: Color(0xFF00D4FF)),
                    ),
                    const Spacer(),
                    TextButton.icon(
                      style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                      onPressed: () {
                        setState(() => _currentTime = 0);
                        _startPlayback(demo: true);
                      },
                      icon: const Icon(Icons.graphic_eq, size: 15),
                      label: const Text('Demo', style: TextStyle(fontSize: 11)),
                    ),
                  ],
                ),
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3,
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                    overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                  ),
                  child: Slider(
                    value: _currentTime.clamp(0.0, _duration),
                    min: 0,
                    max: math.max(1.0, _duration),
                    onChanged: _seekTo,
                  ),
                ),
                _trackRow('BG', _bgPhotoBytes != null ? 'Photo: $_bgPhotoName' : _bgPreset, const Color(0xFF4F46E5)),
                const SizedBox(height: 3),
                _trackRow(
                  'CHAR',
                  '${_charMode == CharMode.maker ? 'Maker (${_maker.outfit})' : (_charMode == CharMode.customPhoto ? 'Custom Photo' : 'Boss Chair')} • ${_mood.name}',
                  const Color(0xFFFF3366),
                ),
                const SizedBox(height: 3),
                _trackRow(
                  'AUDIO',
                  _voiceName.isNotEmpty
                      ? 'Voice: $_voiceName${_songName.isNotEmpty ? ' + Song' : ''}'
                      : (_songName.isNotEmpty ? 'Song: $_songName' : 'Tap Audio tab to add Voice / Song'),
                  const Color(0xFF0D9488),
                ),
              ],
            ),
          ),

          // 4. SCROLLABLE ACTIVE TOOL INSPECTOR PANEL
          Expanded(
            flex: 3,
            child: Container(
              width: double.infinity,
              color: const Color(0xFF121622),
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: SingleChildScrollView(child: _buildToolPanel()),
            ),
          ),

          // 5. INSHOT / CAPCUT BOTTOM ICON DOCK (7 TABS)
          Container(
            color: const Color(0xFF0E111A),
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                children: [
                  _dockItem(0, Icons.dashboard_rounded, 'Templates'),
                  _dockItem(1, Icons.wallpaper_rounded, 'BG'),
                  _dockItem(2, Icons.face_retouching_natural, 'Character'),
                  _dockItem(3, Icons.music_note_rounded, 'Audio/Song'),
                  _dockItem(4, Icons.layers_rounded, 'PIP Photo'),
                  _dockItem(5, Icons.emoji_emotions_rounded, 'Stickers'),
                  _dockItem(6, Icons.text_fields_rounded, 'Text/Filter'),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _trackRow(String tag, String text, Color col) {
    return Row(
      children: [
        SizedBox(
          width: 42,
          child: Text(tag, style: const TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Colors.white54)),
        ),
        Expanded(
          child: Container(
            height: 18,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            alignment: Alignment.centerLeft,
            decoration: BoxDecoration(
              color: Color.fromRGBO(col.red, col.green, col.blue, 0.32),
              borderRadius: BorderRadius.circular(5),
              border: Border.all(color: Color.fromRGBO(col.red, col.green, col.blue, 0.65)),
            ),
            child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10)),
          ),
        ),
      ],
    );
  }

  Widget _dockItem(int idx, IconData icon, String label) {
    final active = _selectedToolTab == idx;
    return InkWell(
      onTap: () => setState(() => _selectedToolTab = idx),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 3),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: active ? const Color.fromRGBO(255, 51, 102, 0.18) : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: active ? const Color(0xFFFF3366) : Colors.transparent),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 19, color: active ? const Color(0xFFFF3366) : Colors.white60),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: active ? Colors.white : Colors.white60,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // =========================================================
  // TOOL PANELS (ALL 7 INSHOT TABS)
  // =========================================================
  Widget _buildToolPanel() {
    switch (_selectedToolTab) {
      case 0:
        return _panelTemplates();
      case 1:
        return _panelBg();
      case 2:
        return _panelCharacter();
      case 3:
        return _panelAudio();
      case 4:
        return _panelPip();
      case 5:
        return _panelStickers();
      default:
        return _panelTextAndFilters();
    }
  }

  Widget _panelTemplates() {
    final items = const [
      ('yt', '🎙️ YouTube Explainer', '16:9 Studio'),
      ('reels', '🔥 Reels / Shorts', '9:16 Viral'),
      ('podcast', '🎧 Podcast Pro', 'Warm Moody'),
      ('news', '📺 Breaking News', 'Red Ticker'),
      ('square', '💡 Facts / Story', '1:1 Square'),
      ('green', '🎬 Green Screen', 'Chroma Key'),
    ];
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: items.map((t) {
        return SizedBox(
          width: 155,
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              backgroundColor: const Color(0xFF1B2030),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () => _applyTemplate(t.$1),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(t.$2, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white)),
                Text(t.$3, style: const TextStyle(fontSize: 10, color: Colors.white54)),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _panelBg() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _pickBgPhoto,
                icon: const Icon(Icons.add_photo_alternate_rounded, size: 18),
                label: const Text('Upload BG Photo', style: TextStyle(fontSize: 12)),
              ),
            ),
            if (_bgPhotoBytes != null) ...[
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: () => setState(() {
                  _bgPhotoBytes = null;
                  _bgPhotoName = '';
                }),
                child: const Text('Clear', style: TextStyle(fontSize: 12)),
              ),
            ],
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: _bgGradients.keys.map((name) {
            final active = _bgPhotoBytes == null && _bgPreset == name;
            return ChoiceChip(
              label: Text(name, style: const TextStyle(fontSize: 11)),
              selected: active,
              selectedColor: const Color(0xFFFF3366),
              onSelected: (_) => setState(() {
                _bgPhotoBytes = null;
                _bgPreset = name;
              }),
            );
          }).toList(),
        ),
        _sliderRow('BG Zoom', _bgZoom, 1.0, 2.0, (v) => setState(() => _bgZoom = v), '${(_bgZoom * 100).round()}%'),
        _sliderRow('Darken BG', _bgDim, 0.0, 0.75, (v) => setState(() => _bgDim = v), '${(_bgDim * 100).round()}%'),
      ],
    );
  }

  Widget _panelCharacter() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SegmentedButton<CharMode>(
          segments: const [
            ButtonSegment(value: CharMode.boss, label: Text('Boss Chair', style: TextStyle(fontSize: 11))),
            ButtonSegment(value: CharMode.maker, label: Text('🎨 Maker', style: TextStyle(fontSize: 11))),
            ButtonSegment(value: CharMode.customPhoto, label: Text('📷 Photo', style: TextStyle(fontSize: 11))),
          ],
          selected: {_charMode},
          onSelectionChanged: (s) => setState(() => _charMode = s.first),
        ),
        const SizedBox(height: 8),
        if (_charMode == CharMode.maker) _buildCharacterMakerControls(),
        if (_charMode == CharMode.customPhoto) ...[
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _pickCustomCharPhoto,
              icon: const Icon(Icons.photo_camera_back_rounded, size: 18),
              label: const Text('Upload Custom Character Photo'),
            ),
          ),
          _sliderRow('Face X', _faceRelX, 0.15, 0.85, (v) => setState(() => _faceRelX = v), '${(_faceRelX * 100).round()}%'),
          _sliderRow('Face Y', _faceRelY, 0.10, 0.75, (v) => setState(() => _faceRelY = v), '${(_faceRelY * 100).round()}%'),
          _sliderRow('Face Scale', _faceRelScale, 0.5, 1.8, (v) => setState(() => _faceRelScale = v), '${(_faceRelScale * 100).round()}%'),
          SwitchListTile.adaptive(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: const Text('White Head Mask', style: TextStyle(fontSize: 12)),
            value: _faceMask,
            onChanged: (v) => setState(() => _faceMask = v),
          ),
        ],
        _sliderRow('Size', _charScale, 0.35, 1.50, (v) => setState(() => _charScale = v), '${(_charScale * 100).round()}%'),
        _sliderRow('Sensitivity', _sensitivity, 0.6, 2.5, (v) => setState(() => _sensitivity = v), '${_sensitivity.toStringAsFixed(1)}x'),
        Row(
          children: [
            OutlinedButton.icon(
              onPressed: () => setState(() => _charFlip = !_charFlip),
              icon: const Icon(Icons.flip, size: 16),
              label: const Text('Flip', style: TextStyle(fontSize: 11)),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: () => setState(() => _charPos = const Offset(0.5, 0.54)),
              icon: const Icon(Icons.center_focus_strong, size: 16),
              label: const Text('Center', style: TextStyle(fontSize: 11)),
            ),
            const Spacer(),
            FilterChip(
              label: const Text('Auto Mood', style: TextStyle(fontSize: 10)),
              selected: _autoEmotion,
              onSelected: (v) => setState(() => _autoEmotion = v),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildCharacterMakerControls() {
    return Container(
      padding: const EdgeInsets.all(10),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF191F31),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color.fromRGBO(0, 212, 255, 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text('🎨 Character Maker', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF00D4FF))),
              const Spacer(),
              TextButton(
                onPressed: () {
                  final rng = math.Random();
                  T pick<T>(List<T> l) => l[rng.nextInt(l.length)];
                  setState(() {
                    _maker.headShape = pick(['round', 'oval', 'square', 'chibi']);
                    _maker.hairStyle = pick(['none', 'spiky', 'side', 'curly', 'cap', 'headphones']);
                    _maker.outfit = pick(['suit', 'hoodie', 'tshirt', 'stickman']);
                    _maker.prop = pick(['boss_chair', 'gaming_chair', 'desk_mic', 'none']);
                    _maker.accessory = pick(['none', 'glasses', 'shades', 'beard', 'mustache']);
                    _maker.outfitColor = pick([
                      const Color(0xFF243046),
                      const Color(0xFFDC2626),
                      const Color(0xFF2563EB),
                      const Color(0xFF059669),
                      const Color(0xFF7C3AED),
                    ]);
                  });
                },
                child: const Text('🎲 Random', style: TextStyle(fontSize: 11)),
              ),
            ],
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _miniDropdown('Head', _maker.headShape, const ['round', 'oval', 'square', 'chibi'], (v) => setState(() => _maker.headShape = v)),
              _miniDropdown('Hair', _maker.hairStyle, const ['none', 'spiky', 'side', 'curly', 'cap', 'headphones'], (v) => setState(() => _maker.hairStyle = v)),
              _miniDropdown('Outfit', _maker.outfit, const ['suit', 'hoodie', 'tshirt', 'stickman'], (v) => setState(() => _maker.outfit = v)),
              _miniDropdown('Prop', _maker.prop, const ['boss_chair', 'gaming_chair', 'desk_mic', 'none'], (v) => setState(() => _maker.prop = v)),
              _miniDropdown('Extra', _maker.accessory, const ['none', 'glasses', 'shades', 'beard', 'mustache'], (v) => setState(() => _maker.accessory = v)),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Text('Skin: ', style: TextStyle(fontSize: 11, color: Colors.white60)),
              for (final c in const [Colors.white, Color(0xFFFFE0BD), Color(0xFFF1C27D), Color(0xFFC68642), Color(0xFF8D5524)])
                GestureDetector(
                  onTap: () => setState(() => _maker.skinColor = c),
                  child: Container(
                    width: 22,
                    height: 22,
                    margin: const EdgeInsets.only(right: 6),
                    decoration: BoxDecoration(
                      color: c,
                      shape: BoxShape.circle,
                      border: Border.all(color: _maker.skinColor == c ? const Color(0xFFFF3366) : Colors.white30, width: 2),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _miniDropdown(String label, String value, List<String> opts, ValueChanged<String> onChanged) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF0E111A),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.white12),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          isDense: true,
          style: const TextStyle(fontSize: 11, color: Colors.white),
          items: opts.map((o) => DropdownMenuItem(value: o, child: Text('$label: $o'))).toList(),
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      ),
    );
  }

  Widget _panelAudio() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _pickVoiceAudio,
                icon: const Icon(Icons.mic_rounded, size: 18),
                label: Text(_voiceName.isEmpty ? 'Upload Voice (MP3/WAV)' : _voiceName, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
              ),
            ),
            if (_voiceName.isNotEmpty) ...[
              const SizedBox(width: 6),
              IconButton(
                onPressed: () async {
                  await _pausePlayback();
                  setState(() {
                    _voicePath = null;
                    _voiceBytes = null;
                    _voiceName = '';
                    _duration = 15.0;
                  });
                },
                icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
              ),
            ],
          ],
        ),
        _sliderRow('Voice Vol', _voiceVol, 0.0, 1.0, (v) {
          setState(() => _voiceVol = v);
          _voicePlayer.setVolume(v);
        }, '${(_voiceVol * 100).round()}%'),
        const Divider(color: Colors.white12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _pickSongAudio,
                icon: const Icon(Icons.music_note_rounded, size: 18),
                label: Text(_songName.isEmpty ? '+ Add Background Song' : _songName, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
              ),
            ),
            if (_songName.isNotEmpty) ...[
              const SizedBox(width: 6),
              IconButton(
                onPressed: () async {
                  await _songPlayer.stop();
                  setState(() {
                    _songPath = null;
                    _songBytes = null;
                    _songName = '';
                  });
                },
                icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
              ),
            ],
          ],
        ),
        _sliderRow('Song Vol', _songVol, 0.0, 1.0, (v) {
          setState(() => _songVol = v);
          _songPlayer.setVolume(v);
        }, '${(_songVol * 100).round()}%'),
        SwitchListTile.adaptive(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Auto-Loop Background Song', style: TextStyle(fontSize: 12)),
          value: _songLoop,
          onChanged: (v) {
            setState(() => _songLoop = v);
            _songPlayer.setReleaseMode(v ? ReleaseMode.loop : ReleaseMode.stop);
          },
        ),
      ],
    );
  }

  Widget _panelPip() {
    final ov = _selectedOverlay;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: () => _pickPipPhoto(asSticker: false),
            icon: const Icon(Icons.add_photo_alternate_rounded, size: 18),
            label: const Text('+ Add Own Photo Overlay (PIP)'),
          ),
        ),
        const SizedBox(height: 8),
        if (ov != null) ...[
          Row(
            children: [
              Expanded(
                child: Text('Selected: ${ov.name}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF00D4FF))),
              ),
              IconButton(
                onPressed: () {
                  setState(() {
                    _overlays.removeWhere((x) => x.id == ov.id);
                    _selectedId = 'character';
                  });
                },
                icon: const Icon(Icons.delete_rounded, color: Colors.redAccent, size: 20),
              ),
            ],
          ),
          _sliderRow('Size', ov.size, 10, 90, (v) => setState(() => ov.size = v), '${ov.size.round()}%'),
          _sliderRow('Rotate', ov.rotationDeg, -180, 180, (v) => setState(() => ov.rotationDeg = v), '${ov.rotationDeg.round()}°'),
          _sliderRow('Opacity', ov.opacity, 0.1, 1.0, (v) => setState(() => ov.opacity = v), '${(ov.opacity * 100).round()}%'),
          _sliderRow('Radius', ov.radius, 0, 36, (v) => setState(() => ov.radius = v), '${ov.radius.round()}px'),
        ] else
          const Text(
            'Koi bhi Photo, Sticker ya Text add karke screen par tap karo — yahan uska size, rotation aur opacity edit hoga.',
            style: TextStyle(fontSize: 11, color: Colors.white54),
          ),
      ],
    );
  }

  Widget _panelStickers() {
    const pills = [
      ('SUBSCRIBE', Color(0xFFFF0033)),
      ('👍 LIKE', Color(0xFF2563EB)),
      ('🔥 VIRAL', Color(0xFFF97316)),
      ('💡 TIP', Color(0xFFEAB308)),
    ];
    const emojis = ['💯', '🔥', '😱', '😂', '🎙️', '👑', '⭐', '✨', '➡️', '⚠️', '✅', '💰'];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text('Tap to Add Sticker', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
            const Spacer(),
            TextButton.icon(
              onPressed: () => _pickPipPhoto(asSticker: true),
              icon: const Icon(Icons.add_photo_alternate_outlined, size: 16),
              label: const Text('Custom PNG', style: TextStyle(fontSize: 11)),
            ),
          ],
        ),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final p in pills)
              ActionChip(
                backgroundColor: p.$2,
                label: Text(p.$1, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white)),
                onPressed: () => _addOverlay(StageOverlay(
                  id: 'ov_${_nextOvId++}',
                  kind: OverlayKind.sticker,
                  name: p.$1,
                  text: p.$1,
                  bgColor: p.$2,
                  pos: const Offset(0.75, 0.22),
                  size: 28,
                  endSec: _duration,
                )),
              ),
            for (final e in emojis)
              ActionChip(
                backgroundColor: const Color(0xFF1B2030),
                label: Text(e, style: const TextStyle(fontSize: 18)),
                onPressed: () => _addOverlay(StageOverlay(
                  id: 'ov_${_nextOvId++}',
                  kind: OverlayKind.sticker,
                  name: e,
                  text: e,
                  isEmoji: true,
                  pos: const Offset(0.76, 0.25),
                  size: 20,
                  endSec: _duration,
                )),
              ),
          ],
        ),
      ],
    );
  }

  Widget _panelTextAndFilters() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _textCtrl,
                style: const TextStyle(fontSize: 12),
                decoration: const InputDecoration(
                  isDense: true,
                  hintText: 'Type text / caption...',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: () {
                final t = _textCtrl.text.trim();
                if (t.isEmpty) return;
                _addOverlay(StageOverlay(
                  id: 'ov_${_nextOvId++}',
                  kind: OverlayKind.text,
                  name: 'T: $t',
                  text: t,
                  textColor: _newTextColor,
                  bgColor: _newTextBg,
                  bgOn: _newTextBgOn,
                  pos: const Offset(0.5, 0.16),
                  size: 32,
                  endSec: _duration,
                ));
                _toast('Text add ho gaya — screen par drag karo');
              },
              child: const Text('+ Add'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            const Text('BG: ', style: TextStyle(fontSize: 11, color: Colors.white60)),
            for (final c in const [Color(0xFFFF3366), Color(0xFFFACC15), Color(0xFF2563EB), Color(0xFF0F172A)])
              GestureDetector(
                onTap: () => setState(() {
                  _newTextBg = c;
                  _newTextColor = c == const Color(0xFFFACC15) ? Colors.black : Colors.white;
                }),
                child: Container(
                  width: 22,
                  height: 22,
                  margin: const EdgeInsets.only(right: 6),
                  decoration: BoxDecoration(
                    color: c,
                    shape: BoxShape.circle,
                    border: Border.all(color: _newTextBg == c ? Colors.white : Colors.white24, width: 2),
                  ),
                ),
              ),
            const Spacer(),
            FilterChip(
              label: const Text('Pill BG', style: TextStyle(fontSize: 10)),
              selected: _newTextBgOn,
              onSelected: (v) => setState(() => _newTextBgOn = v),
            ),
          ],
        ),
        const Divider(color: Colors.white12),
        const Text('Color Filters', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: const ['Original', 'Warm', 'Cool', 'Cinema', 'Vivid', 'B&W'].map((f) {
            return ChoiceChip(
              label: Text(f, style: const TextStyle(fontSize: 11)),
              selected: _filterPreset == f,
              selectedColor: const Color(0xFFFF3366),
              onSelected: (_) => setState(() => _filterPreset = f),
            );
          }).toList(),
        ),
        _sliderRow('Vignette', _vignette, 0.0, 0.80, (v) => setState(() => _vignette = v), '${(_vignette * 100).round()}%'),
      ],
    );
  }

  Widget _sliderRow(String label, double val, double min, double max, ValueChanged<double> onChanged, String badge) {
    return Row(
      children: [
        SizedBox(width: 66, child: Text(label, style: const TextStyle(fontSize: 11, color: Colors.white70))),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
            ),
            child: Slider(value: val.clamp(min, max), min: min, max: max, onChanged: onChanged),
          ),
        ),
        SizedBox(width: 40, child: Text(badge, textAlign: TextAlign.right, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold))),
      ],
    );
  }
}

// =========================================================
// FACE PAINTER (BOSS CHAIR & CUSTOM PHOTO CHARACTER)
// =========================================================
class CharacterFacePainter extends CustomPainter {
  final CharMood mood;
  final MouthViseme viseme;
  final double intensity;
  final bool blinking;
  final double headTiltDeg;
  final double relX;
  final double relY;
  final double relScale;
  final bool withMask;

  CharacterFacePainter({
    required this.mood,
    required this.viseme,
    required this.intensity,
    required this.blinking,
    required this.headTiltDeg,
    required this.relX,
    required this.relY,
    required this.relScale,
    required this.withMask,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final fx = size.width * relX;
    final fy = size.height * relY;
    final s = (size.height * 0.086 / 56.0) * relScale;

    canvas.save();
    canvas.translate(fx, fy);
    canvas.rotate(headTiltDeg * math.pi / 180.0);
    canvas.scale(s, s);
    drawFacePrimitives(canvas, mood, viseme, intensity, blinking, withMask);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CharacterFacePainter oldDelegate) => true;
}

// =========================================================
// BUILT-IN CHARACTER MAKER PAINTER (ZERO-LAG VECTOR)
// =========================================================
class BuiltCharacterPainter extends CustomPainter {
  final MakerConfig maker;
  final CharMood mood;
  final MouthViseme viseme;
  final double intensity;
  final bool blinking;
  final double headTiltDeg;

  BuiltCharacterPainter({
    required this.maker,
    required this.mood,
    required this.viseme,
    required this.intensity,
    required this.blinking,
    required this.headTiltDeg,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.height / 420.0;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(s, s);

    final stroke = Paint()
      ..color = const Color(0xFF0F172A)
      ..strokeWidth = 5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    // 1. Chair Prop
    if (maker.prop == 'boss_chair' || maker.prop == 'gaming_chair') {
      final gaming = maker.prop == 'gaming_chair';
      final backRect = RRect.fromRectAndRadius(const Rect.fromLTWH(-95, -135, 190, 215), const Radius.circular(34));
      canvas.drawRRect(backRect, Paint()..color = gaming ? const Color(0xFF1E293B) : const Color(0xFF272C36));
      canvas.drawRRect(backRect, stroke);
      final inner = RRect.fromRectAndRadius(const Rect.fromLTWH(-65, -110, 130, 155), const Radius.circular(22));
      canvas.drawRRect(inner, Paint()..color = gaming ? const Color(0xFFFF3366) : const Color(0xFF374151));
      canvas.drawRect(const Rect.fromLTWH(-10, 120, 20, 62), Paint()..color = const Color(0xFF475569));
      canvas.drawLine(const Offset(-75, 190), const Offset(75, 190), Paint()..color = const Color(0xFF334155)..strokeWidth = 10..strokeCap = StrokeCap.round);
    }

    // 2. Body / Outfit
    if (maker.outfit == 'stickman') {
      final stick = Paint()..color = const Color(0xFF0F172A)..strokeWidth = 9..strokeCap = StrokeCap.round;
      canvas.drawLine(const Offset(0, -45), const Offset(0, 75), stick);
      canvas.drawLine(const Offset(0, -25), const Offset(-75, 35), stick);
      canvas.drawLine(const Offset(0, -25), const Offset(75, 35), stick);
      canvas.drawLine(const Offset(0, 75), const Offset(-48, 175), stick);
      canvas.drawLine(const Offset(0, 75), const Offset(48, 175), stick);
    } else {
      final pants = Paint()..color = const Color(0xFF1E293B);
      final lLeg = RRect.fromRectAndRadius(const Rect.fromLTWH(-50, 70, 38, 105), const Radius.circular(14));
      final rLeg = RRect.fromRectAndRadius(const Rect.fromLTWH(12, 70, 38, 105), const Radius.circular(14));
      canvas.drawRRect(lLeg, pants);
      canvas.drawRRect(lLeg, stroke);
      canvas.drawRRect(rLeg, pants);
      canvas.drawRRect(rLeg, stroke);

      final torso = RRect.fromRectAndRadius(const Rect.fromLTWH(-64, -52, 128, 132), const Radius.circular(28));
      canvas.drawRRect(torso, Paint()..color = maker.outfitColor);
      canvas.drawRRect(torso, stroke);

      if (maker.outfit == 'suit') {
        final shirt = Path()..moveTo(-24, -52)..lineTo(24, -52)..lineTo(14, 72)..lineTo(-14, 72)..close();
        canvas.drawPath(shirt, Paint()..color = Colors.white);
        final tie = Path()..moveTo(-6, -45)..lineTo(6, -45)..lineTo(10, 30)..lineTo(0, 44)..lineTo(-10, 30)..close();
        canvas.drawPath(tie, Paint()..color = const Color(0xFFFF3366));
      }

      final lArm = RRect.fromRectAndRadius(const Rect.fromLTWH(-96, -34, 34, 92), const Radius.circular(16));
      final rArm = RRect.fromRectAndRadius(const Rect.fromLTWH(62, -34, 34, 92), const Radius.circular(16));
      canvas.drawRRect(lArm, Paint()..color = maker.outfitColor);
      canvas.drawRRect(lArm, stroke);
      canvas.drawRRect(rArm, Paint()..color = maker.outfitColor);
      canvas.drawRRect(rArm, stroke);
      canvas.drawCircle(const Offset(-79, 64), 15, Paint()..color = maker.skinColor);
      canvas.drawCircle(const Offset(-79, 64), 15, stroke);
      canvas.drawCircle(const Offset(79, 64), 15, Paint()..color = maker.skinColor);
      canvas.drawCircle(const Offset(79, 64), 15, stroke);
    }

    // 3. Desk + Mic Prop
    if (maker.prop == 'desk_mic') {
      final desk = RRect.fromRectAndRadius(const Rect.fromLTWH(-145, 72, 290, 34), const Radius.circular(10));
      canvas.drawRRect(desk, Paint()..color = const Color(0xFF1E293B));
      canvas.drawRRect(desk, stroke);
      canvas.drawLine(const Offset(85, 72), const Offset(52, 24), Paint()..color = Colors.grey..strokeWidth = 5);
      canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(34, 4, 24, 32), const Radius.circular(12)), Paint()..color = const Color(0xFF0F172A));
      canvas.drawRect(const Rect.fromLTWH(38, 16, 16, 4), Paint()..color = const Color(0xFFFF3366));
    }

    // 4. Head + Hair + Face + Accessories
    canvas.save();
    canvas.translate(0, -112 - intensity * 3.5);
    canvas.rotate(headTiltDeg * math.pi / 180.0);

    canvas.drawRect(const Rect.fromLTWH(-14, 44, 28, 22), Paint()..color = maker.skinColor);

    final skinPaint = Paint()..color = maker.skinColor;
    if (maker.headShape == 'oval') {
      final r = Rect.fromCenter(center: Offset.zero, width: 104, height: 126);
      canvas.drawOval(r, skinPaint);
      canvas.drawOval(r, stroke);
    } else if (maker.headShape == 'square') {
      final r = RRect.fromRectAndRadius(const Rect.fromLTWH(-56, -56, 112, 112), const Radius.circular(28));
      canvas.drawRRect(r, skinPaint);
      canvas.drawRRect(r, stroke);
    } else if (maker.headShape == 'chibi') {
      canvas.drawCircle(const Offset(0, -4), 65, skinPaint);
      canvas.drawCircle(const Offset(0, -4), 65, stroke);
    } else {
      canvas.drawCircle(Offset.zero, 58, skinPaint);
      canvas.drawCircle(Offset.zero, 58, stroke);
    }

    // Hair
    final hairPaint = Paint()..color = maker.hairColor;
    if (maker.hairStyle == 'spiky') {
      final p = Path()
        ..moveTo(-54, -20)
        ..lineTo(-42, -62)
        ..lineTo(-22, -48)
        ..lineTo(-4, -76)
        ..lineTo(14, -50)
        ..lineTo(36, -68)
        ..lineTo(54, -22)
        ..quadraticBezierTo(0, -42, -54, -20)
        ..close();
      canvas.drawPath(p, hairPaint);
      canvas.drawPath(p, stroke);
    } else if (maker.hairStyle == 'cap') {
      canvas.drawArc(const Rect.fromLTWH(-60, -76, 120, 120), math.pi, math.pi, true, hairPaint);
      canvas.drawRect(const Rect.fromLTWH(-10, -24, 82, 12), hairPaint);
      canvas.drawRect(const Rect.fromLTWH(-10, -24, 82, 12), stroke);
    } else if (maker.hairStyle == 'headphones') {
      canvas.drawArc(const Rect.fromLTWH(-65, -71, 130, 130), math.pi * 1.05, math.pi * 0.9, false, Paint()..color = maker.hairColor..strokeWidth = 10..style = PaintingStyle.stroke);
      canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-72, -16, 18, 40), const Radius.circular(8)), Paint()..color = const Color(0xFFFF3366));
      canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(54, -16, 18, 40), const Radius.circular(8)), Paint()..color = const Color(0xFFFF3366));
    } else if (maker.hairStyle == 'curly') {
      for (double a = -50; a <= 50; a += 20) {
        canvas.drawCircle(Offset(a, -52 + a.abs() * 0.25), 18, hairPaint);
        canvas.drawCircle(Offset(a, -52 + a.abs() * 0.25), 18, stroke);
      }
    } else if (maker.hairStyle == 'side') {
      canvas.drawArc(const Rect.fromLTWH(-58, -72, 116, 116), math.pi * 1.05, math.pi * 0.9, true, hairPaint);
    }

    // Face
    drawFacePrimitives(canvas, mood, viseme, intensity, blinking, false);

    // Accessories
    if (maker.accessory == 'glasses') {
      final g = Paint()..color = const Color(0xFF0F172A)..strokeWidth = 3.5..style = PaintingStyle.stroke;
      canvas.drawCircle(const Offset(-20, -8), 15, g);
      canvas.drawCircle(const Offset(20, -8), 15, g);
      canvas.drawLine(const Offset(-5, -8), const Offset(5, -8), g);
    } else if (maker.accessory == 'shades') {
      final sh = Paint()..color = const Color(0xFF0F172A);
      canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-38, -20, 32, 22), const Radius.circular(6)), sh);
      canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(6, -20, 32, 22), const Radius.circular(6)), sh);
      canvas.drawRect(const Rect.fromLTWH(-6, -13, 12, 4), sh);
    } else if (maker.accessory == 'mustache') {
      canvas.drawOval(Rect.fromCenter(center: const Offset(-11, 10), width: 24, height: 9), hairPaint);
      canvas.drawOval(Rect.fromCenter(center: const Offset(11, 10), width: 24, height: 9), hairPaint);
    } else if (maker.accessory == 'beard') {
      canvas.drawArc(const Rect.fromLTWH(-46, -24, 92, 82), 0.15 * math.pi, 0.7 * math.pi, false, hairPaint);
    }

    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant BuiltCharacterPainter oldDelegate) => true;
}

void drawFacePrimitives(Canvas canvas, CharMood mood, MouthViseme viseme, double intensity, bool blinking, bool withMask) {
  if (withMask) {
    canvas.drawCircle(Offset.zero, 48, Paint()..color = Colors.white);
  }

  if (mood == CharMood.happy || mood == CharMood.surprised) {
    final blush = Paint()..color = const Color.fromRGBO(255, 110, 130, 0.28);
    canvas.drawOval(Rect.fromCenter(center: const Offset(-30, 8), width: 18, height: 10), blush);
    canvas.drawOval(Rect.fromCenter(center: const Offset(30, 8), width: 18, height: 10), blush);
  }

  final strokePaint = Paint()
    ..color = const Color(0xFF0F172A)
    ..strokeWidth = 3.6
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round;

  final fillDark = Paint()..color = const Color(0xFF0F172A);

  // Eyes
  const eyeY = -8.0;
  const eyeX = 18.0;
  if (mood == CharMood.cool) {
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-36, -19, 31, 20), const Radius.circular(5)), fillDark);
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(5, -19, 31, 20), const Radius.circular(5)), fillDark);
    canvas.drawRect(const Rect.fromLTWH(-5, -12, 10, 4), fillDark);
  } else if (blinking) {
    canvas.drawLine(const Offset(-eyeX - 7, eyeY), const Offset(-eyeX + 7, eyeY), strokePaint);
    canvas.drawLine(const Offset(eyeX - 7, eyeY), const Offset(eyeX + 7, eyeY), strokePaint);
  } else if (mood == CharMood.happy) {
    canvas.drawArc(Rect.fromCircle(center: const Offset(-eyeX, eyeY + 2), radius: 7.5), math.pi * 1.1, math.pi * 0.8, false, strokePaint);
    canvas.drawArc(Rect.fromCircle(center: const Offset(eyeX, eyeY + 2), radius: 7.5), math.pi * 1.1, math.pi * 0.8, false, strokePaint);
  } else {
    final rW = mood == CharMood.surprised ? 14.0 : 10.5;
    final rH = mood == CharMood.surprised ? 19.0 : 17.0;
    canvas.drawOval(Rect.fromCenter(center: const Offset(-eyeX, eyeY), width: rW, height: rH), fillDark);
    canvas.drawOval(Rect.fromCenter(center: const Offset(eyeX, eyeY), width: rW, height: rH), fillDark);
    canvas.drawCircle(const Offset(-eyeX - 1.5, eyeY - 3), 2, Paint()..color = Colors.white);
    canvas.drawCircle(const Offset(eyeX - 1.5, eyeY - 3), 2, Paint()..color = Colors.white);
  }

  // Eyebrows
  final browY = -23.0 - intensity * 4.5;
  if (mood == CharMood.angry) {
    canvas.drawLine(Offset(-28, browY - 2), Offset(-9, browY + 7), strokePaint);
    canvas.drawLine(Offset(28, browY - 2), Offset(9, browY + 7), strokePaint);
  } else if (mood == CharMood.sad) {
    canvas.drawLine(Offset(-28, browY + 6), Offset(-10, browY - 2), strokePaint);
    canvas.drawLine(Offset(28, browY + 6), Offset(10, browY - 2), strokePaint);
  } else if (mood == CharMood.thinking) {
    canvas.drawLine(Offset(-28, browY + 2), Offset(-9, browY + 2), strokePaint);
    canvas.drawLine(Offset(9, browY - 4), Offset(28, browY - 7), strokePaint);
  } else {
    canvas.drawLine(Offset(-26, browY), Offset(-10, browY - 2), strokePaint);
    canvas.drawLine(Offset(10, browY - 2), Offset(26, browY), strokePaint);
  }

  // Mouth (6 Visemes)
  const mY = 20.0;
  final mouthFill = Paint()..color = const Color(0xFF7F1D1D);
  if (viseme == MouthViseme.closed) {
    final path = Path();
    if (mood == CharMood.happy || mood == CharMood.cool) {
      path.moveTo(-15, mY - 2);
      path.quadraticBezierTo(0, mY + 11, 15, mY - 2);
    } else if (mood == CharMood.sad || mood == CharMood.angry) {
      path.moveTo(-13, mY + 5);
      path.quadraticBezierTo(0, mY - 5, 13, mY + 5);
    } else if (mood == CharMood.thinking) {
      path.moveTo(-10, mY + 2);
      path.lineTo(11, mY - 1);
    } else {
      path.moveTo(-13, mY + 1);
      path.quadraticBezierTo(0, mY + 5, 13, mY + 1);
    }
    canvas.drawPath(path, strokePaint);
  } else if (viseme == MouthViseme.oo) {
    final r = Rect.fromCenter(center: const Offset(0, mY + 2), width: 17, height: 21);
    canvas.drawOval(r, mouthFill);
    canvas.drawOval(r, strokePaint);
  } else if (viseme == MouthViseme.sf) {
    final r = RRect.fromRectAndRadius(const Rect.fromLTWH(-15, mY - 4, 30, 9), const Radius.circular(4));
    canvas.drawRRect(r, Paint()..color = Colors.white);
    canvas.drawRRect(r, strokePaint);
  } else if (viseme == MouthViseme.aah) {
    final h = 24.0 + intensity * 12.0;
    final r = Rect.fromCenter(center: const Offset(0, mY + 3), width: 34, height: h);
    canvas.drawOval(r, mouthFill);
    canvas.drawOval(r, strokePaint);
    canvas.drawRect(Rect.fromLTWH(-11, mY + 3 - h / 2 + 2, 22, 5), Paint()..color = Colors.white);
  } else {
    final r = Rect.fromCenter(center: const Offset(0, mY + 2), width: 28, height: 14);
    canvas.drawOval(r, mouthFill);
    canvas.drawOval(r, strokePaint);
  }
}

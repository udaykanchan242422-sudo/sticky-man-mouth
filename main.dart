import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';

void main() {
  runApp(const StickCutApp());
}

class StickCutApp extends StatelessWidget {
  const StickCutApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'StickCut Studio',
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

class StudioHomeScreen extends StatefulWidget {
  const StudioHomeScreen({super.key});

  @override
  State<StudioHomeScreen> createState() => _StudioHomeScreenState();
}

class _StudioHomeScreenState extends State<StudioHomeScreen> {
  // Canvas & Project State
  String _aspectRatio = '16:9';
  String _quality = '1080p';
  int _fps = 24;
  int _selectedToolTab = 0;

  // Background State
  String _bgPreset = 'Studio Dark';
  final Map<String, List<Color>> _bgGradients = const {
    'Studio Dark': [Color(0xFF222B45), Color(0xFF0B0F1A)],
    'Podcast': [Color(0xFF3B2314), Color(0xFF0F0A07)],
    'Cyber Neon': [Color(0xFF1A0B2E), Color(0xFF083344)],
    'Green Screen': [Color(0xFF00B140), Color(0xFF00B140)],
    'Studio Light': [Color(0xFFF8FAFC), Color(0xFFE0E7FF)],
  };

  // Character State (Draggable + Resizable + Expressions)
  Offset _charPos = const Offset(0.5, 0.54); // normalized 0..1
  double _charScale = 0.85;
  bool _charFlip = false;
  CharMood _mood = CharMood.normal;
  MouthViseme _viseme = MouthViseme.closed;
  double _intensity = 0.0;
  bool _isBlinking = false;

  // Playback / Demo Lip-Sync State
  bool _isPlaying = false;
  double _currentTime = 0.0;
  final double _duration = 15.0;
  Timer? _playTimer;

  double get _ratioValue {
    switch (_aspectRatio) {
      case '9:16':
        return 9 / 16;
      case '1:1':
        return 1.0;
      case '4:5':
        return 4 / 5;
      default:
        return 16 / 9;
    }
  }

  @override
  void dispose() {
    _playTimer?.cancel();
    super.dispose();
  }

  void _togglePlay() {
    if (_isPlaying) {
      _playTimer?.cancel();
      setState(() {
        _isPlaying = false;
        _viseme = MouthViseme.closed;
        _intensity = 0.0;
      });
      return;
    }

    if (_currentTime >= _duration) _currentTime = 0.0;
    setState(() => _isPlaying = true);

    const stepMs = 42; // ~24 FPS lightweight preview loop
    _playTimer = Timer.periodic(const Duration(milliseconds: stepMs), (_) {
      if (!mounted) return;
      final nextT = _currentTime + stepMs / 1000.0;
      if (nextT >= _duration) {
        _togglePlay();
        setState(() => _currentTime = _duration);
        return;
      }

      final wave = (math.sin(nextT * 13) + math.sin(nextT * 21) * 0.5 + 1.5) / 3.0;
      final talking = math.sin(nextT * 2.6) > -0.5;
      final visemes = MouthViseme.values;
      setState(() {
        _currentTime = nextT;
        _intensity = talking ? wave * 0.9 : 0.0;
        _viseme = talking
            ? visemes[1 + ((nextT * 9).floor() % (visemes.length - 1))]
            : MouthViseme.closed;
        _isBlinking = (nextT % 3.8) > 3.66;
      });
    });
  }

  String _fmt(double sec) {
    final m = (sec ~/ 60).toString().padLeft(2, '0');
    final s = (sec.floor() % 60).toString().padLeft(2, '0');
    final d = ((sec % 1) * 10).floor();
    return '$m:$s.$d';
  }

  void _openExportSheet() {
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
                  const Text(
                    'Export Native MP4 Video',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Hardware-accelerated export settings (FFmpegKit / MediaCodec ready).',
                    style: TextStyle(fontSize: 12, color: Colors.white60),
                  ),
                  const SizedBox(height: 16),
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
                          decoration: const InputDecoration(labelText: 'FPS'),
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
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              'Export config locked: $_aspectRatio • $_quality • $_fps FPS',
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.download_rounded),
                      label: const Text('Start Fast Native Export'),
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

  @override
  Widget build(BuildContext context) {
    final bgColors = _bgGradients[_bgPreset]!;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF121622),
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('StickCut Studio', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
            Text(
              '$_aspectRatio • $_quality • $_fps FPS',
              style: const TextStyle(fontSize: 11, color: Colors.white54),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              const ratios = ['16:9', '9:16', '1:1', '4:5'];
              final idx = (ratios.indexOf(_aspectRatio) + 1) % ratios.length;
              setState(() => _aspectRatio = ratios[idx]);
            },
            child: Text(_aspectRatio, style: const TextStyle(fontWeight: FontWeight.bold)),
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
          // 1. PREVIEW STAGE (DRAGGABLE CHARACTER + LIVE EXPRESSIONS)
          Expanded(
            flex: 5,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: AspectRatio(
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
                        borderRadius: BorderRadius.circular(14),
                        child: GestureDetector(
                          onPanUpdate: (details) {
                            setState(() {
                              _charPos = Offset(
                                (_charPos.dx + details.delta.dx / w).clamp(0.08, 0.92),
                                (_charPos.dy + details.delta.dy / h).clamp(0.08, 0.92),
                              );
                            });
                          },
                          child: Container(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: bgColors,
                              ),
                            ),
                            child: Stack(
                              children: [
                                Positioned(
                                  left: left,
                                  top: top,
                                  width: charW,
                                  height: charH,
                                  child: Transform(
                                    alignment: Alignment.center,
                                    transform: Matrix4.identity()..scale(_charFlip ? -1.0 : 1.0, 1.0),
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        Image.asset(
                                          'assets/boss_character.png',
                                          fit: BoxFit.contain,
                                        ),
                                        CustomPaint(
                                          painter: CharacterFacePainter(
                                            mood: _mood,
                                            viseme: _viseme,
                                            intensity: _intensity,
                                            blinking: _isBlinking,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),

          // 2. QUICK MOOD STRIP
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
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
                    onSelected: (_) => setState(() => _mood = m),
                  ),
                );
              }).toList(),
            ),
          ),

          // 3. PLAYBACK TRANSPORT + MULTI-TRACK TIMELINE
          Container(
            margin: const EdgeInsets.fromLTRB(12, 8, 12, 6),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFF141824),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white10),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton.filled(
                      onPressed: _togglePlay,
                      icon: Icon(_isPlaying ? Icons.pause : Icons.play_arrow),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${_fmt(_currentTime)} / ${_fmt(_duration)}',
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 12, color: Color(0xFF00D4FF)),
                    ),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: () {
                        setState(() => _currentTime = 0);
                        if (!_isPlaying) _togglePlay();
                      },
                      icon: const Icon(Icons.graphic_eq, size: 16),
                      label: const Text('Demo Voice', style: TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(trackHeight: 3),
                  child: Slider(
                    value: _currentTime.clamp(0.0, _duration),
                    min: 0,
                    max: _duration,
                    onChanged: (v) => setState(() => _currentTime = v),
                  ),
                ),
                _buildTrackPill('BG', _bgPreset, Colors.indigo),
                const SizedBox(height: 4),
                _buildTrackPill('CHAR', 'Boss Chair • ${_mood.name}', const Color(0xFFFF3366)),
                const SizedBox(height: 4),
                _buildTrackPill('AUDIO', 'Voice + BGM Mix Track (Ready)', Colors.teal),
              ],
            ),
          ),

          // 4. ACTIVE TOOL INSPECTOR
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            color: const Color(0xFF121622),
            child: _buildToolControls(),
          ),

          // 5. BOTTOM INSHOT-STYLE TOOL DOCK
          Container(
            color: const Color(0xFF0E111A),
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _dockItem(0, Icons.dashboard_customize_outlined, 'BG'),
                _dockItem(1, Icons.face_retouching_natural, 'Character'),
                _dockItem(2, Icons.music_note_outlined, 'Audio'),
                _dockItem(3, Icons.layers_outlined, 'PIP/Text'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTrackPill(String tag, String label, Color color) {
    return Row(
      children: [
        SizedBox(
          width: 44,
          child: Text(tag, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.white54)),
        ),
        Expanded(
          child: Container(
            height: 20,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            alignment: Alignment.centerLeft,
            decoration: BoxDecoration(
              color: color.withOpacity(0.35),
              borderRadius: BorderRadius.circular(5),
              border: Border.all(color: color.withOpacity(0.6)),
            ),
            child: Text(label, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600)),
          ),
        ),
      ],
    );
  }

  Widget _buildToolControls() {
    if (_selectedToolTab == 0) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: _bgGradients.keys.map((name) {
            final active = name == _bgPreset;
            return Padding(
              padding: const EdgeInsets.only(right: 8),
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  backgroundColor: active ? const Color(0xFFFF3366) : const Color(0xFF1B2030),
                  foregroundColor: Colors.white,
                ),
                onPressed: () => setState(() => _bgPreset = name),
                child: Text(name, style: const TextStyle(fontSize: 12)),
              ),
            );
          }).toList(),
        ),
      );
    }
    if (_selectedToolTab == 1) {
      return Row(
        children: [
          const Text('Size', style: TextStyle(fontSize: 12)),
          Expanded(
            child: Slider(
              value: _charScale,
              min: 0.35,
              max: 1.4,
              onChanged: (v) => setState(() => _charScale = v),
            ),
          ),
          IconButton(
            tooltip: 'Flip Character',
            onPressed: () => setState(() => _charFlip = !_charFlip),
            icon: const Icon(Icons.flip),
          ),
          IconButton(
            tooltip: 'Center Character',
            onPressed: () => setState(() => _charPos = const Offset(0.5, 0.54)),
            icon: const Icon(Icons.center_focus_strong),
          ),
        ],
      );
    }
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 8),
      child: Text(
        'Tip: Firebase Studio mein file_picker, just_audio aur ffmpeg_kit_flutter add karke full audio/video upload connect karein.',
        style: TextStyle(fontSize: 12, color: Colors.white70),
      ),
    );
  }

  Widget _dockItem(int idx, IconData icon, String label) {
    final active = _selectedToolTab == idx;
    return InkWell(
      onTap: () => setState(() => _selectedToolTab = idx),
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 20, color: active ? const Color(0xFFFF3366) : Colors.white60),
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
}

class CharacterFacePainter extends CustomPainter {
  final CharMood mood;
  final MouthViseme viseme;
  final double intensity;
  final bool blinking;

  CharacterFacePainter({
    required this.mood,
    required this.viseme,
    required this.intensity,
    required this.blinking,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Calibrated Boss Chair head anchor
    final fx = size.width * 0.50;
    final fy = size.height * 0.203;
    final s = (size.height * 0.086) / 56.0;

    canvas.save();
    canvas.translate(fx, fy);
    canvas.scale(s, s);

    // White head mask to cleanly replace static eyes
    canvas.drawCircle(Offset.zero, 48, Paint()..color = Colors.white);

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
    } else {
      canvas.drawOval(Rect.fromCenter(center: const Offset(-eyeX, eyeY), width: 10.5, height: 17), fillDark);
      canvas.drawOval(Rect.fromCenter(center: const Offset(eyeX, eyeY), width: 10.5, height: 17), fillDark);
    }

    // Eyebrows
    final browY = -23.0 - intensity * 4.5;
    if (mood == CharMood.angry) {
      canvas.drawLine(Offset(-28, browY - 2), Offset(-9, browY + 7), strokePaint);
      canvas.drawLine(Offset(28, browY - 2), Offset(9, browY + 7), strokePaint);
    } else if (mood == CharMood.sad) {
      canvas.drawLine(Offset(-28, browY + 6), Offset(-10, browY - 2), strokePaint);
      canvas.drawLine(Offset(28, browY + 6), Offset(10, browY - 2), strokePaint);
    } else {
      canvas.drawLine(Offset(-26, browY), Offset(-10, browY - 2), strokePaint);
      canvas.drawLine(Offset(10, browY - 2), Offset(26, browY), strokePaint);
    }

    // Mouth Visemes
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
      } else {
        path.moveTo(-13, mY + 1);
        path.quadraticBezierTo(0, mY + 5, 13, mY + 1);
      }
      canvas.drawPath(path, strokePaint);
    } else if (viseme == MouthViseme.oo) {
      final r = Rect.fromCenter(center: const Offset(0, mY + 2), width: 17, height: 21);
      canvas.drawOval(r, mouthFill);
      canvas.drawOval(r, strokePaint);
    } else if (viseme == MouthViseme.aah) {
      final h = 24.0 + intensity * 12.0;
      final r = Rect.fromCenter(center: const Offset(0, mY + 3), width: 34, height: h);
      canvas.drawOval(r, mouthFill);
      canvas.drawOval(r, strokePaint);
    } else {
      final r = Rect.fromCenter(center: const Offset(0, mY + 2), width: 28, height: 14);
      canvas.drawOval(r, mouthFill);
      canvas.drawOval(r, strokePaint);
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CharacterFacePainter oldDelegate) => true;
}

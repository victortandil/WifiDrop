import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:record/record.dart';

import 'state.dart';
import 'widgets.dart';

String fmtMs(int ms) {
  final s = (ms / 1000).round();
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// Un solo reproductor para todas las notas de voz (si empieza otra, se corta la anterior).
class VoicePlayer extends ChangeNotifier {
  static final instance = VoicePlayer._();
  final AudioPlayer _p = AudioPlayer();
  String? playing;
  bool paused = false;
  Duration pos = Duration.zero;
  Duration dur = Duration.zero;

  VoicePlayer._() {
    _p.onPositionChanged.listen((d) {
      pos = d;
      notifyListeners();
    });
    _p.onDurationChanged.listen((d) {
      dur = d;
      notifyListeners();
    });
    _p.onPlayerComplete.listen((_) {
      playing = null;
      paused = false;
      pos = Duration.zero;
      notifyListeners();
    });
  }

  Future<void> toggle(String path) async {
    try {
      if (playing == path) {
        if (paused) {
          await _p.resume();
          paused = false;
        } else {
          await _p.pause();
          paused = true;
        }
      } else {
        await _p.stop();
        playing = path;
        paused = false;
        pos = Duration.zero;
        dur = Duration.zero;
        await _p.play(DeviceFileSource(path));
      }
    } catch (_) {
      playing = null;
    }
    notifyListeners();
  }
}

/// Contenido de un globo de nota de voz: ▶ / ⏸, barra de avance y duración.
class VoiceBubbleContent extends StatelessWidget {
  final ChatMessage m;
  final Color fg;
  const VoiceBubbleContent({super.key, required this.m, required this.fg});

  @override
  Widget build(BuildContext context) {
    final exists = File(m.audio!).existsSync();
    return ListenableBuilder(
      listenable: VoicePlayer.instance,
      builder: (context, _) {
        final vp = VoicePlayer.instance;
        final active = vp.playing == m.audio;
        final total = vp.dur.inMilliseconds > 0 && active ? vp.dur.inMilliseconds : (m.ms ?? 0);
        final progress = active && total > 0 ? (vp.pos.inMilliseconds / total).clamp(0.0, 1.0) : 0.0;
        return SizedBox(
          width: 230,
          child: Row(children: [
            Material(
              color: fg.withValues(alpha: .18),
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: exists ? () => vp.toggle(m.audio!) : null,
                child: SizedBox(
                  width: 42,
                  height: 42,
                  child: Icon(
                    !exists ? Icons.error_outline_rounded : (active && !vp.paused ? Icons.pause_rounded : Icons.play_arrow_rounded),
                    color: fg,
                    size: 28,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 6,
                    color: fg,
                    backgroundColor: fg.withValues(alpha: .2),
                  ),
                ),
                const SizedBox(height: 4),
                Text(active ? '${fmtMs(vp.pos.inMilliseconds)} / ${fmtMs(total)}' : '🎤 ${fmtMs(m.ms ?? 0)}',
                    style: TextStyle(color: fg.withValues(alpha: .8), fontSize: 12)),
              ]),
            ),
          ]),
        );
      },
    );
  }
}

/// Grabador de notas de voz (AAC si el equipo lo permite; si no, WAV).
class VoiceRecorder {
  final AudioRecorder _rec = AudioRecorder();
  final Stopwatch _sw = Stopwatch();
  String? _path;

  int get elapsedMs => _sw.elapsedMilliseconds;
  bool get recording => _sw.isRunning;

  /// Devuelve false si no hay permiso de micrófono o falla.
  Future<bool> start(Directory dir) async {
    try {
      if (!await _rec.hasPermission()) return false;
      final aac = await _rec.isEncoderSupported(AudioEncoder.aacLc);
      final ext = aac ? 'm4a' : 'wav';
      _path = '${dir.path}${Platform.pathSeparator}voz_${DateTime.now().millisecondsSinceEpoch}.$ext';
      await _rec.start(
        RecordConfig(encoder: aac ? AudioEncoder.aacLc : AudioEncoder.wav, bitRate: 64000, numChannels: 1),
        path: _path!,
      );
      _sw
        ..reset()
        ..start();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Termina y devuelve (ruta, duración), o null si falló.
  Future<(String, int)?> stop() async {
    _sw.stop();
    try {
      final p = await _rec.stop() ?? _path;
      if (p == null || !await File(p).exists()) return null;
      return (p, _sw.elapsedMilliseconds);
    } catch (_) {
      return null;
    }
  }

  Future<void> cancel() async {
    _sw.stop();
    try {
      await _rec.cancel();
    } catch (_) {}
  }

  void dispose() => _rec.dispose();
}

/// Punto rojo que late mientras se graba.
class RecordingDot extends StatefulWidget {
  const RecordingDot({super.key});
  @override
  State<RecordingDot> createState() => _RecordingDotState();
}

class _RecordingDotState extends State<RecordingDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: Tween(begin: .35, end: 1.0).animate(_c),
        child: Container(width: 14, height: 14, decoration: BoxDecoration(color: kDanger, shape: BoxShape.circle)),
      );
}

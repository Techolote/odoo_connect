import 'dart:async';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

/// Compact voice note recorder button backed by the `record` package.
class VoiceNoteRecorder extends StatefulWidget {
  const VoiceNoteRecorder({
    super.key,
    required this.onVoiceNoteRecorded,
    this.enabled = true,
  });

  final ValueChanged<String> onVoiceNoteRecorded;
  final bool enabled;

  @override
  State<VoiceNoteRecorder> createState() => _VoiceNoteRecorderState();
}

class _VoiceNoteRecorderState extends State<VoiceNoteRecorder> {
  final AudioRecorder _recorder = AudioRecorder();
  Timer? _timer;
  bool _isRecording = false;
  int _elapsedSeconds = 0;

  @override
  void dispose() {
    _timer?.cancel();
    _recorder.dispose();
    super.dispose();
  }

  Future<void> _toggleRecording() async {
    if (!widget.enabled) return;
    if (_isRecording) {
      await _stopAndEmit();
    } else {
      await _startRecording();
    }
  }

  Future<void> _startRecording() async {
    try {
      final hasPermission = await _recorder.hasPermission();
      if (!hasPermission) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Se necesita permiso del micrófono para las notas de voz.'),
          ),
        );
        return;
      }

      final tempDir = await getTemporaryDirectory();
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final outputPath = '${tempDir.path}/voice_note_$timestamp.m4a';

      await _recorder.start(
        const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 64000),
        path: outputPath,
      );

      _timer?.cancel();
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() {
          _elapsedSeconds += 1;
        });
      });

      if (!mounted) return;
      setState(() {
        _isRecording = true;
        _elapsedSeconds = 0;
      });
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No se pudo iniciar la grabación.')),
      );
    }
  }

  Future<void> _stopAndEmit() async {
    _timer?.cancel();
    _timer = null;
    try {
      final path = await _recorder.stop();
      if (!mounted) return;
      setState(() {
        _isRecording = false;
        _elapsedSeconds = 0;
      });
      if (path != null && path.isNotEmpty) {
        widget.onVoiceNoteRecorded(path);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isRecording = false;
        _elapsedSeconds = 0;
      });
    }
  }

  String _formatDuration(int totalSeconds) {
    final minutes = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    if (_isRecording) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(Icons.fiber_manual_record, size: 12, color: colorScheme.error),
          const SizedBox(width: 4),
          Text(
            _formatDuration(_elapsedSeconds),
            style: textTheme.labelMedium?.copyWith(
              color: colorScheme.error,
              fontWeight: FontWeight.w600,
            ),
          ),
          IconButton(
            tooltip: 'Detener y enviar nota de voz',
            onPressed: _stopAndEmit,
            icon: Icon(Icons.stop_circle_rounded, color: colorScheme.error),
          ),
        ],
      );
    }

    return IconButton(
      tooltip: 'Grabar nota de voz',
      onPressed: widget.enabled ? _toggleRecording : null,
      icon: const Icon(Icons.mic_none_rounded),
    );
  }
}

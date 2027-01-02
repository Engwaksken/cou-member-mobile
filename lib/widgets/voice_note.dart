import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/api_client.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../core/voice_notes.dart';

/// "1:05" from 65.
String voiceLength(int seconds) => '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

/// A finished recording.
typedef VoiceNote = ({Uint8List sound, int seconds});

/// Records a voice note, which can be played back or deleted before it is sent.
class VoiceNoteRecorder extends StatefulWidget {
  const VoiceNoteRecorder({super.key, required this.voice, required this.maxSeconds, required this.onChanged, this.onRecording, this.autoStart = false});

  final VoiceNotes voice;
  final int maxSeconds;

  /// Start recording without waiting for a tap.
  final bool autoStart;

  /// The finished recording, or null when it was deleted.
  final ValueChanged<VoiceNote?> onChanged;

  /// Whether the microphone is on, so the form can wait for the recording to finish.
  final ValueChanged<bool>? onRecording;

  @override
  State<VoiceNoteRecorder> createState() => _VoiceNoteRecorderState();
}

class _VoiceNoteRecorderState extends State<VoiceNoteRecorder> {
  late final AppLifecycleListener _lifecycle;
  Timer? _timer;
  int _seconds = 0;
  bool _busy = false;
  bool _recording = false;
  VoiceNote? _note;
  String? _error;

  @override
  void initState() {
    super.initState();
    // Phones silence the microphone of an app that is not on screen, so finish with what was said so far.
    _lifecycle = AppLifecycleListener(onHide: () {
      if (_recording) _stop();
    });
    if (widget.autoStart) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _start();
      });
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _timer?.cancel();
    if (_recording || _busy) widget.voice.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final problem = await widget.voice.start();
    if (!mounted) {
      // The form was closed while the phone was asking for the microphone.
      if (problem == null) unawaited(widget.voice.cancel());
      return;
    }
    setState(() {
      _busy = false;
      _error = problem;
      _recording = problem == null;
      _seconds = 0;
    });
    if (problem != null) return;
    widget.onRecording?.call(true);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      setState(() => _seconds++);
      if (_seconds >= widget.maxSeconds) _stop();
    });
  }

  Future<void> _stop() async {
    if (_busy) return;
    _timer?.cancel();
    setState(() => _busy = true);
    final sound = await widget.voice.stop();
    if (!mounted) return;
    final note = sound == null || _seconds < 1 ? null : (sound: sound, seconds: _seconds);
    setState(() {
      _busy = false;
      _recording = false;
      _note = note;
      if (note == null) _error = 'Nothing was recorded. Please try again.';
    });
    widget.onRecording?.call(false);
    widget.onChanged(note);
  }

  void _remove() {
    widget.voice.stopPlaying();
    setState(() => _note = null);
    widget.onChanged(null);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final note = _note;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (note != null)
          Row(
            children: [
              Expanded(child: VoicePlayer(voice: widget.voice, seconds: note.seconds, load: () async => note.sound)),
              IconButton(key: const Key('voice-delete'), tooltip: 'Delete voice note', onPressed: _remove, icon: const Icon(Icons.delete_outline)),
            ],
          )
        else if (_recording)
          FilledButton.icon(
            key: const Key('voice-stop'),
            style: FilledButton.styleFrom(backgroundColor: scheme.error, foregroundColor: scheme.onError),
            onPressed: _busy ? null : _stop,
            icon: const Icon(Icons.stop),
            label: Text('Stop   ${voiceLength(_seconds)} / ${voiceLength(widget.maxSeconds)}'),
          )
        else
          OutlinedButton.icon(
            key: const Key('voice-record'),
            onPressed: _busy ? null : _start,
            icon: const Icon(Icons.mic_none),
            label: const Text('Record a voice note'),
          ),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_error!, style: TextStyle(color: scheme.error))),
      ],
    );
  }
}

/// Plays or stops one voice note. [load] is asked for the sound the first time it is played.
class VoicePlayer extends StatefulWidget {
  const VoicePlayer({super.key, required this.voice, required this.seconds, required this.load});

  final VoiceNotes voice;
  final int seconds;
  final Future<Uint8List> Function() load;

  @override
  State<VoicePlayer> createState() => _VoicePlayerState();
}

class _VoicePlayerState extends State<VoicePlayer> {
  Uint8List? _sound;
  bool _loading = false;
  bool _playing = false;

  @override
  void dispose() {
    if (_playing) widget.voice.stopPlaying();
    super.dispose();
  }

  Future<void> _toggle() async {
    if (_playing) return widget.voice.stopPlaying();
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _loading = true);
    try {
      final sound = _sound ??= await widget.load();
      if (!mounted) return;
      await widget.voice.play(sound, () {
        if (mounted) setState(() => _playing = false);
      });
      if (mounted) {
        setState(() => _playing = true);
      } else {
        await widget.voice.stopPlaying();
      }
    } catch (e) {
      debugPrint('Could not play a voice note: $e');
      messenger.showSnackBar(SnackBar(content: Text(e is ApiException ? e.message : 'The voice note could not be played.')));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: FilledButton.tonalIcon(
        onPressed: _loading ? null : _toggle,
        icon: _loading
            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
            : Icon(_playing ? Icons.stop : Icons.play_arrow, color: AppColors.purple),
        label: Text('${_playing ? 'Stop' : 'Play'} voice note  ${voiceLength(widget.seconds)}'),
      ),
    );
  }
}

/// Player for a testimony or prayer request from the server; nothing when it has no voice note.
class FellowshipVoice extends StatelessWidget {
  const FellowshipVoice({super.key, required this.kind, required this.item});

  final String kind;
  final Map<String, dynamic> item;

  @override
  Widget build(BuildContext context) {
    final session = context.read<Session>();
    final voice = session.voice;
    final seconds = (item['voice_seconds'] as num?)?.toInt() ?? 0;
    if (voice == null || seconds < 1) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: VoicePlayer(
        key: ValueKey('voice-$kind-${item['id']}'),
        voice: voice,
        seconds: seconds,
        load: () => session.api.download('fellowship_voice', {'kind': kind, 'id': '${item['id']}'}),
      ),
    );
  }
}

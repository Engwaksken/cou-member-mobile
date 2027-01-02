import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

/// Records and plays voice notes, one at a time. Recordings are private, so nothing stays on the phone afterwards.
abstract class VoiceNotes {
  /// Starts recording, asking for the microphone the first time. Returns null once recording, otherwise what went wrong.
  Future<String?> start();

  /// Ends the recording and returns it; null when nothing was recorded.
  Future<Uint8List?> stop();

  /// Ends the recording and throws it away.
  Future<void> cancel();

  /// Plays [sound]. [onDone] is called when it ends, or when something else is played or recorded instead.
  Future<void> play(Uint8List sound, void Function() onDone);
  Future<void> stopPlaying();
}

class DeviceVoiceNotes implements VoiceNotes {
  // Created on first use, so the microphone and speaker are left alone until someone wants a voice note.
  late final _recorder = AudioRecorder();
  late final _player = AudioPlayer()..onPlayerComplete.listen((_) => stopPlaying());
  void Function()? _onDone;
  File? _playing;
  int _files = 0;

  Future<File> _newFile() async => File('${(await getTemporaryDirectory()).path}/voice_${DateTime.now().millisecondsSinceEpoch}_${_files++}.m4a');

  static Future<void> _delete(File? file) async {
    try {
      if (file != null && await file.exists()) await file.delete();
    } on FileSystemException catch (e) {
      debugPrint('Could not delete a voice note: $e');
    }
  }

  @override
  Future<String?> start() async {
    await stopPlaying();
    try {
      if (!await _recorder.hasPermission()) return 'Allow the microphone for this app in your phone settings, then try again.';
      // Mono speech at a low rate: five minutes is about 1.5 MB.
      await _recorder.start(
        const RecordConfig(bitRate: 32000, sampleRate: 22050, numChannels: 1, audioInterruption: AudioInterruptionMode.pauseResume),
        path: (await _newFile()).path,
      );
      return null;
    } catch (e) {
      debugPrint('Could not record: $e');
      return 'The microphone could not be used. Please write your message instead.';
    }
  }

  @override
  Future<Uint8List?> stop() async {
    try {
      final path = await _recorder.stop();
      if (path == null) return null;
      final file = File(path);
      final sound = await file.readAsBytes();
      await _delete(file);
      return sound.isEmpty ? null : sound;
    } catch (e) {
      debugPrint('Could not finish the recording: $e');
      return null;
    }
  }

  @override
  Future<void> cancel() async {
    try {
      await _recorder.cancel();
    } catch (e) {
      debugPrint('Could not cancel the recording: $e');
    }
  }

  @override
  Future<void> play(Uint8List sound, void Function() onDone) async {
    await stopPlaying();
    _onDone = onDone;
    final file = _playing = await _newFile();
    await file.writeAsBytes(sound, flush: true);
    await _player.play(DeviceFileSource(file.path, mimeType: 'audio/mp4'));
  }

  @override
  Future<void> stopPlaying() async {
    final done = _onDone;
    final file = _playing;
    if (done == null && file == null) return;
    _onDone = null;
    _playing = null;
    try {
      await _player.stop();
    } catch (e) {
      debugPrint('Could not stop the voice note: $e');
    }
    await _delete(file);
    done?.call();
  }
}

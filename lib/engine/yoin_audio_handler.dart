import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:audio_service/audio_service.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'folder_scanner.dart';
import 'media_name_cleaner.dart';

class YoinAudioHandler extends BaseAudioHandler with SeekHandler {
  YoinAudioHandler(this._player) {
    _subs.addAll([
      _player.stream.playing.listen((_) => _broadcastState()),
      _player.stream.buffering.listen((_) => _broadcastState()),
      _player.stream.duration.listen((dur) {
        final cur = mediaItem.value;
        if (cur != null && dur > Duration.zero && cur.duration != dur) {
          mediaItem.add(cur.copyWith(duration: dur));
        }
      }),
      _player.stream.position.listen((pos) {
        if ((pos.inMilliseconds - _lastBroadcastPosMs).abs() >= 1000) {
          _lastBroadcastPosMs = pos.inMilliseconds;
          _broadcastState();
        }
      }),
    ]);
  }

  final Player _player;
  final _subs = <StreamSubscription>[];
  int _lastBroadcastPosMs = -2000;

  // Hooked by YoinPlayerNotifier so earbud & lockscreen taps work on Hybrid + YT Music queues!
  Future<void> Function()? onPlayRequested;
  Future<void> Function()? onPauseRequested;
  Future<void> Function()? onSkipNextRequested;
  Future<void> Function()? onSkipPreviousRequested;
  Future<void> Function(Duration position)? onSeekRequested;

  void _broadcastState() {
    final playing = _player.state.playing;
    final buffering = _player.state.buffering;
    final pos = _player.state.position;
    final rate = _player.state.rate;

    playbackState.add(
      PlaybackState(
        controls: [
          MediaControl.skipToPrevious,
          playing ? MediaControl.pause : MediaControl.play,
          MediaControl.skipToNext,
        ],
        systemActions: const {
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
          MediaAction.skipToNext,
          MediaAction.skipToPrevious,
        },
        androidCompactActionIndices: const [0, 1, 2],
        processingState: buffering
            ? AudioProcessingState.buffering
            : AudioProcessingState.ready,
        playing: playing,
        updatePosition: pos,
        speed: playing ? rate : 0.0,
      ),
    );
  }

  Future<void> updateMetadata(
    YoinTrack track,
    Uint8List? artBytes, {
    String? titleOverride,
    String? artistOverride,
    Duration? durationOverride,
  }) async {
    Uri? artUri;
    if (artBytes != null && artBytes.isNotEmpty) {
      try {
        final tmp = await getTemporaryDirectory();
        final file = File(p.join(tmp.path, 'yoin_notif_art.jpg'));
        await file.writeAsBytes(artBytes, flush: true);
        artUri = Uri.file(file.path);
      } catch (_) {}
    }

    final parsed = MediaNameCleaner.parse(track.title);
    final title = titleOverride ??
        (track.artistOverride != null ? track.title : parsed.title);
    final artist =
        artistOverride ?? track.artistOverride ?? parsed.artist ?? 'Yoin';

    final dur = durationOverride ??
        (_player.state.duration > Duration.zero
            ? _player.state.duration
            : null);

    mediaItem.add(
      MediaItem(
        id: track.path,
        title: title,
        artist: artist,
        album: p.basename(track.folderPath),
        duration: dur,
        artUri: artUri,
      ),
    );
    _broadcastState();
  }

  @override
  Future<void> play() async {
    if (onPlayRequested != null) {
      await onPlayRequested!();
    } else {
      await _player.play();
    }
  }

  @override
  Future<void> pause() async {
    if (onPauseRequested != null) {
      await onPauseRequested!();
    } else {
      await _player.pause();
    }
  }

  @override
  Future<void> skipToNext() async {
    if (onSkipNextRequested != null) {
      await onSkipNextRequested!();
    } else {
      await _player.next();
    }
  }

  @override
  Future<void> skipToPrevious() async {
    if (onSkipPreviousRequested != null) {
      await onSkipPreviousRequested!();
    } else {
      await _player.previous();
    }
  }

  @override
  Future<void> seek(Duration position) async {
    if (onSeekRequested != null) {
      await onSeekRequested!(position);
    } else {
      await _player.seek(position);
    }
    _broadcastState();
  }

  @override
  Future<void> stop() async {
    await _player.stop();
    playbackState.add(
      playbackState.value.copyWith(
        playing: false,
        processingState: AudioProcessingState.idle,
      ),
    );
    await super.stop();
  }

  Future<void> disposeHandler() async {
    for (final s in _subs) {
      await s.cancel();
    }
  }
}
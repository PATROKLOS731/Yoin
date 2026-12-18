import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:audio_service/audio_service.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'embedded_tag_reader.dart';
import 'folder_scanner.dart';
import 'media_name_cleaner.dart';

class YoinAudioHandler extends BaseAudioHandler with SeekHandler {
  YoinAudioHandler(this._player) {
    _subs.addAll([
      _player.stream.playing.listen((_) => _broadcastState()),
      _player.stream.buffering.listen((_) => _broadcastState()),
      _player.stream.rate.listen((_) => _broadcastState()),
      _player.stream.duration.listen((dur) {
        final cur = mediaItem.value;
        if (cur != null && dur > Duration.zero && cur.duration != dur) {
          mediaItem.add(cur.copyWith(duration: dur));
          _broadcastState();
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
  int _artSeq = 0;
  File? _lastArtFile;
  int? _queueIndex;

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
    final buf = _player.state.buffer;
    final rate = _player.state.rate;

    playbackState.add(
      PlaybackState(
        controls: [
          MediaControl.skipToPrevious,
          playing ? MediaControl.pause : MediaControl.play,
          MediaControl.skipToNext,
        ],
        systemActions: const {
          MediaAction.play,
          MediaAction.pause,
          MediaAction.playPause,
          MediaAction.stop,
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
        bufferedPosition: buf,
        speed: playing ? rate : 0.0,
        queueIndex: _queueIndex,
      ),
    );
  }

  Future<Uri?> _writeFreshArtUri(Uint8List? artBytes) async {
    if (artBytes == null || artBytes.isEmpty) return null;
    try {
      final tmp = await getTemporaryDirectory();
      final nextFile = File(p.join(tmp.path, 'yoin_notif_art_${++_artSeq}.jpg'));
      await nextFile.writeAsBytes(artBytes, flush: true);
      final prev = _lastArtFile;
      _lastArtFile = nextFile;
      if (prev != null && prev.path != nextFile.path && prev.existsSync()) {
        try {
          prev.deleteSync();
        } catch (_) {}
      }
      return Uri.file(nextFile.path);
    } catch (_) {
      return null;
    }
  }

  Future<void> updateMetadata(
    YoinTrack track,
    Uint8List? artBytes, {
    String? titleOverride,
    String? artistOverride,
    Duration? durationOverride,
    int? queueIndex,
  }) async {
    _queueIndex = queueIndex ?? _queueIndex;
    final artUri = await _writeFreshArtUri(artBytes);

    final liveTags = (!track.isStream && !track.isVideo)
        ? EmbeddedTagReader.readSync(track.path)
        : EmbeddedAudioTags.empty;

    final parsed = MediaNameCleaner.parse(track.title);
    final title = (titleOverride != null && titleOverride.trim().isNotEmpty)
        ? titleOverride.trim()
        : ((liveTags.title != null && liveTags.title!.isNotEmpty)
            ? MediaNameCleaner.parse(liveTags.title!).title
            : (track.artistOverride != null ? track.title : parsed.title));

    final artist = (artistOverride != null && artistOverride.trim().isNotEmpty)
        ? artistOverride.trim()
        : (track.artistOverride ??
            liveTags.bestArtist ??
            parsed.artist ??
            'Yoin');

    final album = (liveTags.album != null && liveTags.album!.isNotEmpty)
        ? liveTags.album!
        : p.basename(track.folderPath);

    final dur = (durationOverride != null && durationOverride > Duration.zero)
        ? durationOverride
        : (_player.state.duration > Duration.zero
            ? _player.state.duration
            : null);

    mediaItem.add(
      MediaItem(
        id: track.path,
        title: title,
        artist: artist,
        album: album,
        duration: dur,
        artUri: artUri,
      ),
    );
    _lastBroadcastPosMs = _player.state.position.inMilliseconds;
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
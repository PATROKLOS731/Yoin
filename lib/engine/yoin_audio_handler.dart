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
import 'smart_playlist_engine.dart';
import 'yoin_db.dart';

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
  List<YoinTrack> _browseLibrary = const [];

  // Hooked by YoinPlayerNotifier so earbud, lockscreen & Android Auto taps work cleanly
  Future<void> Function()? onPlayRequested;
  Future<void> Function()? onPauseRequested;
  Future<void> Function()? onSkipNextRequested;
  Future<void> Function()? onSkipPreviousRequested;
  Future<void> Function(Duration position)? onSeekRequested;
  Future<void> Function(List<YoinTrack> tracks, int startIndex)?
      onPlayQueueRequested;

  void setBrowseLibrary(List<YoinTrack> tracks) {
    _browseLibrary = tracks;
  }

  MediaItem _trackToMediaItem(YoinTrack t, {String prefix = 'track'}) {
    final parsed = MediaNameCleaner.parse(t.title);
    final title = t.artistOverride != null ? t.title : parsed.title;
    final artist = t.artistOverride ?? parsed.artist ?? 'Yoin';
    final album = t.albumOverride ?? p.basename(t.folderPath);
    return MediaItem(
      id: '$prefix::${t.path}',
      title: title,
      artist: artist,
      album: album,
      playable: true,
    );
  }

  @override
  Future<List<MediaItem>> getChildren(
    String parentMediaId, [
    Map<String, dynamic>? options,
  ]) async {
    if (parentMediaId == AudioService.browsableRootId ||
        parentMediaId == 'root') {
      return const [
        MediaItem(
          id: 'cat_favorites',
          title: 'Favorites',
          playable: false,
        ),
        MediaItem(
          id: 'cat_recent',
          title: 'Recently Played',
          playable: false,
        ),
        MediaItem(
          id: 'cat_smart',
          title: 'Smart Playlists',
          playable: false,
        ),
        MediaItem(
          id: 'cat_playlists',
          title: 'Playlists',
          playable: false,
        ),
        MediaItem(
          id: 'cat_all',
          title: 'Library Tracks',
          playable: false,
        ),
      ];
    }

    if (parentMediaId == 'cat_favorites') {
      final favs = await YoinDb.getFavorites();
      return favs
          .take(100)
          .map((t) => _trackToMediaItem(t, prefix: 'fav'))
          .toList();
    }

    if (parentMediaId == 'cat_recent') {
      final recentPaths = await YoinDb.getRecentTrackPaths(limit: 40);
      final byPath = {for (final t in _browseLibrary) t.path: t};
      return [
        for (final path in recentPaths)
          if (byPath[path] != null)
            _trackToMediaItem(byPath[path]!, prefix: 'recent'),
      ];
    }

    if (parentMediaId == 'cat_smart') {
      final allSmart = await SmartPlaylistEngine.loadAll();
      return allSmart
          .map((sp) => MediaItem(
                id: 'smart::${sp.id}',
                title: sp.name,
                album: sp.subtitle,
                playable: false,
              ))
          .toList();
    }

    if (parentMediaId.startsWith('smart::')) {
      final id = parentMediaId.substring(7);
      final allSmart = await SmartPlaylistEngine.loadAll();
      final match = allSmart.where((s) => s.id == id);
      if (match.isEmpty) return const [];
      final tracks = await SmartPlaylistEngine.evaluate(
        playlist: match.first,
        library: _browseLibrary,
      );
      return tracks
          .take(100)
          .map((t) => _trackToMediaItem(t, prefix: 'smart_item::$id'))
          .toList();
    }

    if (parentMediaId == 'cat_playlists') {
      final pls = await YoinDb.getPlaylists();
      return pls
          .map((pl) => MediaItem(
                id: 'pl::${pl.id}',
                title: pl.name,
                album: '${pl.tracks.length} tracks',
                playable: false,
              ))
          .toList();
    }

    if (parentMediaId.startsWith('pl::')) {
      final id = parentMediaId.substring(4);
      final pls = await YoinDb.getPlaylists();
      final match = pls.where((pl) => pl.id == id);
      if (match.isEmpty) return const [];
      return match.first.tracks
          .take(120)
          .map((t) => _trackToMediaItem(t, prefix: 'pl_item::$id'))
          .toList();
    }

    if (parentMediaId == 'cat_all') {
      return _browseLibrary
          .where((t) => !t.isVideo)
          .take(150)
          .map((t) => _trackToMediaItem(t, prefix: 'all'))
          .toList();
    }

    return const [];
  }

  @override
  Future<void> playFromMediaId(
    String mediaId, [
    Map<String, dynamic>? extras,
  ]) async {
    final cb = onPlayQueueRequested;
    if (cb == null) return;

    if (mediaId.startsWith('fav::')) {
      final targetPath = mediaId.substring(5);
      final favs = await YoinDb.getFavorites();
      final idx = favs.indexWhere((t) => t.path == targetPath);
      if (idx >= 0) await cb(favs, idx);
      return;
    }

    if (mediaId.startsWith('pl_item::')) {
      final parts = mediaId.split('::');
      if (parts.length >= 3) {
        final plId = parts[1];
        final targetPath = parts.sublist(2).join('::');
        final pls = await YoinDb.getPlaylists();
        final match = pls.where((pl) => pl.id == plId);
        if (match.isNotEmpty) {
          final idx = match.first.tracks.indexWhere((t) => t.path == targetPath);
          if (idx >= 0) await cb(match.first.tracks, idx);
        }
      }
      return;
    }

    if (mediaId.startsWith('smart_item::')) {
      final parts = mediaId.split('::');
      if (parts.length >= 3) {
        final spId = parts[1];
        final targetPath = parts.sublist(2).join('::');
        final allSmart = await SmartPlaylistEngine.loadAll();
        final match = allSmart.where((s) => s.id == spId);
        if (match.isNotEmpty) {
          final tracks = await SmartPlaylistEngine.evaluate(
            playlist: match.first,
            library: _browseLibrary,
          );
          final idx = tracks.indexWhere((t) => t.path == targetPath);
          if (idx >= 0) await cb(tracks, idx);
        }
      }
      return;
    }

    final cleanPath = mediaId.contains('::')
        ? mediaId.substring(mediaId.indexOf('::') + 2)
        : mediaId;
    final audioOnly = _browseLibrary.where((t) => !t.isVideo).toList();
    final idx = audioOnly.indexWhere((t) => t.path == cleanPath);
    if (idx >= 0) {
      await cb(audioOnly, idx);
    }
  }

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
        ? EmbeddedTagReader.readSync(track.playbackPath)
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

    final album = track.albumOverride ??
        ((liveTags.album != null && liveTags.album!.isNotEmpty)
            ? liveTags.album!
            : p.basename(track.folderPath));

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

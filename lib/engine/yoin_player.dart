import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/theme/color_extractor.dart';
import '../core/theme/yoin_visual_settings.dart';
import '../features/lyrics/lyrics_engine.dart';
import 'ab_loop_store.dart';
import 'bookmark_store.dart';
import 'folder_profile_store.dart';
import 'folder_scanner.dart';
import 'folder_sort_store.dart';
import 'lyrics_offset_store.dart';
import 'media_name_cleaner.dart';
import 'session_store.dart';
import 'sound_lab_store.dart';
import 'spotify_youtube_bridge.dart';
import 'stream_cache.dart';
import 'thumbnail_cache.dart';
import 'yoin_audio_focus.dart';
import 'yoin_audio_handler.dart';
import 'yoin_db.dart';
import 'yoin_widget_bridge.dart';

final yoinCorePlayerProvider = Provider<Player>((ref) {
  throw UnimplementedError('yoinCorePlayerProvider must be overridden');
});

final yoinAudioHandlerProvider = Provider<YoinAudioHandler?>((ref) => null);

class YoinPlayerState {
  const YoinPlayerState({
    this.queue = const [],
    this.currentIndex = -1,
    this.isPlaying = false,
    this.isResolvingStream = false,
    this.videoMode = false,
    this.canvasMode = false,
    this.isShuffle = false,
    this.repeatMode = PlaylistMode.loop,
    this.crossfadeSeconds = 0,
    this.currentArtBytes,
    this.shaderColors = ColorExtractor.defaultPalette,
    this.lyrics = const [],
    this.lyricsSynced = true,
    this.isFetchingLyrics = false,
    this.isFetchingCover = false,
    this.activeProfile = const FolderProfile(),
    this.soundLab = const SoundLabConfig(),
    this.bookmarks = const [],
    this.sleepRemaining,
    this.isFavorite = false,
    this.smartRadioEnabled = true,
    this.isCurrentStreamCached = false,
    this.activeOverride,
    this.loopPointA,
    this.loopPointB,
    this.savedHighlight,
    this.highlightsMode = false,
    this.lyricsOffsetMs = 0,
  });

  final List<YoinTrack> queue;
  final int currentIndex;
  final bool isPlaying;
  final bool isResolvingStream;
  final bool videoMode;
  final bool canvasMode;
  final bool isShuffle;
  final PlaylistMode repeatMode;
  final int crossfadeSeconds;
  final Uint8List? currentArtBytes;
  final List<Color> shaderColors;
  final List<LyricLine> lyrics;
  final bool lyricsSynced;
  final bool isFetchingLyrics;
  final bool isFetchingCover;
  final FolderProfile activeProfile;
  final SoundLabConfig soundLab;
  final List<TrackBookmark> bookmarks;
  final Duration? sleepRemaining;
  final bool isFavorite;
  final bool smartRadioEnabled;
  final bool isCurrentStreamCached;
  final TrackOverride? activeOverride;
  final Duration? loopPointA;
  final Duration? loopPointB;
  final HighlightRange? savedHighlight;
  final bool highlightsMode;
  final int lyricsOffsetMs;

  YoinTrack? get currentTrack =>
      (currentIndex >= 0 && currentIndex < queue.length)
          ? queue[currentIndex]
          : null;

  YoinPlayerState copyWith({
    List<YoinTrack>? queue,
    int? currentIndex,
    bool? isPlaying,
    bool? isResolvingStream,
    bool? videoMode,
    bool? canvasMode,
    bool? isShuffle,
    PlaylistMode? repeatMode,
    int? crossfadeSeconds,
    Uint8List? currentArtBytes,
    bool clearArt = false,
    List<Color>? shaderColors,
    List<LyricLine>? lyrics,
    bool? lyricsSynced,
    bool? isFetchingLyrics,
    bool? isFetchingCover,
    FolderProfile? activeProfile,
    SoundLabConfig? soundLab,
    List<TrackBookmark>? bookmarks,
    Duration? sleepRemaining,
    bool clearSleep = false,
    bool? isFavorite,
    bool? smartRadioEnabled,
    bool? isCurrentStreamCached,
    TrackOverride? activeOverride,
    bool clearOverride = false,
    Duration? loopPointA,
    bool clearLoopA = false,
    Duration? loopPointB,
    bool clearLoopB = false,
    HighlightRange? savedHighlight,
    bool clearHighlight = false,
    bool? highlightsMode,
    int? lyricsOffsetMs,
  }) {
    return YoinPlayerState(
      queue: queue ?? this.queue,
      currentIndex: currentIndex ?? this.currentIndex,
      isPlaying: isPlaying ?? this.isPlaying,
      isResolvingStream: isResolvingStream ?? this.isResolvingStream,
      videoMode: videoMode ?? this.videoMode,
      canvasMode: canvasMode ?? this.canvasMode,
      isShuffle: isShuffle ?? this.isShuffle,
      repeatMode: repeatMode ?? this.repeatMode,
      crossfadeSeconds: crossfadeSeconds ?? this.crossfadeSeconds,
      currentArtBytes:
          clearArt ? null : (currentArtBytes ?? this.currentArtBytes),
      shaderColors: shaderColors ?? this.shaderColors,
      lyrics: lyrics ?? this.lyrics,
      lyricsSynced: lyricsSynced ?? this.lyricsSynced,
      isFetchingLyrics: isFetchingLyrics ?? this.isFetchingLyrics,
      isFetchingCover: isFetchingCover ?? this.isFetchingCover,
      activeProfile: activeProfile ?? this.activeProfile,
      soundLab: soundLab ?? this.soundLab,
      bookmarks: bookmarks ?? this.bookmarks,
      sleepRemaining:
          clearSleep ? null : (sleepRemaining ?? this.sleepRemaining),
      isFavorite: isFavorite ?? this.isFavorite,
      smartRadioEnabled: smartRadioEnabled ?? this.smartRadioEnabled,
      isCurrentStreamCached:
          isCurrentStreamCached ?? this.isCurrentStreamCached,
      activeOverride:
          clearOverride ? null : (activeOverride ?? this.activeOverride),
      loopPointA: clearLoopA ? null : (loopPointA ?? this.loopPointA),
      loopPointB: clearLoopB ? null : (loopPointB ?? this.loopPointB),
      savedHighlight:
          clearHighlight ? null : (savedHighlight ?? this.savedHighlight),
      highlightsMode: highlightsMode ?? this.highlightsMode,
      lyricsOffsetMs: lyricsOffsetMs ?? this.lyricsOffsetMs,
    );
  }
}

class YoinPlayerNotifier extends Notifier<YoinPlayerState> {
  late final Player player;
  late final Player _deckB;
  late final VideoController videoController;
  YoinAudioHandler? _audioHandler;

  final ValueNotifier<Duration> positionNotifier = ValueNotifier(Duration.zero);
  final ValueNotifier<Duration> durationNotifier = ValueNotifier(Duration.zero);

  final _subs = <StreamSubscription>[];
  Timer? _sleepTimer;
  Timer? _statsTimer;
  String? _loadedTrackPath;
  int _lastSavedSec = -10;
  int _pendingStatSeconds = 0;
  bool _countedPlayForCurrent = false;
  bool _isHybridQueue = false;
  bool _advancingHybrid = false;
  bool _fetchingRadio = false;
  bool _highlightAdvancing = false;
  bool _deckBActive = false;
  int? _deckBTargetIndex;
  bool _isDucked = false;
  bool _pausedByTransientFocus = false;
  bool _pendingSessionRestore = false;
  Duration _pendingRestorePos = Duration.zero;
  List<YoinTrack> _knownLocalLibrary = const [];

  void setLocalLibraryReference(List<YoinTrack> tracks) {
    _knownLocalLibrary = tracks;
  }

  @override
  YoinPlayerState build() {
    player = ref.read(yoinCorePlayerProvider);
    _deckB = Player(
      configuration: const PlayerConfiguration(title: 'Yoin Deck B'),
    );
    _deckB.setVolume(0.0);
    videoController = VideoController(player);
    _audioHandler = ref.read(yoinAudioHandlerProvider);

    // Route lockscreen & Bluetooth earbud controls directly through YoinPlayerNotifier
    _audioHandler?.onPlayRequested = () => play();
    _audioHandler?.onPauseRequested = () => pause(userInitiated: true);
    _audioHandler?.onSkipNextRequested = () => next();
    _audioHandler?.onSkipPreviousRequested = () => previous();
    _audioHandler?.onSeekRequested = (pos) => seek(pos);

    YoinWidgetBridge.init(
      onPlayPause: () => togglePlayPause(),
      onNext: () => next(),
      onPrevious: () => previous(),
      onToggleFavorite: () => toggleFavoriteCurrent(),
    );

    ref.listen<YoinVisualSettings>(yoinVisualSettingsProvider, (prev, next) {
      if (prev?.skin != next.skin) {
        _syncHomeWidget(forceArt: true);
      }
    });

    YoinAudioFocusBridge.init(
      onNoisyOrLoss: () {
        _pausedByTransientFocus = false;
        if (state.isPlaying) unawaited(pause(userInitiated: false));
      },
      onTransientLoss: () {
        if (state.isPlaying) {
          _pausedByTransientFocus = true;
          unawaited(pause(userInitiated: false));
        }
      },
      onDuck: () {
        if (state.isPlaying && !_deckBActive) {
          _isDucked = true;
          unawaited(player.setVolume(28.0));
        }
      },
      onGain: () {
        if (_isDucked) {
          _isDucked = false;
          if (!_deckBActive) unawaited(player.setVolume(100.0));
        }
        if (_pausedByTransientFocus) {
          _pausedByTransientFocus = false;
          unawaited(play());
        }
      },
    );

    unawaited(_initEngineProps());

    _statsTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (state.isPlaying && state.currentTrack != null) {
        _pendingStatSeconds++;
        if (!_countedPlayForCurrent && _pendingStatSeconds >= 5) {
          _countedPlayForCurrent = true;
          unawaited(YoinDb.recordListen(
            track: state.currentTrack!,
            addSeconds: _pendingStatSeconds,
            incrementPlay: true,
          ));
          _pendingStatSeconds = 0;
        } else if (_pendingStatSeconds >= 10) {
          unawaited(YoinDb.recordListen(
            track: state.currentTrack!,
            addSeconds: _pendingStatSeconds,
          ));
          _pendingStatSeconds = 0;
        }
      }
    });

    _subs.addAll([
      player.stream.playing.listen((playing) {
        if (state.isPlaying != playing) {
          state = state.copyWith(isPlaying: playing);
          _syncHomeWidget();
        }
        if (playing) {
          unawaited(YoinAudioFocusBridge.requestFocus());
        } else {
          _saveFolderResume();
          _persistSession();
          _flushStats();
        }
      }),
      player.stream.position.listen((pos) {
        if (_pendingSessionRestore) return;
        if ((pos.inMilliseconds - positionNotifier.value.inMilliseconds)
                .abs() >=
            120) {
          positionNotifier.value = pos;
        }
        _handleLoopAndHighlights(pos);
        _driveDualDeckCrossfade(pos, durationNotifier.value);
        if ((pos.inSeconds - _lastSavedSec).abs() >= 5) {
          _lastSavedSec = pos.inSeconds;
          _saveFolderResume();
          _persistSession();
        }
      }),
      player.stream.duration.listen((dur) {
        durationNotifier.value = dur;
      }),
      player.stream.completed.listen((done) {
        if (done && !_advancingHybrid) {
          _advancingHybrid = true;
          unawaited(_onPrimaryTrackCompleted().whenComplete(() {
            _advancingHybrid = false;
          }));
        }
      }),
      player.stream.playlist.listen((pl) {
        if (!_isHybridQueue &&
            !_deckBActive &&
            !_pendingSessionRestore &&
            pl.index >= 0 &&
            pl.index < state.queue.length) {
          final track = state.queue[pl.index];
          state = state.copyWith(
            currentIndex: pl.index,
            videoMode: track.isVideo ? state.videoMode : false,
          );
          _onTrackActivated(track);
          _maybeTriggerSmartRadio();
        }
      }),
    ]);

    ref.onDispose(() {
      _sleepTimer?.cancel();
      _statsTimer?.cancel();
      positionNotifier.dispose();
      durationNotifier.dispose();
      for (final s in _subs) {
        s.cancel();
      }
      unawaited(YoinAudioFocusBridge.abandonFocus());
      unawaited(_deckB.dispose());
    });

    return const YoinPlayerState();
  }

  Future<void> _initEngineProps() async {
    try {
      await (player.platform as dynamic).setProperty('gapless-audio', 'yes');
      await (_deckB.platform as dynamic).setProperty('gapless-audio', 'yes');
    } catch (_) {}
    try {
      final prefs = await SharedPreferences.getInstance();
      final cf = prefs.getInt('yoin_crossfade_sec') ?? 0;
      final lab = await SoundLabStore.load();
      state = state.copyWith(crossfadeSeconds: cf, soundLab: lab);
      await _applyAudioDsp();
    } catch (_) {}

    // Instant Cold-Start Session Restore (paused on frame 1 at exact timestamp)
    try {
      final saved = await SessionStore.load();
      if (saved != null && state.queue.isEmpty) {
        _pendingSessionRestore = true;
        _pendingRestorePos = Duration(milliseconds: saved.positionMs);
        _isHybridQueue = saved.queue.any((t) => t.isStream);
        positionNotifier.value = _pendingRestorePos;

        state = state.copyWith(
          queue: saved.queue,
          currentIndex: saved.currentIndex,
          isShuffle: saved.isShuffle,
          repeatMode: saved.repeatMode,
          isPlaying: false,
        );
        await _onTrackActivated(saved.queue[saved.currentIndex]);
      }
    } catch (_) {}
  }

  void _persistSession() {
    if (state.queue.isEmpty || state.currentIndex < 0) return;
    unawaited(SessionStore.save(
      queue: state.queue,
      currentIndex: state.currentIndex,
      positionMs: positionNotifier.value.inMilliseconds,
      isShuffle: state.isShuffle,
      repeatMode: state.repeatMode,
    ));
  }

  /// True Dual-Deck Overlapping Crossfade with millisecond-accurate Deck B -> Deck A handoff.
  void _driveDualDeckCrossfade(Duration pos, Duration dur) {
    final cf = state.crossfadeSeconds;
    if (cf <= 0 || dur.inSeconds <= cf * 2 + 3 || state.queue.length < 2) {
      return;
    }
    if (state.currentTrack?.isVideo == true) return;

    final cfMs = cf * 1000;
    final remMs = dur.inMilliseconds - pos.inMilliseconds;

    if (!_deckBActive && remMs > 0 && remMs <= cfMs) {
      final nextIdx = _computeNextIndex();
      if (nextIdx == null || nextIdx == state.currentIndex) return;
      final nextTrack = state.queue[nextIdx];
      if (nextTrack.isVideo || nextTrack.isStream) return;

      _deckBActive = true;
      _deckBTargetIndex = nextIdx;
      unawaited(_startDeckBOverlap(nextTrack));
      return;
    }

    if (_deckBActive && remMs > 0 && remMs <= cfMs) {
      final frac = (1.0 - (remMs / cfMs)).clamp(0.0, 1.0);
      final maxVol = _isDucked ? 28.0 : 100.0;
      player.setVolume((1.0 - frac) * maxVol);
      _deckB.setVolume(frac * maxVol);
    }
  }

  Future<void> _startDeckBOverlap(YoinTrack nextTrack) async {
    try {
      await _deckB.setVolume(0.0);
      await _deckB.open(Media(nextTrack.path), play: true);
    } catch (_) {
      _deckBActive = false;
      _deckBTargetIndex = null;
    }
  }

  Future<void> _onPrimaryTrackCompleted() async {
    // Seamless millisecond-matched Deck B handoff (no 00:00 restart glitch!)
    if (_deckBActive && _deckBTargetIndex != null) {
      final targetIdx = _deckBTargetIndex!;
      final targetTrack = state.queue[targetIdx];
      final targetVol = _isDucked ? 28.0 : 100.0;

      // Keep Deck B playing audibly while Deck A loads and seeks to Deck B's exact position
      await player.setVolume(0.0);
      await _deckB.setVolume(targetVol);

      if (_isHybridQueue) {
        await player.open(Media(targetTrack.path), play: false);
      } else {
        await player.open(
          Playlist(
            state.queue.map((t) => Media(t.path)).toList(),
            index: targetIdx,
          ),
          play: false,
        );
        await player.setPlaylistMode(state.repeatMode);
        await player.setShuffle(state.isShuffle);
      }

      try {
        await player.stream.duration
            .firstWhere((d) => d > Duration.zero)
            .timeout(const Duration(milliseconds: 800));
      } catch (_) {}

      final liveDeckBPos = _deckB.state.position;
      if (liveDeckBPos > const Duration(milliseconds: 250)) {
        await player.seek(liveDeckBPos + const Duration(milliseconds: 70));
      }

      await _applyAudioDsp();
      await player.play();
      await player.setVolume(targetVol);
      await _deckB.stop();

      _deckBActive = false;
      _deckBTargetIndex = null;

      state = state.copyWith(currentIndex: targetIdx, videoMode: false);
      _onTrackActivated(targetTrack);
      _maybeTriggerSmartRadio();
      return;
    }

    await player.setVolume(_isDucked ? 28.0 : 100.0);
    if (_isHybridQueue) {
      await _advanceHybridQueue();
    } else if (state.smartRadioEnabled &&
        state.queue.length - state.currentIndex <= 1) {
      await _maybeTriggerSmartRadio();
    }
  }

  int? _computeNextIndex() {
    if (state.queue.isEmpty) return null;
    if (state.repeatMode == PlaylistMode.single) return state.currentIndex;
    final n = state.currentIndex + 1;
    if (n < state.queue.length) return n;
    if (state.repeatMode == PlaylistMode.loop) return 0;
    return null;
  }

  Future<void> _applyAudioDsp() async {
    final lab = state.soundLab;
    final profile = state.activeProfile;
    final effectiveSpeed =
        (profile.speed * lab.speed * lab.fxSpeedMultiplier).clamp(0.5, 2.0);

    try {
      await (player.platform as dynamic).setProperty(
        'audio-pitch-correction',
        lab.pitchCorrectionEnabled ? 'yes' : 'no',
      );
    } catch (_) {}
    try {
      await player.setRate(effectiveSpeed);
    } catch (_) {}

    final af = lab.isModified ? lab.buildMpvFilter() : profile.mpvAudioFilter;
    if (lab.pitchSemitones.abs() >= 0.05) {
      try {
        await (player.platform as dynamic).setProperty('af', '');
      } catch (_) {}
      try {
        await player.setPitch(lab.pitchRatio);
      } catch (_) {}
      if (af.isNotEmpty) {
        try {
          await (player.platform as dynamic).command(['af', 'add', af]);
        } catch (_) {}
      }
    } else {
      try {
        await player.setPitch(1.0);
      } catch (_) {}
      try {
        await (player.platform as dynamic).setProperty('af', af);
      } catch (_) {}
    }
  }

  Future<void> updateSoundLab(SoundLabConfig cfg) async {
    state = state.copyWith(soundLab: cfg);
    await SoundLabStore.save(cfg);
    await _applyAudioDsp();
  }

  void toggleSmartRadio() {
    state = state.copyWith(smartRadioEnabled: !state.smartRadioEnabled);
    _maybeTriggerSmartRadio();
  }

  Future<void> _maybeTriggerSmartRadio() async {
    if (!state.smartRadioEnabled || _fetchingRadio) return;
    final track = state.currentTrack;
    if (track == null || track.isVideo) return;
    if (state.queue.length - state.currentIndex > 2) return;

    _fetchingRadio = true;
    try {
      final exclude = state.queue.map((t) => t.path).toSet();
      final additions = await SpotifyYouTubeBridge.fetchSmartRadioTracks(
        seed: track,
        localLibrary: _knownLocalLibrary,
        excludePaths: exclude,
      );
      if (additions.isNotEmpty) {
        final updated = [...state.queue, ...additions];
        if (!_isHybridQueue && additions.any((t) => t.isStream)) {
          _isHybridQueue = true;
        } else if (!_isHybridQueue && !_pendingSessionRestore) {
          for (final t in additions) {
            await player.add(Media(t.path));
          }
        }
        state = state.copyWith(queue: updated);
      }
    } finally {
      _fetchingRadio = false;
    }
  }

  Future<Uint8List?> _loadAlbumCoverOverride(YoinTrack track) async {
    if (track.isStream || track.isVideo) return null;
    final saved = await FolderSortStore.getSavedAlbumOrder(track.folderPath);
    final cp = saved?.coverPath;
    if (cp == null) return null;
    final f = File(cp);
    if (!f.existsSync()) return null;
    try {
      return await f.readAsBytes();
    } catch (_) {
      return null;
    }
  }

  Future<void> refreshCurrentMetadata() async {
    final track = state.currentTrack;
    if (track == null) return;
    final ov = await YoinDb.getOverride(track.path);
    final art = await _loadAlbumCoverOverride(track) ??
        await ThumbnailCache.getThumbnail(
          track,
          maxSize: 600,
          autoFetchOnline: false,
        );
    final palette = await ColorExtractor.extractPalette(art);
    state = state.copyWith(
      activeOverride: ov,
      clearOverride: ov == null,
      currentArtBytes: art,
      clearArt: art == null,
      shaderColors: palette,
    );
    await _audioHandler?.updateMetadata(
      track,
      art,
      titleOverride: ov?.customTitle,
      artistOverride: ov?.customArtist,
    );
    _syncHomeWidget(forceArt: true);
  }

  Future<void> setCrossfadeSeconds(int seconds) async {
    state = state.copyWith(crossfadeSeconds: seconds);
    await player.setVolume(_isDucked ? 28.0 : 100.0);
    await _deckB.stop();
    _deckBActive = false;
    _deckBTargetIndex = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('yoin_crossfade_sec', seconds);
  }

  void toggleCanvasMode() {
    state = state.copyWith(canvasMode: !state.canvasMode);
  }

  void _flushStats() {
    final track = state.currentTrack;
    if (track != null && _pendingStatSeconds > 0) {
      final sec = _pendingStatSeconds;
      _pendingStatSeconds = 0;
      unawaited(YoinDb.recordListen(track: track, addSeconds: sec));
    }
  }

  Future<void> _saveFolderResume() async {
    final track = state.currentTrack;
    if (track == null || track.isStream) return;
    final current = await FolderProfileStore.get(track.folderPath);
    await FolderProfileStore.save(
      track.folderPath,
      current.copyWith(
        lastTrackPath: track.path,
        lastPositionMs: positionNotifier.value.inMilliseconds,
      ),
    );
  }

  Future<void> updateFolderProfile(
    String folderPath,
    FolderProfile profile,
  ) async {
    await FolderProfileStore.save(folderPath, profile);
    if (state.currentTrack?.folderPath == folderPath) {
      state = state.copyWith(activeProfile: profile, isShuffle: profile.shuffle);
      await _applyAudioDsp();
      await player.setShuffle(profile.shuffle);
    }
  }

  Future<void> _onTrackActivated(YoinTrack track) async {
    if (_loadedTrackPath == track.path) return;
    _flushStats();
    _loadedTrackPath = track.path;
    _lastSavedSec = -10;
    _countedPlayForCurrent = false;

    final profile = track.isStream
        ? const FolderProfile()
        : await FolderProfileStore.get(track.folderPath);
    final pins = await BookmarkStore.getForTrack(track.path);
    final fav = await YoinDb.isFavorite(track.path);
    final ov = await YoinDb.getOverride(track.path);
    final hl = await AbLoopStore.getForTrack(track.path);
    final lrcOffset = await LyricsOffsetStore.getOffsetMs(track.path);
    final cached =
        track.isStream ? await StreamCache.isCached(track.path) : false;

    if (_loadedTrackPath != track.path) return;

    state = state.copyWith(
      lyrics: const [],
      lyricsSynced: true,
      isFetchingLyrics: false,
      isFetchingCover: false,
      activeProfile: profile,
      bookmarks: pins,
      isFavorite: fav,
      isCurrentStreamCached: cached,
      activeOverride: ov,
      clearOverride: ov == null,
      clearLoopA: true,
      clearLoopB: true,
      savedHighlight: hl,
      clearHighlight: hl == null,
      lyricsOffsetMs: lrcOffset,
    );
    await _applyAudioDsp();
    if (!_pendingSessionRestore && state.highlightsMode && hl != null && hl.isValid) {
      unawaited(Future<void>.delayed(const Duration(milliseconds: 220), () {
        if (state.currentTrack?.path == track.path) seek(hl.start);
      }));
    }

    final artBytes = await _loadAlbumCoverOverride(track) ??
        await ThumbnailCache.getThumbnail(
          track,
          maxSize: 600,
          autoFetchOnline: false,
        );
    if (_loadedTrackPath != track.path) return;

    final palette = await ColorExtractor.extractPalette(artBytes);
    final localLyrics = await LyricsEngine.loadFromSidecar(track.path);
    if (_loadedTrackPath != track.path) return;

    state = state.copyWith(
      currentArtBytes: artBytes,
      clearArt: artBytes == null,
      shaderColors: palette,
      lyrics: localLyrics.lines,
      lyricsSynced: localLyrics.isSynced,
    );

    await _audioHandler?.updateMetadata(
      track,
      artBytes,
      titleOverride: ov?.customTitle,
      artistOverride: ov?.customArtist,
    );
    _syncHomeWidget(forceArt: true);
    _persistSession();

    if (artBytes == null && !track.isVideo) {
      unawaited(fetchCoverOnline(forceRetry: false));
    }
    if (localLyrics.isEmpty) {
      unawaited(fetchLyricsOnline(forceRetry: false));
    }
  }

  Future<void> playTracks(
    List<YoinTrack> tracks, {
    int startIndex = 0,
    Duration? startPosition,
  }) async {
    if (tracks.isEmpty) return;
    _pendingSessionRestore = false;
    _pausedByTransientFocus = false;
    _deckBActive = false;
    _deckBTargetIndex = null;
    await _deckB.stop();
    await player.setVolume(_isDucked ? 28.0 : 100.0);
    await YoinAudioFocusBridge.requestFocus();

    final safeIdx = startIndex.clamp(0, tracks.length - 1);
    final target = tracks[safeIdx];
    _isHybridQueue = tracks.any((t) => t.isStream);
    _loadedTrackPath = null;
    positionNotifier.value = startPosition ?? Duration.zero;
    durationNotifier.value = Duration.zero;

    if (_isHybridQueue) {
      state = state.copyWith(
        queue: tracks,
        currentIndex: safeIdx,
        videoMode: target.isVideo,
      );
      await _playSingleHybridIndex(safeIdx, startPosition: startPosition);
      return;
    }

    final profile = await FolderProfileStore.get(target.folderPath);
    state = state.copyWith(
      queue: tracks,
      currentIndex: safeIdx,
      videoMode: target.isVideo,
      isShuffle: profile.shuffle,
      activeProfile: profile,
      isResolvingStream: false,
    );

    await player.open(
      Playlist(
        tracks.map((t) => Media(t.path)).toList(),
        index: safeIdx,
      ),
    );
    await player.setPlaylistMode(state.repeatMode);
    await player.setShuffle(profile.shuffle);
    await _applyAudioDsp();

    if (startPosition != null && startPosition > Duration.zero) {
      try {
        await player.stream.duration
            .firstWhere((d) => d > Duration.zero)
            .timeout(const Duration(seconds: 2));
        await player.seek(startPosition);
      } catch (_) {}
    }

    _onTrackActivated(target);
    _maybeTriggerSmartRadio();
  }

  Future<void> _playSingleHybridIndex(
    int index, {
    Duration? startPosition,
  }) async {
    if (index < 0 || index >= state.queue.length) return;
    final track = state.queue[index];
    _loadedTrackPath = null;
    positionNotifier.value = startPosition ?? Duration.zero;

    String? playable = track.path;
    var cachedHit = false;

    if (track.isStream) {
      final cachedPath = await StreamCache.getCachedPath(track.path);
      if (cachedPath != null) {
        playable = cachedPath;
        cachedHit = true;
      }
    }

    state = state.copyWith(
      currentIndex: index,
      videoMode: track.isVideo,
      isResolvingStream: track.isStream && !cachedHit,
      isCurrentStreamCached: cachedHit,
    );

    unawaited(_onTrackActivated(track));

    if (track.isStream && !cachedHit) {
      final resolved = await SpotifyYouTubeBridge.resolveAudioStreamUrl(track);
      if (state.currentIndex != index) return;
      state = state.copyWith(isResolvingStream: false);
      if (resolved == null) return;
      playable = resolved;

      unawaited(
        StreamCache.cacheInBackground(track.path, resolved).then((saved) {
          if (saved != null && state.currentTrack?.path == track.path) {
            state = state.copyWith(isCurrentStreamCached: true);
          }
        }),
      );
    }

    await player.open(
      track.isStream && !cachedHit
          ? Media(
              playable,
              httpHeaders: const {
                'User-Agent':
                    'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/131.0.0.0 Mobile Safari/537.36',
              },
            )
          : Media(playable),
    );
    await player.setPlaylistMode(PlaylistMode.none);
    await _applyAudioDsp();
    if (startPosition != null && startPosition > Duration.zero) {
      try {
        await player.stream.duration
            .firstWhere((d) => d > Duration.zero)
            .timeout(const Duration(seconds: 3));
        await player.seek(startPosition);
      } catch (_) {}
    }
    _maybeTriggerSmartRadio();
  }

  Future<void> _advanceHybridQueue() async {
    if (state.queue.isEmpty) return;
    if (state.repeatMode == PlaylistMode.single) {
      await _playSingleHybridIndex(state.currentIndex);
      return;
    }
    var nextIdx = state.currentIndex + 1;
    if (nextIdx >= state.queue.length) {
      if (state.smartRadioEnabled) {
        await _maybeTriggerSmartRadio();
      }
      if (nextIdx >= state.queue.length) {
        if (state.repeatMode == PlaylistMode.loop) {
          nextIdx = 0;
        } else {
          return;
        }
      }
    }
    await _playSingleHybridIndex(nextIdx);
  }

  Future<void> jumpToQueueIndex(int index) async {
    if (index < 0 || index >= state.queue.length) return;
    if (_pendingSessionRestore) {
      await playTracks(state.queue, startIndex: index);
      return;
    }
    _deckBActive = false;
    _deckBTargetIndex = null;
    await _deckB.stop();
    await player.setVolume(_isDucked ? 28.0 : 100.0);
    if (_isHybridQueue) {
      await _playSingleHybridIndex(index);
    } else {
      await player.jump(index);
    }
  }

  Future<void> playNext(YoinTrack track) async {
    if (state.queue.isEmpty || state.currentIndex < 0) {
      await playTracks([track]);
      return;
    }
    final insertAt = (state.currentIndex + 1).clamp(0, state.queue.length);
    final updated = List<YoinTrack>.from(state.queue)..insert(insertAt, track);
    if (track.isStream) {
      _isHybridQueue = true;
    } else if (!_isHybridQueue && !_pendingSessionRestore) {
      await player.add(Media(track.path));
      try {
        await player.move(updated.length - 1, insertAt);
      } catch (_) {}
    }
    state = state.copyWith(queue: updated);
    _persistSession();
  }

  Future<void> addToQueue(YoinTrack track) async {
    if (state.queue.isEmpty) {
      await playTracks([track]);
      return;
    }
    final updated = [...state.queue, track];
    if (track.isStream) {
      _isHybridQueue = true;
    } else if (!_isHybridQueue && !_pendingSessionRestore) {
      await player.add(Media(track.path));
    }
    state = state.copyWith(queue: updated);
    _persistSession();
  }

  Future<void> toggleFavoriteCurrent() async {
    final track = state.currentTrack;
    if (track == null) return;
    final nowFav = await YoinDb.toggleFavorite(track);
    if (state.currentTrack?.path == track.path) {
      state = state.copyWith(isFavorite: nowFav);
      _syncHomeWidget();
    }
  }

  Future<void> saveSyncedLyrics(List<LyricLine> lines) async {
    final track = state.currentTrack;
    if (track == null) return;
    final saved = await LyricsEngine.saveCustomLrc(
      mediaPath: track.path,
      isStream: track.isStream,
      lines: lines,
    );
    if (state.currentTrack?.path == track.path) {
      state = state.copyWith(lyrics: saved.lines, lyricsSynced: true);
    }
  }

  Future<void> fetchLyricsOnline({bool forceRetry = true}) async {
    final track = state.currentTrack;
    if (track == null || state.isFetchingLyrics) return;
    final targetPath = track.path;
    state = state.copyWith(isFetchingLyrics: true);

    final queryName = track.artistOverride != null
        ? '${track.artistOverride} - ${track.title}'
        : track.title;

    final ytId = targetPath.startsWith('yoin_stream://yt/')
        ? targetPath.substring('yoin_stream://yt/'.length)
        : null;

    final fetched = await LyricsEngine.fetchAndCacheBestLyrics(
      mediaPath: targetPath,
      rawTitle: queryName,
      ytVideoId: ytId,
      duration: durationNotifier.value,
      forceRetry: forceRetry,
    );

    if (state.currentTrack?.path == targetPath) {
      state = state.copyWith(
        lyrics: fetched.isNotEmpty ? fetched.lines : state.lyrics,
        lyricsSynced:
            fetched.isNotEmpty ? fetched.isSynced : state.lyricsSynced,
        isFetchingLyrics: false,
      );
    }
  }

  Future<void> fetchCoverOnline({bool forceRetry = true}) async {
    final track = state.currentTrack;
    if (track == null || state.isFetchingCover) return;
    final targetPath = track.path;
    state = state.copyWith(isFetchingCover: true);

    final bytes = await ThumbnailCache.fetchOnlineCover(
      track,
      forceRetry: forceRetry,
    );
    if (state.currentTrack?.path != targetPath) return;

    if (bytes != null) {
      final palette = await ColorExtractor.extractPalette(bytes);
      state = state.copyWith(
        currentArtBytes: bytes,
        shaderColors: palette,
        isFetchingCover: false,
      );
      await _audioHandler?.updateMetadata(track, bytes);
      _syncHomeWidget(forceArt: true);
    } else {
      state = state.copyWith(isFetchingCover: false);
    }
  }

  Future<void> pinCurrentTimestamp() async {
    final track = state.currentTrack;
    if (track == null) return;
    final updated =
        await BookmarkStore.addPin(track.path, positionNotifier.value);
    if (state.currentTrack?.path == track.path) {
      state = state.copyWith(bookmarks: updated);
    }
  }

  Future<void> removePin(int positionMs) async {
    final track = state.currentTrack;
    if (track == null) return;
    final updated = await BookmarkStore.removePin(track.path, positionMs);
    if (state.currentTrack?.path == track.path) {
      state = state.copyWith(bookmarks: updated);
    }
  }

  void _handleLoopAndHighlights(Duration pos) {
    final a = state.loopPointA;
    final b = state.loopPointB;
    if (a != null && b != null && b > a && pos >= b) {
      seek(a);
      return;
    }
    if (state.highlightsMode && !_highlightAdvancing) {
      final hl = state.savedHighlight;
      if (hl != null && hl.isValid && pos >= hl.end) {
        _highlightAdvancing = true;
        unawaited(next().whenComplete(() {
          Future<void>.delayed(const Duration(milliseconds: 400), () {
            _highlightAdvancing = false;
          });
        }));
      }
    }
  }

  void tapAbLoop() {
    final pos = positionNotifier.value;
    if (state.loopPointA == null) {
      state = state.copyWith(loopPointA: pos, clearLoopB: true);
    } else if (state.loopPointB == null) {
      if (pos > state.loopPointA! + const Duration(seconds: 1)) {
        state = state.copyWith(loopPointB: pos);
        seek(state.loopPointA!);
      } else {
        state = state.copyWith(clearLoopA: true, clearLoopB: true);
      }
    } else {
      state = state.copyWith(clearLoopA: true, clearLoopB: true);
    }
  }

  Future<bool> saveCurrentLoopAsHighlight() async {
    final track = state.currentTrack;
    final a = state.loopPointA;
    final b = state.loopPointB;
    if (track == null || a == null || b == null || b <= a) return false;
    final range = HighlightRange(
      startMs: a.inMilliseconds,
      endMs: b.inMilliseconds,
    );
    await AbLoopStore.saveForTrack(track.path, range);
    if (state.currentTrack?.path == track.path) {
      state = state.copyWith(savedHighlight: range);
    }
    return true;
  }

  void toggleHighlightsMode() {
    final nextVal = !state.highlightsMode;
    state = state.copyWith(highlightsMode: nextVal);
    if (nextVal && state.savedHighlight != null) {
      seek(state.savedHighlight!.start);
    }
  }

  void setSleepTimer(Duration? duration) {
    _sleepTimer?.cancel();
    if (duration == null || duration <= Duration.zero) {
      state = state.copyWith(clearSleep: true);
      return;
    }
    state = state.copyWith(sleepRemaining: duration);
    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      final rem = state.sleepRemaining;
      if (rem == null || rem <= const Duration(seconds: 1)) {
        timer.cancel();
        state = state.copyWith(clearSleep: true);
        unawaited(pause(userInitiated: true));
      } else {
        state = state.copyWith(
          sleepRemaining: rem - const Duration(seconds: 1),
        );
      }
    });
  }

  Future<void> play() async {
    if (_pendingSessionRestore && state.queue.isNotEmpty) {
      final pos = _pendingRestorePos;
      await playTracks(
        state.queue,
        startIndex: state.currentIndex,
        startPosition: pos,
      );
      return;
    }
    _pausedByTransientFocus = false;
    await YoinAudioFocusBridge.requestFocus();
    await player.play();
  }

  Future<void> pause({bool userInitiated = true}) async {
    if (userInitiated) _pausedByTransientFocus = false;
    if (_deckBActive) {
      await _deckB.pause();
    }
    await player.pause();
  }

  Future<void> togglePlayPause() async {
    if (state.isPlaying) {
      await pause(userInitiated: true);
    } else {
      await play();
    }
  }

  Future<void> next() async {
    if (state.queue.isEmpty) return;
    if (_pendingSessionRestore) {
      final nextIdx = (state.currentIndex + 1) % state.queue.length;
      await playTracks(state.queue, startIndex: nextIdx);
      return;
    }
    _deckBActive = false;
    _deckBTargetIndex = null;
    await _deckB.stop();
    await player.setVolume(_isDucked ? 28.0 : 100.0);
    if (_isHybridQueue) {
      await _advanceHybridQueue();
    } else {
      await player.next();
    }
  }

  Future<void> previous() async {
    if (state.queue.isEmpty) return;
    if (_pendingSessionRestore) {
      final prevIdx = (state.currentIndex - 1) >= 0
          ? state.currentIndex - 1
          : state.queue.length - 1;
      await playTracks(state.queue, startIndex: prevIdx);
      return;
    }
    _deckBActive = false;
    _deckBTargetIndex = null;
    await _deckB.stop();
    await player.setVolume(_isDucked ? 28.0 : 100.0);
    if (_isHybridQueue) {
      final prevIdx = (state.currentIndex - 1) >= 0
          ? state.currentIndex - 1
          : state.queue.length - 1;
      await _playSingleHybridIndex(prevIdx);
    } else {
      await player.previous();
    }
  }

  Future<void> seek(Duration pos) async {
    positionNotifier.value = pos;
    if (_pendingSessionRestore) {
      _pendingRestorePos = pos;
      return;
    }
    await player.seek(pos);
  }

  Future<void> setTemporarySpeed(double rate) async {
    try {
      await player.setRate(rate);
    } catch (_) {}
  }

  Future<void> restoreConfiguredSpeed() => _applyAudioDsp();

  void toggleVideoMode() {
    if (state.currentTrack?.isVideo != true) return;
    state = state.copyWith(videoMode: !state.videoMode);
  }

  Future<void> toggleShuffle() async {
    final nextVal = !state.isShuffle;
    if (!_isHybridQueue && !_pendingSessionRestore) {
      await player.setShuffle(nextVal);
    }
    state = state.copyWith(isShuffle: nextVal);
    _persistSession();
  }

  Future<void> cycleRepeat() async {
    final nextMode = switch (state.repeatMode) {
      PlaylistMode.none => PlaylistMode.loop,
      PlaylistMode.loop => PlaylistMode.single,
      PlaylistMode.single => PlaylistMode.none,
    };
    if (!_isHybridQueue && !_pendingSessionRestore) {
      await player.setPlaylistMode(nextMode);
    }
    state = state.copyWith(repeatMode: nextMode);
    _persistSession();
  }

  void _syncHomeWidget({bool forceArt = false}) {
    final track = state.currentTrack;
    if (track == null) return;
    final parsed = MediaNameCleaner.parse(track.title);
    final title = state.activeOverride?.customTitle ??
        (track.artistOverride != null ? track.title : parsed.title);
    final artist = state.activeOverride?.customArtist ??
        track.artistOverride ??
        parsed.artist ??
        track.extension;
    final activeSkin = ref.read(yoinVisualSettingsProvider).skin.name;
    unawaited(YoinWidgetBridge.sync(
      trackPath: track.path,
      title: title,
      artist: artist,
      isPlaying: state.isPlaying,
      isFavorite: state.isFavorite,
      skin: activeSkin,
      artBytes: state.currentArtBytes,
      forceArt: forceArt,
    ));
  }

  Future<void> reorderQueue(int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= state.queue.length) return;
    final target = newIndex.clamp(0, state.queue.length - 1);
    if (oldIndex == target) return;

    final updated = List<YoinTrack>.from(state.queue);
    final moved = updated.removeAt(oldIndex);
    updated.insert(target, moved);

    var curIdx = state.currentIndex;
    if (oldIndex == curIdx) {
      curIdx = target;
    } else if (oldIndex < curIdx && target >= curIdx) {
      curIdx -= 1;
    } else if (oldIndex > curIdx && target <= curIdx) {
      curIdx += 1;
    }

    if (!_isHybridQueue && !_pendingSessionRestore) {
      try {
        await player.move(oldIndex, target);
      } catch (_) {}
    }
    state = state.copyWith(queue: updated, currentIndex: curIdx);
    _persistSession();
  }

  Future<void> removeFromQueue(int index) async {
    if (index < 0 || index >= state.queue.length) return;
    if (state.queue.length == 1) {
      await player.stop();
      state = state.copyWith(queue: const [], currentIndex: -1, isPlaying: false);
      return;
    }

    final updated = List<YoinTrack>.from(state.queue)..removeAt(index);
    var curIdx = state.currentIndex;

    if (index == curIdx) {
      final nextIdx = index.clamp(0, updated.length - 1);
      await playTracks(updated, startIndex: nextIdx);
      return;
    }

    if (index < curIdx) curIdx -= 1;
    if (!_isHybridQueue && !_pendingSessionRestore) {
      try {
        await player.remove(index);
      } catch (_) {}
    }
    state = state.copyWith(queue: updated, currentIndex: curIdx);
    _persistSession();
  }

  Future<void> adjustLyricsOffset(int deltaMs) async {
    final track = state.currentTrack;
    if (track == null) return;
    final nextVal = (state.lyricsOffsetMs + deltaMs).clamp(-10000, 10000);
    state = state.copyWith(lyricsOffsetMs: nextVal);
    await LyricsOffsetStore.setOffsetMs(track.path, nextVal);
  }

  Future<void> resetLyricsOffset() async {
    final track = state.currentTrack;
    if (track == null) return;
    state = state.copyWith(lyricsOffsetMs: 0);
    await LyricsOffsetStore.setOffsetMs(track.path, 0);
  }

  Future<void> clearUpcomingQueue() async {
    final cur = state.currentTrack;
    if (cur == null || state.queue.length <= 1) return;
    final curIdx = state.currentIndex;
    if (!_isHybridQueue && !_pendingSessionRestore) {
      for (var i = state.queue.length - 1; i > curIdx; i--) {
        try {
          await player.remove(i);
        } catch (_) {}
      }
    }
    final kept = state.queue.sublist(0, curIdx + 1);
    state = state.copyWith(queue: kept);
    _persistSession();
  }
}

final yoinPlayerProvider =
    NotifierProvider<YoinPlayerNotifier, YoinPlayerState>(
  YoinPlayerNotifier.new,
);
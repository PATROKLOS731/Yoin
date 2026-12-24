import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui';
import 'package:flutter/foundation.dart';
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
import 'embedded_tag_reader.dart';
import 'folder_scanner.dart';
import 'folder_sort_store.dart';
import 'lyrics_offset_store.dart';
import 'media_name_cleaner.dart';
import 'play_history_store.dart';
import 'play_stats_store.dart';
import 'session_store.dart';
import 'sound_lab_store.dart';
import 'spotify_youtube_bridge.dart';
import 'stream_cache.dart';
import 'thumbnail_cache.dart';
import 'yoin_audio_focus.dart';
import 'yoin_audio_handler.dart';
import 'yoin_db.dart';
import 'yoin_shake_bridge.dart';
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
    this.smartRadioEnabled = false,
    this.autoFetchOnlineMeta = false,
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
  final bool autoFetchOnlineMeta;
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
    bool? autoFetchOnlineMeta,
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
      autoFetchOnlineMeta: autoFetchOnlineMeta ?? this.autoFetchOnlineMeta,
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
  final _rng = Random();
  StreamSubscription<void>? _globalShakeSub;
  Timer? _sleepTimer;
  int _sleepFadeGen = 0;
  Timer? _statsTimer;
  Timer? _stallWatchdog;
  String? _loadedTrackPath;
  int _lastSavedSec = -10;
  int _pendingStatSeconds = 0;
  bool _countedPlayForCurrent = false;
  bool _advancingAuto = false;
  bool _fetchingRadio = false;
  bool _highlightAdvancing = false;
  bool _deckBActive = false;
  int? _deckBTargetIndex;
  bool _isDucked = false;
  bool _pausedByTransientFocus = false;
  bool _pendingSessionRestore = false;
  Duration _pendingRestorePos = Duration.zero;
  List<YoinTrack> _knownLocalLibrary = const [];

  // Single-Media deterministic transition guards (eliminates multi-track skips)
  int _playGeneration = 0;
  bool _openingTrack = false;
  bool _armedForCompletion = false;
  int _lastManualNavMs = 0;
  DateTime _navGraceUntil = DateTime.fromMillisecondsSinceEpoch(0);

  // Cached DSP values so flat playback never thrashes mpv's filter graph
  String? _lastAppliedAf;
  double? _lastAppliedRate;
  double? _lastAppliedPitch;
  bool? _lastAppliedPitchCorr;

  List<YoinTrack> get localLibrary => _knownLocalLibrary;

  void setLocalLibraryReference(List<YoinTrack> tracks) {
    _knownLocalLibrary = tracks;
  }

  void _armNavigationGrace([int graceMs = 900]) {
    _navGraceUntil = DateTime.now().add(Duration(milliseconds: graceMs));
  }

  bool get _inNavGrace => DateTime.now().isBefore(_navGraceUntil);

  @override
  YoinPlayerState build() {
    player = ref.read(yoinCorePlayerProvider);
    _deckB = Player(
      configuration: const PlayerConfiguration(title: 'Yoin Deck B'),
    );
    _deckB.setVolume(0.0);
    videoController = VideoController(player);
    _audioHandler = ref.read(yoinAudioHandlerProvider);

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

    ref.listen<ShakeConfig>(shakeSettingsProvider, (prev, next) {
      _syncGlobalShake(next);
    });
    _syncGlobalShake(ref.read(shakeSettingsProvider));

    ref.listen<YoinVisualSettings>(yoinVisualSettingsProvider, (prev, next) {
      if (prev?.skin != next.skin) {
        _syncHomeWidget(forceArt: false);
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
          unawaited(PlayStatsStore.record(
            track: state.currentTrack!,
            addSeconds: _pendingStatSeconds,
            incrementPlay: true,
          ));
          unawaited(PlayHistoryStore.record(state.currentTrack!));
          _pendingStatSeconds = 0;
        } else if (_pendingStatSeconds >= 10) {
          unawaited(YoinDb.recordListen(
            track: state.currentTrack!,
            addSeconds: _pendingStatSeconds,
          ));
          unawaited(PlayStatsStore.record(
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
        if (_pendingSessionRestore || _openingTrack) { positionNotifier.value = Duration.zero; return; }
        if ((pos.inMilliseconds - positionNotifier.value.inMilliseconds)
                .abs() >=
            40) {
          positionNotifier.value = pos;
        }

        // Only arm automatic EOF advance after real playback progress on the current track
        if (durationNotifier.value.inMilliseconds <= 0 &&
            player.state.duration.inMilliseconds > 0) {
          durationNotifier.value = player.state.duration;
        }
        final durMs = durationNotifier.value.inMilliseconds;
        if (!_inNavGrace && pos.inMilliseconds >= 600 && durMs >= 1500) {
          _armedForCompletion = true;
        }

        if (_armedForCompletion && !_inNavGrace) {
          _handleLoopAndHighlights(pos);
          _driveDualDeckCrossfade(pos, durationNotifier.value);
        }

        if ((pos.inSeconds - _lastSavedSec).abs() >= 5) {
          _lastSavedSec = pos.inSeconds;
          _saveFolderResume();
          _persistSession();
        }
      }),
      player.stream.duration.listen((dur) {
        if (_openingTrack) return;
        durationNotifier.value = dur;
      }),
      player.stream.error.listen((err) {
        debugPrint('[YOIN MPV ERROR] $err');
        final lower = err.toLowerCase();
        if (lower.contains('lavfi') ||
            lower.contains('filter') ||
            lower.contains('af') ||
            lower.contains('audio')) {
          _lastAppliedAf = '';
          unawaited(() async {
            try {
              await (player.platform as dynamic).setProperty('af', '');
            } catch (_) {}
          }());
        }
      }),
      player.stream.completed.listen((done) {
        if (!done ||
            !_armedForCompletion ||
            _openingTrack ||
            _inNavGrace ||
            _advancingAuto) {
          return;
        }
        _armedForCompletion = false;
        _advancingAuto = true;
        final gen = _playGeneration;
        unawaited(_onPrimaryTrackCompleted(gen).whenComplete(() {
          _advancingAuto = false;
        }));
      }),
    ]);

    ref.onDispose(() {
      _globalShakeSub?.cancel();
      _sleepTimer?.cancel();
      _statsTimer?.cancel();
      _stallWatchdog?.cancel();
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
      await player.setPlaylistMode(PlaylistMode.none);
      await _deckB.setPlaylistMode(PlaylistMode.none);
      await (player.platform as dynamic).setProperty('gapless-audio', 'no');
      await (_deckB.platform as dynamic).setProperty('gapless-audio', 'no');
    } catch (_) {}
    try {
      final prefs = await SharedPreferences.getInstance();
      final cf = prefs.getInt('yoin_crossfade_sec') ?? 0;
      final radioOn = prefs.getBool('yoin_smart_radio_v1') ?? false;
      final autoMeta = prefs.getBool('yoin_auto_fetch_meta_v1') ?? false;
      final lab = await SoundLabStore.load();
      state = state.copyWith(
        crossfadeSeconds: cf,
        soundLab: lab,
        smartRadioEnabled: radioOn,
        autoFetchOnlineMeta: autoMeta,
      );
      await _applyAudioDsp(force: true);
    } catch (_) {}

    try {
      final saved = await SessionStore.load();
      if (saved != null && state.queue.isEmpty) {
        _pendingSessionRestore = true;
        _pendingRestorePos = Duration(milliseconds: saved.positionMs);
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

  void _driveDualDeckCrossfade(Duration pos, Duration dur) {
    if (!state.isPlaying || _openingTrack || _inNavGrace) return;
    final cf = state.crossfadeSeconds;
    if (cf <= 0 || dur.inSeconds <= cf * 2 + 3 || state.queue.length < 2) {
      return;
    }
    if (state.currentTrack?.isVideo == true) return;

    final cfMs = cf * 1000;
    final remMs = dur.inMilliseconds - pos.inMilliseconds;

    if (!_deckBActive && remMs > 0 && remMs <= cfMs) {
      final nextIdx = _computeNextIndex(isManual: false);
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

  Future<void> _onPrimaryTrackCompleted(int gen) async {
    if (gen != _playGeneration || state.queue.isEmpty) return;

    if (_deckBActive && _deckBTargetIndex != null) {
      final targetIdx = _deckBTargetIndex!;
      final targetTrack = state.queue[targetIdx];
      final targetVol = _isDucked ? 28.0 : 100.0;

      final nextGen = ++_playGeneration;
      _openingTrack = true;
      _armedForCompletion = false;
      _armNavigationGrace(1100);
      try {
        await player.setVolume(0.0);
        await _deckB.setVolume(targetVol);
        await player.open(Media(targetTrack.path), play: false);
        await player.setPlaylistMode(PlaylistMode.none);

        try {
          await player.stream.duration
              .firstWhere((d) => d > Duration.zero)
              .timeout(const Duration(milliseconds: 800));
        } catch (_) {}

        if (nextGen != _playGeneration) return;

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
        unawaited(_onTrackActivated(targetTrack));
        unawaited(_maybeTriggerSmartRadio());
      } finally {
        if (nextGen == _playGeneration) _openingTrack = false;
      }
      return;
    }

    await player.setVolume(_isDucked ? 28.0 : 100.0);

    if (state.repeatMode == PlaylistMode.single) {
      await _openTrackForGeneration(
        index: state.currentIndex,
        gen: ++_playGeneration,
        autoPlay: true,
      );
      return;
    }

    var nextIdx = _computeNextIndex(isManual: false);
    if (nextIdx == null && state.smartRadioEnabled) {
      await _maybeTriggerSmartRadio();
      if (gen != _playGeneration) return;
      nextIdx = _computeNextIndex(isManual: false);
    }
    if (nextIdx == null) return;

    await _openTrackForGeneration(
      index: nextIdx,
      gen: ++_playGeneration,
      autoPlay: true,
    );
  }

  int? _computeNextIndex({required bool isManual}) {
    final len = state.queue.length;
    if (len == 0) return null;
    if (!isManual && state.repeatMode == PlaylistMode.single) {
      return state.currentIndex;
    }
    if (state.isShuffle && len > 1) {
      var pick = _rng.nextInt(len - 1);
      if (pick >= state.currentIndex) pick += 1;
      return pick;
    }
    final n = state.currentIndex + 1;
    if (n < len) return n;
    if (state.repeatMode == PlaylistMode.loop ||
        (isManual && state.repeatMode == PlaylistMode.single)) {
      return 0;
    }
    return isManual ? 0 : null;
  }

  Future<void> _applyAudioDsp({bool force = false}) async {
    final lab = state.soundLab;
    final profile = state.activeProfile;
    final effectiveSpeed =
        (profile.speed * lab.speed * lab.fxSpeedMultiplier).clamp(0.5, 2.0);
    final af = lab.isModified ? lab.buildMpvFilter() : profile.mpvAudioFilter;
    final pitchRatio = lab.pitchRatio;
    final pitchCorr = lab.pitchCorrectionEnabled;

    if (force || _lastAppliedPitchCorr != pitchCorr) {
      _lastAppliedPitchCorr = pitchCorr;
      try {
        await (player.platform as dynamic).setProperty(
          'audio-pitch-correction',
          pitchCorr ? 'yes' : 'no',
        );
      } catch (_) {}
    }

    if (force ||
        _lastAppliedRate == null ||
        (effectiveSpeed - _lastAppliedRate!).abs() > 0.005) {
      _lastAppliedRate = effectiveSpeed;
      try {
        await player.setRate(effectiveSpeed);
      } catch (_) {}
    }

    final afChanged = force || af != _lastAppliedAf;
    final pitchChanged = force ||
        _lastAppliedPitch == null ||
        (pitchRatio - _lastAppliedPitch!).abs() > 0.002;

    if (!afChanged && !pitchChanged) return;
    _lastAppliedAf = af;
    _lastAppliedPitch = pitchRatio;

    if (lab.pitchSemitones.abs() >= 0.05) {
      try {
        await (player.platform as dynamic).setProperty('af', '');
      } catch (_) {}
      try {
        await player.setPitch(pitchRatio);
      } catch (_) {}
      if (af.isNotEmpty) {
        try {
          await (player.platform as dynamic).command(['af', 'add', af]);
        } catch (_) {}
      }
    } else {
      if (pitchChanged) {
        try {
          await player.setPitch(1.0);
        } catch (_) {}
      }
      if (afChanged || pitchChanged) {
        try {
          await (player.platform as dynamic).setProperty('af', af);
        } catch (_) {}
      }
    }
  }

  Future<void> updateSoundLab(SoundLabConfig cfg) async {
    state = state.copyWith(soundLab: cfg);
    await SoundLabStore.save(cfg);
    await _applyAudioDsp();
  }

  Future<void> toggleSmartRadio() async {
    final nextVal = !state.smartRadioEnabled;
    state = state.copyWith(smartRadioEnabled: nextVal);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('yoin_smart_radio_v1', nextVal);
    if (nextVal) unawaited(_maybeTriggerSmartRadio());
  }

  Future<void> toggleAutoFetchOnlineMeta() async {
    final nextVal = !state.autoFetchOnlineMeta;
    state = state.copyWith(autoFetchOnlineMeta: nextVal);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('yoin_auto_fetch_meta_v1', nextVal);
  }

  YoinTrack? _findOfflineMatch(YoinTrack track) {
    if (!track.isStream || _knownLocalLibrary.isEmpty) return null;
    final targetTitle =
        MediaNameCleaner.parse(track.title).title.toLowerCase().trim();
    if (targetTitle.length < 3) return null;
    for (final local in _knownLocalLibrary) {
      if (local.isStream || local.isVideo) continue;
      final localTitle =
          MediaNameCleaner.parse(local.title).title.toLowerCase().trim();
      if (localTitle == targetTitle && File(local.path).existsSync()) {
        return local;
      }
    }
    return null;
  }

  Future<void> _maybeTriggerSmartRadio() async {
    if (!state.smartRadioEnabled || _fetchingRadio) return;
    final track = state.currentTrack;
    if (track == null || track.isVideo) return;
    if (state.queue.length - state.currentIndex > 2) return;

    _fetchingRadio = true;
    try {
      final exclude = state.queue.map((t) => t.path).toSet();

      // Offline tracks stay 100% local — never pull from YT Music
      if (!track.isStream) {
        final pool = _knownLocalLibrary
            .where((t) => !t.isVideo && !t.isStream && !exclude.contains(t.path))
            .toList();
        if (pool.isEmpty) return;
        pool.shuffle(_rng);
        final curArtist =
            MediaNameCleaner.parse(track.title).artist?.toLowerCase();
        pool.sort((a, b) {
          int score(YoinTrack t) {
            var s = 0;
            if (t.folderPath == track.folderPath) s += 2;
            if (curArtist != null &&
                MediaNameCleaner.parse(t.title).artist?.toLowerCase() ==
                    curArtist) {
              s += 3;
            }
            return s;
          }

          return score(b).compareTo(score(a));
        });
        final localAdds = pool.take(8).toList();
        if (localAdds.isNotEmpty) {
          state = state.copyWith(queue: [...state.queue, ...localAdds]);
        }
        return;
      }

      // Only query YT Music radio when playing an online stream
      final additions = await SpotifyYouTubeBridge.fetchSmartRadioTracks(
        seed: track,
        localLibrary: _knownLocalLibrary,
        excludePaths: exclude,
      );
      if (additions.isNotEmpty) {
        state = state.copyWith(queue: [...state.queue, ...additions]);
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
    final art = await ThumbnailCache.getThumbnail(
          track,
          maxSize: 600,
          autoFetchOnline: false,
        ) ??
        await _loadAlbumCoverOverride(track);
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
      durationOverride: durationNotifier.value > Duration.zero
          ? durationNotifier.value
          : null,
      queueIndex: state.currentIndex,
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
      unawaited(PlayStatsStore.record(track: track, addSeconds: sec));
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
    }
  }

  Future<void> _onTrackActivated(YoinTrack track) async {
    if (_loadedTrackPath == track.path) return;
    _flushStats();
    _loadedTrackPath = track.path;
    _lastSavedSec = -10;
    _countedPlayForCurrent = false;

    final results = await Future.wait<dynamic>([
      track.isStream
          ? Future<FolderProfile>.value(const FolderProfile())
          : FolderProfileStore.get(track.folderPath),
      BookmarkStore.getForTrack(track.path),
      YoinDb.isFavorite(track.path),
      YoinDb.getOverride(track.path),
      AbLoopStore.getForTrack(track.path),
      LyricsOffsetStore.getOffsetMs(track.path),
      track.isStream
          ? StreamCache.isCached(track.path)
          : Future<bool>.value(false),
    ]);
    final profile = results[0] as FolderProfile;
    final pins = results[1] as List<TrackBookmark>;
    final fav = results[2] as bool;
    final ov = results[3] as TrackOverride?;
    final hl = results[4] as HighlightRange?;
    final lrcOffset = results[5] as int;
    final cached = results[6] as bool;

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
    if (!_pendingSessionRestore &&
        state.highlightsMode &&
        hl != null &&
        hl.isValid) {
      unawaited(Future<void>.delayed(const Duration(milliseconds: 220), () {
        if (state.currentTrack?.path == track.path) seek(hl.start);
      }));
    }

    final artBytes = await ThumbnailCache.getThumbnail(
          track,
          maxSize: 600,
          autoFetchOnline: false,
        ) ??
        await _loadAlbumCoverOverride(track);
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
      durationOverride: durationNotifier.value > Duration.zero
          ? durationNotifier.value
          : null,
      queueIndex: state.currentIndex,
    );
    _syncHomeWidget(forceArt: true);
    _persistSession();

    if (state.autoFetchOnlineMeta || track.isStream) {
      if (artBytes == null && !track.isVideo) {
        unawaited(fetchCoverOnline(forceRetry: false));
      }
      if (localLyrics.isEmpty) {
        unawaited(fetchLyricsOnline(forceRetry: false));
      }
    }
  }

  /// Opens strictly ONE track in mpv (PlaylistMode.none) so mpv can never skip ahead.
  Future<void> _openTrackForGeneration({
    required int index,
    required int gen,
    Duration? startPosition,
    bool autoPlay = true,
  }) async {
    if (index < 0 || index >= state.queue.length) return;
    if (gen != _playGeneration) return;

    _openingTrack = true;
    _armedForCompletion = false;
    _armNavigationGrace(1000);
    _pendingSessionRestore = false;
    _pausedByTransientFocus = false;
    final wasDeckBActive = _deckBActive;
    _deckBActive = false;
    _deckBTargetIndex = null;
    _loadedTrackPath = null;
    positionNotifier.value = startPosition ?? Duration.zero;
    durationNotifier.value = Duration.zero;

    try {
      if (wasDeckBActive) {
        unawaited(_deckB.stop());
      }
      if (_isDucked || wasDeckBActive) {
        unawaited(player.setVolume(_isDucked ? 28.0 : 100.0));
      }
      if (autoPlay) unawaited(YoinAudioFocusBridge.requestFocus());
      if (gen != _playGeneration) return;

      final rawTrack = state.queue[index];
      final localMatch = _findOfflineMatch(rawTrack);
      final track = localMatch ?? rawTrack;
      String playable = track.path;
      var cachedHit = false;

      if (track.isStream) {
        final cachedPath = await StreamCache.getCachedPath(track.path);
        if (gen != _playGeneration) return;
        if (cachedPath != null) {
          playable = cachedPath;
          cachedHit = true;
        }
      }

      state = state.copyWith(
        currentIndex: index,
        videoMode: track.isVideo ? state.videoMode : false,
        isResolvingStream: track.isStream && !cachedHit,
        isCurrentStreamCached: cachedHit,
      );


      if (track.isStream && !cachedHit) {
        final resolved =
            await SpotifyYouTubeBridge.resolveAudioStreamUrl(track);
        if (gen != _playGeneration) return;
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

      if (gen != _playGeneration) return;

      _stallWatchdog?.cancel();
      final media = track.isStream && !cachedHit
          ? Media(
              playable,
              httpHeaders: const {
                'User-Agent':
                    'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/131.0.0.0 Mobile Safari/537.36',
              },
            )
          : Media(playable);

      try {
        await (player.platform as dynamic).setProperty(
          'vid',
          track.isVideo ? 'auto' : 'no',
        );
      } catch (_) {}

      await player.open(media, play: autoPlay);
      if (gen != _playGeneration) return;

      unawaited(_onTrackActivated(track));
      unawaited(_applyAudioDsp());
      if (autoPlay && startPosition == null) {
        _armStallWatchdog(gen, media);
      }

      if (startPosition != null && startPosition > Duration.zero) {
        try {
          await player.stream.duration
              .firstWhere((d) => d > Duration.zero)
              .timeout(const Duration(seconds: 3));
          if (gen == _playGeneration) {
            await player.seek(startPosition);
          }
        } catch (_) {}
      }

      if (gen == _playGeneration) {
        unawaited(_maybeTriggerSmartRadio());
      }
    } finally {
      if (gen == _playGeneration) {
        _openingTrack = false;
      }
    }
  }

  /// Auto-recovers if Android AudioTrack/Bluetooth or a SoundLab filter stalls mpv at 00:00.
  void _armStallWatchdog(int gen, Media media) {
    _stallWatchdog?.cancel();
    _stallWatchdog = Timer(const Duration(milliseconds: 2200), () {
      if (gen != _playGeneration || _openingTrack || !state.isPlaying) return;
      if (positionNotifier.value.inMilliseconds >= 150) return;

      debugPrint('[YOIN] Stalled at 00:00 — clearing DSP filter & retrying open');
      _lastAppliedAf = '';
      _lastAppliedRate = 1.0;
      _lastAppliedPitch = 1.0;
      unawaited(() async {
        try {
          await (player.platform as dynamic).setProperty('af', '');
          await player.setPitch(1.0);
          await player.setRate(1.0);
          await player.open(media, play: true);
        } catch (e) {
          debugPrint('[YOIN] Stall recovery error: $e');
        }
      }());
    });
  }

  Future<void> playTracks(
    List<YoinTrack> tracks, {
    int startIndex = 0,
    Duration? startPosition,
  }) async {
    if (tracks.isEmpty) return;
    final safeIdx = startIndex.clamp(0, tracks.length - 1);
    final target = tracks[safeIdx];
    final profile = target.isStream
        ? const FolderProfile()
        : await FolderProfileStore.get(target.folderPath);

    state = state.copyWith(
      queue: List<YoinTrack>.from(tracks),
      currentIndex: safeIdx,
      videoMode: target.isVideo,
      isShuffle: profile.shuffle,
      activeProfile: profile,
      isResolvingStream: false,
    );

    await _openTrackForGeneration(
      index: safeIdx,
      gen: ++_playGeneration,
      startPosition: startPosition,
      autoPlay: true,
    );
  }

  Future<void> jumpToQueueIndex(int index) async {
    if (index < 0 || index >= state.queue.length) return;
    await _openTrackForGeneration(
      index: index,
      gen: ++_playGeneration,
      autoPlay: true,
    );
  }

  Future<void> playNext(YoinTrack track) async {
    if (state.queue.isEmpty || state.currentIndex < 0) {
      await playTracks([track]);
      return;
    }
    final insertAt = (state.currentIndex + 1).clamp(0, state.queue.length);
    final updated = List<YoinTrack>.from(state.queue)..insert(insertAt, track);
    state = state.copyWith(queue: updated);
    _persistSession();
  }

  Future<void> addToQueue(YoinTrack track) async {
    if (state.queue.isEmpty) {
      await playTracks([track]);
      return;
    }
    state = state.copyWith(queue: [...state.queue, track]);
    _persistSession();
  }

  Future<void> toggleFavoriteCurrent() async {
    final track = state.currentTrack;
    if (track == null) return;
    await toggleFavoriteTrack(track);
  }

  Future<bool> toggleFavoriteTrack(YoinTrack track) async {
    final nowFav = await YoinDb.toggleFavorite(track);
    if (state.currentTrack?.path == track.path) {
      state = state.copyWith(isFavorite: nowFav);
      _syncHomeWidget();
    }
    return nowFav;
  }

  Future<void> _fadeOutAndPauseForSleep() async {
    if (!state.isPlaying) return;
    final fadeGen = ++_sleepFadeGen;
    const steps = 16;
    try {
      for (var i = steps - 1; i >= 0; i--) {
        if (fadeGen != _sleepFadeGen || !state.isPlaying) return;
        final baseVol = _isDucked ? 28.0 : 100.0;
        final targetVol = (i / steps) * baseVol;
        await player.setVolume(targetVol);
        if (_deckBActive) {
          await _deckB.setVolume(targetVol);
        }
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      if (fadeGen != _sleepFadeGen) return;
      await pause(userInitiated: false);
    } finally {
      final restoreVol = _isDucked ? 28.0 : 100.0;
      await player.setVolume(restoreVol);
      if (_deckBActive) {
        await _deckB.setVolume(restoreVol);
      }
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
    if (forceRetry) {
      await LyricsEngine.clearCachedLyrics(targetPath);
    }

    final liveTags = (!track.isStream && !track.isVideo)
        ? EmbeddedTagReader.readSync(track.path)
        : EmbeddedAudioTags.empty;
    final effectiveArtist = state.activeOverride?.customArtist ??
        track.artistOverride ??
        liveTags.bestArtist;
    final cleanTitle = state.activeOverride?.customTitle ??
        ((liveTags.title != null && liveTags.title!.isNotEmpty)
            ? MediaNameCleaner.parse(liveTags.title!).title
            : (effectiveArtist != null
                ? MediaNameCleaner.parse(track.title).title
                : track.title));
    final queryName =
        (effectiveArtist != null && effectiveArtist.isNotEmpty)
            ? '$effectiveArtist - $cleanTitle'
            : cleanTitle;

    final ytId = targetPath.startsWith('yoin_stream://yt/')
        ? targetPath.substring('yoin_stream://yt/'.length)
        : null;

    var dur = durationNotifier.value;
    if (dur <= Duration.zero) {
      try {
        dur = await player.stream.duration
            .firstWhere((d) => d > Duration.zero)
            .timeout(const Duration(milliseconds: 1500));
      } catch (_) {}
    }
    if (state.currentTrack?.path != targetPath) return;

    // Wait briefly for mpv to report true duration so LRCLIB matches the exact cut/version
    Duration? resolvedDur = durationNotifier.value.inSeconds > 0
        ? durationNotifier.value
        : dur;
    if (resolvedDur.inSeconds <= 0) {
      for (var w = 0; w < 16; w++) {
        await Future<void>.delayed(const Duration(milliseconds: 150));
        if (state.currentTrack?.path != targetPath) return;
        final d = durationNotifier.value;
        if (d.inSeconds > 0) {
          resolvedDur = d;
          break;
        }
      }
    }

    final fetched = await LyricsEngine.fetchAndCacheBestLyrics(
      mediaPath: targetPath,
      rawTitle: queryName,
      ytVideoId: ytId,
      duration: resolvedDur,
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
      await _audioHandler?.updateMetadata(
        track,
        bytes,
        titleOverride: state.activeOverride?.customTitle,
        artistOverride: state.activeOverride?.customArtist,
        durationOverride: durationNotifier.value > Duration.zero
            ? durationNotifier.value
            : null,
        queueIndex: state.currentIndex,
      );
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
          Future<void>.delayed(const Duration(milliseconds: 500), () {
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
    ++_sleepFadeGen;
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
        unawaited(_fadeOutAndPauseForSleep());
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
      await _openTrackForGeneration(
        index: state.currentIndex,
        gen: ++_playGeneration,
        startPosition: pos,
        autoPlay: true,
      );
      return;
    }
    ++_sleepFadeGen;
    _pausedByTransientFocus = false;
    await player.setVolume(_isDucked ? 28.0 : 100.0);
    await YoinAudioFocusBridge.requestFocus();
    await player.play();
  }

  Future<void> pause({bool userInitiated = true}) async {
    _stallWatchdog?.cancel();
    if (userInitiated) {
      ++_sleepFadeGen;
      _pausedByTransientFocus = false;
    }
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

  /// Advances strictly 1 track (420ms debounce + single-media open).
  Future<void> next() async {
    if (state.queue.isEmpty) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if ((nowMs - _lastManualNavMs) < 420) return;
    _lastManualNavMs = nowMs;

    final targetIdx = _computeNextIndex(isManual: true);
    if (targetIdx == null) return;
    await jumpToQueueIndex(targetIdx);
  }

  /// Moves strictly 1 track back (420ms debounce + single-media open).
  Future<void> previous() async {
    if (state.queue.isEmpty) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if ((nowMs - _lastManualNavMs) < 420) return;
    _lastManualNavMs = nowMs;

    final prevIdx = (state.currentIndex - 1) >= 0
        ? state.currentIndex - 1
        : state.queue.length - 1;
    await jumpToQueueIndex(prevIdx);
  }

  Future<void> seek(Duration pos) async {
    final durMs = durationNotifier.value.inMilliseconds;
    var clampedMs = pos.inMilliseconds;
    if (clampedMs < 0) clampedMs = 0;
    if (durMs > 2000 && clampedMs > durMs - 400) {
      clampedMs = durMs - 400;
    }
    final safePos = Duration(milliseconds: clampedMs);

    _armNavigationGrace(700);
    if (_deckBActive) {
      _deckBActive = false;
      _deckBTargetIndex = null;
      unawaited(_deckB.stop());
      unawaited(player.setVolume(_isDucked ? 28.0 : 100.0));
    }
    positionNotifier.value = safePos;
    if (_pendingSessionRestore) {
      _pendingRestorePos = safePos;
      return;
    }
    await player.seek(safePos);
  }

  Future<void> setTemporarySpeed(double rate) async {
    _lastAppliedRate = rate;
    try {
      await player.setRate(rate);
    } catch (_) {}
  }

  Future<void> restoreConfiguredSpeed() => _applyAudioDsp(force: true);

  void toggleVideoMode() {
    if (state.currentTrack?.isVideo != true) return;
    state = state.copyWith(videoMode: !state.videoMode);
  }

  Future<void> toggleShuffle() async {
    state = state.copyWith(isShuffle: !state.isShuffle);
    _persistSession();
  }

  Future<void> cycleRepeat() async {
    final nextMode = switch (state.repeatMode) {
      PlaylistMode.none => PlaylistMode.loop,
      PlaylistMode.loop => PlaylistMode.single,
      PlaylistMode.single => PlaylistMode.none,
    };
    state = state.copyWith(repeatMode: nextMode);
    _persistSession();
  }

  void _syncHomeWidget({bool forceArt = false}) {
    final activeSkin = ref.read(yoinVisualSettingsProvider).skin.name;
    final track = state.currentTrack;
    if (track == null) {
      unawaited(YoinWidgetBridge.sync(
        trackPath: '',
        title: 'Not Playing',
        artist: 'Tap to open Yoin',
        isPlaying: false,
        isFavorite: false,
        skin: activeSkin,
        forceArt: false,
      ));
      return;
    }
    final parsed = MediaNameCleaner.parse(track.title);
    final title = state.activeOverride?.customTitle ??
        (track.artistOverride != null ? track.title : parsed.title);
    final artist = state.activeOverride?.customArtist ??
        track.artistOverride ??
        parsed.artist ??
        track.extension;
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

    state = state.copyWith(queue: updated, currentIndex: curIdx);
    _persistSession();
  }

  Future<void> removeFromQueue(int index) async {
    if (index < 0 || index >= state.queue.length) return;
    if (state.queue.length == 1) {
      _playGeneration++;
      _armedForCompletion = false;
      await player.stop();
      state =
          state.copyWith(queue: const [], currentIndex: -1, isPlaying: false);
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

  Future<void> setLyricsOffsetMs(int offsetMs) async {
    final track = state.currentTrack;
    if (track == null) return;
    final clamped = offsetMs.clamp(-15000, 15000);
    state = state.copyWith(lyricsOffsetMs: clamped);
    await LyricsOffsetStore.setOffsetMs(track.path, clamped);
  }

  Future<void> resetLyricsOffset() async {
    final track = state.currentTrack;
    if (track == null) return;
    state = state.copyWith(lyricsOffsetMs: 0);
    await LyricsOffsetStore.setOffsetMs(track.path, 0);
  }

  Future<void> applyPickedLyrics(LyricSearchCandidate candidate) async {
    final track = state.currentTrack;
    if (track == null) return;
    final res = await LyricsEngine.applyCandidate(
      mediaPath: track.path,
      candidate: candidate,
    );
    if (state.currentTrack?.path != track.path) return;
    state = state.copyWith(
      lyrics: res.lines,
      lyricsSynced: res.isSynced,
      isFetchingLyrics: false,
      lyricsOffsetMs: 0,
    );
    await LyricsOffsetStore.setOffsetMs(track.path, 0);
  }

  Future<void> clearCurrentLyrics() async {
    final track = state.currentTrack;
    if (track == null) return;
    await LyricsEngine.clearCachedLyrics(track.path);
    if (state.currentTrack?.path != track.path) return;
    state = state.copyWith(
      lyrics: const [],
      lyricsSynced: false,
      isFetchingLyrics: false,
    );
  }

  Future<void> clearUpcomingQueue() async {
    final cur = state.currentTrack;
    if (cur == null || state.queue.length <= 1) return;
    final kept = state.queue.sublist(0, state.currentIndex + 1);
    state = state.copyWith(queue: kept);
    _persistSession();
  }

  void _syncGlobalShake(ShakeConfig cfg) {
    _globalShakeSub?.cancel();
    _globalShakeSub = null;
    if (!cfg.globalShakeEnabled) return;
    _globalShakeSub = YoinShakeBridge.shakeStream(cfg.sensitivity).listen((_) {
      if (!YoinShakeBridge.driveModeOpen && state.isPlaying) {
        unawaited(next());
      }
    });
  }
}

final yoinPlayerProvider =
    NotifierProvider<YoinPlayerNotifier, YoinPlayerState>(
  YoinPlayerNotifier.new,
);
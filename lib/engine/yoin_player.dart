import 'yoin_auto_media_sync.dart';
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
import 'audio_telemetry.dart';
import 'replaygain_scanner.dart';
import 'file_tag_writer.dart';
import 'autoeq_engine.dart';
import 'crash_diagnostics.dart';
import 'library_search_index.dart';
import 'scrobble_engine.dart';
import 'sound_lab_store.dart';
import 'spotify_youtube_bridge.dart';
import 'stream_cache.dart';
import 'thumbnail_cache.dart';
import 'yoin_audio_focus.dart';
import 'yoin_audio_handler.dart';
import 'yoin_db.dart';
import 'yoin_shake_bridge.dart';
import 'android_usb_dac.dart';
import 'dap_mode_store.dart';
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
    this.autoFetchOnlineMeta = true,
    this.isCurrentStreamCached = false,
    this.activeOverride,
    this.loopPointA,
    this.loopPointB,
    this.savedHighlight,
    this.highlightsMode = false,
    this.lyricsOffsetMs = 0,
    this.isBuffering = false,
    this.audioTelemetry = const AudioTelemetry(),
    this.availableAudioDevices = const [],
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
  final bool isBuffering;
  final AudioTelemetry audioTelemetry;
  final List<AudioDevice> availableAudioDevices;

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
    bool? isBuffering,
    AudioTelemetry? audioTelemetry,
    List<AudioDevice>? availableAudioDevices,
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
      isBuffering: isBuffering ?? this.isBuffering,
      audioTelemetry: audioTelemetry ?? this.audioTelemetry,
      availableAudioDevices: availableAudioDevices ?? this.availableAudioDevices,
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
  bool _scrobbledCurrent = false;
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

  // Cached DSP & output hygiene values so track switches never thrash libmpv
  String? _lastAppliedAf;
  double? _lastAppliedRate;
  double? _lastAppliedPitch;
  bool? _lastAppliedPitchCorr;
  String? _lastAppliedVid;
  String? _lastAppliedRgMode;
  double? _lastAppliedRgPreamp;
  double? _lastAppliedRgFallback;
  bool? _lastAppliedRgClip;
  bool? _lastAppliedExclusive;
  String _activeDeviceKey = '';
  bool _engineReady = false;
  bool _loadingDeviceProfile = false;
  bool? _lastAppliedBitPerfect;
  bool? _lastAppliedGapless;
  int? _gaplessAppendedIndex;
  int _gaplessAppendedGen = -1;

  List<YoinTrack> get localLibrary => _knownLocalLibrary;

  void setLocalLibraryReference(List<YoinTrack> tracks) {
    _knownLocalLibrary = tracks;
    LibrarySearchIndex.instance.rebuild(tracks);
    _audioHandler?.setBrowseLibrary(tracks);
    unawaited(YoinDb.indexTracksFts(tracks));
    YoinAutoMediaSync.instance.configure(
      library: tracks,
      getCurrentTrack: () => state.currentTrack,
      getQueue: () => state.queue,
      onCurrentEnriched: () => refreshCurrentMetadata(),
    );
  }

  void _cancelPendingGaplessPreload() {
    if (_gaplessAppendedIndex == null) return;
    _gaplessAppendedIndex = null;
    unawaited(() async {
      try {
        await (player.platform as dynamic).command(['playlist-clear']);
      } catch (_) {}
    }());
  }

  void _armNavigationGrace([int graceMs = 900]) {
    _cancelPendingGaplessPreload();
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
    _audioHandler?.onPlayQueueRequested = (tracks, idx) => playTracks(tracks, startIndex: idx);

    YoinWidgetBridge.init(
      onPlayPause: () => togglePlayPause(),
      onNext: () => next(),
      onPrevious: () => previous(),
      onToggleFavorite: () => toggleFavoriteCurrent(),
      onToggleShuffle: () => toggleShuffle(),
      onCycleRepeat: () => cycleRepeat(),
      onJumpToQueueIndex: (idx) => jumpToQueueIndex(idx),
    );
    DapModeStore.bindNativeOutputConnectListener(
      onAudioOutputConnected: () {
        if (!state.isPlaying && state.queue.isNotEmpty) {
          unawaited(play());
        }
      },
      onVolumeSkipNext: () => unawaited(next()),
      onVolumeSkipPrev: () => unawaited(previous()),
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
        if (!_scrobbledCurrent) {
          final durSec = durationNotifier.value.inSeconds;
          final posSec = positionNotifier.value.inSeconds;
          final threshold = (durSec > 30) ? (durSec ~/ 2).clamp(20, 30) : 20;
          if (posSec >= threshold || _pendingStatSeconds >= threshold) {
            _scrobbledCurrent = true;
            unawaited(ScrobbleEngine.instance.submitScrobble(
              state.currentTrack!,
              override: state.activeOverride,
              duration: durationNotifier.value,
            ));
          }
        }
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
          unawaited(DapModeStore.syncScreenWakeLock(isPlaying: playing));
        }
        if (playing) {
          unawaited(YoinAudioFocusBridge.requestFocus());
        } else {
          _saveFolderResume();
          _persistSession();
          _syncHomeWidget();
          _flushStats();
        }
      }),
      player.stream.position.listen((pos) {
        if (_pendingSessionRestore || _openingTrack || state.isBuffering) { if (_openingTrack) positionNotifier.value = Duration.zero; return; }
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
          final cueCur = state.currentTrack;
          if (cueCur != null &&
              cueCur.isCueTrack &&
              cueCur.cueEndMs != null &&
              pos.inMilliseconds >= cueCur.cueEndMs! &&
              !_advancingAuto) {
            _armedForCompletion = false;
            _advancingAuto = true;
            final gen = _playGeneration;
            unawaited(_onPrimaryTrackCompleted(gen).whenComplete(() {
              _advancingAuto = false;
            }));
          }
          _handleLoopAndHighlights(pos);
          _driveDualDeckCrossfade(pos, durationNotifier.value);
        }

        if ((pos.inSeconds - _lastSavedSec).abs() >= 5) {
          _lastSavedSec = pos.inSeconds;
          _saveFolderResume();
          _persistSession();
          _syncHomeWidget();
        }
      }),
      player.stream.duration.listen((dur) {
        if (_openingTrack) return;
        durationNotifier.value = dur;
      }),
      player.stream.error.listen((err) {
        debugPrint('[YOIN MPV ERROR] $err');
        unawaited(CrashDiagnostics.instance.log('MPV_ERROR', err));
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
      player.stream.buffering.listen((buf) {
        if (state.isBuffering != buf) {
          state = state.copyWith(
            isBuffering: buf,
            audioTelemetry: state.audioTelemetry.copyWith(isBuffering: buf),
          );
        }
      }),
      player.stream.audioParams.listen((p) {
        state = state.copyWith(
          audioTelemetry: state.audioTelemetry.copyWith(
            sampleRate: p.sampleRate,
            format: p.format,
            channels: p.hrChannels ?? p.channels,
            channelCount: p.channelCount,
          ),
        );
      }),
      player.stream.audioBitrate.listen((br) {
        if (br != null && br > 0) {
          state = state.copyWith(
            audioTelemetry: state.audioTelemetry.copyWith(bitrateBps: br),
          );
        }
      }),
      player.stream.audioDevice.listen((dev) {
        final desc = dev.description.trim().isNotEmpty
            ? dev.description.trim()
            : (dev.name == 'auto' ? 'System Default' : dev.name);
        state = state.copyWith(
          audioTelemetry: state.audioTelemetry.copyWith(
            deviceName: dev.name,
            deviceDescription: desc,
          ),
        );
        if (_engineReady &&
            !_loadingDeviceProfile &&
            dev.name.isNotEmpty &&
            dev.name != _activeDeviceKey) {
          _activeDeviceKey = dev.name;
          if (state.soundLab.autoSwitchDeviceProfile) {
            unawaited(_loadProfileForActiveDevice(dev.name));
          }
        }
      }),
      player.stream.audioDevices.listen((devices) {
        state = state.copyWith(availableAudioDevices: devices);
      }),
      player.stream.playlist.listen((pl) {
        final targetIdx = _gaplessAppendedIndex;
        if (targetIdx != null &&
            _gaplessAppendedGen == _playGeneration &&
            pl.index > 0 &&
            targetIdx >= 0 &&
            targetIdx < state.queue.length) {
          _gaplessAppendedIndex = null;
          _armedForCompletion = false;
          _armNavigationGrace(850);
          positionNotifier.value = Duration.zero;
          final nextTrack = state.queue[targetIdx];
          state = state.copyWith(
            currentIndex: targetIdx,
            videoMode: nextTrack.isVideo ? state.videoMode : false,
          );
          unawaited(_onTrackActivated(nextTrack));
          unawaited(() async {
            try {
              await (player.platform as dynamic).command(['playlist-remove', '0']);
            } catch (_) {}
          }());
        }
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
      await (player.platform as dynamic).setProperty('gapless-audio', 'yes');
      await (player.platform as dynamic).setProperty('prefetch-playlist', 'yes');
      await (player.platform as dynamic).setProperty('audio-samplerate', '0');
      await (player.platform as dynamic).setProperty('audio-stream-silence', 'yes');
      await (player.platform as dynamic).setProperty('vid', 'no');
      _lastAppliedVid = 'no';
      await (_deckB.platform as dynamic).setProperty('gapless-audio', 'no');
    } catch (_) {}
    try {
      final prefs = await SharedPreferences.getInstance();
      final cf = prefs.getInt('yoin_crossfade_sec') ?? 0;
      final radioOn = prefs.getBool('yoin_smart_radio_v1') ?? false;
      final autoMeta = prefs.getBool('yoin_auto_fetch_meta_v2') ?? true;
      final lab = await SoundLabStore.load();
      state = state.copyWith(
        crossfadeSeconds: cf,
        soundLab: lab,
        smartRadioEnabled: radioOn,
        autoFetchOnlineMeta: autoMeta,
      );
      final initDev = player.state.audioDevice;
      _activeDeviceKey = initDev.name;
      if (lab.autoSwitchDeviceProfile &&
          initDev.name.isNotEmpty &&
          initDev.name != 'auto') {
        final devCfg = await SoundLabStore.loadForDevice(initDev.name);
        if (devCfg != null) {
          state = state.copyWith(soundLab: devCfg);
        }
      }
      state = state.copyWith(
        availableAudioDevices: player.state.audioDevices,
        audioTelemetry: state.audioTelemetry.copyWith(
          deviceName: initDev.name,
          deviceDescription: initDev.description.trim().isNotEmpty
              ? initDev.description.trim()
              : 'System Default',
          isExclusive: state.soundLab.exclusiveOutput || state.soundLab.bitPerfectMode,
          replayGainMode: state.soundLab.replayGainMode,
          dspBypassed: state.soundLab.bypassDsp,
          bitPerfect: state.soundLab.bitPerfectMode,
          gaplessEnabled: state.soundLab.gaplessPlayback,
        ),
      );
      _engineReady = true;
      await _applyAudioDsp(force: true);
    } catch (_) {
      _engineReady = true;
    }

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
        final dapCfg = await DapModeStore.load();
        if (dapCfg.autoResumeOnLaunch) {
          unawaited(play());
        }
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
    if (cf <= 0 &&
        state.soundLab.gaplessPlayback &&
        dur.inSeconds >= 6 &&
        state.queue.length >= 2 &&
        _gaplessAppendedIndex == null) {
      final cur = state.currentTrack;
      final remMs = dur.inMilliseconds - pos.inMilliseconds;
      if (cur != null &&
          !cur.isVideo &&
          !cur.isStream &&
          !cur.isCueTrack &&
          remMs > 300 &&
          remMs <= 2600) {
        final nextIdx = _computeNextIndex(isManual: false);
        if (nextIdx != null && nextIdx != state.currentIndex) {
          final nextTrack = state.queue[nextIdx];
          if (!nextTrack.isVideo && !nextTrack.isStream && !nextTrack.isCueTrack) {
            _gaplessAppendedIndex = nextIdx;
            _gaplessAppendedGen = _playGeneration;
            unawaited(() async {
              try {
                await (player.platform as dynamic).command([
                  'loadfile',
                  nextTrack.playbackPath,
                  'append',
                ]);
              } catch (_) {
                _gaplessAppendedIndex = null;
              }
            }());
          }
        }
      }
    }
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

  Future<void> _loadProfileForActiveDevice(String deviceKey) async {
    _loadingDeviceProfile = true;
    try {
      final devCfg = await SoundLabStore.loadForDevice(deviceKey);
      if (devCfg != null) {
        state = state.copyWith(
          soundLab: devCfg,
          audioTelemetry: state.audioTelemetry.copyWith(
            isExclusive: devCfg.exclusiveOutput,
            replayGainMode: devCfg.replayGainMode,
            dspBypassed: devCfg.bypassDsp,
          ),
        );
        await _applyAudioDsp();
      }
    } finally {
      _loadingDeviceProfile = false;
    }
  }

  Future<void> _applyAudioDsp({bool force = false}) async {
    final lab = state.soundLab;
    final profile = state.activeProfile;
    final bypassAll = lab.dspEffectivelyBypassed;
    final effectiveSpeed = bypassAll
        ? 1.0
        : (profile.speed * lab.speed * lab.fxSpeedMultiplier).clamp(0.5, 2.0);
    final af = bypassAll
        ? ''
        : (lab.isModified ? lab.buildMpvFilter() : profile.mpvAudioFilter);
    final pitchRatio = lab.pitchRatio;
    final pitchCorr = lab.pitchCorrectionEnabled;

    // 0. Bit-Perfect Direct Mode & True Gapless property sync
    if (force || _lastAppliedBitPerfect != lab.bitPerfectMode) {
      if (Platform.isAndroid) {
        unawaited(AndroidUsbDacEngine.setBitPerfectUsbDac(
          enable: lab.bitPerfectMode,
          sampleRate: state.audioTelemetry.sampleRate ?? 0,
        ));
      }
      _lastAppliedBitPerfect = lab.bitPerfectMode;
      try {
        await (player.platform as dynamic).setProperty('audio-samplerate', '0');
        await (player.platform as dynamic).setProperty(
          'audio-format',
          lab.bitPerfectMode ? 'no' : 'no',
        );
      } catch (_) {}
    }
    if (force || _lastAppliedGapless != lab.gaplessPlayback) {
      _lastAppliedGapless = lab.gaplessPlayback;
      try {
        await (player.platform as dynamic).setProperty(
          'gapless-audio',
          lab.gaplessPlayback ? 'yes' : 'no',
        );
      } catch (_) {}
    }

    // 1. Native libmpv ReplayGain (disabled in Bit-Perfect mode)
    final rgMode = lab.bitPerfectMode
        ? 'no'
        : (lab.replayGainMode == 'track'
            ? 'track'
            : (lab.replayGainMode == 'album' ? 'album' : 'no'));
    if (force || _lastAppliedRgMode != rgMode) {
      _lastAppliedRgMode = rgMode;
      try {
        await (player.platform as dynamic).setProperty('replaygain', rgMode);
      } catch (_) {}
    }
    if (force || _lastAppliedRgPreamp != lab.replayGainPreampDb) {
      _lastAppliedRgPreamp = lab.replayGainPreampDb;
      try {
        await (player.platform as dynamic).setProperty(
          'replaygain-preamp',
          lab.replayGainPreampDb.toStringAsFixed(1),
        );
      } catch (_) {}
    }
    if (force || _lastAppliedRgFallback != lab.replayGainFallbackDb) {
      _lastAppliedRgFallback = lab.replayGainFallbackDb;
      try {
        await (player.platform as dynamic).setProperty(
          'replaygain-fallback',
          lab.replayGainFallbackDb.toStringAsFixed(1),
        );
      } catch (_) {}
    }
    if (force || _lastAppliedRgClip != lab.replayGainPreventClip) {
      _lastAppliedRgClip = lab.replayGainPreventClip;
      try {
        await (player.platform as dynamic).setProperty(
          'replaygain-clip',
          lab.replayGainPreventClip ? 'no' : 'yes',
        );
      } catch (_) {}
    }

    // 2. Windows WASAPI Exclusive Mode (auto-enabled in Bit-Perfect Direct mode)
    final wantExclusive = lab.exclusiveOutput || lab.bitPerfectMode;
    if (Platform.isWindows &&
        (force || _lastAppliedExclusive != wantExclusive)) {
      _lastAppliedExclusive = wantExclusive;
      try {
        await (player.platform as dynamic).setProperty(
          'audio-exclusive',
          wantExclusive ? 'yes' : 'no',
        );
      } catch (_) {}
    }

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

    if (!lab.dspEffectivelyBypassed && lab.pitchSemitones.abs() >= 0.05) {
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
    state = state.copyWith(
      soundLab: cfg,
      audioTelemetry: state.audioTelemetry.copyWith(
        isExclusive: cfg.exclusiveOutput || cfg.bitPerfectMode,
        replayGainMode: cfg.replayGainMode,
        dspBypassed: cfg.bypassDsp,
        bitPerfect: cfg.bitPerfectMode,
        gaplessEnabled: cfg.gaplessPlayback,
      ),
    );
    await SoundLabStore.save(cfg);
    if (cfg.autoSwitchDeviceProfile &&
        _activeDeviceKey.isNotEmpty &&
        _activeDeviceKey != 'auto') {
      await SoundLabStore.saveForDevice(_activeDeviceKey, cfg);
    }
    await _applyAudioDsp();
  }

  Future<void> setAudioOutputDevice(AudioDevice device) async {
    try {
      await player.setAudioDevice(device);
    } catch (_) {}
  }

  Future<void> toggleDspBypass() async {
    await updateSoundLab(
      state.soundLab.copyWith(bypassDsp: !state.soundLab.bypassDsp),
    );
  }

  String? _activeLyricsFetchPath;
  final Set<String> _prefetchedLyricsPaths = <String>{};

  Future<void> cycleReplayGainMode() async {
    final cur = state.soundLab.replayGainMode;
    final next = switch (cur) {
      'off' => 'track',
      'track' => 'album',
      _ => 'off',
    };
    await setReplayGainMode(next);
  }

  Future<ReplayGainScanResult?> scanCurrentTrackReplayGain() async {
    final track = state.currentTrack;
    if (track == null || track.isStream || track.isVideo) return null;
    final targetPath = track.path;
    final res = await ReplayGainScanner.scanTrack(
      track,
      writeToFile: true,
      overwriteExisting: false,
    );
    if (res != null && state.currentTrack?.path == targetPath) {
      state = state.copyWith(
        audioTelemetry: state.audioTelemetry.copyWith(
          trackGainDb: res.trackGainDb,
        ),
      );
      if (state.soundLab.replayGainMode == 'off') {
        await setReplayGainMode('track');
      } else {
        await _applyAudioDsp(force: true);
      }
    }
    return res;
  }

  double? _readLocalReplayGainDb(YoinTrack track) {
    if (track.isStream || track.isVideo) return null;
    try {
      final tags = FileTagWriter.readReplayGainTagsSync(track.playbackPath);
      final raw = tags['REPLAYGAIN_TRACK_GAIN'];
      if (raw == null || raw.isEmpty) return null;
      final cleaned = raw.replaceAll(RegExp(r'[^0-9.+\-]'), '');
      return double.tryParse(cleaned);
    } catch (_) {
      return null;
    }
  }

  /// Silently pre-fetches & saves lyrics for the upcoming track in queue
  /// so when the next song starts, its synced lyrics pop up in 0ms.
  Future<void> _prefetchUpcomingTrackLyrics() async {
    if (DapModeStore.cached.offlineOnly) return;
    final nextIdx = state.currentIndex + 1;
    if (nextIdx < 0 || nextIdx >= state.queue.length) return;
    final nextTrack = state.queue[nextIdx];
    if (nextTrack.isVideo || _prefetchedLyricsPaths.contains(nextTrack.path)) {
      return;
    }
    _prefetchedLyricsPaths.add(nextTrack.path);
    if (_prefetchedLyricsPaths.length > 120) {
      _prefetchedLyricsPaths.clear();
      _prefetchedLyricsPaths.add(nextTrack.path);
    }
    try {
      final existing = await LyricsEngine.loadFromSidecar(nextTrack.path);
      if (existing.isNotEmpty) return;
      final liveTags = (!nextTrack.isStream && !nextTrack.isVideo)
          ? EmbeddedTagReader.readSync(nextTrack.path)
          : EmbeddedAudioTags.empty;
      final artist = nextTrack.artistOverride ?? liveTags.bestArtist;
      final title = (liveTags.title != null && liveTags.title!.isNotEmpty)
          ? MediaNameCleaner.parse(liveTags.title!).title
          : MediaNameCleaner.parse(
              nextTrack.title,
              knownArtist: nextTrack.artistOverride,
            ).title;
      final q = (artist != null && artist.isNotEmpty) ? '$artist - $title' : title;
      final fetched = await LyricsEngine.fetchAndCacheBestLyrics(
        mediaPath: nextTrack.path,
        rawTitle: q,
        forceRetry: false,
      );
      if (fetched.isNotEmpty && fetched.isSynced && !nextTrack.isStream) {
        await LyricsEngine.saveCustomLrc(
          mediaPath: nextTrack.path,
          isStream: false,
          lines: fetched.lines,
        );
      }
    } catch (_) {}
  }

  Future<void> setReplayGainMode(String mode) async {
    final safe =
        SoundLabConfig.replayGainModes.containsKey(mode) ? mode : 'off';
    await updateSoundLab(state.soundLab.copyWith(replayGainMode: safe));
  }

  Future<void> toggleExclusiveOutput() async {
    await updateSoundLab(
      state.soundLab.copyWith(exclusiveOutput: !state.soundLab.exclusiveOutput),
    );
  }

  Future<void> applyAutoEqPreset(AutoEqProfile? profile) async {
    if (profile == null) {
      await updateSoundLab(state.soundLab.copyWith(clearAutoEq: true));
      return;
    }
    await updateSoundLab(
      state.soundLab.copyWith(
        autoEqName: profile.name,
        autoEqFilter: profile.buildLavfiFragment(),
        autoEqPreampDb: profile.preampDb,
      ),
    );
  }

  /// Imports a standard AutoEQ / squig.link ParametricEQ.txt string.
  /// Returns null on success or an error message if parsing failed.
  Future<String?> importAutoEqParametricTxt(String name, String rawTxt) async {
    final parsed = AutoEqEngine.parseParametricTxt(name: name, rawText: rawTxt);
    if (parsed == null) {
      return 'No valid AutoEQ Filter lines found (expected "Filter 1: ON PK Fc ... Hz Gain ... dB Q ...").';
    }
    await applyAutoEqPreset(parsed);
    return null;
  }

  Future<void> clearCurrentDeviceProfile() async {
    if (_activeDeviceKey.isNotEmpty && _activeDeviceKey != 'auto') {
      await SoundLabStore.clearForDevice(_activeDeviceKey);
    }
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
    await prefs.setBool('yoin_auto_fetch_meta_v2', nextVal);
  }

  YoinTrack? _findOfflineMatch(YoinTrack track) {
    if (!track.isStream || _knownLocalLibrary.isEmpty) return null;
    final targetTitle =
        MediaNameCleaner.parse(track.title, knownArtist: track.artistOverride).title.toLowerCase().trim();
    if (targetTitle.length < 3) return null;
    for (final local in _knownLocalLibrary) {
      if (local.isStream || local.isVideo) continue;
      final localTitle =
          MediaNameCleaner.parse(local.title, knownArtist: local.artistOverride).title.toLowerCase().trim();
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
            MediaNameCleaner.parse(track.title, knownArtist: track.artistOverride).artist?.toLowerCase();
        pool.sort((a, b) {
          int score(YoinTrack t) {
            var s = 0;
            if (t.folderPath == track.folderPath) s += 2;
            if (curArtist != null &&
                MediaNameCleaner.parse(t.title, knownArtist: t.artistOverride).artist?.toLowerCase() ==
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
    _scrobbledCurrent = false;
    unawaited(ScrobbleEngine.instance.notifyNowPlaying(track));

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
    final localRgDb = _readLocalReplayGainDb(track);
    if (_loadedTrackPath != track.path) return;

    state = state.copyWith(
      currentArtBytes: artBytes,
      clearArt: artBytes == null,
      shaderColors: palette,
      lyrics: localLyrics.lines,
      lyricsSynced: localLyrics.isSynced,
      isFetchingLyrics: false,
      audioTelemetry: state.audioTelemetry.copyWith(
        trackGainDb: localRgDb,
        clearTrackGain: localRgDb == null,
      ),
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

    if (!DapModeStore.cached.offlineOnly && !track.isVideo) {
      // Always auto-fetch & permanently save lyrics when missing so they pop up automatically
      if (localLyrics.isEmpty) {
        unawaited(fetchLyricsOnline(forceRetry: false));
      } else {
        unawaited(_prefetchUpcomingTrackLyrics());
      }
      if (artBytes == null && (state.autoFetchOnlineMeta || track.isStream)) {
        unawaited(fetchCoverOnline(forceRetry: false));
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
    _gaplessAppendedIndex = null;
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

      // Immediately clear previous track's art & lyrics so stale visuals never stick on switch
      state = state.copyWith(
        currentIndex: index,
        videoMode: track.isVideo ? state.videoMode : false,
        isResolvingStream: track.isStream && !cachedHit,
        isCurrentStreamCached: cachedHit,
        clearArt: true,
        clearOverride: true,
        clearLoopA: true,
        clearLoopB: true,
        lyrics: const [],
        lyricsSynced: true,
        isFetchingLyrics: false,
        isFetchingCover: false,
      );

      // Load the new track's cover art & lyrics immediately while stream resolves
      unawaited(_onTrackActivated(track));

      Map<String, String> streamHeaders = const {};
      if (track.isStream && !cachedHit) {
        final resolved =
            await SpotifyYouTubeBridge.resolvePlayableStream(track);
        if (gen != _playGeneration) return;
        state = state.copyWith(isResolvingStream: false);
        if (resolved == null) {
          try {
            await player.stop();
          } catch (_) {}
          state = state.copyWith(isPlaying: false, isBuffering: false);
          return;
        }
        playable = resolved.url;
        streamHeaders = resolved.headers;

        unawaited(
          StreamCache.cacheInBackground(track.path, resolved.url).then((saved) {
            if (saved != null && state.currentTrack?.path == track.path) {
              state = state.copyWith(isCurrentStreamCached: true);
            }
          }),
        );
      }

      if (gen != _playGeneration) return;

      _stallWatchdog?.cancel();
      final media = track.isStream && !cachedHit && streamHeaders.isNotEmpty
          ? Media(playable, httpHeaders: streamHeaders)
          : Media(playable);

      final wantVid = track.isVideo ? 'auto' : 'no';
      if (_lastAppliedVid != wantVid) {
        _lastAppliedVid = wantVid;
        try {
          await (player.platform as dynamic).setProperty('vid', wantVid);
        } catch (_) {}
      }

      await player.open(media, play: autoPlay);
      if (track.isCueTrack &&
          startPosition == null &&
          (track.cueStartMs ?? 0) > 0) {
        try {
          await player.seek(Duration(milliseconds: track.cueStartMs!));
        } catch (_) {}
      }
      if (gen != _playGeneration) return;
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

  /// Auto-recovers if Android AudioTrack/Bluetooth, SoundLab DSP, or a YT stream URL stalls mpv at 00:00.
  void _armStallWatchdog(int gen, Media media) {
    _stallWatchdog?.cancel();
    _stallWatchdog = Timer(const Duration(milliseconds: 2800), () {
      if (gen != _playGeneration || _openingTrack || !state.isPlaying) return;
      if (positionNotifier.value.inMilliseconds >= 150) return;

      final curTrack = state.currentTrack;
      debugPrint('[YOIN] Stalled at 00:00 — retrying open / refreshing stream URL');
      _lastAppliedAf = '';
      _lastAppliedRate = 1.0;
      _lastAppliedPitch = 1.0;
      unawaited(() async {
        try {
          await (player.platform as dynamic).setProperty('af', '');
          await player.setPitch(1.0);
          await player.setRate(1.0);
          var retryMedia = media;
          if (curTrack != null && curTrack.isStream) {
            SpotifyYouTubeBridge.invalidateUrlCache(curTrack.path);
            final fresh = await SpotifyYouTubeBridge.resolvePlayableStream(
              curTrack,
              forceRefresh: true,
            );
            if (gen != _playGeneration) return;
            if (fresh != null) {
              retryMedia = fresh.headers.isNotEmpty
                  ? Media(fresh.url, httpHeaders: fresh.headers)
                  : Media(fresh.url);
            }
          }
          await player.open(retryMedia, play: true);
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
    if (track == null) return;
    final targetPath = track.path;
    if (_activeLyricsFetchPath == targetPath && !forceRetry) return;
    _activeLyricsFetchPath = targetPath;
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
                ? MediaNameCleaner.parse(track.title, knownArtist: track.artistOverride).title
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

    // Persist synced .lrc sidecar next to the local file so future plays load in 0ms offline
    if (fetched.isNotEmpty && fetched.isSynced && !track.isStream && !track.isVideo) {
      unawaited(
        LyricsEngine.saveCustomLrc(
          mediaPath: targetPath,
          isStream: false,
          lines: fetched.lines,
        ),
      );
    }
    if (_activeLyricsFetchPath == targetPath) {
      _activeLyricsFetchPath = null;
    }
    if (state.currentTrack?.path == targetPath) {
      state = state.copyWith(
        lyrics: fetched.isNotEmpty ? fetched.lines : state.lyrics,
        lyricsSynced:
            fetched.isNotEmpty ? fetched.isSynced : state.lyricsSynced,
        isFetchingLyrics: false,
      );
      unawaited(_prefetchUpcomingTrackLyrics());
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

  void _syncHomeWidget({bool forceArt = false, bool forceQueue = false}) {
    final activeSkin = ref.read(yoinVisualSettingsProvider).skin.name;
    final track = state.currentTrack;
    if (track == null) {
      unawaited(YoinWidgetBridge.sync(
        trackPath: '',
        title: 'Not Playing',
        artist: 'Tap to open Yoin',
        isPlaying: false,
        isFavorite: false,
        isShuffle: state.isShuffle,
        repeatMode: state.repeatMode.name,
        telemetry: 'OFFLINE DAP',
        queueHeader: 'UP NEXT · EMPTY',
        queueItems: const [],
        skin: activeSkin,
        forceArt: false,
        forceQueue: forceQueue,
      ));
      return;
    }

    final parsed = MediaNameCleaner.parse(track.title, knownArtist: track.artistOverride);
    final title = state.activeOverride?.customTitle ??
        (track.artistOverride != null ? track.title : parsed.title);
    final artist = state.activeOverride?.customArtist ??
        track.artistOverride ??
        parsed.artist ??
        track.extension;

    // Build interactive 25-track Queue window starting at current track (wrapping around)
    final queue = state.queue;
    final curIdx = state.currentIndex.clamp(0, queue.isEmpty ? 0 : queue.length - 1);
    final widgetQueue = <YoinWidgetQueueEntry>[];
    if (queue.isNotEmpty) {
      final count = queue.length < 25 ? queue.length : 25;
      for (var offset = 0; offset < count; offset++) {
        final idx = (curIdx + offset) % queue.length;
        final qt = queue[idx];
        final qp = MediaNameCleaner.parse(qt.title, knownArtist: qt.artistOverride);
        final qTitle = qt.artistOverride != null ? qt.title : qp.title;
        final qArtist = qt.artistOverride ?? qp.artist ?? qt.extension;
        widgetQueue.add(YoinWidgetQueueEntry(
          index: idx,
          title: qTitle,
          artist: qArtist,
          ext: qt.extension,
          isCurrent: idx == curIdx,
        ));
      }
    }

    final telem = state.audioTelemetry.sampleRate != null
        ? '${track.extension} · ${state.audioTelemetry.sampleRateLabel}'
        : track.extension;

    unawaited(YoinWidgetBridge.sync(
      trackPath: track.path,
      title: title,
      artist: artist,
      isPlaying: state.isPlaying,
      isFavorite: state.isFavorite,
      isShuffle: state.isShuffle,
      repeatMode: state.repeatMode.name,
      telemetry: telem,
      positionMs: positionNotifier.value.inMilliseconds,
      durationMs: durationNotifier.value.inMilliseconds,
      queueHeader: 'UP NEXT · ${curIdx + 1} / ${queue.length}',
      queueItems: widgetQueue,
      skin: activeSkin,
      artBytes: state.currentArtBytes,
      forceArt: forceArt,
      forceQueue: forceQueue,
    ));
  }

  void refreshHomeWidgetNow() => _syncHomeWidget(forceArt: true, forceQueue: true);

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

    _cancelPendingGaplessPreload();
    state = state.copyWith(queue: updated, currentIndex: curIdx);
    _persistSession();
    _syncHomeWidget(forceQueue: true);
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
    _cancelPendingGaplessPreload();
    state = state.copyWith(queue: updated, currentIndex: curIdx);
    _persistSession();
    _syncHomeWidget(forceQueue: true);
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
    _cancelPendingGaplessPreload();
    state = state.copyWith(queue: kept);
    _persistSession();
    _syncHomeWidget(forceQueue: true);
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

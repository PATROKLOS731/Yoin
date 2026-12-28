import 'dart:async';
import 'package:flutter/foundation.dart';
import '../features/lyrics/lyrics_engine.dart';
import 'dap_mode_store.dart';
import 'folder_scanner.dart';
import 'metadata_enricher.dart';
import 'thumbnail_cache.dart';
import 'yoin_db.dart';

class YoinAutoSyncProgress {
  const YoinAutoSyncProgress({
    this.isSyncing = false,
    this.isOnline = false,
    this.syncedCovers = 0,
    this.syncedLyrics = 0,
    this.checkedTracks = 0,
    this.totalTracks = 0,
  });

  final bool isSyncing;
  final bool isOnline;
  final int syncedCovers;
  final int syncedLyrics;
  final int checkedTracks;
  final int totalTracks;
}

/// Automatically syncs & permanently saves missing covers, synced lyrics, and
/// metadata whenever internet is available so offline playback never loses them.
class YoinAutoMediaSync {
  YoinAutoMediaSync._();
  static final YoinAutoMediaSync instance = YoinAutoMediaSync._();

  final ValueNotifier<YoinAutoSyncProgress> progress =
      ValueNotifier<YoinAutoSyncProgress>(const YoinAutoSyncProgress());

  Timer? _heartbeat;
  bool _running = false;
  List<YoinTrack> _library = const [];
  YoinTrack? Function()? _getCurrentTrack;
  List<YoinTrack> Function()? _getQueue;
  Future<void> Function()? _onCurrentEnriched;
  final Set<String> _sessionChecked = <String>{};

  void configure({
    required List<YoinTrack> library,
    required YoinTrack? Function() getCurrentTrack,
    required List<YoinTrack> Function() getQueue,
    required Future<void> Function() onCurrentEnriched,
  }) {
    _library = library;
    _getCurrentTrack = getCurrentTrack;
    _getQueue = getQueue;
    _onCurrentEnriched = onCurrentEnriched;

    _heartbeat ??= Timer.periodic(
      const Duration(seconds: 45),
      (_) => unawaited(kick()),
    );

    // Defer slightly so app boot / first track playback never stutters
    Future<void>.delayed(const Duration(seconds: 3), () => unawaited(kick()));
  }

  void updateLibrary(List<YoinTrack> library) {
    _library = library;
    Future<void>.delayed(const Duration(seconds: 2), () => unawaited(kick()));
  }

  void dispose() {
    _heartbeat?.cancel();
    _heartbeat = null;
  }

  Future<void> kick() async {
    if (_running || kIsWeb) return;
    if (DapModeStore.cached.offlineOnly) return;

    final targets = _buildPriorityList();
    if (targets.isEmpty) return;

    final online = await LyricsEngine.hasInternetConnection();
    if (!online) {
      progress.value = YoinAutoSyncProgress(
        isSyncing: false,
        isOnline: false,
        syncedCovers: progress.value.syncedCovers,
        syncedLyrics: progress.value.syncedLyrics,
        checkedTracks: progress.value.checkedTracks,
        totalTracks: targets.length,
      );
      return;
    }

    _running = true;
    var covers = progress.value.syncedCovers;
    var lyrics = progress.value.syncedLyrics;
    var checked = 0;

    try {
      progress.value = YoinAutoSyncProgress(
        isSyncing: true,
        isOnline: true,
        syncedCovers: covers,
        syncedLyrics: lyrics,
        checkedTracks: 0,
        totalTracks: targets.length,
      );

      for (final track in targets) {
        if (DapModeStore.cached.offlineOnly) break;
        if (_sessionChecked.contains(track.path)) {
          checked++;
          continue;
        }

        var networkUsed = false;
        var updatedCurrent = false;
        final activePath = _getCurrentTrack?.call()?.path;

        // 1. Permanent Cover Art check & fetch
        final existingArt = await ThumbnailCache.getThumbnail(
          track,
          autoFetchOnline: false,
        );
        if (existingArt == null) {
          if (!await LyricsEngine.hasInternetConnection()) break;
          networkUsed = true;
          final fetchedArt = await ThumbnailCache.fetchOnlineCover(
            track,
            forceRetry: false,
          );
          if (fetchedArt != null && fetchedArt.isNotEmpty) {
            covers++;
            if (track.path == activePath) updatedCurrent = true;
          }
        }

        // 2. Permanent Synced Lyrics check & fetch
        final existingLyrics = await LyricsEngine.loadFromSidecar(track.path);
        if (existingLyrics.isEmpty) {
          if (!await LyricsEngine.hasInternetConnection()) break;
          networkUsed = true;
          String? ytId;
          if (track.path.startsWith('yoin_stream://yt/')) {
            ytId = track.path.substring('yoin_stream://yt/'.length);
          }
          final fetchedLyrics = await LyricsEngine.fetchAndCacheBestLyrics(
            mediaPath: track.path,
            rawTitle: track.title,
            ytVideoId: ytId,
            forceRetry: false,
          );
          if (fetchedLyrics.isNotEmpty) {
            lyrics++;
            if (track.path == activePath) updatedCurrent = true;
          }
        }

        // 3. Permanent Metadata (Album / Release Year / Genre) check & fetch
        final existingMeta = await YoinDb.getTrackMetadata(track.path);
        if (existingMeta == null || !existingMeta.hasDetails) {
          if (await LyricsEngine.hasInternetConnection()) {
            networkUsed = true;
            await MetadataEnricher.fetchAndSave(track);
          } else {
            break;
          }
        }

        _sessionChecked.add(track.path);
        checked++;

        if (updatedCurrent && _onCurrentEnriched != null) {
          try {
            await _onCurrentEnriched!();
          } catch (_) {}
        }

        progress.value = YoinAutoSyncProgress(
          isSyncing: true,
          isOnline: true,
          syncedCovers: covers,
          syncedLyrics: lyrics,
          checkedTracks: checked,
          totalTracks: targets.length,
        );

        // Gentle pacing only when we actually hit the network
        if (networkUsed) {
          await Future<void>.delayed(const Duration(milliseconds: 650));
        } else if (checked % 15 == 0) {
          await Future<void>.delayed(const Duration(milliseconds: 16));
        }
      }
    } catch (_) {
    } finally {
      _running = false;
      progress.value = YoinAutoSyncProgress(
        isSyncing: false,
        isOnline: true,
        syncedCovers: covers,
        syncedLyrics: lyrics,
        checkedTracks: checked,
        totalTracks: targets.length,
      );
    }
  }

  List<YoinTrack> _buildPriorityList() {
    final seen = <String>{};
    final out = <YoinTrack>[];

    void add(YoinTrack? t) {
      if (t == null || t.isVideo) return;
      if (seen.add(t.path)) out.add(t);
    }

    add(_getCurrentTrack?.call());
    for (final t in (_getQueue?.call() ?? const <YoinTrack>[])) {
      add(t);
    }
    for (final t in _library) {
      add(t);
    }
    return out;
  }
}

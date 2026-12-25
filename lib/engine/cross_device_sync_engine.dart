import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:path/path.dart' as p;
import 'folder_scanner.dart';
import 'smart_playlist_engine.dart';
import 'sound_lab_store.dart';
import 'yoin_db.dart';

class SyncMergeSummary {
  const SyncMergeSummary({
    required this.favoritesMerged,
    required this.playlistsMerged,
    required this.statsMerged,
    required this.overridesMerged,
    required this.smartPlaylistsMerged,
  });

  final int favoritesMerged;
  final int playlistsMerged;
  final int statsMerged;
  final int overridesMerged;
  final int smartPlaylistsMerged;

  String get summaryText =>
      '$favoritesMerged favorites · $playlistsMerged playlists · $statsMerged track stats · $overridesMerged tags merged';
}

/// Zero-cloud PC <-> Android cross-device state sync over LAN Wi-Fi or JSON snapshot.
/// Syncs favorites, playlists, smart playlists, play counts, track overrides, and Sound Lab DSP.
class CrossDeviceSyncEngine {
  CrossDeviceSyncEngine._();
  static final CrossDeviceSyncEngine instance = CrossDeviceSyncEngine._();

  HttpServer? _server;
  String? _activePin;
  String? _activeUrl;

  bool get isHosting => _server != null;
  String? get hostUrl => _activeUrl;
  String? get hostPin => _activePin;

  static String _matchKey(String rawPath, String title) {
    final base = p.basenameWithoutExtension(rawPath).toLowerCase().trim();
    if (base.isNotEmpty) return base;
    return title.toLowerCase().trim();
  }

  Future<Map<String, dynamic>> buildSnapshot() async {
    final favorites = await YoinDb.getFavorites();
    final playlists = await YoinDb.getPlaylists();
    final stats = await YoinDb.getAllTrackStatsMap();
    final overrides = await YoinDb.getAllOverrides();
    final smartPlaylists = await SmartPlaylistEngine.loadCustom();
    final soundLab = await SoundLabStore.load();

    return {
      'schema': 'yoin_sync_v1',
      'exportedAt': DateTime.now().millisecondsSinceEpoch,
      'platform': Platform.operatingSystem,
      'favorites': favorites.map((t) => t.toJson()).toList(),
      'playlists': playlists
          .map((pl) => {
                'id': pl.id,
                'name': pl.name,
                'tracks': pl.tracks.map((t) => t.toJson()).toList(),
              })
          .toList(),
      'stats': stats.values.map((s) => s.toJson()).toList(),
      'overrides': overrides.values.map((o) => o.toJson()).toList(),
      'smartPlaylists': smartPlaylists.map((s) => s.toJson()).toList(),
      'soundLab': soundLab.toJson(),
    };
  }

  /// Conflict-free merge of a remote snapshot into the local library.
  /// Matches cross-OS paths by filename/title against [localLibrary] so Windows
  /// tracks map onto Android tracks automatically!
  Future<SyncMergeSummary> mergeSnapshot(
    Map<String, dynamic> snap, {
    required List<YoinTrack> localLibrary,
    bool importSoundLab = false,
  }) async {
    final localByKey = <String, YoinTrack>{};
    for (final t in localLibrary) {
      localByKey[_matchKey(t.path, t.title)] = t;
    }

    YoinTrack resolveTrack(YoinTrack remote) {
      return localByKey[_matchKey(remote.path, remote.title)] ?? remote;
    }

    // 1. Merge Favorites
    var favCount = 0;
    final existingFavs =
        (await YoinDb.getFavorites()).map((e) => e.path).toSet();
    final rawFavs = (snap['favorites'] as List?) ?? const [];
    for (final raw in rawFavs) {
      if (raw is! Map) continue;
      final remote = YoinTrack.fromJson(Map<String, dynamic>.from(raw));
      final local = resolveTrack(remote);
      if (!existingFavs.contains(local.path)) {
        await YoinDb.toggleFavorite(local);
        existingFavs.add(local.path);
        favCount++;
      }
    }

    // 2. Merge Playlists
    var plCount = 0;
    final existingPlaylists = await YoinDb.getPlaylists();
    final byPlName = {for (final pl in existingPlaylists) pl.name.toLowerCase(): pl};
    final rawPls = (snap['playlists'] as List?) ?? const [];
    for (final raw in rawPls) {
      if (raw is! Map) continue;
      final m = Map<String, dynamic>.from(raw);
      final name = (m['name'] as String?)?.trim() ?? '';
      if (name.isEmpty) continue;
      final remoteTracks = ((m['tracks'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => resolveTrack(YoinTrack.fromJson(Map<String, dynamic>.from(e))))
          .toList();
      final existing = byPlName[name.toLowerCase()];
      if (existing == null) {
        await YoinDb.savePlaylist(name, remoteTracks);
        plCount++;
      } else {
        final seen = existing.tracks.map((t) => t.path).toSet();
        final merged = [
          ...existing.tracks,
          for (final t in remoteTracks)
            if (seen.add(t.path)) t,
        ];
        if (merged.length > existing.tracks.length) {
          await YoinDb.savePlaylist(existing.name, merged, existingId: existing.id);
          plCount++;
        }
      }
    }

    // 3. Merge Play Stats (additive delta where remote has more plays/seconds)
    var statCount = 0;
    final localStats = await YoinDb.getAllTrackStatsMap();
    final rawStats = (snap['stats'] as List?) ?? const [];
    for (final raw in rawStats) {
      if (raw is! Map) continue;
      final st = TrackStat.fromJson(Map<String, dynamic>.from(raw));
      final localTrack = localByKey[_matchKey(st.path, st.title)];
      if (localTrack == null) continue;
      final existing = localStats[localTrack.path];
      final diffSecs = st.listenSeconds - (existing?.listenSeconds ?? 0);
      final needsPlay = st.playCount > (existing?.playCount ?? 0);
      if (diffSecs > 0 || needsPlay) {
        await YoinDb.recordListen(
          track: localTrack,
          addSeconds: diffSecs > 0 ? diffSecs : 0,
          incrementPlay: needsPlay,
        );
        statCount++;
      }
    }

    // 4. Merge Track Overrides
    var ovCount = 0;
    final ovBatch = <TrackOverride>[];
    final rawOvs = (snap['overrides'] as List?) ?? const [];
    for (final raw in rawOvs) {
      if (raw is! Map) continue;
      final ov = TrackOverride.fromJson(Map<String, dynamic>.from(raw));
      final localTrack = localByKey[_matchKey(ov.path, ov.customTitle ?? '')];
      if (localTrack == null) continue;
      ovBatch.add(TrackOverride(
        path: localTrack.path,
        customTitle: ov.customTitle,
        customArtist: ov.customArtist,
      ));
      ovCount++;
    }
    if (ovBatch.isNotEmpty) await YoinDb.saveOverridesBatch(ovBatch);

    // 5. Merge Custom Smart Playlists
    var spCount = 0;
    final rawSps = (snap['smartPlaylists'] as List?) ?? const [];
    for (final raw in rawSps) {
      if (raw is! Map) continue;
      final sp = SmartPlaylist.fromJson(Map<String, dynamic>.from(raw));
      await SmartPlaylistEngine.saveCustom(sp);
      spCount++;
    }

    if (importSoundLab && snap['soundLab'] is Map) {
      final cfg = SoundLabConfig.fromJson(
        Map<String, dynamic>.from(snap['soundLab'] as Map),
      );
      await SoundLabStore.save(cfg);
    }

    return SyncMergeSummary(
      favoritesMerged: favCount,
      playlistsMerged: plCount,
      statsMerged: statCount,
      overridesMerged: ovCount,
      smartPlaylistsMerged: spCount,
    );
  }

  /// Starts a local LAN Sync HTTP endpoint with a 6-digit pairing PIN.
  Future<({String url, String pin})> startHostServer({
    int port = 8765,
    required List<YoinTrack> Function() getLocalLibrary,
  }) async {
    await stopHostServer();
    final pin = (100000 + Random().nextInt(900000)).toString();
    final server = await HttpServer.bind(InternetAddress.anyIPv4, port);
    final ip = await _detectLocalIpv4() ?? '127.0.0.1';
    _server = server;
    _activePin = pin;
    _activeUrl = 'http://$ip:$port';

    server.listen((req) async {
      try {
        final reqPin = req.headers.value('x-yoin-pin') ??
            req.uri.queryParameters['pin'] ??
            '';
        if (reqPin != _activePin) {
          req.response.statusCode = HttpStatus.unauthorized;
          req.response.write('Invalid Yoin Sync PIN');
          await req.response.close();
          return;
        }

        if (req.method == 'GET' && req.uri.path == '/sync') {
          final snap = await buildSnapshot();
          req.response.headers.contentType = ContentType.json;
          req.response.write(jsonEncode(snap));
          await req.response.close();
          return;
        }

        if (req.method == 'POST' && req.uri.path == '/sync') {
          final body = await utf8.decoder.bind(req).join();
          final remote = jsonDecode(body) as Map<String, dynamic>;
          final summary = await mergeSnapshot(
            remote,
            localLibrary: getLocalLibrary(),
          );
          final updated = await buildSnapshot();
          req.response.headers.contentType = ContentType.json;
          req.response.write(jsonEncode({
            'merged': summary.summaryText,
            'snapshot': updated,
          }));
          await req.response.close();
          return;
        }

        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
      } catch (_) {
        try {
          req.response.statusCode = HttpStatus.internalServerError;
          await req.response.close();
        } catch (_) {}
      }
    });

    return (url: _activeUrl!, pin: pin);
  }

  Future<void> stopHostServer() async {
    try {
      await _server?.close(force: true);
    } catch (_) {}
    _server = null;
    _activePin = null;
    _activeUrl = null;
  }

  /// Two-way sync with a remote Yoin LAN host (pushes local state + pulls remote state).
  Future<SyncMergeSummary> syncWithHost({
    required String hostUrl,
    required String pin,
    required List<YoinTrack> localLibrary,
  }) async {
    final cleanUrl = hostUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$cleanUrl/sync');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final localSnap = await buildSnapshot();
      final req = await client.postUrl(uri);
      req.headers.set('x-yoin-pin', pin.trim());
      req.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      req.write(jsonEncode(localSnap));
      final resp = await req.close().timeout(const Duration(seconds: 15));
      final raw = await utf8.decoder.bind(resp).join();
      if (resp.statusCode != 200) {
        throw Exception('Sync rejected (${resp.statusCode}): $raw');
      }
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final remoteSnap = (decoded['snapshot'] is Map)
          ? Map<String, dynamic>.from(decoded['snapshot'] as Map)
          : decoded;
      return await mergeSnapshot(remoteSnap, localLibrary: localLibrary);
    } finally {
      client.close(force: true);
    }
  }

  static Future<String?> _detectLocalIpv4() async {
    try {
      final ifaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final iface in ifaces) {
        for (final addr in iface.addresses) {
          final ip = addr.address;
          if (ip.startsWith('192.168.') ||
              ip.startsWith('10.') ||
              ip.startsWith('172.')) {
            return ip;
          }
        }
      }
      if (ifaces.isNotEmpty && ifaces.first.addresses.isNotEmpty) {
        return ifaces.first.addresses.first.address;
      }
    } catch (_) {}
    return null;
  }
}

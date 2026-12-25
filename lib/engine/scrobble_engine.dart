import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'crash_diagnostics.dart';
import 'folder_scanner.dart';
import 'media_name_cleaner.dart';
import 'yoin_db.dart';

class ScrobbleConfig {
  const ScrobbleConfig({
    this.enabled = false,
    this.listenBrainzToken = '',
    this.lastFmApiKey = '',
    this.lastFmApiSecret = '',
    this.lastFmSessionKey = '',
  });

  final bool enabled;
  final String listenBrainzToken;
  final String lastFmApiKey;
  final String lastFmApiSecret;
  final String lastFmSessionKey;

  bool get hasListenBrainz => listenBrainzToken.trim().isNotEmpty;
  bool get hasLastFm =>
      lastFmApiKey.trim().isNotEmpty &&
      lastFmApiSecret.trim().isNotEmpty &&
      lastFmSessionKey.trim().isNotEmpty;

  ScrobbleConfig copyWith({
    bool? enabled,
    String? listenBrainzToken,
    String? lastFmApiKey,
    String? lastFmApiSecret,
    String? lastFmSessionKey,
  }) {
    return ScrobbleConfig(
      enabled: enabled ?? this.enabled,
      listenBrainzToken: listenBrainzToken ?? this.listenBrainzToken,
      lastFmApiKey: lastFmApiKey ?? this.lastFmApiKey,
      lastFmApiSecret: lastFmApiSecret ?? this.lastFmApiSecret,
      lastFmSessionKey: lastFmSessionKey ?? this.lastFmSessionKey,
    );
  }

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'listenBrainzToken': listenBrainzToken,
        'lastFmApiKey': lastFmApiKey,
        'lastFmApiSecret': lastFmApiSecret,
        'lastFmSessionKey': lastFmSessionKey,
      };

  factory ScrobbleConfig.fromJson(Map<String, dynamic> m) => ScrobbleConfig(
        enabled: (m['enabled'] as bool?) ?? false,
        listenBrainzToken: (m['listenBrainzToken'] as String?) ?? '',
        lastFmApiKey: (m['lastFmApiKey'] as String?) ?? '',
        lastFmApiSecret: (m['lastFmApiSecret'] as String?) ?? '',
        lastFmSessionKey: (m['lastFmSessionKey'] as String?) ?? '',
      );
}

class PendingScrobble {
  const PendingScrobble({
    required this.artist,
    required this.track,
    this.album,
    required this.timestampSec,
    this.durationSec,
  });

  final String artist;
  final String track;
  final String? album;
  final int timestampSec;
  final int? durationSec;

  Map<String, dynamic> toJson() => {
        'artist': artist,
        'track': track,
        if (album != null) 'album': album,
        'timestampSec': timestampSec,
        if (durationSec != null) 'durationSec': durationSec,
      };

  factory PendingScrobble.fromJson(Map<String, dynamic> m) => PendingScrobble(
        artist: (m['artist'] as String?) ?? 'Unknown Artist',
        track: (m['track'] as String?) ?? 'Unknown Track',
        album: m['album'] as String?,
        timestampSec: (m['timestampSec'] as num?)?.toInt() ?? 0,
        durationSec: (m['durationSec'] as num?)?.toInt(),
      );
}

/// Native ListenBrainz & Last.fm scrobbler with persistent offline retry queue.
class ScrobbleEngine {
  ScrobbleEngine._();
  static final ScrobbleEngine instance = ScrobbleEngine._();

  static const _prefCfg = 'yoin_scrobble_cfg_v1';
  static const _prefQueue = 'yoin_scrobble_queue_v1';

  ScrobbleConfig _config = const ScrobbleConfig();
  bool _loaded = false;
  bool _flushing = false;

  Future<ScrobbleConfig> loadConfig() async {
    if (_loaded) return _config;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefCfg);
      if (raw != null && raw.isNotEmpty) {
        _config = ScrobbleConfig.fromJson(
          jsonDecode(raw) as Map<String, dynamic>,
        );
      }
    } catch (_) {}
    return _config;
  }

  Future<void> saveConfig(ScrobbleConfig cfg) async {
    _config = cfg;
    _loaded = true;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefCfg, jsonEncode(cfg.toJson()));
  }

  Future<List<PendingScrobble>> getPendingQueue() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefQueue);
      if (raw == null || raw.isEmpty) return const [];
      final list = jsonDecode(raw) as List;
      return list
          .whereType<Map>()
          .map((e) => PendingScrobble.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> _savePendingQueue(List<PendingScrobble> items) async {
    final prefs = await SharedPreferences.getInstance();
    final capped = items.length > 500 ? items.sublist(items.length - 500) : items;
    await prefs.setString(
      _prefQueue,
      jsonEncode(capped.map((e) => e.toJson()).toList()),
    );
  }

  ({String artist, String title, String? album}) _resolveTrackFields(
    YoinTrack track,
    TrackOverride? ov,
  ) {
    final parsed = MediaNameCleaner.parse(track.title);
    final title = (ov?.customTitle != null && ov!.customTitle!.trim().isNotEmpty)
        ? ov.customTitle!.trim()
        : (track.artistOverride != null ? track.title : parsed.title);
    final artist =
        (ov?.customArtist != null && ov!.customArtist!.trim().isNotEmpty)
            ? ov.customArtist!.trim()
            : (track.artistOverride ?? parsed.artist ?? 'Unknown Artist');
    final album = track.albumOverride ??
        (track.isStream ? null : p.basename(track.folderPath));
    return (artist: artist, title: title, album: album);
  }

  Future<void> notifyNowPlaying(
    YoinTrack track, {
    TrackOverride? override,
    Duration? duration,
  }) async {
    final cfg = await loadConfig();
    if (!cfg.enabled || (!cfg.hasListenBrainz && !cfg.hasLastFm)) return;
    final info = _resolveTrackFields(track, override);
    final durSec =
        (duration != null && duration.inSeconds > 0) ? duration.inSeconds : null;

    if (cfg.hasListenBrainz) {
      await _postListenBrainz(
        token: cfg.listenBrainzToken.trim(),
        listenType: 'playing_now',
        payload: [
          {
            'track_metadata': {
              'artist_name': info.artist,
              'track_name': info.title,
              if (info.album != null) 'release_name': info.album,
            },
          },
        ],
      );
    }

    if (cfg.hasLastFm) {
      await _postLastFm(
        cfg: cfg,
        method: 'track.updateNowPlaying',
        params: {
          'artist': info.artist,
          'track': info.title,
          if (info.album != null) 'album': info.album!,
          if (durSec != null) 'duration': durSec.toString(),
        },
      );
    }
  }

  Future<void> submitScrobble(
    YoinTrack track, {
    TrackOverride? override,
    Duration? duration,
  }) async {
    final cfg = await loadConfig();
    if (!cfg.enabled || (!cfg.hasListenBrainz && !cfg.hasLastFm)) return;
    final info = _resolveTrackFields(track, override);
    final item = PendingScrobble(
      artist: info.artist,
      track: info.title,
      album: info.album,
      timestampSec: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      durationSec: (duration != null && duration.inSeconds > 0)
          ? duration.inSeconds
          : null,
    );

    final queue = List<PendingScrobble>.from(await getPendingQueue())..add(item);
    await _savePendingQueue(queue);
    await flushQueue();
  }

  /// Flushes all queued scrobbles; items that fail due to offline state stay queued.
  Future<int> flushQueue() async {
    if (_flushing) return 0;
    final cfg = await loadConfig();
    if (!cfg.enabled || (!cfg.hasListenBrainz && !cfg.hasLastFm)) return 0;

    _flushing = true;
    var sent = 0;
    try {
      final queue = await getPendingQueue();
      if (queue.isEmpty) return 0;

      final remaining = <PendingScrobble>[];
      for (final item in queue) {
        var ok = true;
        if (cfg.hasListenBrainz) {
          final lbOk = await _postListenBrainz(
            token: cfg.listenBrainzToken.trim(),
            listenType: 'single',
            payload: [
              {
                'listened_at': item.timestampSec,
                'track_metadata': {
                  'artist_name': item.artist,
                  'track_name': item.track,
                  if (item.album != null) 'release_name': item.album,
                },
              },
            ],
          );
          if (!lbOk) ok = false;
        }

        if (cfg.hasLastFm) {
          final lfmOk = await _postLastFm(
            cfg: cfg,
            method: 'track.scrobble',
            params: {
              'artist': item.artist,
              'track': item.track,
              'timestamp': item.timestampSec.toString(),
              if (item.album != null) 'album': item.album!,
              if (item.durationSec != null)
                'duration': item.durationSec.toString(),
            },
          );
          if (!lfmOk) ok = false;
        }

        if (ok) {
          sent++;
        } else {
          remaining.add(item);
        }
      }

      await _savePendingQueue(remaining);
    } catch (e) {
      await CrashDiagnostics.instance.log('SCROBBLE', 'Flush error: $e');
    } finally {
      _flushing = false;
    }
    return sent;
  }

  Future<bool> _postListenBrainz({
    required String token,
    required String listenType,
    required List<Map<String, dynamic>> payload,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client
          .postUrl(Uri.parse('https://api.listenbrainz.org/1/submit-listens'));
      req.headers.set(HttpHeaders.authorizationHeader, 'Token $token');
      req.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      req.write(jsonEncode({'listen_type': listenType, 'payload': payload}));
      final resp = await req.close().timeout(const Duration(seconds: 10));
      await resp.drain<void>();
      return resp.statusCode >= 200 && resp.statusCode < 300;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  Future<bool> _postLastFm({
    required ScrobbleConfig cfg,
    required String method,
    required Map<String, String> params,
  }) async {
    final all = <String, String>{
      ...params,
      'method': method,
      'api_key': cfg.lastFmApiKey.trim(),
      'sk': cfg.lastFmSessionKey.trim(),
    };
    final keys = all.keys.toList()..sort();
    final sigBuf = StringBuffer();
    for (final k in keys) {
      sigBuf.write(k);
      sigBuf.write(all[k]);
    }
    sigBuf.write(cfg.lastFmApiSecret.trim());
    all['api_sig'] = _md5Hex(sigBuf.toString());
    all['format'] = 'json';

    final body = all.entries
        .map((e) =>
            '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}')
        .join('&');

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req =
          await client.postUrl(Uri.parse('https://ws.audioscrobbler.com/2.0/'));
      req.headers.set(
        HttpHeaders.contentTypeHeader,
        'application/x-www-form-urlencoded; charset=utf-8',
      );
      req.write(body);
      final resp = await req.close().timeout(const Duration(seconds: 10));
      await resp.drain<void>();
      return resp.statusCode >= 200 && resp.statusCode < 300;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  /// Pure-Dart RFC 1321 MD5 for Last.fm API signing (zero external packages).
  static String _md5Hex(String input) {
    final msg = utf8.encode(input);
    final origBitLen = msg.length * 8;
    final padded = List<int>.from(msg)..add(0x80);
    while ((padded.length % 64) != 56) {
      padded.add(0);
    }
    final lenBytes = ByteData(8)..setUint64(0, origBitLen, Endian.little);
    padded.addAll(lenBytes.buffer.asUint8List());

    const s = <int>[
      7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22,
      5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20,
      4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23,
      6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21,
    ];
    const k = <int>[
      0xd76aa478, 0xe8c7b756, 0x242070db, 0xc1bdceee,
      0xf57c0faf, 0x4787c62a, 0xa8304613, 0xfd469501,
      0x698098d8, 0x8b44f7af, 0xffff5bb1, 0x895cd7be,
      0x6b901122, 0xfd987193, 0xa679438e, 0x49b40821,
      0xf61e2562, 0xc040b340, 0x265e5a51, 0xe9b6c7aa,
      0xd62f105d, 0x02441453, 0xd8a1e681, 0xe7d3fbc8,
      0x21e1cde6, 0xc33707d6, 0xf4d50d87, 0x455a14ed,
      0xa9e3e905, 0xfcefa3f8, 0x676f02d9, 0x8d2a4c8a,
      0xfffa3942, 0x8771f681, 0x6d9d6122, 0xfde5380c,
      0xa4beea44, 0x4bdecfa9, 0xf6bb4b60, 0xbebfbc70,
      0x289b7ec6, 0xeaa127fa, 0xd4ef3085, 0x04881d05,
      0xd9d4d039, 0xe6db99e5, 0x1fa27cf8, 0xc4ac5665,
      0xf4292244, 0x432aff97, 0xab9423a7, 0xfc93a039,
      0x655b59c3, 0x8f0ccc92, 0xffeff47d, 0x85845dd1,
      0x6fa87e4f, 0xfe2ce6e0, 0xa3014314, 0x4e0811a1,
      0xf7537e82, 0xbd3af235, 0x2ad7d2bb, 0xeb86d391,
    ];

    int a0 = 0x67452301;
    int b0 = 0xefcdab89;
    int c0 = 0x98badcfe;
    int d0 = 0x10325476;

    int rotl(int x, int c) => ((x << c) | ((x & 0xffffffff) >> (32 - c))) & 0xffffffff;

    final data = ByteData.sublistView(Uint8List.fromList(padded));
    for (var offset = 0; offset < padded.length; offset += 64) {
      final m = List<int>.generate(
        16,
        (j) => data.getUint32(offset + j * 4, Endian.little),
      );
      int a = a0, b = b0, c = c0, d = d0;
      for (var i = 0; i < 64; i++) {
        int f, g;
        if (i < 16) {
          f = (b & c) | ((~b & 0xffffffff) & d);
          g = i;
        } else if (i < 32) {
          f = (d & b) | ((~d & 0xffffffff) & c);
          g = (5 * i + 1) % 16;
        } else if (i < 48) {
          f = b ^ c ^ d;
          g = (3 * i + 5) % 16;
        } else {
          f = c ^ (b | (~d & 0xffffffff));
          g = (7 * i) % 16;
        }
        final sum = (a + f + k[i] + m[g]) & 0xffffffff;
        a = d;
        d = c;
        c = b;
        b = (b + rotl(sum, s[i])) & 0xffffffff;
      }
      a0 = (a0 + a) & 0xffffffff;
      b0 = (b0 + b) & 0xffffffff;
      c0 = (c0 + c) & 0xffffffff;
      d0 = (d0 + d) & 0xffffffff;
    }

    final out = ByteData(16)
      ..setUint32(0, a0, Endian.little)
      ..setUint32(4, b0, Endian.little)
      ..setUint32(8, c0, Endian.little)
      ..setUint32(12, d0, Endian.little);
    return out.buffer
        .asUint8List()
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
  }
}

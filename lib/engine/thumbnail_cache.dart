import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'artwork_extractor.dart';
import 'folder_scanner.dart';
import 'media_name_cleaner.dart';

class ThumbnailCache {
  static const _channel = MethodChannel('dev.yoin/media_thumb');
  static final ValueNotifier<int> cacheVersion = ValueNotifier<int>(0);

  static final Map<String, Uint8List?> _memCache = {};
  static final Map<String, Future<Uint8List?>> _inFlight = {};
  static final Queue<YoinTrack> _autoQueue = Queue<YoinTrack>();
  static final Set<String> _queuedPaths = {};
  static int _activeOnlineJobs = 0;
  static const int _maxOnlineJobs = 2;
  static Directory? _cacheDir;

  static Future<Directory> _getCacheDir() async {
    if (_cacheDir != null) return _cacheDir!;
    final tmp = await getTemporaryDirectory();
    final dir = Directory(p.join(tmp.path, 'yoin_thumbs'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    _cacheDir = dir;
    return dir;
  }

  static String _hashPath(String path) {
    final hash = path.codeUnits.fold<int>(
      5381,
      (acc, c) => ((acc << 5) + acc + c) & 0x7FFFFFFF,
    );
    return '$hash';
  }

  static String _keyFor(String path, int maxSize) =>
      '${_hashPath(path)}_$maxSize';

  static Future<Uint8List?> getThumbnail(
    YoinTrack track, {
    int maxSize = 240,
    bool autoFetchOnline = true,
  }) {
    final key = _keyFor(track.path, maxSize);
    if (_memCache.containsKey(key) && _memCache[key] != null) {
      return Future.value(_memCache[key]);
    }
    if (_inFlight.containsKey(key)) return _inFlight[key]!;

    final future = _loadOrExtract(track, maxSize, key, autoFetchOnline);
    _inFlight[key] = future;
    future.whenComplete(() => _inFlight.remove(key));
    return future;
  }

  static Future<Uint8List?> _loadOrExtract(
    YoinTrack track,
    int maxSize,
    String key,
    bool autoFetchOnline,
  ) async {
    try {
      final dir = await _getCacheDir();
      final hash = _hashPath(track.path);
      final onlineFile = File(p.join(dir.path, '${hash}_online.jpg'));
      final cacheFile = File(p.join(dir.path, '$key.jpg'));

      if (onlineFile.existsSync()) {
        final bytes = await onlineFile.readAsBytes();
        _storeMem(key, bytes);
        return bytes;
      }

      if (cacheFile.existsSync()) {
        final bytes = await cacheFile.readAsBytes();
        _storeMem(key, bytes);
        return bytes;
      }

      // Remote art URL for Spotify/Discover streamed tracks
      if (track.remoteArtUrl != null && track.remoteArtUrl!.isNotEmpty) {
        final downloaded = await _downloadUrl(track.remoteArtUrl!);
        if (downloaded != null) {
          await onlineFile.writeAsBytes(downloaded, flush: false);
          _storeOnlineEverywhere(track.path, downloaded);
          return downloaded;
        }
      }

      if (track.isStream) {
        if (autoFetchOnline) _enqueueAutoFetch(track);
        return null;
      }

      Uint8List? bytes;

      if (Platform.isAndroid) {
        try {
          bytes = await _channel.invokeMethod<Uint8List>('extract', {
            'path': track.path,
            'isVideo': track.isVideo,
            'maxSize': maxSize,
          });
        } catch (_) {}
      }

      bytes ??= await ArtworkExtractor.extract(track);

      if (bytes == null && track.coverPath != null) {
        final f = File(track.coverPath!);
        if (f.existsSync()) bytes = await f.readAsBytes();
      }

      if (bytes != null && bytes.isNotEmpty) {
        await cacheFile.writeAsBytes(bytes, flush: false);
        _storeMem(key, bytes);
        return bytes;
      }

      _storeMem(key, null);

      if (autoFetchOnline && !track.isVideo) {
        final missFile = File(p.join(dir.path, '$hash.miss'));
        if (!missFile.existsSync()) {
          _enqueueAutoFetch(track);
        }
      }
      return null;
    } catch (_) {
      _storeMem(key, null);
      return null;
    }
  }

  static Future<Uint8List?> _downloadUrl(String url) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final req = await client.getUrl(Uri.parse(url));
      final res = await req.close().timeout(const Duration(seconds: 7));
      if (res.statusCode != 200) return null;
      final chunks = <int>[];
      await for (final c in res) {
        chunks.addAll(c);
      }
      final bytes = Uint8List.fromList(chunks);
      return bytes.length >= 512 ? bytes : null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static void _enqueueAutoFetch(YoinTrack track) {
    if (_queuedPaths.contains(track.path)) return;
    _queuedPaths.add(track.path);
    _autoQueue.add(track);
    _pumpQueue();
  }

  static void _pumpQueue() {
    while (_activeOnlineJobs < _maxOnlineJobs && _autoQueue.isNotEmpty) {
      final track = _autoQueue.removeFirst();
      _activeOnlineJobs++;
      fetchOnlineCover(track).whenComplete(() {
        _activeOnlineJobs--;
        _queuedPaths.remove(track.path);
        _pumpQueue();
      });
    }
  }

  static Future<Uint8List?> fetchOnlineCover(
    YoinTrack track, {
    bool forceRetry = false,
  }) async {
    final dir = await _getCacheDir();
    final hash = _hashPath(track.path);
    final onlineFile = File(p.join(dir.path, '${hash}_online.jpg'));
    final missFile = File(p.join(dir.path, '$hash.miss'));

    if (!forceRetry && onlineFile.existsSync()) {
      final existing = await onlineFile.readAsBytes();
      _storeOnlineEverywhere(track.path, existing);
      return existing;
    }
    if (!forceRetry && missFile.existsSync()) return null;

    if (track.remoteArtUrl != null && track.remoteArtUrl!.isNotEmpty) {
      final direct = await _downloadUrl(track.remoteArtUrl!);
      if (direct != null) {
        await onlineFile.writeAsBytes(direct, flush: true);
        _storeOnlineEverywhere(track.path, direct);
        cacheVersion.value++;
        return direct;
      }
    }

    final parsed = MediaNameCleaner.parse(
      track.artistOverride != null
          ? '${track.artistOverride} - ${track.title}'
          : track.title,
    );
    if (parsed.searchQuery.length < 2) return null;

    final queries = <String>[
      parsed.searchQuery,
      if (parsed.artist != null && parsed.title != parsed.searchQuery)
        parsed.title,
    ];

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      String? artUrl;
      for (final q in queries) {
        artUrl ??= await _searchItunesArt(client, q);
        artUrl ??= await _searchDeezerArt(client, q);
        if (artUrl != null) break;
      }

      if (artUrl == null) {
        try {
          await missFile.writeAsString('0');
        } catch (_) {}
        return null;
      }

      final bytes = await _downloadUrl(artUrl);
      if (bytes == null) return null;

      if (missFile.existsSync()) {
        try {
          missFile.deleteSync();
        } catch (_) {}
      }
      await onlineFile.writeAsBytes(bytes, flush: true);
      _storeOnlineEverywhere(track.path, bytes);
      cacheVersion.value++;
      return bytes;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static Future<String?> _searchItunesArt(HttpClient client, String q) async {
    try {
      final uri = Uri.https('itunes.apple.com', '/search', {
        'term': q,
        'entity': 'song',
        'limit': '3',
      });
      final req = await client.getUrl(uri);
      final res = await req.close().timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return null;
      final body = await res.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      final results = (decoded is Map) ? decoded['results'] : null;
      if (results is! List || results.isEmpty) return null;
      for (final item in results) {
        if (item is Map && item['artworkUrl100'] is String) {
          return (item['artworkUrl100'] as String)
              .replaceAll('100x100bb', '600x600bb');
        }
      }
    } catch (_) {}
    return null;
  }

  static Future<String?> _searchDeezerArt(HttpClient client, String q) async {
    try {
      final uri = Uri.https('api.deezer.com', '/search', {
        'q': q,
        'limit': '3',
      });
      final req = await client.getUrl(uri);
      final res = await req.close().timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return null;
      final body = await res.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      final data = (decoded is Map) ? decoded['data'] : null;
      if (data is! List || data.isEmpty) return null;
      for (final item in data) {
        final album = (item is Map) ? item['album'] : null;
        if (album is Map) {
          final url = (album['cover_xl'] ?? album['cover_big']) as String?;
          if (url != null && url.isNotEmpty) return url;
        }
      }
    } catch (_) {}
    return null;
  }

  static void _storeOnlineEverywhere(String path, Uint8List bytes) {
    _storeMem(_keyFor(path, 220), bytes);
    _storeMem(_keyFor(path, 240), bytes);
    _storeMem(_keyFor(path, 600), bytes);
  }

  static void _storeMem(String key, Uint8List? bytes) {
    if (_memCache.length > 220) {
      _memCache.remove(_memCache.keys.first);
    }
    _memCache[key] = bytes;
  }

  static Future<Uint8List?> saveCustomCoverFromUrl(
    String trackPath,
    String imageUrl,
  ) async {
    final bytes = await _downloadUrl(imageUrl.trim());
    if (bytes == null) return null;
    final dir = await _getCacheDir();
    final hash = _hashPath(trackPath);
    final onlineFile = File(p.join(dir.path, '${hash}_online.jpg'));
    await onlineFile.writeAsBytes(bytes, flush: true);
    _storeOnlineEverywhere(trackPath, bytes);
    cacheVersion.value++;
    return bytes;
  }
}
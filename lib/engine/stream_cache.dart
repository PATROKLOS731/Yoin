import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class StreamCache {
  static Directory? _dir;
  static final Set<String> _downloading = {};

  static Future<Directory> _getDir() async {
    if (_dir != null) return _dir!;
    final support = await getApplicationSupportDirectory();
    final d = Directory(p.join(support.path, 'yoin_stream_cache'));
    if (!d.existsSync()) d.createSync(recursive: true);
    _dir = d;
    return d;
  }

  static String _hash(String key) {
    final h = key.codeUnits.fold<int>(
      5381,
      (acc, c) => ((acc << 5) + acc + c) & 0x7FFFFFFF,
    );
    return '$h';
  }

  static Future<String?> getCachedPath(String virtualTrackPath) async {
    final d = await _getDir();
    final f = File(p.join(d.path, '${_hash(virtualTrackPath)}.m4a'));
    if (f.existsSync() && f.lengthSync() > 8192) {
      return f.path;
    }
    return null;
  }

  static Future<bool> isCached(String virtualTrackPath) async =>
      (await getCachedPath(virtualTrackPath)) != null;

  static Future<String?> cacheInBackground(
    String virtualTrackPath,
    String streamUrl,
  ) async {
    if (streamUrl.contains('.m3u8') || streamUrl.contains('manifest.googlevideo.com')) return null;
    final existing = await getCachedPath(virtualTrackPath);
    if (existing != null) return existing;
    if (_downloading.contains(virtualTrackPath)) return null;
    _downloading.add(virtualTrackPath);

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final d = await _getDir();
      final finalFile = File(p.join(d.path, '${_hash(virtualTrackPath)}.m4a'));
      final tmpFile = File('${finalFile.path}.part');

      final req = await client.getUrl(Uri.parse(streamUrl));
      req.headers.set('User-Agent', 'Mozilla/5.0');
      final res = await req.close().timeout(const Duration(seconds: 15));
      if (res.statusCode != 200 && res.statusCode != 206) return null;

      final sink = tmpFile.openWrite();
      var totalBytes = 0;
      try {
        await for (final chunk in res) {
          sink.add(chunk);
          totalBytes += chunk.length;
          // Guardrail: skip caching streams > 35MB
          if (totalBytes > 35 * 1024 * 1024) {
            await sink.close();
            if (tmpFile.existsSync()) tmpFile.deleteSync();
            return null;
          }
        }
        await sink.flush();
      } finally {
        await sink.close();
      }

      if (totalBytes > 8192) {
        if (finalFile.existsSync()) finalFile.deleteSync();
        await tmpFile.rename(finalFile.path);
        return finalFile.path;
      }
      if (tmpFile.existsSync()) tmpFile.deleteSync();
      return null;
    } catch (_) {
      return null;
    } finally {
      _downloading.remove(virtualTrackPath);
      client.close(force: true);
    }
  }
}
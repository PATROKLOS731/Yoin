import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'folder_scanner.dart';

class ArtworkExtractor {
  static final Map<String, Uint8List?> _cache = {};

  static Future<Uint8List?> extract(YoinTrack track) async {
    if (_cache.containsKey(track.path)) return _cache[track.path];

    final bytes = await Isolate.run(
      () => _extractSync(track.path, track.coverPath, track.extension),
    );
    if (_cache.length > 40) _cache.remove(_cache.keys.first);
    _cache[track.path] = bytes;
    return bytes;
  }

  static Uint8List? _extractSync(String filePath, String? coverPath, String ext) {
    // 1. Try embedded artwork inside audio file first
    final embedded = _extractEmbedded(filePath, ext.toLowerCase());
    if (embedded != null && embedded.length > 256) return embedded;

    // 2. Fall back to folder cover.jpg / folder.png
    if (coverPath != null) {
      try {
        final f = File(coverPath);
        if (f.existsSync()) return f.readAsBytesSync();
      } catch (_) {}
    }
    return null;
  }

  static Uint8List? _extractEmbedded(String path, String ext) {
    RandomAccessFile? raf;
    try {
      final file = File(path);
      if (!file.existsSync()) return null;
      final fileLen = file.lengthSync();
      final readLen = fileLen < 768 * 1024 ? fileLen : 768 * 1024;
      raf = file.openSync();
      final data = raf.readSync(readLen);

      if (ext == 'mp3' || _matchesAscii(data, 0, 'ID3')) {
        return _fromId3(data);
      }
      if (ext == 'flac' || _matchesAscii(data, 0, 'fLaC')) {
        return _fromFlac(data);
      }
      if (ext == 'm4a' || ext == 'mp4' || ext == 'alac') {
        return _fromMp4(data);
      }
    } catch (_) {
      return null;
    } finally {
      raf?.closeSync();
    }
    return null;
  }

  static Uint8List? _fromId3(Uint8List d) {
    if (d.length < 10 || !_matchesAscii(d, 0, 'ID3')) return null;
    final ver = d[3];
    final tagSize = _syncsafe(d, 6) + 10;
    final limit = tagSize < d.length ? tagSize : d.length;
    var offset = 10;

    while (offset + 10 < limit) {
      if (d[offset] == 0) break;
      final isApic = _matchesAscii(d, offset, 'APIC');
      final frameSize = ver == 4 ? _syncsafe(d, offset + 4) : _be32(d, offset + 4);
      if (frameSize <= 0 || offset + 10 + frameSize > d.length) break;
      if (isApic) {
        final start = offset + 10;
        final end = start + frameSize;
        final imgStart = _findImageMagic(d, start, end);
        if (imgStart != -1) return Uint8List.sublistView(d, imgStart, end);
      }
      offset += 10 + frameSize;
    }
    return null;
  }

  static Uint8List? _fromFlac(Uint8List d) {
    if (d.length < 8 || !_matchesAscii(d, 0, 'fLaC')) return null;
    var offset = 4;
    while (offset + 4 < d.length) {
      final header = d[offset];
      final isLast = (header & 0x80) != 0;
      final blockType = header & 0x7F;
      final len = (d[offset + 1] << 16) | (d[offset + 2] << 8) | d[offset + 3];
      final start = offset + 4;
      final end = start + len;
      if (end > d.length) break;
      if (blockType == 6) {
        final imgStart = _findImageMagic(d, start, end);
        if (imgStart != -1) return Uint8List.sublistView(d, imgStart, end);
      }
      offset = end;
      if (isLast) break;
    }
    return null;
  }

  static Uint8List? _fromMp4(Uint8List d) {
    for (var i = 0; i + 16 < d.length; i++) {
      if (d[i] == 0x63 && d[i + 1] == 0x6F && d[i + 2] == 0x76 && d[i + 3] == 0x72) {
        // Found 'covr' atom -> look for 'data' sub-atom right after
        final searchEnd = (i + 32) < d.length ? (i + 32) : d.length;
        for (var j = i + 4; j + 12 < searchEnd; j++) {
          if (_matchesAscii(d, j, 'data')) {
            final atomSize = _be32(d, j - 4);
            final dataStart = j + 12;
            final dataEnd = (j - 4) + atomSize;
            if (dataStart < dataEnd && dataEnd <= d.length) {
              final imgStart = _findImageMagic(d, dataStart, dataEnd);
              if (imgStart != -1) return Uint8List.sublistView(d, imgStart, dataEnd);
            }
          }
        }
      }
    }
    return null;
  }

  static int _findImageMagic(Uint8List d, int start, int end) {
    final limit = (start + 128) < end ? (start + 128) : end;
    for (var i = start; i + 4 < limit; i++) {
      // JPEG: FF D8 FF
      if (d[i] == 0xFF && d[i + 1] == 0xD8 && d[i + 2] == 0xFF) return i;
      // PNG: 89 50 4E 47
      if (d[i] == 0x89 && d[i + 1] == 0x50 && d[i + 2] == 0x4E && d[i + 3] == 0x47) {
        return i;
      }
    }
    return -1;
  }

  static bool _matchesAscii(Uint8List d, int o, String s) {
    if (o + s.length > d.length) return false;
    for (var i = 0; i < s.length; i++) {
      if (d[o + i] != s.codeUnitAt(i)) return false;
    }
    return true;
  }

  static int _syncsafe(Uint8List d, int o) =>
      ((d[o] & 0x7F) << 21) |
      ((d[o + 1] & 0x7F) << 14) |
      ((d[o + 2] & 0x7F) << 7) |
      (d[o + 3] & 0x7F);

  static int _be32(Uint8List d, int o) =>
      (d[o] << 24) | (d[o + 1] << 16) | (d[o + 2] << 8) | d[o + 3];
}
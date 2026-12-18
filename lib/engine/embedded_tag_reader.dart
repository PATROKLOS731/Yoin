import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

class EmbeddedAudioTags {
  const EmbeddedAudioTags({
    this.title,
    this.artist,
    this.albumArtist,
    this.album,
  });

  static const empty = EmbeddedAudioTags();

  final String? title;
  final String? artist;
  final String? albumArtist;
  final String? album;

  String? get bestArtist =>
      (artist != null && artist!.isNotEmpty) ? artist : albumArtist;

  bool get hasAny =>
      (title != null && title!.isNotEmpty) ||
      (bestArtist != null && bestArtist!.isNotEmpty) ||
      (album != null && album!.isNotEmpty);
}

/// Fast, zero-dependency binary metadata & artwork reader for local audio files.
/// Uses RandomAccessFile seeking to skip audio payloads & oversized blocks.
class EmbeddedTagReader {
  static final Map<String, EmbeddedAudioTags> _cache = {};
  static final Set<String> _noArtworkPaths = {};
  static const int _maxCacheEntries = 4000;
  static const int _maxArtworkBytes = 8 * 1024 * 1024; // 8 MB safety cap

  static final _junkExact = <String>{
    'unknown',
    'unknown artist',
    'unknown album',
    '<unknown>',
    'various',
    'various artists',
    'none',
    'n/a',
    'na',
    'null',
    'undefined',
    'track',
    'audio',
  };

  static final _pureDomainRe = RegExp(
    r'^(?:https?://)?(?:www\.)?[a-z0-9\-_]+\.(?:com|in|net|org|co|cc|me|xyz|info|pk|mobi)(?:/.*)?$',
    caseSensitive: false,
  );

  static final _trailingDomainSpamRe = RegExp(
    r'\s*[-–—|•(]*\s*(?:https?://)?(?:www\.)?[a-z0-9\-_]+\.(?:com|in|net|org|cc|xyz|info|pk|mobi)\s*\)?$',
    caseSensitive: false,
  );

  static void clearCache() {
    _cache.clear();
    _noArtworkPaths.clear();
  }

  /// Extracts embedded cover artwork off the UI thread (JPEG/PNG/WebP/GIF).
  static Future<Uint8List?> readArtwork(String filePath) async {
    if (filePath.isEmpty ||
        filePath.startsWith('yoin_stream://') ||
        _noArtworkPaths.contains(filePath)) {
      return null;
    }
    final bytes = await Isolate.run(() => readArtworkSync(filePath));
    if (bytes == null) {
      if (_noArtworkPaths.length >= _maxCacheEntries) {
        _noArtworkPaths.remove(_noArtworkPaths.first);
      }
      _noArtworkPaths.add(filePath);
    }
    return bytes;
  }

  /// Synchronous embedded artwork extractor (APIC/PIC, MP4 covr, FLAC PICTURE, OGG).
  static Uint8List? readArtworkSync(String filePath) {
    if (filePath.isEmpty || filePath.startsWith('yoin_stream://')) {
      return null;
    }

    RandomAccessFile? raf;
    try {
      final file = File(filePath);
      if (!file.existsSync()) return null;
      final fileLen = file.lengthSync();
      if (fileLen < 32) return null;

      raf = file.openSync(mode: FileMode.read);
      final head = raf.readSync(12);
      if (head.length < 12) return null;

      if (head[0] == 0x49 && head[1] == 0x44 && head[2] == 0x33) {
        return _readId3v2Artwork(raf, fileLen, head);
      } else if (head[4] == 0x66 &&
          head[5] == 0x74 &&
          head[6] == 0x79 &&
          head[7] == 0x70) {
        return _readMp4Artwork(raf, fileLen);
      } else if (head[0] == 0x66 &&
          head[1] == 0x4C &&
          head[2] == 0x61 &&
          head[3] == 0x43) {
        return _readFlacArtwork(raf, fileLen);
      } else if (head[0] == 0x4F &&
          head[1] == 0x67 &&
          head[2] == 0x67 &&
          head[3] == 0x53) {
        return _readOggArtwork(raf, fileLen);
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      try {
        raf?.closeSync();
      } catch (_) {}
    }
  }

  static EmbeddedAudioTags readSync(String filePath) {
    if (filePath.isEmpty || filePath.startsWith('yoin_stream://')) {
      return EmbeddedAudioTags.empty;
    }
    final cached = _cache[filePath];
    if (cached != null) return cached;

    EmbeddedAudioTags result = EmbeddedAudioTags.empty;
    RandomAccessFile? raf;
    try {
      final file = File(filePath);
      if (!file.existsSync()) return EmbeddedAudioTags.empty;
      final fileLen = file.lengthSync();
      if (fileLen < 16) return EmbeddedAudioTags.empty;

      raf = file.openSync(mode: FileMode.read);
      final head = raf.readSync(12);
      if (head.length < 12) return EmbeddedAudioTags.empty;

      if (head[0] == 0x49 && head[1] == 0x44 && head[2] == 0x33) {
        // 'ID3' (MP3 / ID3v2)
        result = _readId3v2(raf, fileLen, head);
        if (result.bestArtist == null && result.title == null) {
          result = _readId3v1(raf, fileLen);
        }
      } else if (head[4] == 0x66 &&
          head[5] == 0x74 &&
          head[6] == 0x79 &&
          head[7] == 0x70) {
        // 'ftyp' (M4A / MP4 / ALAC)
        result = _readMp4(raf, fileLen);
      } else if (head[0] == 0x66 &&
          head[1] == 0x4C &&
          head[2] == 0x61 &&
          head[3] == 0x43) {
        // 'fLaC'
        result = _readFlac(raf, fileLen);
      } else if (head[0] == 0x4F &&
          head[1] == 0x67 &&
          head[2] == 0x67 &&
          head[3] == 0x53) {
        // 'OggS' (Opus / Ogg Vorbis)
        result = _readOgg(raf, fileLen);
      } else if (filePath.toLowerCase().endsWith('.mp3')) {
        result = _readId3v1(raf, fileLen);
      }
    } catch (_) {
      result = EmbeddedAudioTags.empty;
    } finally {
      try {
        raf?.closeSync();
      } catch (_) {}
    }

    if (_cache.length >= _maxCacheEntries) {
      _cache.remove(_cache.keys.first);
    }
    _cache[filePath] = result;
    return result;
  }

  // ---------------------------------------------------------------------------
  // MP3: ID3v2.2 / ID3v2.3 / ID3v2.4 (TEXT TAGS + APIC/PIC ARTWORK)
  // ---------------------------------------------------------------------------
  static int _skipId3ExtendedHeader(
    RandomAccessFile raf,
    int major,
    int flags,
    int tagEnd,
  ) {
    var pos = 10;
    if ((flags & 0x40) != 0 && pos + 4 <= tagEnd) {
      raf.setPositionSync(pos);
      final ext = raf.readSync(4);
      if (ext.length == 4) {
        final extSize = major == 4 ? _synchsafe32(ext, 0) : _uint32BE(ext, 0);
        if (extSize > 0) {
          pos += major == 4 ? extSize : (4 + extSize);
        }
      }
    }
    return pos;
  }

  static EmbeddedAudioTags _readId3v2(
    RandomAccessFile raf,
    int fileLen,
    Uint8List head,
  ) {
    final major = head[3];
    if (major < 2 || major > 4) return EmbeddedAudioTags.empty;
    final flags = head[5];
    final tagSize = _synchsafe32(head, 6);
    final tagEnd = (10 + tagSize).clamp(10, fileLen);
    var pos = _skipId3ExtendedHeader(raf, major, flags, tagEnd);

    String? title;
    String? artist;
    String? albumArtist;
    String? album;

    final hdrLen = major == 2 ? 6 : 10;

    while (pos + hdrLen <= tagEnd) {
      raf.setPositionSync(pos);
      final fh = raf.readSync(hdrLen);
      if (fh.length < hdrLen) break;
      if (fh[0] == 0) break; // Padding

      String frameId;
      int frameSize;
      if (major == 2) {
        frameId = String.fromCharCodes(fh.sublist(0, 3));
        frameSize = (fh[3] << 16) | (fh[4] << 8) | fh[5];
      } else {
        frameId = String.fromCharCodes(fh.sublist(0, 4));
        frameSize = major == 4 ? _synchsafe32(fh, 4) : _uint32BE(fh, 4);
      }

      if (frameSize <= 0) break;
      final dataStart = pos + hdrLen;
      final dataEnd = dataStart + frameSize;
      if (dataEnd > tagEnd) break;

      final wanted = frameId == 'TPE1' ||
          frameId == 'TPE2' ||
          frameId == 'TIT2' ||
          frameId == 'TALB' ||
          frameId == 'TP1' ||
          frameId == 'TP2' ||
          frameId == 'TT2' ||
          frameId == 'TAL';

      if (wanted && frameSize <= 4096) {
        raf.setPositionSync(dataStart);
        final payload = raf.readSync(frameSize);
        final text = _sanitizeTag(_decodeId3Text(payload));
        if (text != null) {
          switch (frameId) {
            case 'TPE1' || 'TP1':
              artist ??= text;
            case 'TPE2' || 'TP2':
              albumArtist ??= text;
            case 'TIT2' || 'TT2':
              title ??= text;
            case 'TALB' || 'TAL':
              album ??= text;
          }
        }
      }

      pos = dataEnd;
      if (title != null && artist != null && album != null) break;
    }

    return EmbeddedAudioTags(
      title: title,
      artist: artist,
      albumArtist: albumArtist,
      album: album,
    );
  }

  static Uint8List? _readId3v2Artwork(
    RandomAccessFile raf,
    int fileLen,
    Uint8List head,
  ) {
    final major = head[3];
    if (major < 2 || major > 4) return null;
    final tagFlags = head[5];
    final tagUnsync = (tagFlags & 0x80) != 0;
    final tagSize = _synchsafe32(head, 6);
    final tagEnd = (10 + tagSize).clamp(10, fileLen);
    var pos = _skipId3ExtendedHeader(raf, major, tagFlags, tagEnd);
    final hdrLen = major == 2 ? 6 : 10;

    Uint8List? fallbackArt;

    while (pos + hdrLen <= tagEnd) {
      raf.setPositionSync(pos);
      final fh = raf.readSync(hdrLen);
      if (fh.length < hdrLen || fh[0] == 0) break;

      String frameId;
      int frameSize;
      var frameFormatFlags = 0;

      if (major == 2) {
        frameId = String.fromCharCodes(fh.sublist(0, 3));
        frameSize = (fh[3] << 16) | (fh[4] << 8) | fh[5];
      } else {
        frameId = String.fromCharCodes(fh.sublist(0, 4));
        frameFormatFlags = fh[9];
        frameSize = major == 4 ? _synchsafe32(fh, 4) : _uint32BE(fh, 4);
        // Handle non-standard ID3v2.4 taggers that write raw 32-bit frame sizes
        if (major == 4 &&
            ((fh[4] | fh[5] | fh[6] | fh[7]) & 0x80) != 0) {
          frameSize = _uint32BE(fh, 4);
        }
      }

      if (frameSize <= 0) break;
      final dataStart = pos + hdrLen;
      final dataEnd = dataStart + frameSize;
      if (dataEnd > tagEnd) break;

      final isPicFrame = (major == 2 && frameId == 'PIC') ||
          (major >= 3 && frameId == 'APIC');

      if (isPicFrame && frameSize > 16 && frameSize <= _maxArtworkBytes) {
        raf.setPositionSync(dataStart);
        var payload = raf.readSync(frameSize);

        // ID3v2.4 Data Length Indicator (bit 0) & Frame Unsync (bit 1)
        var offset = 0;
        if (major == 4 && (frameFormatFlags & 0x01) != 0 && payload.length > 4) {
          offset += 4;
        }
        if (offset > 0) {
          payload = payload.sublist(offset);
        }
        final frameUnsync =
            (major == 4 && (frameFormatFlags & 0x02) != 0) || tagUnsync;
        if (frameUnsync) {
          payload = _deUnsync(payload);
        }

        final parsed = major == 2
            ? _parseId3v22Pic(payload)
            : _parseId3v2Apic(payload);
        if (parsed != null) {
          if (parsed.$1 == 3) return parsed.$2; // 3 = Front Cover
          fallbackArt ??= parsed.$2;
        }
      }

      pos = dataEnd;
    }

    return fallbackArt;
  }

  static (int, Uint8List)? _parseId3v2Apic(Uint8List payload) {
    if (payload.length < 16) return null;
    final enc = payload[0];
    var i = 1;
    // Skip null-terminated MIME string
    while (i < payload.length && payload[i] != 0) {
      i++;
    }
    i++; // consume NUL
    if (i >= payload.length) return null;

    final picType = payload[i];
    i++; // consume picture type

    // Skip null-terminated description
    if (enc == 1 || enc == 2) {
      while (i + 1 < payload.length) {
        if (payload[i] == 0 && payload[i + 1] == 0) {
          i += 2;
          break;
        }
        i += 2;
      }
    } else {
      while (i < payload.length && payload[i] != 0) {
        i++;
      }
      if (i < payload.length) i++;
    }

    if (i >= payload.length) return null;
    final img = _trimToImageMagic(payload, i);
    if (img == null) return null;
    return (picType, img);
  }

  static (int, Uint8List)? _parseId3v22Pic(Uint8List payload) {
    if (payload.length < 12) return null;
    final enc = payload[0];
    // Bytes 1..3 = 3-char image format (JPG/PNG), byte 4 = picType
    final picType = payload[4];
    var i = 5;
    if (enc == 1 || enc == 2) {
      while (i + 1 < payload.length) {
        if (payload[i] == 0 && payload[i + 1] == 0) {
          i += 2;
          break;
        }
        i += 2;
      }
    } else {
      while (i < payload.length && payload[i] != 0) {
        i++;
      }
      if (i < payload.length) i++;
    }
    if (i >= payload.length) return null;
    final img = _trimToImageMagic(payload, i);
    if (img == null) return null;
    return (picType, img);
  }

  static Uint8List _deUnsync(Uint8List data) {
    final out = BytesBuilder(copy: false);
    for (var i = 0; i < data.length; i++) {
      out.addByte(data[i]);
      if (data[i] == 0xFF && i + 1 < data.length && data[i + 1] == 0x00) {
        i++; // skip inserted 0x00
      }
    }
    return out.takeBytes();
  }

  static EmbeddedAudioTags _readId3v1(RandomAccessFile raf, int fileLen) {
    if (fileLen < 128) return EmbeddedAudioTags.empty;
    raf.setPositionSync(fileLen - 128);
    final tail = raf.readSync(128);
    if (tail.length < 128) return EmbeddedAudioTags.empty;
    if (tail[0] != 0x54 || tail[1] != 0x41 || tail[2] != 0x47) {
      return EmbeddedAudioTags.empty; // Not 'TAG'
    }
    String? readField(int start, int end) {
      final raw = latin1.decode(tail.sublist(start, end), allowInvalid: true);
      return _sanitizeTag(raw.replaceAll('\x00', '').trim());
    }

    return EmbeddedAudioTags(
      title: readField(3, 33),
      artist: readField(33, 63),
      album: readField(63, 93),
    );
  }

  static String? _decodeId3Text(Uint8List payload) {
    if (payload.length < 2) return null;
    final enc = payload[0];
    final body = payload.sublist(1);
    String raw;
    switch (enc) {
      case 0: // ISO-8859-1
        raw = latin1.decode(body, allowInvalid: true);
      case 1: // UTF-16 with BOM
        raw = _decodeUtf16(body);
      case 2: // UTF-16BE without BOM
        raw = _decodeUtf16(body, forceBigEndian: true);
      case 3: // UTF-8
        raw = utf8.decode(body, allowMalformed: true);
      default:
        raw = utf8.decode(body, allowMalformed: true);
    }

    final parts = raw
        .split('\x00')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    if (parts.isEmpty) return null;
    return parts.join(', ');
  }

  static String _decodeUtf16(Uint8List bytes, {bool forceBigEndian = false}) {
    if (bytes.length < 2) return '';
    var offset = 0;
    var bigEndian = forceBigEndian;
    if (!forceBigEndian) {
      if (bytes[0] == 0xFE && bytes[1] == 0xFF) {
        bigEndian = true;
        offset = 2;
      } else if (bytes[0] == 0xFF && bytes[1] == 0xFE) {
        bigEndian = false;
        offset = 2;
      }
    }
    final units = <int>[];
    for (var i = offset; i + 1 < bytes.length; i += 2) {
      final cu = bigEndian
          ? ((bytes[i] << 8) | bytes[i + 1])
          : (bytes[i] | (bytes[i + 1] << 8));
      units.add(cu);
    }
    return String.fromCharCodes(units);
  }

  // ---------------------------------------------------------------------------
  // M4A / MP4 / ALAC: Walks top-level atoms (supports moov at start OR end!)
  // ---------------------------------------------------------------------------
  static EmbeddedAudioTags _readMp4(RandomAccessFile raf, int fileLen) {
    final found = <String, String>{};
    _scanMp4Container(raf, 0, fileLen, depth: 0, out: found);
    return EmbeddedAudioTags(
      title: _sanitizeTag(found['title']),
      artist: _sanitizeTag(found['artist']),
      albumArtist: _sanitizeTag(found['albumArtist']),
      album: _sanitizeTag(found['album']),
    );
  }

  static Uint8List? _readMp4Artwork(RandomAccessFile raf, int fileLen) {
    return _scanMp4ForCovr(raf, 0, fileLen, depth: 0);
  }

  static int _mp4MetaContentStart(
    RandomAccessFile raf,
    int contentStart,
    int boxEnd,
  ) {
    if (contentStart + 12 <= boxEnd) {
      raf.setPositionSync(contentStart + 8);
      final probe = raf.readSync(4);
      if (probe.length == 4 &&
          (_isBox(probe[0], probe[1], probe[2], probe[3], 'hdlr') ||
              _isBox(probe[0], probe[1], probe[2], probe[3], 'ilst') ||
              _isBox(probe[0], probe[1], probe[2], probe[3], 'mdta') ||
              _isBox(probe[0], probe[1], probe[2], probe[3], 'free'))) {
        return contentStart + 4;
      }
    }
    return contentStart;
  }

  static Uint8List? _scanMp4ForCovr(
    RandomAccessFile raf,
    int start,
    int end, {
    required int depth,
  }) {
    if (depth > 6) return null;
    var pos = start;
    while (pos + 8 <= end) {
      raf.setPositionSync(pos);
      final hdr = raf.readSync(8);
      if (hdr.length < 8) break;

      var boxSize = _uint32BE(hdr, 0);
      var headerLen = 8;
      if (boxSize == 1 && pos + 16 <= end) {
        final ext = raf.readSync(8);
        if (ext.length < 8) break;
        boxSize = ByteData.sublistView(ext).getUint64(0, Endian.big);
        headerLen = 16;
      } else if (boxSize == 0) {
        boxSize = end - pos;
      }

      if (boxSize < headerLen || pos + boxSize > end) break;
      final contentStart = pos + headerLen;
      final boxEnd = pos + boxSize;
      final b0 = hdr[4], b1 = hdr[5], b2 = hdr[6], b3 = hdr[7];

      if (_isBox(b0, b1, b2, b3, 'moov') ||
          _isBox(b0, b1, b2, b3, 'udta') ||
          _isBox(b0, b1, b2, b3, 'ilst')) {
        final hit = _scanMp4ForCovr(raf, contentStart, boxEnd, depth: depth + 1);
        if (hit != null) return hit;
      } else if (_isBox(b0, b1, b2, b3, 'meta')) {
        final metaStart = _mp4MetaContentStart(raf, contentStart, boxEnd);
        final hit = _scanMp4ForCovr(raf, metaStart, boxEnd, depth: depth + 1);
        if (hit != null) return hit;
      } else if (depth >= 2 && _isBox(b0, b1, b2, b3, 'covr')) {
        final img = _readMp4CovrBytes(raf, contentStart, boxEnd);
        if (img != null) return img;
      }

      pos = boxEnd;
    }
    return null;
  }

  static Uint8List? _readMp4CovrBytes(RandomAccessFile raf, int start, int end) {
    var pos = start;
    while (pos + 8 <= end) {
      raf.setPositionSync(pos);
      final hdr = raf.readSync(8);
      if (hdr.length < 8) break;
      final size = _uint32BE(hdr, 0);
      if (size < 8 || pos + size > end) break;
      if (_isBox(hdr[4], hdr[5], hdr[6], hdr[7], 'data')) {
        final payloadLen = size - 16; // 8-byte box hdr + 4-byte type + 4-byte locale
        if (payloadLen > 16 && payloadLen <= _maxArtworkBytes) {
          raf.setPositionSync(pos + 16);
          final raw = raf.readSync(payloadLen);
          final validated = _trimToImageMagic(raw, 0);
          if (validated != null) return validated;
        }
      }
      pos += size;
    }
    return null;
  }

  static void _scanMp4Container(
    RandomAccessFile raf,
    int start,
    int end, {
    required int depth,
    required Map<String, String> out,
  }) {
    if (depth > 6) return;
    var pos = start;
    while (pos + 8 <= end) {
      raf.setPositionSync(pos);
      final hdr = raf.readSync(8);
      if (hdr.length < 8) break;

      var boxSize = _uint32BE(hdr, 0);
      var headerLen = 8;
      if (boxSize == 1 && pos + 16 <= end) {
        final ext = raf.readSync(8);
        if (ext.length < 8) break;
        boxSize = ByteData.sublistView(ext).getUint64(0, Endian.big);
        headerLen = 16;
      } else if (boxSize == 0) {
        boxSize = end - pos;
      }

      if (boxSize < headerLen || pos + boxSize > end) break;
      final contentStart = pos + headerLen;
      final boxEnd = pos + boxSize;

      final b0 = hdr[4], b1 = hdr[5], b2 = hdr[6], b3 = hdr[7];

      if (_isBox(b0, b1, b2, b3, 'moov') ||
          _isBox(b0, b1, b2, b3, 'udta') ||
          _isBox(b0, b1, b2, b3, 'ilst')) {
        _scanMp4Container(raf, contentStart, boxEnd, depth: depth + 1, out: out);
      } else if (_isBox(b0, b1, b2, b3, 'meta')) {
        final metaStart = _mp4MetaContentStart(raf, contentStart, boxEnd);
        _scanMp4Container(raf, metaStart, boxEnd, depth: depth + 1, out: out);
      } else if (depth >= 2) {
        String? key;
        if (b0 == 0xA9 && b1 == 0x41 && b2 == 0x52 && b3 == 0x54) {
          key = 'artist';
        } else if (_isBox(b0, b1, b2, b3, 'aART')) {
          key = 'albumArtist';
        } else if (b0 == 0xA9 && b1 == 0x6E && b2 == 0x61 && b3 == 0x6D) {
          key = 'title';
        } else if (b0 == 0xA9 && b1 == 0x61 && b2 == 0x6C && b3 == 0x62) {
          key = 'album';
        }

        if (key != null && !out.containsKey(key)) {
          final val = _readMp4DataValue(raf, contentStart, boxEnd);
          if (val != null && val.isNotEmpty) {
            out[key] = val;
          }
        }
      }

      pos = boxEnd;
      if (out.length >= 4) break;
    }
  }

  static String? _readMp4DataValue(RandomAccessFile raf, int start, int end) {
    var pos = start;
    while (pos + 8 <= end) {
      raf.setPositionSync(pos);
      final hdr = raf.readSync(8);
      if (hdr.length < 8) break;
      final size = _uint32BE(hdr, 0);
      if (size < 8 || pos + size > end) break;
      if (_isBox(hdr[4], hdr[5], hdr[6], hdr[7], 'data')) {
        final payloadLen = size - 16;
        if (payloadLen > 0 && payloadLen <= 4096) {
          raf.setPositionSync(pos + 8);
          final meta = raf.readSync(8);
          if (meta.length == 8) {
            final typeInd = _uint32BE(meta, 0);
            final data = raf.readSync(payloadLen);
            if (typeInd == 2) {
              return _decodeUtf16(data, forceBigEndian: true).trim();
            }
            return utf8.decode(data, allowMalformed: true).trim();
          }
        }
      }
      pos += size;
    }
    return null;
  }

  static bool _isBox(int b0, int b1, int b2, int b3, String name) =>
      b0 == name.codeUnitAt(0) &&
      b1 == name.codeUnitAt(1) &&
      b2 == name.codeUnitAt(2) &&
      b3 == name.codeUnitAt(3);

  // ---------------------------------------------------------------------------
  // FLAC: VORBIS_COMMENT (type 4) + PICTURE (type 6)
  // ---------------------------------------------------------------------------
  static EmbeddedAudioTags _readFlac(RandomAccessFile raf, int fileLen) {
    var pos = 4;
    while (pos + 4 <= fileLen) {
      raf.setPositionSync(pos);
      final hdr = raf.readSync(4);
      if (hdr.length < 4) break;
      final isLast = (hdr[0] & 0x80) != 0;
      final blockType = hdr[0] & 0x7F;
      final blockLen = (hdr[1] << 16) | (hdr[2] << 8) | hdr[3];
      pos += 4;
      if (pos + blockLen > fileLen) break;

      if (blockType == 4 && blockLen <= 262144) {
        final bytes = raf.readSync(blockLen);
        return _parseVorbisComments(bytes, 0);
      }
      pos += blockLen;
      if (isLast) break;
    }
    return EmbeddedAudioTags.empty;
  }

  static Uint8List? _readFlacArtwork(RandomAccessFile raf, int fileLen) {
    var pos = 4;
    Uint8List? fallbackArt;

    while (pos + 4 <= fileLen) {
      raf.setPositionSync(pos);
      final hdr = raf.readSync(4);
      if (hdr.length < 4) break;
      final isLast = (hdr[0] & 0x80) != 0;
      final blockType = hdr[0] & 0x7F;
      final blockLen = (hdr[1] << 16) | (hdr[2] << 8) | hdr[3];
      pos += 4;
      if (pos + blockLen > fileLen) break;

      if (blockType == 6 && blockLen > 32 && blockLen <= _maxArtworkBytes) {
        final block = raf.readSync(blockLen);
        final parsed = _parseFlacPictureBlock(block);
        if (parsed != null) {
          if (parsed.$1 == 3) return parsed.$2; // Front Cover
          fallbackArt ??= parsed.$2;
        }
      }
      pos += blockLen;
      if (isLast) break;
    }

    return fallbackArt;
  }

  static (int, Uint8List)? _parseFlacPictureBlock(Uint8List b) {
    if (b.length < 32) return null;
    var p = 0;
    final picType = _uint32BE(b, p);
    p += 4;
    if (p + 4 > b.length) return null;
    final mimeLen = _uint32BE(b, p);
    p += 4 + mimeLen;
    if (p + 4 > b.length) return null;
    final descLen = _uint32BE(b, p);
    p += 4 + descLen;
    p += 16; // width, height, depth, color count
    if (p + 4 > b.length) return null;
    final dataLen = _uint32BE(b, p);
    p += 4;
    if (dataLen <= 16 || p + dataLen > b.length) return null;

    final img = _trimToImageMagic(b.sublist(p, p + dataLen), 0);
    if (img == null) return null;
    return (picType, img);
  }

  // ---------------------------------------------------------------------------
  // OGG / OPUS: Text Tags + Multi-Page METADATA_BLOCK_PICTURE Artwork
  // ---------------------------------------------------------------------------
  static EmbeddedAudioTags _readOgg(RandomAccessFile raf, int fileLen) {
    raf.setPositionSync(0);
    final chunk = raf.readSync(fileLen < 65536 ? fileLen : 65536);

    final opusIdx = _indexOfAscii(chunk, 'OpusTags');
    if (opusIdx >= 0) {
      return _parseVorbisComments(chunk, opusIdx + 8);
    }
    final vorbisIdx = _indexOfBytes(
      chunk,
      const [0x03, 0x76, 0x6F, 0x72, 0x62, 0x69, 0x73],
    );
    if (vorbisIdx >= 0) {
      return _parseVorbisComments(chunk, vorbisIdx + 7);
    }
    return EmbeddedAudioTags.empty;
  }

  static Uint8List? _readOggArtwork(RandomAccessFile raf, int fileLen) {
    final packet = _extractOggCommentPacket(raf, fileLen);
    if (packet == null || packet.length < 16) return null;

    var pos = 0;
    if (_indexOfAscii(packet, 'OpusTags') == 0) {
      pos = 8;
    } else if (packet.length >= 7 &&
        packet[0] == 0x03 &&
        packet[1] == 0x76 &&
        packet[2] == 0x6F &&
        packet[3] == 0x72 &&
        packet[4] == 0x62 &&
        packet[5] == 0x69 &&
        packet[6] == 0x73) {
      pos = 7;
    } else {
      return null;
    }

    if (pos + 4 > packet.length) return null;
    final vendorLen = _uint32LE(packet, pos);
    pos += 4 + vendorLen;
    if (pos + 4 > packet.length) return null;

    final count = _uint32LE(packet, pos).clamp(0, 256);
    pos += 4;

    Uint8List? fallbackArt;
    for (var i = 0; i < count; i++) {
      if (pos + 4 > packet.length) break;
      final len = _uint32LE(packet, pos);
      pos += 4;
      if (len <= 0 || pos + len > packet.length) break;

      if (len > 24 && len <= (_maxArtworkBytes * 4 ~/ 3) + 64) {
        const prefix = 'METADATA_BLOCK_PICTURE=';
        final headStr = ascii
            .decode(packet.sublist(pos, pos + prefix.length), allowInvalid: true)
            .toUpperCase();
        if (headStr == prefix) {
          try {
            final b64 = ascii
                .decode(packet.sublist(pos + prefix.length, pos + len),
                    allowInvalid: true)
                .replaceAll(RegExp(r'\s+'), '');
            final rawBlock = base64Decode(b64);
            final parsed = _parseFlacPictureBlock(rawBlock);
            if (parsed != null) {
              if (parsed.$1 == 3) return parsed.$2;
              fallbackArt ??= parsed.$2;
            }
          } catch (_) {}
        }
      }
      pos += len;
    }
    return fallbackArt;
  }

  /// Reassembles the 2nd logical packet (OpusTags / Vorbis Comment) across OggS pages.
  static Uint8List? _extractOggCommentPacket(RandomAccessFile raf, int fileLen) {
    final limit = fileLen < _maxArtworkBytes ? fileLen : _maxArtworkBytes;
    var pos = 0;
    var pageIndex = 0;
    final packetBuf = BytesBuilder(copy: false);
    var collecting = false;

    while (pos + 27 <= limit) {
      raf.setPositionSync(pos);
      final hdr = raf.readSync(27);
      if (hdr.length < 27 ||
          hdr[0] != 0x4F ||
          hdr[1] != 0x67 ||
          hdr[2] != 0x67 ||
          hdr[3] != 0x53) {
        break;
      }
      final segCount = hdr[26];
      if (pos + 27 + segCount > limit) break;
      final segTable = raf.readSync(segCount);
      var bodySize = 0;
      for (final s in segTable) {
        bodySize += s;
      }
      final bodyStart = pos + 27 + segCount;
      if (bodyStart + bodySize > limit) break;

      if (pageIndex >= 1) {
        raf.setPositionSync(bodyStart);
        final body = raf.readSync(bodySize);
        var bOff = 0;
        for (final s in segTable) {
          if (!collecting) collecting = true;
          packetBuf.add(body.sublist(bOff, bOff + s));
          bOff += s;
          if (s < 255) {
            // End of comment packet!
            return packetBuf.takeBytes();
          }
        }
      }

      pos = bodyStart + bodySize;
      pageIndex++;
      if (pageIndex > 120) break;
    }
    return packetBuf.isEmpty ? null : packetBuf.takeBytes();
  }

  static EmbeddedAudioTags _parseVorbisComments(Uint8List buf, int offset) {
    if (offset + 4 > buf.length) return EmbeddedAudioTags.empty;
    var pos = offset;
    final vendorLen = _uint32LE(buf, pos);
    pos += 4 + vendorLen;
    if (pos + 4 > buf.length) return EmbeddedAudioTags.empty;

    final count = _uint32LE(buf, pos);
    pos += 4;

    String? title;
    final artists = <String>[];
    String? albumArtist;
    String? album;

    final safeCount = count.clamp(0, 256);
    for (var i = 0; i < safeCount; i++) {
      if (pos + 4 > buf.length) break;
      final len = _uint32LE(buf, pos);
      pos += 4;
      if (len <= 0 || pos + len > buf.length) break;
      if (len > 4096) {
        pos += len; // Skip large METADATA_BLOCK_PICTURE during fast text scan
        continue;
      }
      final entry = utf8.decode(
        buf.sublist(pos, pos + len),
        allowMalformed: true,
      );
      pos += len;

      final eq = entry.indexOf('=');
      if (eq <= 0) continue;
      final k = entry.substring(0, eq).toUpperCase().trim();
      final v = _sanitizeTag(entry.substring(eq + 1));
      if (v == null) continue;

      switch (k) {
        case 'ARTIST':
          if (!artists.contains(v)) artists.add(v);
        case 'ALBUMARTIST' || 'ALBUM ARTIST':
          albumArtist ??= v;
        case 'TITLE':
          title ??= v;
        case 'ALBUM':
          album ??= v;
      }
    }

    return EmbeddedAudioTags(
      title: title,
      artist: artists.isEmpty ? null : artists.join(', '),
      albumArtist: albumArtist,
      album: album,
    );
  }

  // ---------------------------------------------------------------------------
  // Image Magic Validator + Helpers
  // ---------------------------------------------------------------------------
  static Uint8List? _trimToImageMagic(Uint8List data, int start) {
    if (start >= data.length || data.length - start < 12) return null;
    final scanEnd = (start + 64).clamp(start, data.length - 4);
    for (var i = start; i <= scanEnd; i++) {
      // JPEG: FF D8 FF
      if (data[i] == 0xFF && data[i + 1] == 0xD8 && data[i + 2] == 0xFF) {
        return data.sublist(i);
      }
      // PNG: 89 50 4E 47
      if (data[i] == 0x89 &&
          data[i + 1] == 0x50 &&
          data[i + 2] == 0x4E &&
          data[i + 3] == 0x47) {
        return data.sublist(i);
      }
      // WebP: RIFF....WEBP
      if (i + 11 < data.length &&
          data[i] == 0x52 &&
          data[i + 1] == 0x49 &&
          data[i + 2] == 0x46 &&
          data[i + 3] == 0x46 &&
          data[i + 8] == 0x57 &&
          data[i + 9] == 0x45 &&
          data[i + 10] == 0x42 &&
          data[i + 11] == 0x50) {
        return data.sublist(i);
      }
      // GIF: GIF8
      if (data[i] == 0x47 &&
          data[i + 1] == 0x49 &&
          data[i + 2] == 0x46 &&
          data[i + 3] == 0x38) {
        return data.sublist(i);
      }
    }
    return null;
  }

  static String? _sanitizeTag(String? raw) {
    if (raw == null) return null;
    var s = raw
        .replaceAll(RegExp(r'[\x00-\x1F]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (s.isEmpty) return null;
    if (_pureDomainRe.hasMatch(s)) return null;

    s = s.replaceAll(_trailingDomainSpamRe, '').trim();
    if (s.isEmpty || s.length < 2) return null;
    if (_junkExact.contains(s.toLowerCase())) return null;
    return s;
  }

  static int _synchsafe32(Uint8List b, int o) =>
      ((b[o] & 0x7F) << 21) |
      ((b[o + 1] & 0x7F) << 14) |
      ((b[o + 2] & 0x7F) << 7) |
      (b[o + 3] & 0x7F);

  static int _uint32BE(Uint8List b, int o) =>
      (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];

  static int _uint32LE(Uint8List b, int o) =>
      b[o] | (b[o + 1] << 8) | (b[o + 2] << 16) | (b[o + 3] << 24);

  static int _indexOfAscii(Uint8List haystack, String needle) =>
      _indexOfBytes(haystack, needle.codeUnits);

  static int _indexOfBytes(Uint8List haystack, List<int> needle) {
    if (needle.isEmpty || haystack.length < needle.length) return -1;
    final limit = haystack.length - needle.length;
    for (var i = 0; i <= limit; i++) {
      var ok = true;
      for (var j = 0; j < needle.length; j++) {
        if (haystack[i + j] != needle[j]) {
          ok = false;
          break;
        }
      }
      if (ok) return i;
    }
    return -1;
  }
}
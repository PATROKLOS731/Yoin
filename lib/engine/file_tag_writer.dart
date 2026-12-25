import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:path/path.dart' as p;

class FileTagWritePayload {
  const FileTagWritePayload({
    this.title,
    this.artist,
    this.album,
    this.genre,
    this.year,
    this.trackNumber,
    this.discNumber,
    this.replayGainTrackGain,
    this.replayGainTrackPeak,
    this.replayGainAlbumGain,
    this.replayGainAlbumPeak,
  });

  final String? title;
  final String? artist;
  final String? album;
  final String? genre;
  final int? year;
  final int? trackNumber;
  final int? discNumber;
  final String? replayGainTrackGain;
  final String? replayGainTrackPeak;
  final String? replayGainAlbumGain;
  final String? replayGainAlbumPeak;

  bool get isEmpty =>
      (title == null || title!.trim().isEmpty) &&
      (artist == null || artist!.trim().isEmpty) &&
      (album == null || album!.trim().isEmpty) &&
      (genre == null || genre!.trim().isEmpty) &&
      year == null &&
      trackNumber == null &&
      discNumber == null &&
      replayGainTrackGain == null &&
      replayGainTrackPeak == null &&
      replayGainAlbumGain == null &&
      replayGainAlbumPeak == null;
}

class FileTagWriteResult {
  const FileTagWriteResult({
    required this.wroteToDisk,
    required this.message,
  });

  final bool wroteToDisk;
  final String message;
}

/// Safe, atomic on-disk metadata writer for FLAC (Vorbis Comments) and MP3 (ID3v2.3/v2.4).
/// Writes to a temporary file, verifies headers, and atomically swaps with rollback safety.
class FileTagWriter {
  static bool supportsOnDiskWrite(String filePath) {
    final ext = p.extension(filePath).toLowerCase();
    return ext == '.flac' || ext == '.mp3';
  }

  static Future<FileTagWriteResult> writeTags(
    String filePath,
    FileTagWritePayload payload,
  ) async {
    if (payload.isEmpty) {
      return const FileTagWriteResult(
        wroteToDisk: false,
        message: 'No tag fields to write.',
      );
    }
    final file = File(filePath);
    if (!file.existsSync()) {
      return const FileTagWriteResult(
        wroteToDisk: false,
        message: 'File does not exist on disk.',
      );
    }
    final ext = p.extension(filePath).toLowerCase();
    try {
      if (ext == '.flac') {
        await _writeFlacVorbisComments(file, payload);
        return const FileTagWriteResult(
          wroteToDisk: true,
          message: 'Wrote Vorbis comments directly into FLAC file.',
        );
      }
      if (ext == '.mp3') {
        await _writeMp3Id3v2(file, payload);
        return const FileTagWriteResult(
          wroteToDisk: true,
          message: 'Wrote ID3v2 tags directly into MP3 file.',
        );
      }
      return FileTagWriteResult(
        wroteToDisk: false,
        message:
            'On-disk write supports FLAC & MP3; saved $ext edits in Yoin DB.',
      );
    } catch (e) {
      return FileTagWriteResult(
        wroteToDisk: false,
        message: 'Disk tag write skipped ($e); saved in Yoin DB.',
      );
    }
  }

  /// Reads existing ReplayGain tags from FLAC or MP3 files on disk (if present).
  static Map<String, String> readReplayGainTagsSync(String filePath) {
    final out = <String, String>{};
    final file = File(filePath);
    if (!file.existsSync()) return out;
    final ext = p.extension(filePath).toLowerCase();
    try {
      if (ext == '.flac') {
        final comments = _readFlacCommentsSync(file);
        for (final entry in comments) {
          final eq = entry.indexOf('=');
          if (eq <= 0) continue;
          final k = entry.substring(0, eq).toUpperCase().trim();
          if (k.startsWith('REPLAYGAIN_')) {
            out[k] = entry.substring(eq + 1).trim();
          }
        }
      } else if (ext == '.mp3') {
        final raf = file.openSync(mode: FileMode.read);
        try {
          final hdr = raf.readSync(10);
          if (hdr.length == 10 &&
              hdr[0] == 0x49 &&
              hdr[1] == 0x44 &&
              hdr[2] == 0x33) {
            final vMajor = hdr[3];
            final tagSize = _readSyncsafe32(hdr, 6);
            if (tagSize > 0 && tagSize < 16 * 1024 * 1024) {
              final tagBytes = raf.readSync(tagSize);
              final frames = _parseId3Frames(tagBytes, vMajor);
              for (final f in frames) {
                if (f.id == 'TXXX') {
                  final kv = _decodeTxxx(f.data);
                  if (kv != null &&
                      kv.key.toUpperCase().startsWith('REPLAYGAIN_')) {
                    out[kv.key.toUpperCase()] = kv.value;
                  }
                }
              }
            }
          }
        } finally {
          raf.closeSync();
        }
      }
    } catch (_) {}
    return out;
  }

  // ---------------------------------------------------------------------------
  // FLAC (RFC 9639) VORBIS COMMENT ATOMIC WRITER
  // ---------------------------------------------------------------------------
  static List<String> _readFlacCommentsSync(File file) {
    final raf = file.openSync(mode: FileMode.read);
    try {
      final magic = raf.readSync(4);
      if (magic.length < 4 ||
          magic[0] != 0x66 ||
          magic[1] != 0x4C ||
          magic[2] != 0x61 ||
          magic[3] != 0x43) {
        return const [];
      }
      var isLast = false;
      while (!isLast) {
        final bh = raf.readSync(4);
        if (bh.length < 4) break;
        isLast = (bh[0] & 0x80) != 0;
        final type = bh[0] & 0x7F;
        final len = (bh[1] << 16) | (bh[2] << 8) | bh[3];
        if (type == 4) {
          final data = raf.readSync(len);
          return _parseVorbisCommentBlock(data).comments;
        }
        raf.setPositionSync(raf.positionSync() + len);
      }
    } finally {
      raf.closeSync();
    }
    return const [];
  }

  static ({String vendor, List<String> comments}) _parseVorbisCommentBlock(
    Uint8List data,
  ) {
    if (data.length < 8) return (vendor: 'Yoin', comments: <String>[]);
    final bd = ByteData.sublistView(data);
    var pos = 0;
    final vendorLen = bd.getUint32(pos, Endian.little);
    pos += 4;
    if (pos + vendorLen + 4 > data.length) {
      return (vendor: 'Yoin', comments: <String>[]);
    }
    final vendor = utf8.decode(
      data.sublist(pos, pos + vendorLen),
      allowMalformed: true,
    );
    pos += vendorLen;
    final count = bd.getUint32(pos, Endian.little);
    pos += 4;
    final comments = <String>[];
    for (var i = 0; i < count; i++) {
      if (pos + 4 > data.length) break;
      final cLen = bd.getUint32(pos, Endian.little);
      pos += 4;
      if (pos + cLen > data.length) break;
      comments.add(
        utf8.decode(data.sublist(pos, pos + cLen), allowMalformed: true),
      );
      pos += cLen;
    }
    return (vendor: vendor, comments: comments);
  }

  static Uint8List _buildVorbisCommentBlock(
    String vendor,
    List<String> comments,
  ) {
    final vendorBytes = utf8.encode(vendor.isEmpty ? 'Yoin' : vendor);
    final encoded = comments.map(utf8.encode).toList(growable: false);
    final totalLen = 4 +
        vendorBytes.length +
        4 +
        encoded.fold<int>(0, (sum, b) => sum + 4 + b.length);
    final out = Uint8List(totalLen);
    final bd = ByteData.sublistView(out);
    var pos = 0;
    bd.setUint32(pos, vendorBytes.length, Endian.little);
    pos += 4;
    out.setRange(pos, pos + vendorBytes.length, vendorBytes);
    pos += vendorBytes.length;
    bd.setUint32(pos, encoded.length, Endian.little);
    pos += 4;
    for (final b in encoded) {
      bd.setUint32(pos, b.length, Endian.little);
      pos += 4;
      out.setRange(pos, pos + b.length, b);
      pos += b.length;
    }
    return out;
  }

  static Future<void> _writeFlacVorbisComments(
    File file,
    FileTagWritePayload payload,
  ) async {
    final raf = await file.open(mode: FileMode.read);
    final preservedBlocks = <({int type, Uint8List data})>[];
    var vendor = 'Yoin';
    var comments = <String>[];
    int audioOffset = 0;

    try {
      final magic = await raf.read(4);
      if (magic.length < 4 ||
          magic[0] != 0x66 ||
          magic[1] != 0x4C ||
          magic[2] != 0x61 ||
          magic[3] != 0x43) {
        throw const FormatException('Not a valid FLAC stream.');
      }

      var isLast = false;
      while (!isLast) {
        final bh = await raf.read(4);
        if (bh.length < 4) throw const FormatException('Truncated FLAC block.');
        isLast = (bh[0] & 0x80) != 0;
        final type = bh[0] & 0x7F;
        final len = (bh[1] << 16) | (bh[2] << 8) | bh[3];
        final data = await raf.read(len);
        if (data.length < len) {
          throw const FormatException('Truncated FLAC block payload.');
        }

        if (type == 4) {
          final parsed = _parseVorbisCommentBlock(data);
          vendor = parsed.vendor;
          comments = List<String>.from(parsed.comments);
        } else if (type != 1) {
          // Keep STREAMINFO (0), APPLICATION (2), SEEKTABLE (3), CUESHEET (5), PICTURE (6)
          preservedBlocks.add((type: type, data: data));
        }
      }
      audioOffset = await raf.position();
    } finally {
      await raf.close();
    }

    if (preservedBlocks.isEmpty || preservedBlocks.first.type != 0) {
      throw const FormatException('Missing FLAC STREAMINFO block.');
    }

    final updates = <String, String>{};
    if (payload.title != null && payload.title!.trim().isNotEmpty) {
      updates['TITLE'] = payload.title!.trim();
    }
    if (payload.artist != null && payload.artist!.trim().isNotEmpty) {
      updates['ARTIST'] = payload.artist!.trim();
    }
    if (payload.album != null && payload.album!.trim().isNotEmpty) {
      updates['ALBUM'] = payload.album!.trim();
    }
    if (payload.genre != null && payload.genre!.trim().isNotEmpty) {
      updates['GENRE'] = payload.genre!.trim();
    }
    if (payload.year != null) {
      updates['DATE'] = payload.year.toString();
    }
    if (payload.trackNumber != null) {
      updates['TRACKNUMBER'] = payload.trackNumber.toString();
    }
    if (payload.discNumber != null) {
      updates['DISCNUMBER'] = payload.discNumber.toString();
    }
    if (payload.replayGainTrackGain != null) {
      updates['REPLAYGAIN_TRACK_GAIN'] = payload.replayGainTrackGain!;
    }
    if (payload.replayGainTrackPeak != null) {
      updates['REPLAYGAIN_TRACK_PEAK'] = payload.replayGainTrackPeak!;
    }
    if (payload.replayGainAlbumGain != null) {
      updates['REPLAYGAIN_ALBUM_GAIN'] = payload.replayGainAlbumGain!;
    }
    if (payload.replayGainAlbumPeak != null) {
      updates['REPLAYGAIN_ALBUM_PEAK'] = payload.replayGainAlbumPeak!;
    }

    final keysToReplace = updates.keys.toSet();
    final mergedComments = <String>[
      for (final c in comments)
        if (!keysToReplace.contains(
          c.contains('=') ? c.substring(0, c.indexOf('=')).toUpperCase() : '',
        ))
          c,
      for (final e in updates.entries) '${e.key}=${e.value}',
    ];

    final vcPayload = _buildVorbisCommentBlock(vendor, mergedComments);
    final allBlocks = <({int type, Uint8List data})>[
      preservedBlocks.first, // STREAMINFO must stay first
      (type: 4, data: vcPayload),
      ...preservedBlocks.skip(1),
      (type: 1, data: Uint8List(2048)), // PADDING block last
    ];

    final tmpFile = File('${file.path}.yoin_tag_tmp');
    final sink = tmpFile.openWrite();
    try {
      sink.add(const [0x66, 0x4C, 0x61, 0x43]); // 'fLaC'
      for (var i = 0; i < allBlocks.length; i++) {
        final b = allBlocks[i];
        final lastBit = (i == allBlocks.length - 1) ? 0x80 : 0x00;
        final len = b.data.length;
        sink.add([
          lastBit | (b.type & 0x7F),
          (len >> 16) & 0xFF,
          (len >> 8) & 0xFF,
          len & 0xFF,
        ]);
        sink.add(b.data);
      }

      // Stream-copy original compressed FLAC audio frames untouched
      await for (final chunk in file.openRead(audioOffset)) {
        sink.add(chunk);
      }
      await sink.flush();
      await sink.close();

      await _atomicSwap(target: file, temp: tmpFile);
    } catch (_) {
      try {
        await sink.close();
      } catch (_) {}
      if (tmpFile.existsSync()) {
        try {
          tmpFile.deleteSync();
        } catch (_) {}
      }
      rethrow;
    }
  }

  // ---------------------------------------------------------------------------
  // MP3 ID3v2.3 / ID3v2.4 ATOMIC WRITER
  // ---------------------------------------------------------------------------
  static int _readSyncsafe32(List<int> b, int off) =>
      ((b[off] & 0x7F) << 21) |
      ((b[off + 1] & 0x7F) << 14) |
      ((b[off + 2] & 0x7F) << 7) |
      (b[off + 3] & 0x7F);

  static Uint8List _writeSyncsafe32(int val) => Uint8List.fromList([
        (val >> 21) & 0x7F,
        (val >> 14) & 0x7F,
        (val >> 7) & 0x7F,
        val & 0x7F,
      ]);

  static int _readBigEndian32(List<int> b, int off) =>
      ((b[off] & 0xFF) << 24) |
      ((b[off + 1] & 0xFF) << 16) |
      ((b[off + 2] & 0xFF) << 8) |
      (b[off + 3] & 0xFF);

  static Uint8List _writeBigEndian32(int val) => Uint8List.fromList([
        (val >> 24) & 0xFF,
        (val >> 16) & 0xFF,
        (val >> 8) & 0xFF,
        val & 0xFF,
      ]);

  static List<({String id, int f1, int f2, Uint8List data})> _parseId3Frames(
    Uint8List tagBytes,
    int vMajor,
  ) {
    final frames = <({String id, int f1, int f2, Uint8List data})>[];
    var pos = 0;
    while (pos + 10 <= tagBytes.length) {
      if (tagBytes[pos] == 0) break; // Padding reached
      final idBytes = tagBytes.sublist(pos, pos + 4);
      final validId = idBytes.every(
        (c) => (c >= 0x41 && c <= 0x5A) || (c >= 0x30 && c <= 0x39),
      );
      if (!validId) break;
      final id = ascii.decode(idBytes);
      final size = vMajor == 4
          ? _readSyncsafe32(tagBytes, pos + 4)
          : _readBigEndian32(tagBytes, pos + 4);
      final f1 = tagBytes[pos + 8];
      final f2 = tagBytes[pos + 9];
      pos += 10;
      if (size <= 0 || pos + size > tagBytes.length) break;
      frames.add((
        id: id,
        f1: f1,
        f2: f2,
        data: Uint8List.sublistView(tagBytes, pos, pos + size),
      ));
      pos += size;
    }
    return frames;
  }

  static ({String key, String value})? _decodeTxxx(Uint8List data) {
    if (data.length < 3) return null;
    final enc = data[0];
    if (enc == 0 || enc == 3) {
      final sep = data.indexOf(0, 1);
      if (sep < 1) return null;
      final key = (enc == 3
              ? utf8.decode(data.sublist(1, sep), allowMalformed: true)
              : latin1.decode(data.sublist(1, sep), allowInvalid: true))
          .trim();
      final val = (enc == 3
              ? utf8.decode(data.sublist(sep + 1), allowMalformed: true)
              : latin1.decode(data.sublist(sep + 1), allowInvalid: true))
          .trim();
      return (key: key, value: val);
    }
    if (enc == 1 || enc == 2) {
      var sep = -1;
      for (var i = 1; i + 1 < data.length; i += 2) {
        if (data[i] == 0 && data[i + 1] == 0) {
          sep = i;
          break;
        }
      }
      if (sep < 1) return null;
      final key = _decodeUtf16(data.sublist(1, sep), bigEndian: enc == 2).trim();
      final val =
          _decodeUtf16(data.sublist(sep + 2), bigEndian: enc == 2).trim();
      return (key: key, value: val);
    }
    return null;
  }

  static String _decodeUtf16(Uint8List bytes, {bool bigEndian = false}) {
    if (bytes.length < 2) return '';
    var off = 0;
    var be = bigEndian;
    if (bytes[0] == 0xFF && bytes[1] == 0xFE) {
      be = false;
      off = 2;
    } else if (bytes[0] == 0xFE && bytes[1] == 0xFF) {
      be = true;
      off = 2;
    }
    final units = <int>[];
    for (var i = off; i + 1 < bytes.length; i += 2) {
      final cu = be
          ? ((bytes[i] << 8) | bytes[i + 1])
          : (bytes[i] | (bytes[i + 1] << 8));
      if (cu == 0) break;
      units.add(cu);
    }
    return String.fromCharCodes(units);
  }

  static Uint8List _encodeUtf16LeWithBom(String text) {
    final units = text.codeUnits;
    final out = Uint8List(2 + units.length * 2);
    out[0] = 0xFF;
    out[1] = 0xFE;
    for (var i = 0; i < units.length; i++) {
      out[2 + i * 2] = units[i] & 0xFF;
      out[2 + i * 2 + 1] = (units[i] >> 8) & 0xFF;
    }
    return out;
  }

  static Uint8List _encodeId3TextFrame(String text, int vMajor) {
    if (vMajor == 4) {
      final b = utf8.encode(text);
      return Uint8List.fromList([0x03, ...b]);
    }
    return Uint8List.fromList([0x01, ..._encodeUtf16LeWithBom(text)]);
  }

  static Uint8List _encodeId3TxxxFrame(
    String desc,
    String value,
    int vMajor,
  ) {
    if (vMajor == 4) {
      return Uint8List.fromList([
        0x03,
        ...utf8.encode(desc),
        0x00,
        ...utf8.encode(value),
      ]);
    }
    return Uint8List.fromList([
      0x01,
      ..._encodeUtf16LeWithBom(desc),
      0x00,
      0x00,
      ..._encodeUtf16LeWithBom(value),
    ]);
  }

  static Future<void> _writeMp3Id3v2(
    File file,
    FileTagWritePayload payload,
  ) async {
    final raf = await file.open(mode: FileMode.read);
    var vMajor = 3;
    var audioOffset = 0;
    var existingFrames = <({String id, int f1, int f2, Uint8List data})>[];

    try {
      final hdr = await raf.read(10);
      if (hdr.length == 10 &&
          hdr[0] == 0x49 &&
          hdr[1] == 0x44 &&
          hdr[2] == 0x33) {
        final rawMajor = hdr[3];
        final flags = hdr[5];
        final tagSize = _readSyncsafe32(hdr, 6);
        final hasFooter = rawMajor == 4 && (flags & 0x10) != 0;
        audioOffset = 10 + tagSize + (hasFooter ? 10 : 0);

        if ((rawMajor == 3 || rawMajor == 4) &&
            (flags & 0x80) == 0 &&
            (flags & 0x40) == 0) {
          vMajor = rawMajor;
          final tagBytes = await raf.read(tagSize);
          existingFrames = _parseId3Frames(tagBytes, rawMajor);
        }
      }
    } finally {
      await raf.close();
    }

    final textUpdates = <String, String>{};
    if (payload.title != null && payload.title!.trim().isNotEmpty) {
      textUpdates['TIT2'] = payload.title!.trim();
    }
    if (payload.artist != null && payload.artist!.trim().isNotEmpty) {
      textUpdates['TPE1'] = payload.artist!.trim();
    }
    if (payload.album != null && payload.album!.trim().isNotEmpty) {
      textUpdates['TALB'] = payload.album!.trim();
    }
    if (payload.genre != null && payload.genre!.trim().isNotEmpty) {
      textUpdates['TCON'] = payload.genre!.trim();
    }
    if (payload.year != null) {
      textUpdates[vMajor == 4 ? 'TDRC' : 'TYER'] = payload.year.toString();
    }
    if (payload.trackNumber != null) {
      textUpdates['TRCK'] = payload.trackNumber.toString();
    }
    if (payload.discNumber != null) {
      textUpdates['TPOS'] = payload.discNumber.toString();
    }

    final txxxUpdates = <String, String>{};
    if (payload.replayGainTrackGain != null) {
      txxxUpdates['REPLAYGAIN_TRACK_GAIN'] = payload.replayGainTrackGain!;
    }
    if (payload.replayGainTrackPeak != null) {
      txxxUpdates['REPLAYGAIN_TRACK_PEAK'] = payload.replayGainTrackPeak!;
    }
    if (payload.replayGainAlbumGain != null) {
      txxxUpdates['REPLAYGAIN_ALBUM_GAIN'] = payload.replayGainAlbumGain!;
    }
    if (payload.replayGainAlbumPeak != null) {
      txxxUpdates['REPLAYGAIN_ALBUM_PEAK'] = payload.replayGainAlbumPeak!;
    }

    final outFrames = <({String id, int f1, int f2, Uint8List data})>[];
    for (final f in existingFrames) {
      if (textUpdates.containsKey(f.id)) continue;
      if (payload.year != null && (f.id == 'TYER' || f.id == 'TDRC')) continue;
      if (f.id == 'TXXX' && txxxUpdates.isNotEmpty) {
        final kv = _decodeTxxx(f.data);
        if (kv != null && txxxUpdates.containsKey(kv.key.toUpperCase())) {
          continue;
        }
      }
      outFrames.add(f);
    }

    for (final e in textUpdates.entries) {
      outFrames.add((
        id: e.key,
        f1: 0,
        f2: 0,
        data: _encodeId3TextFrame(e.value, vMajor),
      ));
    }
    for (final e in txxxUpdates.entries) {
      outFrames.add((
        id: 'TXXX',
        f1: 0,
        f2: 0,
        data: _encodeId3TxxxFrame(e.key, e.value, vMajor),
      ));
    }

    const paddingBytes = 1024;
    final bodySize = outFrames.fold<int>(
          0,
          (sum, f) => sum + 10 + f.data.length,
        ) +
        paddingBytes;

    final tmpFile = File('${file.path}.yoin_tag_tmp');
    final sink = tmpFile.openWrite();
    try {
      sink.add([
        0x49, 0x44, 0x33, // 'ID3'
        vMajor, 0x00, // version
        0x00, // flags
        ..._writeSyncsafe32(bodySize),
      ]);
      for (final f in outFrames) {
        sink.add(ascii.encode(f.id));
        sink.add(
          vMajor == 4
              ? _writeSyncsafe32(f.data.length)
              : _writeBigEndian32(f.data.length),
        );
        sink.add([f.f1, f.f2]);
        sink.add(f.data);
      }
      sink.add(Uint8List(paddingBytes));

      await for (final chunk in file.openRead(audioOffset)) {
        sink.add(chunk);
      }
      await sink.flush();
      await sink.close();

      await _atomicSwap(target: file, temp: tmpFile);
    } catch (_) {
      try {
        await sink.close();
      } catch (_) {}
      if (tmpFile.existsSync()) {
        try {
          tmpFile.deleteSync();
        } catch (_) {}
      }
      rethrow;
    }
  }

  static Future<void> _atomicSwap({
    required File target,
    required File temp,
  }) async {
    if (!temp.existsSync() || await temp.length() < 64) {
      throw const FileSystemException('Tag output verification failed.');
    }
    final backup = File('${target.path}.yoin_bak');
    if (backup.existsSync()) {
      try {
        await backup.delete();
      } catch (_) {}
    }
    await target.rename(backup.path);
    try {
      await temp.rename(target.path);
      try {
        await backup.delete();
      } catch (_) {}
    } catch (_) {
      // Restore backup immediately on failure
      if (!target.existsSync() && backup.existsSync()) {
        try {
          await backup.rename(target.path);
        } catch (_) {}
      }
      rethrow;
    }
  }
}

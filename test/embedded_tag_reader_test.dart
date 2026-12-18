import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:yoin/engine/embedded_tag_reader.dart';

Uint8List _u32BE(int v) =>
    Uint8List.fromList([(v >> 24) & 0xFF, (v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF]);

Uint8List _u32LE(int v) =>
    Uint8List.fromList([v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF]);

Uint8List _synchsafe(int v) => Uint8List.fromList([
      (v >> 21) & 0x7F,
      (v >> 14) & 0x7F,
      (v >> 7) & 0x7F,
      v & 0x7F,
    ]);

Uint8List _mp4Box(List<int> type4, List<int> body) {
  final b = BytesBuilder();
  b.add(_u32BE(8 + body.length));
  b.add(type4);
  b.add(body);
  return b.takeBytes();
}

Uint8List _mp4IlstText(List<int> atom4, String text) {
  final dataBody = BytesBuilder()
    ..add(_u32BE(1))
    ..add(_u32BE(0))
    ..add(utf8.encode(text));
  return _mp4Box(atom4, _mp4Box('data'.codeUnits, dataBody.takeBytes()));
}

final _fakeJpeg = Uint8List.fromList([
  0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46, 0x00, 0x01,
  0x02, 0x03, 0x04, 0x05, 0xFF, 0xD9,
]);

final _fakePng = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00,
]);

void main() {
  late Directory tmpDir;

  setUp(() {
    tmpDir = Directory.systemTemp.createTempSync('yoin_tags_test_');
    EmbeddedTagReader.clearCache();
  });

  tearDown(() {
    if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
  });

  test('reads MP3 ID3v2.3 UTF-16 tags & APIC JPEG cover art', () {
    final frames = BytesBuilder();

    // APIC frame with UTF-16 description + Front Cover (type 3) JPEG
    final apic = BytesBuilder()
      ..addByte(1) // UTF-16
      ..add(ascii.encode('image/jpeg'))
      ..addByte(0)
      ..addByte(3) // Front Cover
      ..add([0xFF, 0xFE, 0x43, 0x00, 0x00, 0x00]) // "C\0" UTF-16LE
      ..add(_fakeJpeg);
    final apicBytes = apic.takeBytes();
    frames.add('APIC'.codeUnits);
    frames.add(_u32BE(apicBytes.length));
    frames.add([0, 0]);
    frames.add(apicBytes);

    // UTF-16LE TPE1: "Masoom Sharma"
    final artistPayload = BytesBuilder()..add([1, 0xFF, 0xFE]);
    for (final cu in 'Masoom Sharma'.codeUnits) {
      artistPayload.add([cu & 0xFF, (cu >> 8) & 0xFF]);
    }
    final ap = artistPayload.takeBytes();
    frames.add('TPE1'.codeUnits);
    frames.add(_u32BE(ap.length));
    frames.add([0, 0]);
    frames.add(ap);

    // Latin-1 TIT2: "Warning"
    final tp = Uint8List.fromList([0, ...latin1.encode('Warning')]);
    frames.add('TIT2'.codeUnits);
    frames.add(_u32BE(tp.length));
    frames.add([0, 0]);
    frames.add(tp);

    final body = frames.takeBytes();
    final mp3 = BytesBuilder()
      ..add('ID3'.codeUnits)
      ..add([3, 0, 0])
      ..add(_synchsafe(body.length))
      ..add(body)
      ..add(Uint8List(64));

    final f = File('${tmpDir.path}/Warning.mp3')..writeAsBytesSync(mp3.takeBytes());
    final tags = EmbeddedTagReader.readSync(f.path);
    expect(tags.artist, 'Masoom Sharma');
    expect(tags.title, 'Warning');

    final art = EmbeddedTagReader.readArtworkSync(f.path);
    expect(art, _fakeJpeg);
  });

  test('reads M4A/MP4 tags & covr PNG artwork when moov is after mdat', () {
    final covrData = BytesBuilder()
      ..add(_u32BE(14)) // PNG type indicator
      ..add(_u32BE(0))
      ..add(_fakePng);
    final covr = _mp4Box('covr'.codeUnits, _mp4Box('data'.codeUnits, covrData.takeBytes()));

    final ilst = _mp4Box('ilst'.codeUnits, [
      ..._mp4IlstText([0xA9, 0x41, 0x52, 0x54], 'Drake'),
      ..._mp4IlstText([0xA9, 0x6E, 0x61, 0x6D], 'Legend'),
      ...covr,
    ]);
    final metaBody = BytesBuilder()
      ..add([0, 0, 0, 0])
      ..add(ilst);
    final meta = _mp4Box('meta'.codeUnits, metaBody.takeBytes());
    final udta = _mp4Box('udta'.codeUnits, meta);
    final moov = _mp4Box('moov'.codeUnits, udta);

    final m4a = BytesBuilder()
      ..add(_mp4Box('ftyp'.codeUnits, 'M4A \x00\x00\x00\x00'.codeUnits))
      ..add(_mp4Box('mdat'.codeUnits, Uint8List(32768)))
      ..add(moov);

    final f = File('${tmpDir.path}/Legend.m4a')..writeAsBytesSync(m4a.takeBytes());
    final tags = EmbeddedTagReader.readSync(f.path);
    expect(tags.artist, 'Drake');
    expect(tags.title, 'Legend');

    final art = EmbeddedTagReader.readArtworkSync(f.path);
    expect(art, _fakePng);
  });

  test('reads FLAC VORBIS_COMMENT and PICTURE block type 6 artwork', () {
    final comments = BytesBuilder()
      ..add(_u32LE(4))
      ..add('yoin'.codeUnits)
      ..add(_u32LE(2));
    for (final c in ['ARTIST=Karan Aujla - PagalWorld.Com', 'TITLE=Softly']) {
      final b = utf8.encode(c);
      comments.add(_u32LE(b.length));
      comments.add(b);
    }
    final vc = comments.takeBytes();

    final picBlock = BytesBuilder()
      ..add(_u32BE(3)) // Front Cover
      ..add(_u32BE(10))
      ..add(ascii.encode('image/jpeg'))
      ..add(_u32BE(0)) // empty desc
      ..add(Uint8List(16)) // w, h, depth, colors
      ..add(_u32BE(_fakeJpeg.length))
      ..add(_fakeJpeg);
    final pic = picBlock.takeBytes();

    final flac = BytesBuilder()
      ..add('fLaC'.codeUnits)
      ..add([0x04, (vc.length >> 16) & 0xFF, (vc.length >> 8) & 0xFF, vc.length & 0xFF])
      ..add(vc)
      ..add([0x86, (pic.length >> 16) & 0xFF, (pic.length >> 8) & 0xFF, pic.length & 0xFF])
      ..add(pic);

    final f = File('${tmpDir.path}/Softly.flac')..writeAsBytesSync(flac.takeBytes());
    final tags = EmbeddedTagReader.readSync(f.path);
    expect(tags.artist, 'Karan Aujla');
    expect(tags.title, 'Softly');

    final art = EmbeddedTagReader.readArtworkSync(f.path);
    expect(art, _fakeJpeg);
  });

  test('reads Ogg Opus OpusTags and rejects pure domain spam', () {
    final vc = BytesBuilder()
      ..add(_u32LE(4))
      ..add('opus'.codeUnits)
      ..add(_u32LE(2));
    for (final c in ['ARTIST=PagalWorld.Com', 'ALBUMARTIST=Sidhu Moose Wala']) {
      final b = utf8.encode(c);
      vc.add(_u32LE(b.length));
      vc.add(b);
    }
    final ogg = BytesBuilder()
      ..add('OggS'.codeUnits)
      ..add(Uint8List(24))
      ..add('OpusTags'.codeUnits)
      ..add(vc.takeBytes());

    final f = File('${tmpDir.path}/295.opus')..writeAsBytesSync(ogg.takeBytes());
    final tags = EmbeddedTagReader.readSync(f.path);
    expect(tags.artist, isNull);
    expect(tags.bestArtist, 'Sidhu Moose Wala');
  });
}
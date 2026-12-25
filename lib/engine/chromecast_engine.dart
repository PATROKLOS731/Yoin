import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:path/path.dart' as p;
import 'folder_scanner.dart';

class ChromecastDevice {
  const ChromecastDevice({
    required this.name,
    required this.model,
    required this.host,
    required this.port,
  });

  final String name;
  final String model;
  final String host;
  final int port;
}

/// Pure-Dart Google Cast (Chromecast / Google TV / Nest Speaker) engine.
/// Uses mDNS (_googlecast._tcp.local) discovery + native CastV2 TLS Protobuf framing
/// + embedded HTTP Range server to cast local FLAC/MP3/WAV with zero Play Services bloat.
class ChromecastEngine {
  ChromecastEngine._();
  static final ChromecastEngine instance = ChromecastEngine._();

  static const _nsConnection = 'urn:x-cast:com.google.cast.tp.connection';
  static const _nsHeartbeat = 'urn:x-cast:com.google.cast.tp.heartbeat';
  static const _nsReceiver = 'urn:x-cast:com.google.cast.receiver';
  static const _nsMedia = 'urn:x-cast:com.google.cast.media';
  static const _defaultMediaAppId = 'CC1AD845';
  static const _senderId = 'sender-yoin-0';

  SecureSocket? _socket;
  HttpServer? _mediaServer;
  File? _activeFile;
  ChromecastDevice? _activeDevice;
  String? _transportId;
  int? _mediaSessionId;
  int _reqId = 1;
  Timer? _heartbeatTimer;
  final BytesBuilder _rxBuf = BytesBuilder(copy: false);
  final _incoming = StreamController<Map<String, dynamic>>.broadcast();

  ChromecastDevice? get activeDevice => _activeDevice;
  bool get isCasting => _activeDevice != null && _socket != null;

  /// Discovers Chromecast / Google TV / Nest Audio devices on LAN via mDNS UDP 5353.
  Future<List<ChromecastDevice>> discover({
    Duration timeout = const Duration(seconds: 3),
  }) async {
    final found = <String, ChromecastDevice>{};
    RawDatagramSocket? sock;
    try {
      sock = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        0,
        reuseAddress: true,
      );
      sock.broadcastEnabled = true;

      final query = _buildMdnsPtrQuery('_googlecast._tcp.local');
      sock.send(query, InternetAddress('224.0.0.251'), 5353);

      final completer = Completer<void>();
      final timer = Timer(timeout, () {
        if (!completer.isCompleted) completer.complete();
      });

      final sub = sock.listen((ev) {
        if (ev != RawSocketEvent.read) return;
        final dg = sock?.receive();
        if (dg == null || dg.data.length < 16) return;
        final parsed = _parseMdnsCastPacket(dg.data, dg.address.address);
        if (parsed != null) {
          found['${parsed.host}:${parsed.port}'] = parsed;
        }
      });

      await completer.future;
      timer.cancel();
      await sub.cancel();
    } catch (_) {
    } finally {
      sock?.close();
    }
    return found.values.toList(growable: false);
  }

  /// Connects via CastV2 TLS, launches Default Media Receiver, and casts [track].
  Future<void> castTrack({
    required ChromecastDevice device,
    required YoinTrack track,
  }) async {
    final file = File(track.playbackPath);
    if (!file.existsSync()) {
      throw Exception('Audio file does not exist on disk.');
    }

    await disconnect();
    final streamUrl = await _ensureMediaServer(file);
    final mime = _mimeForPath(file.path);

    final sock = await SecureSocket.connect(
      device.host,
      device.port,
      onBadCertificate: (_) => true,
      timeout: const Duration(seconds: 6),
    );
    _socket = sock;
    _activeDevice = device;
    _rxBuf.clear();

    sock.listen(
      _onSocketBytes,
      onError: (_) => disconnect(),
      onDone: () => disconnect(),
    );

    _sendCastMsg('receiver-0', _nsConnection, {'type': 'CONNECT'});

    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      _sendCastMsg('receiver-0', _nsHeartbeat, {'type': 'PING'});
    });

    final launchId = _reqId++;
    final transportCompleter = Completer<String>();
    final launchSub = _incoming.stream.listen((msg) {
      if (msg['type'] == 'RECEIVER_STATUS') {
        final status = msg['status'];
        if (status is Map) {
          final apps = status['applications'];
          if (apps is List && apps.isNotEmpty) {
            final app = apps.first;
            if (app is Map && app['transportId'] is String) {
              if (!transportCompleter.isCompleted) {
                transportCompleter.complete(app['transportId'] as String);
              }
            }
          }
        }
      }
    });

    _sendCastMsg('receiver-0', _nsReceiver, {
      'type': 'LAUNCH',
      'appId': _defaultMediaAppId,
      'requestId': launchId,
    });

    String transportId;
    try {
      transportId =
          await transportCompleter.future.timeout(const Duration(seconds: 8));
    } finally {
      await launchSub.cancel();
    }

    _transportId = transportId;
    _sendCastMsg(transportId, _nsConnection, {'type': 'CONNECT'});

    final loadId = _reqId++;
    final mediaSub = _incoming.stream.listen((msg) {
      if (msg['type'] == 'MEDIA_STATUS') {
        final list = msg['status'];
        if (list is List && list.isNotEmpty && list.first is Map) {
          final sid = (list.first as Map)['mediaSessionId'];
          if (sid is num) _mediaSessionId = sid.toInt();
        }
      }
    });

    _sendCastMsg(transportId, _nsMedia, {
      'type': 'LOAD',
      'requestId': loadId,
      'autoplay': true,
      'currentTime': 0,
      'media': {
        'contentId': streamUrl,
        'streamType': 'BUFFERED',
        'contentType': mime,
        'metadata': {
          'metadataType': 3,
          'title': track.title,
          'artist': track.artistOverride ?? 'Yoin',
          'albumName': track.albumOverride ?? p.basename(track.folderPath),
        },
      },
    });

    await Future<void>.delayed(const Duration(milliseconds: 600));
    await mediaSub.cancel();
  }

  Future<void> pause() async {
    final tid = _transportId;
    final sid = _mediaSessionId;
    if (tid == null || sid == null) return;
    _sendCastMsg(tid, _nsMedia, {
      'type': 'PAUSE',
      'mediaSessionId': sid,
      'requestId': _reqId++,
    });
  }

  Future<void> resume() async {
    final tid = _transportId;
    final sid = _mediaSessionId;
    if (tid == null || sid == null) return;
    _sendCastMsg(tid, _nsMedia, {
      'type': 'PLAY',
      'mediaSessionId': sid,
      'requestId': _reqId++,
    });
  }

  Future<void> seek(Duration pos) async {
    final tid = _transportId;
    final sid = _mediaSessionId;
    if (tid == null || sid == null) return;
    _sendCastMsg(tid, _nsMedia, {
      'type': 'SEEK',
      'mediaSessionId': sid,
      'currentTime': pos.inMilliseconds / 1000.0,
      'requestId': _reqId++,
    });
  }

  Future<void> disconnect() async {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    try {
      if (_transportId != null && _socket != null) {
        _sendCastMsg(_transportId!, _nsConnection, {'type': 'CLOSE'});
      }
    } catch (_) {}
    try {
      await _socket?.close();
    } catch (_) {}
    _socket = null;
    _transportId = null;
    _mediaSessionId = null;
    _activeDevice = null;
    try {
      await _mediaServer?.close(force: true);
    } catch (_) {}
    _mediaServer = null;
  }

  void _onSocketBytes(Uint8List chunk) {
    _rxBuf.add(chunk);
    var all = _rxBuf.toBytes();
    while (all.length >= 4) {
      final bd = ByteData.sublistView(all);
      final len = bd.getUint32(0, Endian.big);
      if (len <= 0 || len > 512 * 1024) {
        _rxBuf.clear();
        return;
      }
      if (all.length < 4 + len) break;
      final frame = all.sublist(4, 4 + len);
      final rest = all.sublist(4 + len);
      _rxBuf.clear();
      if (rest.isNotEmpty) _rxBuf.add(rest);
      all = rest;

      final decoded = _decodeCastProtobuf(frame);
      if (decoded != null) {
        if (decoded['type'] == 'PING') {
          _sendCastMsg('receiver-0', _nsHeartbeat, {'type': 'PONG'});
        } else {
          _incoming.add(decoded);
        }
      }
    }
  }

  void _sendCastMsg(
    String destinationId,
    String namespace,
    Map<String, dynamic> payload,
  ) {
    final sock = _socket;
    if (sock == null) return;
    try {
      final body = _encodeCastProtobuf(
        sourceId: _senderId,
        destinationId: destinationId,
        namespace: namespace,
        payloadUtf8: jsonEncode(payload),
      );
      final hdr = ByteData(4)..setUint32(0, body.length, Endian.big);
      sock.add(hdr.buffer.asUint8List());
      sock.add(body);
    } catch (_) {}
  }

  static Uint8List _encodeCastProtobuf({
    required String sourceId,
    required String destinationId,
    required String namespace,
    required String payloadUtf8,
  }) {
    final b = BytesBuilder(copy: false);
    void writeVarint(int v) {
      var x = v;
      while (x >= 0x80) {
        b.addByte((x & 0x7F) | 0x80);
        x >>= 7;
      }
      b.addByte(x & 0x7F);
    }

    void writeStr(int fieldNum, String s) {
      final bytes = utf8.encode(s);
      writeVarint((fieldNum << 3) | 2);
      writeVarint(bytes.length);
      b.add(bytes);
    }

    writeVarint((1 << 3) | 0);
    writeVarint(0);
    writeStr(2, sourceId);
    writeStr(3, destinationId);
    writeStr(4, namespace);
    writeVarint((5 << 3) | 0);
    writeVarint(0);
    writeStr(6, payloadUtf8);
    return b.toBytes();
  }

  static Map<String, dynamic>? _decodeCastProtobuf(Uint8List data) {
    var pos = 0;
    int readVarint() {
      var res = 0;
      var shift = 0;
      while (pos < data.length) {
        final byte = data[pos++];
        res |= (byte & 0x7F) << shift;
        if ((byte & 0x80) == 0) break;
        shift += 7;
      }
      return res;
    }

    String? payloadUtf8;
    while (pos < data.length) {
      final tag = readVarint();
      final field = tag >> 3;
      final wire = tag & 0x07;
      if (wire == 0) {
        readVarint();
      } else if (wire == 2) {
        final len = readVarint();
        if (pos + len > data.length) break;
        if (field == 6) {
          payloadUtf8 = utf8.decode(
            data.sublist(pos, pos + len),
            allowMalformed: true,
          );
        }
        pos += len;
      } else {
        break;
      }
    }
    if (payloadUtf8 == null || payloadUtf8.isEmpty) return null;
    try {
      final parsed = jsonDecode(payloadUtf8);
      if (parsed is Map) return Map<String, dynamic>.from(parsed);
    } catch (_) {}
    return null;
  }

  static Uint8List _buildMdnsPtrQuery(String domain) {
    final b = BytesBuilder(copy: false);
    b.add(const [0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0]);
    for (final label in domain.split('.')) {
      final bytes = ascii.encode(label);
      b.addByte(bytes.length);
      b.add(bytes);
    }
    b.addByte(0);
    b.add(const [0, 12, 0, 1]);
    return b.toBytes();
  }

  static ChromecastDevice? _parseMdnsCastPacket(Uint8List data, String ip) {
    final text = latin1.decode(data, allowInvalid: true);
    if (!text.contains('googlecast') && !text.contains('fn=')) return null;
    final fnMatch = RegExp(r'fn=([^\x00-\x1F]{1,48})').firstMatch(text);
    final mdMatch = RegExp(r'md=([^\x00-\x1F]{1,36})').firstMatch(text);
    final name = fnMatch?.group(1)?.trim();
    if (name == null || name.isEmpty) return null;
    return ChromecastDevice(
      name: name,
      model: mdMatch?.group(1)?.trim() ?? 'Google Cast',
      host: ip,
      port: 8009,
    );
  }

  String _mimeForPath(String filePath) {
    switch (p.extension(filePath).toLowerCase()) {
      case '.flac':
        return 'audio/flac';
      case '.mp3':
        return 'audio/mpeg';
      case '.wav':
        return 'audio/wav';
      case '.m4a':
      case '.aac':
      case '.alac':
        return 'audio/mp4';
      case '.ogg':
      case '.opus':
        return 'audio/ogg';
      default:
        return 'audio/mpeg';
    }
  }

  Future<String> _ensureMediaServer(File file) async {
    _activeFile = file;
    if (_mediaServer == null) {
      final server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
      _mediaServer = server;
      server.listen((req) async {
        final f = _activeFile;
        if (f == null || !f.existsSync()) {
          req.response.statusCode = HttpStatus.notFound;
          await req.response.close();
          return;
        }
        final totalLen = await f.length();
        req.response.headers.set('Access-Control-Allow-Origin', '*');
        req.response.headers
            .set(HttpHeaders.contentTypeHeader, _mimeForPath(f.path));
        req.response.headers.set('Accept-Ranges', 'bytes');

        final rangeHdr = req.headers.value(HttpHeaders.rangeHeader);
        if (rangeHdr != null && rangeHdr.startsWith('bytes=')) {
          final spec = rangeHdr.substring(6).split('-');
          final start = int.tryParse(spec[0]) ?? 0;
          final end = (spec.length > 1 && spec[1].isNotEmpty)
              ? (int.tryParse(spec[1]) ?? (totalLen - 1))
              : (totalLen - 1);
          final safeEnd = end.clamp(start, totalLen - 1);
          req.response.statusCode = HttpStatus.partialContent;
          req.response.headers.set(
            HttpHeaders.contentRangeHeader,
            'bytes $start-$safeEnd/$totalLen',
          );
          req.response.headers.contentLength = safeEnd - start + 1;
          await req.response.addStream(f.openRead(start, safeEnd + 1));
          await req.response.close();
          return;
        }

        req.response.headers.contentLength = totalLen;
        await req.response.addStream(f.openRead());
        await req.response.close();
      });
    }

    final ip = await _localIpv4() ?? '127.0.0.1';
    final ext = p.extension(file.path).replaceFirst('.', '');
    return 'http://$ip:${_mediaServer!.port}/cast_${DateTime.now().millisecondsSinceEpoch}.${ext.isEmpty ? 'mp3' : ext}';
  }

  static Future<String?> _localIpv4() async {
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
    } catch (_) {}
    return null;
  }
}

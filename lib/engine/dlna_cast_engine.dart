import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'folder_scanner.dart';

class DlnaCastDevice {
  const DlnaCastDevice({
    required this.friendlyName,
    required this.location,
    required this.ip,
    required this.avTransportControlUrl,
    this.manufacturer = '',
  });

  final String friendlyName;
  final String location;
  final String ip;
  final String avTransportControlUrl;
  final String manufacturer;

  bool get canCast => avTransportControlUrl.isNotEmpty;
}

/// Complete pure-Dart UPnP / DLNA Audio Casting Engine.
/// Discovers LAN speakers/AVRs/TVs, resolves their AVTransport SOAP endpoint,
/// streams local audio via an embedded HTTP Range server, and controls playback.
class DlnaCastEngine {
  DlnaCastEngine._();
  static final DlnaCastEngine instance = DlnaCastEngine._();

  HttpServer? _mediaServer;
  File? _activeFile;
  DlnaCastDevice? _activeDevice;
  String? _activeStreamUrl;

  DlnaCastDevice? get activeDevice => _activeDevice;
  bool get isCasting => _activeDevice != null && _mediaServer != null;

  static final RegExp _friendlyNameRe = RegExp(
    r'<friendlyName>(.*?)</friendlyName>',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _manufacturerRe = RegExp(
    r'<manufacturer>(.*?)</manufacturer>',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _serviceRe = RegExp(
    r'<service>([\s\S]*?)</service>',
    caseSensitive: false,
  );
  static final RegExp _controlUrlRe = RegExp(
    r'<controlURL>(.*?)</controlURL>',
    caseSensitive: false,
    dotAll: true,
  );

  Future<List<DlnaCastDevice>> discoverRenderers({
    Duration timeout = const Duration(seconds: 3),
  }) async {
    final locations = <String, String>{};
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;

      const targets = [
        'urn:schemas-upnp-org:device:MediaRenderer:1',
        'urn:schemas-upnp-org:service:AVTransport:1',
      ];
      final mcast = InternetAddress('239.255.255.250');
      for (final st in targets) {
        final msg = 'M-SEARCH * HTTP/1.1\r\n'
            'HOST: 239.255.255.250:1900\r\n'
            'MAN: "ssdp:discover"\r\n'
            'MX: 2\r\n'
            'ST: $st\r\n\r\n';
        socket.send(utf8.encode(msg), mcast, 1900);
      }

      final completer = Completer<void>();
      final timer = Timer(timeout, () {
        if (!completer.isCompleted) completer.complete();
      });

      final sub = socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final dg = socket?.receive();
        if (dg == null) return;
        final raw = utf8.decode(dg.data, allowMalformed: true);
        for (final line in raw.split('\r\n')) {
          if (line.toLowerCase().startsWith('location:')) {
            final loc = line.substring(9).trim();
            if (loc.isNotEmpty) locations[loc] = dg.address.address;
          }
        }
      });

      await completer.future;
      timer.cancel();
      await sub.cancel();
    } catch (_) {
    } finally {
      socket?.close();
    }

    final devices = <DlnaCastDevice>[];
    for (final e in locations.entries) {
      final parsed = await _fetchDeviceDescription(e.key, e.value);
      if (parsed != null && parsed.canCast) {
        devices.add(parsed);
      }
    }
    return devices;
  }

  Future<DlnaCastDevice?> _fetchDeviceDescription(
    String location,
    String ip,
  ) async {
    final uri = Uri.tryParse(location);
    if (uri == null) return null;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
    try {
      final req = await client.getUrl(uri);
      final resp = await req.close().timeout(const Duration(seconds: 4));
      if (resp.statusCode != 200) return null;
      final xml = await utf8.decoder.bind(resp).join();

      final friendly =
          _friendlyNameRe.firstMatch(xml)?.group(1)?.trim() ?? 'DLNA Renderer ($ip)';
      final mfg = _manufacturerRe.firstMatch(xml)?.group(1)?.trim() ?? '';

      String controlUrl = '';
      for (final svc in _serviceRe.allMatches(xml)) {
        final block = svc.group(1) ?? '';
        if (block.contains('AVTransport')) {
          final rawCtrl = _controlUrlRe.firstMatch(block)?.group(1)?.trim() ?? '';
          if (rawCtrl.isNotEmpty) {
            controlUrl = uri.resolve(rawCtrl).toString();
            break;
          }
        }
      }

      return DlnaCastDevice(
        friendlyName: friendly,
        location: location,
        ip: ip,
        avTransportControlUrl: controlUrl,
        manufacturer: mfg,
      );
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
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
        final mime = _mimeForPath(f.path);
        req.response.headers.set(HttpHeaders.contentTypeHeader, mime);
        req.response.headers.set('Accept-Ranges', 'bytes');
        req.response.headers.set('transferMode.dlna.org', 'Streaming');
        req.response.headers.set(
          'contentFeatures.dlna.org',
          'DLNA.ORG_OP=01;DLNA.ORG_CI=0;DLNA.ORG_FLAGS=01700000000000000000000000000000',
        );

        if (req.method == 'HEAD') {
          req.response.headers.contentLength = totalLen;
          await req.response.close();
          return;
        }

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
    final url =
        'http://$ip:${_mediaServer!.port}/yoin_stream_${DateTime.now().millisecondsSinceEpoch}.${ext.isEmpty ? 'mp3' : ext}';
    _activeStreamUrl = url;
    return url;
  }

  /// Casts a local [track] directly to [device] and starts playback immediately.
  Future<void> castTrack({
    required DlnaCastDevice device,
    required YoinTrack track,
  }) async {
    final file = File(track.playbackPath);
    if (!file.existsSync()) {
      throw Exception('Track file not found on disk.');
    }
    final streamUrl = await _ensureMediaServer(file);
    final mime = _mimeForPath(file.path);
    final escTitle = _xmlEscape(track.title);
    final escArtist = _xmlEscape(track.artistOverride ?? 'Yoin');
    final escUrl = _xmlEscape(streamUrl);

    final didl = '<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/" '
        'xmlns:dc="http://purl.org/dc/elements/1.1/" '
        'xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/">'
        '<item id="1" parentID="0" restricted="1">'
        '<dc:title>$escTitle</dc:title>'
        '<upnp:artist>$escArtist</upnp:artist>'
        '<upnp:class>object.item.audioItem.musicTrack</upnp:class>'
        '<res protocolInfo="http-get:*:$mime:*">$escUrl</res>'
        '</item></DIDL-Lite>';

    await _sendSoap(
      controlUrl: device.avTransportControlUrl,
      action: 'SetAVTransportURI',
      bodyXml: '<u:SetAVTransportURI xmlns:u="urn:schemas-upnp-org:service:AVTransport:1">'
          '<InstanceID>0</InstanceID>'
          '<CurrentURI>$escUrl</CurrentURI>'
          '<CurrentURIMetaData>${_xmlEscape(didl)}</CurrentURIMetaData>'
          '</u:SetAVTransportURI>',
    );

    await _sendSoap(
      controlUrl: device.avTransportControlUrl,
      action: 'Play',
      bodyXml: '<u:Play xmlns:u="urn:schemas-upnp-org:service:AVTransport:1">'
          '<InstanceID>0</InstanceID><Speed>1</Speed></u:Play>',
    );

    _activeDevice = device;
  }

  Future<void> pause() async {
    final dev = _activeDevice;
    if (dev == null) return;
    await _sendSoap(
      controlUrl: dev.avTransportControlUrl,
      action: 'Pause',
      bodyXml: '<u:Pause xmlns:u="urn:schemas-upnp-org:service:AVTransport:1">'
          '<InstanceID>0</InstanceID></u:Pause>',
    );
  }

  Future<void> resume() async {
    final dev = _activeDevice;
    if (dev == null) return;
    await _sendSoap(
      controlUrl: dev.avTransportControlUrl,
      action: 'Play',
      bodyXml: '<u:Play xmlns:u="urn:schemas-upnp-org:service:AVTransport:1">'
          '<InstanceID>0</InstanceID><Speed>1</Speed></u:Play>',
    );
  }

  Future<void> seek(Duration pos) async {
    final dev = _activeDevice;
    if (dev == null) return;
    final h = pos.inHours.toString().padLeft(2, '0');
    final m = (pos.inMinutes % 60).toString().padLeft(2, '0');
    final s = (pos.inSeconds % 60).toString().padLeft(2, '0');
    await _sendSoap(
      controlUrl: dev.avTransportControlUrl,
      action: 'Seek',
      bodyXml: '<u:Seek xmlns:u="urn:schemas-upnp-org:service:AVTransport:1">'
          '<InstanceID>0</InstanceID><Unit>REL_TIME</Unit>'
          '<Target>$h:$m:$s</Target></u:Seek>',
    );
  }

  Future<void> stopCasting() async {
    final dev = _activeDevice;
    if (dev != null) {
      try {
        await _sendSoap(
          controlUrl: dev.avTransportControlUrl,
          action: 'Stop',
          bodyXml: '<u:Stop xmlns:u="urn:schemas-upnp-org:service:AVTransport:1">'
              '<InstanceID>0</InstanceID></u:Stop>',
        );
      } catch (_) {}
    }
    _activeDevice = null;
    _activeStreamUrl = null;
    try {
      await _mediaServer?.close(force: true);
    } catch (_) {}
    _mediaServer = null;
  }

  String? get activeStreamUrl => _activeStreamUrl;

  Future<void> _sendSoap({
    required String controlUrl,
    required String action,
    required String bodyXml,
  }) async {
    final envelope = '<?xml version="1.0" encoding="utf-8"?>'
        '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" '
        's:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">'
        '<s:Body>$bodyXml</s:Body></s:Envelope>';

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final req = await client.postUrl(Uri.parse(controlUrl));
      req.headers.set(
        HttpHeaders.contentTypeHeader,
        'text/xml; charset="utf-8"',
      );
      req.headers.set(
        'SOAPACTION',
        '"urn:schemas-upnp-org:service:AVTransport:1#$action"',
      );
      req.write(envelope);
      final resp = await req.close().timeout(const Duration(seconds: 6));
      await resp.drain<void>();
      if (resp.statusCode >= 400) {
        throw Exception('DLNA $action failed (HTTP ${resp.statusCode})');
      }
    } finally {
      client.close(force: true);
    }
  }

  static String _xmlEscape(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');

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

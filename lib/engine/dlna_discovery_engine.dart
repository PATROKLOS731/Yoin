import 'dart:async';
import 'dart:convert';
import 'dart:io';

class DlnaRendererDevice {
  const DlnaRendererDevice({
    required this.name,
    required this.location,
    required this.server,
    required this.ip,
  });

  final String name;
  final String location;
  final String server;
  final String ip;
}

/// Pure-Dart SSDP (UPnP/DLNA) multicast discovery for local cast/audio renderers.
class DlnaDiscoveryEngine {
  static Future<List<DlnaRendererDevice>> discover({
    Duration timeout = const Duration(seconds: 3),
  }) async {
    final found = <String, DlnaRendererDevice>{};
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;

      const targets = [
        'urn:schemas-upnp-org:device:MediaRenderer:1',
        'urn:dial-multiscreen-org:service:dial:1',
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
        String? location;
        String server = 'UPnP / DLNA Renderer';
        for (final line in raw.split('\r\n')) {
          final lower = line.toLowerCase();
          if (lower.startsWith('location:')) {
            location = line.substring(9).trim();
          } else if (lower.startsWith('server:')) {
            server = line.substring(7).trim();
          }
        }
        if (location != null && !found.containsKey(location)) {
          final host = Uri.tryParse(location)?.host ?? dg.address.address;
          found[location] = DlnaRendererDevice(
            name: '$server ($host)',
            location: location,
            server: server,
            ip: dg.address.address,
          );
        }
      });

      await completer.future;
      timer.cancel();
      await sub.cancel();
    } catch (_) {
    } finally {
      socket?.close();
    }

    return found.values.toList(growable: false);
  }
}

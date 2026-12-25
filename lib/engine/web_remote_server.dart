import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:path/path.dart' as p;
import 'folder_scanner.dart';

class WebRemoteSnapshot {
  const WebRemoteSnapshot({
    required this.title,
    required this.artist,
    required this.telemetry,
    required this.isPlaying,
    required this.isFavorite,
    required this.isShuffle,
    required this.repeatMode,
    required this.positionMs,
    required this.durationMs,
    required this.currentIndex,
    required this.queue,
    this.artBytes,
    this.activeFilePath,
  });

  final String title;
  final String artist;
  final String telemetry;
  final bool isPlaying;
  final bool isFavorite;
  final bool isShuffle;
  final String repeatMode;
  final int positionMs;
  final int durationMs;
  final int currentIndex;
  final List<YoinTrack> queue;
  final Uint8List? artBytes;
  final String? activeFilePath;
}

/// Embedded LAN Web Remote & Multi-Device Browser Audio Receiver.
/// Open `http://<device-ip>:8766` from any phone, tablet, laptop, or TV on Wi-Fi
/// to control Yoin (Play/Pause/Next/Prev/Shuffle/Repeat/Queue) or listen in browser!
class YoinWebRemoteServer {
  YoinWebRemoteServer._();
  static final YoinWebRemoteServer instance = YoinWebRemoteServer._();

  HttpServer? _server;
  String? _url;

  bool get isRunning => _server != null;
  String? get url => _url;

  Future<String> start({
    int port = 8766,
    required WebRemoteSnapshot Function() getSnapshot,
    required Future<void> Function(String action, int? index) onCommand,
  }) async {
    await stop();
    final server = await HttpServer.bind(InternetAddress.anyIPv4, port);
    final ip = await _localIpv4() ?? '127.0.0.1';
    _server = server;
    _url = 'http://$ip:$port';

    server.listen((req) async {
      try {
        final path = req.uri.path;
        if (path == '/' || path == '/index.html') {
          req.response.headers.contentType = ContentType.html;
          req.response.write(_webDeckHtml);
          await req.response.close();
          return;
        }

        if (path == '/api/state') {
          final snap = getSnapshot();
          req.response.headers.contentType = ContentType.json;
          req.response.write(jsonEncode({
            'title': snap.title,
            'artist': snap.artist,
            'telemetry': snap.telemetry,
            'isPlaying': snap.isPlaying,
            'isFavorite': snap.isFavorite,
            'isShuffle': snap.isShuffle,
            'repeatMode': snap.repeatMode,
            'positionMs': snap.positionMs,
            'durationMs': snap.durationMs,
            'currentIndex': snap.currentIndex,
            'hasArt': snap.artBytes != null && snap.artBytes!.isNotEmpty,
            'canStream': snap.activeFilePath != null &&
                File(snap.activeFilePath!).existsSync(),
            'queue': [
              for (var i = 0; i < snap.queue.length && i < 60; i++)
                {
                  'index': i,
                  'title': snap.queue[i].title,
                  'artist': snap.queue[i].artistOverride ??
                      p.basename(snap.queue[i].folderPath),
                  'ext': snap.queue[i].extension,
                  'isCurrent': i == snap.currentIndex,
                },
            ],
          }));
          await req.response.close();
          return;
        }

        if (path == '/api/art') {
          final art = getSnapshot().artBytes;
          if (art == null || art.isEmpty) {
            req.response.statusCode = HttpStatus.notFound;
          } else {
            req.response.headers.contentType = ContentType('image', 'jpeg');
            req.response.add(art);
          }
          await req.response.close();
          return;
        }

        if (path == '/api/stream') {
          final fp = getSnapshot().activeFilePath;
          if (fp == null || !File(fp).existsSync()) {
            req.response.statusCode = HttpStatus.notFound;
            await req.response.close();
            return;
          }
          final f = File(fp);
          final len = await f.length();
          req.response.headers.set(HttpHeaders.contentTypeHeader, _mimeFor(fp));
          req.response.headers.set('Accept-Ranges', 'bytes');
          req.response.headers.contentLength = len;
          await req.response.addStream(f.openRead());
          await req.response.close();
          return;
        }

        if (path == '/api/cmd') {
          final action = req.uri.queryParameters['action'] ?? '';
          final idx = int.tryParse(req.uri.queryParameters['index'] ?? '');
          if (action.isNotEmpty) {
            await onCommand(action, idx);
          }
          req.response.headers.contentType = ContentType.json;
          req.response.write('{"ok":true}');
          await req.response.close();
          return;
        }

        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
      } catch (_) {
        try {
          req.response.statusCode = HttpStatus.internalServerError;
          await req.response.close();
        } catch (_) {}
      }
    });

    return _url!;
  }

  Future<void> stop() async {
    try {
      await _server?.close(force: true);
    } catch (_) {}
    _server = null;
    _url = null;
  }

  static String _mimeFor(String fp) {
    switch (p.extension(fp).toLowerCase()) {
      case '.flac':
        return 'audio/flac';
      case '.wav':
        return 'audio/wav';
      case '.m4a':
      case '.aac':
        return 'audio/mp4';
      case '.ogg':
      case '.opus':
        return 'audio/ogg';
      default:
        return 'audio/mpeg';
    }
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

  static const _webDeckHtml = r'''<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Yoin Web Deck</title>
<style>
  *{box-sizing:border-box;font-family:system-ui,-apple-system,sans-serif}
  body{margin:0;background:#090B10;color:#fff;padding:16px;max-width:560px;margin:auto}
  .card{background:#12151F;border:1px solid #D4AF3744;border-radius:16px;padding:16px}
  .top{display:flex;gap:14px;align-items:center}
  .art{width:76px;height:76px;border-radius:12px;object-fit:cover;background:#1d2232}
  .meta{flex:1;min-width:0}
  .badge{font-family:monospace;font-size:11px;color:#D4AF37;font-weight:700}
  .title{font-size:17px;font-weight:800;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;margin-top:3px}
  .artist{font-size:13px;color:#9aa3b2;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
  .bar{height:4px;background:#ffffff1a;border-radius:4px;margin:14px 0;overflow:hidden}
  .fill{height:100%;background:#D4AF37;width:0%;transition:width .3s}
  .ctrls{display:flex;justify-content:center;gap:12px;align-items:center}
  button{background:#1c2130;color:#fff;border:1px solid #ffffff22;border-radius:10px;padding:10px 14px;font-weight:700;cursor:pointer}
  button.play{background:#D4AF37;color:#000;border-color:#D4AF37;padding:12px 22px;font-size:15px}
  button.on{border-color:#D4AF37;color:#D4AF37}
  .qhead{font-family:monospace;font-size:11px;color:#9aa3b2;margin:18px 0 8px;display:flex;justify-content:space-between}
  .qrow{display:flex;align-items:center;padding:9px 8px;border-bottom:1px solid #ffffff12;cursor:pointer}
  .qrow.cur{background:#D4AF3722;color:#D4AF37;border-radius:8px}
  .qi{font-family:monospace;width:28px;font-size:11px;opacity:.7}
  .qt{flex:1;min-width:0;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;font-size:13px;font-weight:600}
  .qe{font-family:monospace;font-size:10px;opacity:.6;margin-left:8px}
  audio{width:100%;margin-top:12px;display:none}
</style>
</head>
<body>
<div class="card">
  <div class="top">
    <img id="art" class="art" alt="">
    <div class="meta">
      <div id="badge" class="badge">YOIN WEB DECK</div>
      <div id="title" class="title">Connecting...</div>
      <div id="artist" class="artist"></div>
    </div>
  </div>
  <div class="bar"><div id="fill" class="fill"></div></div>
  <div class="ctrls">
    <button id="shuf" onclick="cmd('shuffle')">SHUF</button>
    <button onclick="cmd('prev')">PREV</button>
    <button id="pp" class="play" onclick="cmd('playPause')">PLAY</button>
    <button onclick="cmd('next')">NEXT</button>
    <button id="rep" onclick="cmd('repeat')">REP</button>
    <button id="fav" onclick="cmd('fav')">FAV</button>
  </div>
  <div style="margin-top:10px;text-align:center">
    <button onclick="listenHere()" style="font-size:11px;padding:6px 12px">Stream Active Track In This Browser</button>
  </div>
  <audio id="aud" controls></audio>
</div>
<div class="qhead"><span id="qtitle">QUEUE</span><span>TAP TO PLAY</span></div>
<div id="queue"></div>
<script>
let lastTrack='';
async function cmd(a,idx){await fetch('/api/cmd?action='+a+(idx!=null?'&index='+idx:''));poll();}
function listenHere(){const a=document.getElementById('aud');a.style.display='block';a.src='/api/stream?t='+Date.now();a.play();}
async function poll(){
  try{
    const r=await fetch('/api/state');const s=await r.json();
    document.getElementById('badge').textContent='YOIN // '+(s.telemetry||'LOCAL');
    document.getElementById('title').textContent=s.title;
    document.getElementById('artist').textContent=s.artist;
    document.getElementById('pp').textContent=s.isPlaying?'PAUSE':'PLAY';
    document.getElementById('shuf').className=s.isShuffle?'on':'';
    document.getElementById('rep').className=s.repeatMode!=='none'?'on':'';
    document.getElementById('rep').textContent=s.repeatMode==='single'?'REP1':'REP';
    document.getElementById('fav').className=s.isFavorite?'on':'';
    const pct=s.durationMs>0?Math.min(100,(s.positionMs/s.durationMs)*100):0;
    document.getElementById('fill').style.width=pct+'%';
    if(s.title!==lastTrack&&s.hasArt){lastTrack=s.title;document.getElementById('art').src='/api/art?t='+Date.now();}
    document.getElementById('qtitle').textContent='QUEUE ('+(s.currentIndex+1)+' / '+s.queue.length+')';
    const qEl=document.getElementById('queue');
    qEl.innerHTML=s.queue.map(q=>`<div class="qrow ${q.isCurrent?'cur':''}" onclick="cmd('jump',${q.index})"><div class="qi">${q.isCurrent?'*':String(q.index+1).padStart(2,'0')}</div><div class="qt">${q.title}</div><div class="qe">${q.ext}</div></div>`).join('');
  }catch(e){}
}
poll();setInterval(poll,1500);
</script>
</body>
</html>''';
}

import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;

class WifiDropServer {
  HttpServer? _server;
  String? _url;
  int _uploadedCount = 0;

  String? get url => _url;
  int get uploadedCount => _uploadedCount;
  bool get isRunning => _server != null;

  Future<String?> start({
    required String targetDirPath,
    required void Function(String relativeFile, int count) onFileReceived,
    int port = 8765,
  }) async {
    await stop();
    _uploadedCount = 0;

    final ip = await _findLocalIp();
    if (ip == null) return null;

    _server = await HttpServer.bind(InternetAddress.anyIPv4, port, shared: true);
    _url = 'http://$ip:$port';

    _server!.listen((req) async {
      try {
        if (req.method == 'GET' && req.uri.path == '/') {
          req.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.html
            ..write(_buildWebUi(p.basename(targetDirPath)));
          await req.response.close();
          return;
        }

        if (req.method == 'POST' && req.uri.path == '/upload') {
          final rawRel = req.headers.value('x-yoin-path') ?? '';
          final decodedRel = Uri.decodeComponent(rawRel).replaceAll('\\', '/');
          final safeParts = decodedRel
              .split('/')
              .where((seg) => seg.isNotEmpty && seg != '.' && seg != '..')
              .toList();

          if (safeParts.isEmpty) {
            req.response
              ..statusCode = HttpStatus.badRequest
              ..write('Invalid file path');
            await req.response.close();
            return;
          }

          final destPath = p.joinAll([targetDirPath, ...safeParts]);
          final outFile = File(destPath);
          await outFile.parent.create(recursive: true);

          final sink = outFile.openWrite();
          try {
            await for (final chunk in req) {
              sink.add(chunk);
            }
            await sink.flush();
          } finally {
            await sink.close();
          }

          _uploadedCount++;
          onFileReceived(safeParts.join('/'), _uploadedCount);

          req.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({'ok': true, 'saved': safeParts.join('/')}));
          await req.response.close();
          return;
        }

        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
      } catch (e) {
        try {
          req.response
            ..statusCode = HttpStatus.internalServerError
            ..write('Error: $e');
          await req.response.close();
        } catch (_) {}
      }
    });

    return _url;
  }

  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
    _url = null;
  }

  static Future<String?> _findLocalIp() async {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLinkLocal: false,
    );
    String? fallback;
    for (final iface in interfaces) {
      for (final addr in iface.addresses) {
        if (addr.isLoopback) continue;
        final ip = addr.address;
        if (ip.startsWith('192.168.') || ip.startsWith('10.') || ip.startsWith('172.')) {
          return ip;
        }
        fallback ??= ip;
      }
    }
    return fallback;
  }

  static String _buildWebUi(String folderName) => '''
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width,initial-scale=1" />
<title>Yoin — Wi-Fi Folder Drop</title>
<style>
  * { box-sizing: border-box; font-family: system-ui, -apple-system, sans-serif; }
  body { margin: 0; min-height: 100vh; background: radial-gradient(circle at 20% 20%, #1e1b4b, #07080d 65%); color: #fff; display: grid; place-items: center; padding: 24px; }
  .card { width: 100%; max-width: 560px; background: rgba(255,255,255,0.06); border: 1px solid rgba(255,255,255,0.14); border-radius: 24px; padding: 28px; backdrop-filter: blur(16px); }
  h1 { margin: 0 0 6px; font-size: 28px; letter-spacing: -0.5px; }
  .sub { color: rgba(255,255,255,0.65); font-size: 14px; margin-bottom: 22px; }
  .drop { border: 2px dashed rgba(34,211,238,0.45); border-radius: 18px; padding: 36px 20px; text-align: center; transition: 0.2s; background: rgba(34,211,238,0.04); }
  .drop.over { border-color: #22d3ee; background: rgba(34,211,238,0.14); transform: scale(1.01); }
  .btns { display: flex; gap: 12px; justify-content: center; margin-top: 18px; flex-wrap: wrap; }
  button { background: #fff; color: #000; border: 0; border-radius: 99px; padding: 11px 20px; font-weight: 700; cursor: pointer; }
  button.sec { background: rgba(255,255,255,0.14); color: #fff; }
  .bar-bg { height: 8px; border-radius: 99px; background: rgba(255,255,255,0.12); overflow: hidden; margin-top: 20px; display: none; }
  .bar { height: 100%; width: 0%; background: linear-gradient(90deg, #22d3ee, #818cf8); transition: width 0.2s; }
  #log { margin-top: 14px; max-height: 180px; overflow-y: auto; font-size: 12px; color: rgba(255,255,255,0.75); line-height: 1.6; }
</style>
</head>
<body>
  <div class="card">
    <h1>Yoin <span style="opacity:.45;font-weight:400">余韻</span></h1>
    <div class="sub">Dropping directly into phone folder: <b>$folderName</b> (exact folder tree preserved)</div>
    <div class="drop" id="drop">
      <div style="font-size:16px;font-weight:700">Drag & Drop Entire Music Folders Here</div>
      <div style="font-size:13px;opacity:.65;margin-top:6px">Audio, Video, cover.jpg, and .lrc files supported</div>
      <div class="btns">
        <button onclick="document.getElementById('folderIn').click()">Pick Folder</button>
        <button class="sec" onclick="document.getElementById('fileIn').click()">Pick Files</button>
      </div>
      <input id="folderIn" type="file" webkitdirectory multiple hidden />
      <input id="fileIn" type="file" multiple hidden />
    </div>
    <div class="bar-bg" id="barBg"><div class="bar" id="bar"></div></div>
    <div id="log"></div>
  </div>
<script>
const logEl = document.getElementById('log');
const barBg = document.getElementById('barBg');
const bar = document.getElementById('bar');
const drop = document.getElementById('drop');

function addLog(msg) { logEl.innerHTML = '<div>' + msg + '</div>' + logEl.innerHTML; }

async function uploadQueue(items) {
  if (!items.length) return;
  barBg.style.display = 'block';
  let done = 0;
  for (const {file, relPath} of items) {
    const res = await fetch('/upload', {
      method: 'POST',
      headers: { 'X-Yoin-Path': encodeURIComponent(relPath) },
      body: file
    });
    done++;
    bar.style.width = Math.round((done / items.length) * 100) + '%';
    addLog((res.ok ? '✓ ' : '✗ ') + relPath);
  }
  addLog('<b>Done! Uploaded ' + done + ' files to Yoin.</b>');
}

async function traverseEntry(entry, prefix = '') {
  if (entry.isFile) {
    return new Promise(r => entry.file(f => r([{ file: f, relPath: prefix + f.name }])));
  }
  if (entry.isDirectory) {
    const reader = entry.createReader();
    const entries = await new Promise(r => reader.readEntries(r));
    let out = [];
    for (const child of entries) {
      out = out.concat(await traverseEntry(child, prefix + entry.name + '/'));
    }
    return out;
  }
  return [];
}

drop.addEventListener('dragover', e => { e.preventDefault(); drop.classList.add('over'); });
drop.addEventListener('dragleave', () => drop.classList.remove('over'));
drop.addEventListener('drop', async e => {
  e.preventDefault();
  drop.classList.remove('over');
  let items = [];
  for (const dt of e.dataTransfer.items) {
    const entry = dt.webkitGetAsEntry && dt.webkitGetAsEntry();
    if (entry) items = items.concat(await traverseEntry(entry));
  }
  uploadQueue(items);
});

document.getElementById('folderIn').onchange = e => {
  const items = [...e.target.files].map(f => ({ file: f, relPath: f.webkitRelativePath || f.name }));
  uploadQueue(items);
};
document.getElementById('fileIn').onchange = e => {
  const items = [...e.target.files].map(f => ({ file: f, relPath: f.name }));
  uploadQueue(items);
};
</script>
</body>
</html>
''';
}
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';

class YtDlpService {
  static const _channel = MethodChannel('com.yoin.app/ytdlp');

  static String get _winBinDir {
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    return '$exeDir\\bin';
  }

  /// Fetches playlist or single track metadata without downloading
  static Future<List<Map<String, dynamic>>> fetchMetadata(String url) async {
    if (Platform.isWindows) {
      final ytDlp = '$_winBinDir\\yt-dlp.exe';
      final res = await Process.run(ytDlp, ['--flat-playlist', '-J', url]);
      if (res.exitCode != 0) throw Exception('Metadata error: ${res.stderr}');
      final json = jsonDecode(res.stdout as String) as Map<String, dynamic>;
      final entries = json['entries'] as List<dynamic>?;
      return entries != null ? entries.cast<Map<String, dynamic>>() : [json];
    } else if (Platform.isAndroid) {
      final raw = await _channel.invokeMethod<String>('fetchMetadata', {'url': url});
      final json = jsonDecode(raw!) as Map<String, dynamic>;
      final entries = json['entries'] as List<dynamic>?;
      return entries != null ? entries.cast<Map<String, dynamic>>() : [json];
    }
    throw UnsupportedError('Unsupported platform');
  }

  /// Downloads audio to [outputDir] and streams progress (0.0 to 1.0)
  static Stream<double> downloadAudio({
    required String url,
    required String outputDir,
    String format = 'm4a',
  }) {
    if (Platform.isWindows) {
      return _downloadWindows(url, outputDir, format);
    } else if (Platform.isAndroid) {
      return _downloadAndroid(url, outputDir, format);
    }
    throw UnsupportedError('Unsupported platform');
  }

  static Stream<double> _downloadWindows(String url, String outputDir, String format) async* {
    final ytDlp = '$_winBinDir\\yt-dlp.exe';
    final proc = await Process.start(ytDlp, [
      '--ffmpeg-location', _winBinDir,
      '--extract-audio',
      '--audio-format', format,
      '--embed-metadata',
      '--embed-thumbnail',
      '--newline',
      '-o', '$outputDir/%(title)s.%(ext)s',
      url,
    ]);

    final regex = RegExp(r'\[download\]\s+(\d+(?:\.\d+)?)%');
    await for (final line in proc.stdout.transform(utf8.decoder).transform(const LineSplitter())) {
      final match = regex.firstMatch(line);
      if (match != null) {
        yield (double.tryParse(match.group(1)!) ?? 0.0) / 100.0;
      }
    }

    if (await proc.exitCode != 0) {
      final err = await proc.stderr.transform(utf8.decoder).join();
      throw Exception('Download failed: $err');
    }
  }

  static Stream<double> _downloadAndroid(String url, String outputDir, String format) {
    final controller = StreamController<double>();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onProgress') {
        controller.add((call.arguments as num).toDouble());
      }
    });

    _channel.invokeMethod('downloadAudio', {
      'url': url,
      'outputDir': outputDir,
      'format': format,
    }).then((_) {
      controller.close();
    }).catchError((e) {
      controller.addError(e);
      controller.close();
    });

    return controller.stream;
  }
}

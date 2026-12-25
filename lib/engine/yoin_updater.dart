import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

class YoinUpdateInfo {
  const YoinUpdateInfo({
    required this.currentVersion,
    required this.latestVersion,
    required this.releaseTitle,
    required this.notes,
    required this.releaseUrl,
    this.downloadUrl,
    this.winUpdateZipUrl,
    this.winUpdateZipSize,
    this.winFullZipUrl,
    this.winFullZipSize,
    this.winSetupExeUrl,
    this.winSetupExeSize,
    this.androidApkUrl,
    this.androidApkSize,
    required this.hasUpdate,
  });

  final String currentVersion;
  final String latestVersion;
  final String releaseTitle;
  final String notes;
  final String releaseUrl;
  final String? downloadUrl;

  final String? winUpdateZipUrl;
  final int? winUpdateZipSize;
  final String? winFullZipUrl;
  final int? winFullZipSize;
  final String? winSetupExeUrl;
  final int? winSetupExeSize;
  final String? androidApkUrl;
  final int? androidApkSize;
  final bool hasUpdate;

  bool get hasWinUpdateZip =>
      winUpdateZipUrl != null && winUpdateZipUrl!.isNotEmpty;
  bool get hasWinFullZip => winFullZipUrl != null && winFullZipUrl!.isNotEmpty;
  bool get hasWinSetupExe =>
      winSetupExeUrl != null && winSetupExeUrl!.isNotEmpty;

  static String formatSize(int? bytes) {
    if (bytes == null || bytes <= 0) return '';
    final mb = bytes / (1024 * 1024);
    if (mb >= 1.0) return '${mb.toStringAsFixed(1)} MB';
    return '${(bytes / 1024).round()} KB';
  }
}

class YoinUpdater {
  YoinUpdater._();

  static const String currentVersion = '1.5.0';
  static const String repoSlug = 'PATROKLOS731/Yoin';
  static const String latestApiUrl =
      'https://api.github.com/repos/$repoSlug/releases/latest';
  static const String releasesPageUrl =
      'https://github.com/$repoSlug/releases/latest';

  static Future<YoinUpdateInfo?> checkLatest() async {
    if (kIsWeb) return null;
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.getUrl(Uri.parse(latestApiUrl));
      req.headers.set(HttpHeaders.userAgentHeader, 'Yoin-Player/$currentVersion');
      req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');

      final res = await req.close().timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;

      final bodyText = await res.transform(utf8.decoder).join();
      final decoded = jsonDecode(bodyText);
      if (decoded is! Map<String, dynamic>) return null;

      final rawTag = (decoded['tag_name'] as String?) ?? currentVersion;
      final latestVer = _cleanVersion(rawTag);
      final title = (decoded['name'] as String?)?.trim();
      final notes = ((decoded['body'] as String?) ?? '').trim();
      final htmlUrl = (decoded['html_url'] as String?) ?? releasesPageUrl;

      String? winUpdateZipUrl;
      int? winUpdateZipSize;
      String? winFullZipUrl;
      int? winFullZipSize;
      String? winSetupExeUrl;
      int? winSetupExeSize;
      String? androidApkUrl;
      int? androidApkSize;

      final assets = decoded['assets'];
      if (assets is List) {
        for (final item in assets) {
          if (item is! Map) continue;
          final name = ((item['name'] as String?) ?? '').toLowerCase();
          final url = item['browser_download_url'] as String?;
          final size = (item['size'] as num?)?.toInt();
          if (url == null || url.isEmpty) continue;

          if (name.endsWith('.apk')) {
            androidApkUrl ??= url;
            androidApkSize ??= size;
          } else if (name.endsWith('.exe')) {
            winSetupExeUrl ??= url;
            winSetupExeSize ??= size;
          } else if (name.endsWith('.zip')) {
            if (name.contains('update') || name.contains('patch')) {
              winUpdateZipUrl = url;
              winUpdateZipSize = size;
            } else {
              winFullZipUrl ??= url;
              winFullZipSize ??= size;
            }
          }
        }
      }

      final isWin = defaultTargetPlatform == TargetPlatform.windows;
      final bestAsset = isWin
          ? (winUpdateZipUrl ?? winFullZipUrl ?? winSetupExeUrl ?? htmlUrl)
          : (androidApkUrl ?? htmlUrl);

      return YoinUpdateInfo(
        currentVersion: currentVersion,
        latestVersion: latestVer,
        releaseTitle:
            (title != null && title.isNotEmpty) ? title : 'Yoin v$latestVer',
        notes: notes,
        releaseUrl: htmlUrl,
        downloadUrl: bestAsset,
        winUpdateZipUrl: winUpdateZipUrl,
        winUpdateZipSize: winUpdateZipSize,
        winFullZipUrl: winFullZipUrl,
        winFullZipSize: winFullZipSize,
        winSetupExeUrl: winSetupExeUrl,
        winSetupExeSize: winSetupExeSize,
        androidApkUrl: androidApkUrl,
        androidApkSize: androidApkSize,
        hasUpdate: _isNewer(latestVer, currentVersion),
      );
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// Downloads a Windows release package (Update-Only ZIP, Complete ZIP, or Setup EXE)
  /// and automatically applies it in-place over the running Yoin folder, then relaunches.
  /// Returns null when the restart handoff starts, or an error string on failure.
  static Future<String?> downloadAndApplyWindowsUpdate({
    required String url,
    required bool isUpdateOnly,
    void Function(double progress, String status)? onProgress,
  }) async {
    if (kIsWeb || !Platform.isWindows) {
      return 'In-place auto-update is supported on Windows desktop.';
    }

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final workDir = Directory(
        p.join(
          Directory.systemTemp.path,
          'yoin_updater_${DateTime.now().millisecondsSinceEpoch}',
        ),
      );
      await workDir.create(recursive: true);

      final lowerUrl = url.toLowerCase();
      final isExe = lowerUrl.endsWith('.exe');
      final fileName = isExe
          ? 'yoin_setup.exe'
          : (isUpdateOnly ? 'yoin_update.zip' : 'yoin_full.zip');
      final outFile = File(p.join(workDir.path, fileName));

      onProgress?.call(0.02, 'Connecting to GitHub Releases...');
      final req = await client.getUrl(Uri.parse(url));
      req.followRedirects = true;
      req.maxRedirects = 8;
      req.headers.set(HttpHeaders.userAgentHeader, 'Yoin-Player/$currentVersion');

      final res = await req.close().timeout(const Duration(seconds: 25));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return 'Download failed (HTTP ${res.statusCode}).';
      }

      final totalBytes = res.contentLength;
      var received = 0;
      final sink = outFile.openWrite();

      try {
        await for (final chunk in res) {
          sink.add(chunk);
          received += chunk.length;
          if (totalBytes > 0) {
            final frac = (received / totalBytes).clamp(0.0, 1.0);
            final rMb = (received / (1024 * 1024)).toStringAsFixed(1);
            final tMb = (totalBytes / (1024 * 1024)).toStringAsFixed(1);
            onProgress?.call(
              frac * 0.92,
              'Downloading ${isUpdateOnly ? 'patch' : 'complete package'}... ${(frac * 100).round()}% ($rMb / $tMb MB)',
            );
          } else {
            final rMb = (received / (1024 * 1024)).toStringAsFixed(1);
            onProgress?.call(0.45, 'Downloading... $rMb MB');
          }
        }
        await sink.flush();
      } finally {
        await sink.close();
      }

      if (!outFile.existsSync() || await outFile.length() < 1024) {
        return 'Downloaded file appears incomplete. Try again.';
      }

      if (isExe) {
        onProgress?.call(0.98, 'Launching silent installer & restarting...');
        await Process.start(
          outFile.path,
          const [
            '/VERYSILENT',
            '/SUPPRESSMSGBOXES',
            '/NORESTART',
            '/CLOSEAPPLICATIONS',
            '/RESTARTAPPLICATIONS',
          ],
          mode: ProcessStartMode.detached,
        );
        await Future<void>.delayed(const Duration(milliseconds: 300));
        exit(0);
      }

      // ZIP in-place updater (works for BOTH Update-Only ZIP & Complete ZIP)
      final appDir = File(Platform.resolvedExecutable).parent.path;
      final exeName = p.basename(Platform.resolvedExecutable);
      final extractDir = p.join(workDir.path, 'extracted');
      final scriptFile = File(p.join(workDir.path, 'apply_update.ps1'));

      String psEscape(String s) => s.replaceAll("'", "''");
      final psScript = '''
\$ErrorActionPreference = 'Stop'
\$appPid = $pid
\$appDir = '${psEscape(appDir)}'
\$exePath = Join-Path \$appDir '${psEscape(exeName)}'
\$zipPath = '${psEscape(outFile.path)}'
\$extractDir = '${psEscape(extractDir)}'
\$workDir = '${psEscape(workDir.path)}'

for (\$i = 0; \$i -lt 30; \$i++) {
  if (-not (Get-Process -Id \$appPid -ErrorAction SilentlyContinue)) { break }
  Start-Sleep -Milliseconds 300
}
Stop-Process -Id \$appPid -Force -ErrorAction SilentlyContinue
Start-Sleep -Milliseconds 350

Expand-Archive -Path \$zipPath -DestinationPath \$extractDir -Force

\$srcRoot = \$extractDir
if (-not (Test-Path (Join-Path \$srcRoot 'yoin.exe'))) {
  \$nested = Get-ChildItem \$extractDir -Directory | Select-Object -First 1
  if (\$nested -and (Test-Path (Join-Path \$nested.FullName 'yoin.exe'))) {
    \$srcRoot = \$nested.FullName
  }
}

Get-ChildItem \$srcRoot -Force | Where-Object { \$_.Name -ne 'Update-Yoin.bat' } | ForEach-Object {
  Copy-Item \$_.FullName \$appDir -Recurse -Force
}

Start-Process \$exePath
Start-Sleep -Seconds 2
Remove-Item \$workDir -Recurse -Force -ErrorAction SilentlyContinue
''';

      await scriptFile.writeAsString(psScript);
      onProgress?.call(0.98, 'Applying update & restarting Yoin...');

      await Process.start(
        'powershell.exe',
        [
          '-NoProfile',
          '-ExecutionPolicy',
          'Bypass',
          '-WindowStyle',
          'Hidden',
          '-File',
          scriptFile.path,
        ],
        mode: ProcessStartMode.detached,
      );

      await Future<void>.delayed(const Duration(milliseconds: 300));
      exit(0);
    } catch (e) {
      return 'Auto-update failed: $e';
    } finally {
      client.close(force: true);
    }
  }

  static String _cleanVersion(String raw) {
    var s = raw.trim();
    if (s.startsWith('v') || s.startsWith('V')) s = s.substring(1);
    final plus = s.indexOf('+');
    if (plus >= 0) s = s.substring(0, plus);
    final dash = s.indexOf('-');
    if (dash >= 0) s = s.substring(0, dash);
    return s.trim();
  }

  static bool _isNewer(String candidate, String current) {
    final a = _parseParts(candidate);
    final b = _parseParts(current);
    for (var i = 0; i < 3; i++) {
      if (a[i] > b[i]) return true;
      if (a[i] < b[i]) return false;
    }
    return false;
  }

  static List<int> _parseParts(String ver) {
    final parts = ver.split('.');
    return List<int>.generate(
      3,
      (i) => i < parts.length ? (int.tryParse(parts[i]) ?? 0) : 0,
    );
  }
}

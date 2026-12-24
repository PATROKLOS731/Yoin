import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';

class YoinUpdateInfo {
  const YoinUpdateInfo({
    required this.currentVersion,
    required this.latestVersion,
    required this.releaseTitle,
    required this.notes,
    required this.releaseUrl,
    this.downloadUrl,
    required this.hasUpdate,
  });

  final String currentVersion;
  final String latestVersion;
  final String releaseTitle;
  final String notes;
  final String releaseUrl;
  final String? downloadUrl;
  final bool hasUpdate;
}

class YoinUpdater {
  YoinUpdater._();

  static const String currentVersion = '1.2.0';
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

      String? bestAsset;
      final assets = decoded['assets'];
      if (assets is List) {
        final isWin = defaultTargetPlatform == TargetPlatform.windows;
        for (final item in assets) {
          if (item is! Map) continue;
          final name = ((item['name'] as String?) ?? '').toLowerCase();
          final url = item['browser_download_url'] as String?;
          if (url == null || url.isEmpty) continue;
          if (isWin && name.endsWith('.exe')) {
            bestAsset = url;
            break;
          }
          if (isWin && name.endsWith('.zip') && bestAsset == null) {
            bestAsset = url;
          }
          if (!isWin && name.endsWith('.apk')) {
            bestAsset = url;
            break;
          }
        }
      }

      return YoinUpdateInfo(
        currentVersion: currentVersion,
        latestVersion: latestVer,
        releaseTitle: (title != null && title.isNotEmpty) ? title : 'Yoin v$latestVer',
        notes: notes,
        releaseUrl: htmlUrl,
        downloadUrl: bestAsset ?? htmlUrl,
        hasUpdate: _isNewer(latestVer, currentVersion),
      );
    } catch (_) {
      return null;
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
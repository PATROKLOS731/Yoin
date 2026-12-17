import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'folder_scanner.dart';
import 'yoin_db.dart';

typedef BackupJsonMap = Map<String, dynamic>;

class BackupFileInfo {
  const BackupFileInfo({
    required this.file,
    required this.name,
    required this.sizeBytes,
    required this.modifiedAt,
  });

  final File file;
  final String name;
  final int sizeBytes;
  final DateTime modifiedAt;
}

class BackupRestoreReport {
  const BackupRestoreReport({
    required this.prefsRestored,
    required this.favoritesAdded,
    required this.playlistsRestored,
  });

  final int prefsRestored;
  final int favoritesAdded;
  final int playlistsRestored;
}

class YoinBackupManager {
  static const _schemaVersion = 1;

  static Future<String> buildBackupJson() async {
    final prefs = await SharedPreferences.getInstance();
    final prefsDump = <String, dynamic>{};

    for (final key in prefs.getKeys()) {
      // Skip ephemeral playback session so restores stay clean
      if (key == 'yoin_last_session_v1') continue;
      final val = prefs.get(key);
      if (val is String) {
        prefsDump[key] = {'t': 's', 'v': val};
      } else if (val is bool) {
        prefsDump[key] = {'t': 'b', 'v': val};
      } else if (val is int) {
        prefsDump[key] = {'t': 'i', 'v': val};
      } else if (val is double) {
        prefsDump[key] = {'t': 'd', 'v': val};
      } else if (val is List) {
        prefsDump[key] = {'t': 'l', 'v': val.whereType<String>().toList()};
      }
    }

    final favorites = await YoinDb.getFavorites();
    final playlists = await YoinDb.getPlaylists();

    final payload = <String, dynamic>{
      'app': 'Yoin',
      'schemaVersion': _schemaVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'prefs': prefsDump,
      'favorites': favorites.map((t) => t.toJson()).toList(),
      'playlists': playlists
          .map((pl) => {
                'name': pl.name,
                'tracks': pl.tracks.map((t) => t.toJson()).toList(),
              })
          .toList(),
    };

    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  static Future<File> exportToFile() async {
    final jsonText = await buildBackupJson();
    final now = DateTime.now();
    final stamp =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_'
        '${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';
    final fileName = 'Yoin_Backup_$stamp.json';

    Directory targetDir;
    if (Platform.isAndroid) {
      final downloads = Directory('/storage/emulated/0/Download');
      if (downloads.existsSync()) {
        targetDir = downloads;
      } else {
        targetDir = await getApplicationDocumentsDirectory();
      }
    } else {
      targetDir = await getApplicationDocumentsDirectory();
    }

    try {
      final out = File(p.join(targetDir.path, fileName));
      await out.writeAsString(jsonText, flush: true);
      return out;
    } catch (_) {
      final fallbackDir = await getApplicationDocumentsDirectory();
      final out = File(p.join(fallbackDir.path, fileName));
      await out.writeAsString(jsonText, flush: true);
      return out;
    }
  }

  static Future<List<BackupFileInfo>> listSavedBackups() async {
    final dirs = <Directory>[];
    if (Platform.isAndroid) {
      final dl = Directory('/storage/emulated/0/Download');
      if (dl.existsSync()) dirs.add(dl);
    }
    try {
      dirs.add(await getApplicationDocumentsDirectory());
    } catch (_) {}

    final out = <BackupFileInfo>[];
    final seen = <String>{};

    for (final d in dirs) {
      try {
        await for (final ent in d.list(followLinks: false)) {
          if (ent is! File) continue;
          final name = p.basename(ent.path);
          if (!name.startsWith('Yoin_Backup_') || !name.endsWith('.json')) {
            continue;
          }
          if (!seen.add(ent.path)) continue;
          final stat = await ent.stat();
          out.add(BackupFileInfo(
            file: ent,
            name: name,
            sizeBytes: stat.size,
            modifiedAt: stat.modified,
          ));
        }
      } catch (_) {}
    }

    out.sort((a, b) => b.modifiedAt.compareTo(a.modifiedAt));
    return out;
  }

  static Future<BackupRestoreReport> restoreFromFile(File file) async {
    final raw = await file.readAsString();
    return restoreFromJsonString(raw);
  }

  static Future<BackupRestoreReport> restoreFromJsonString(String raw) async {
    final decoded = jsonDecode(raw);
    if (decoded is! BackupJsonMap || decoded['app'] != 'Yoin') {
      throw const FormatException('Not a valid Yoin backup JSON file.');
    }

    final prefs = await SharedPreferences.getInstance();
    var prefsCount = 0;
    final rawPrefs = decoded['prefs'];
    if (rawPrefs is BackupJsonMap) {
      for (final entry in rawPrefs.entries) {
        final item = entry.value;
        if (item is! BackupJsonMap) continue;
        final type = item['t'] as String?;
        final val = item['v'];
        switch (type) {
          case 's' when val is String:
            await prefs.setString(entry.key, val);
            prefsCount++;
          case 'b' when val is bool:
            await prefs.setBool(entry.key, val);
            prefsCount++;
          case 'i' when val is num:
            await prefs.setInt(entry.key, val.toInt());
            prefsCount++;
          case 'd' when val is num:
            await prefs.setDouble(entry.key, val.toDouble());
            prefsCount++;
          case 'l' when val is List:
            await prefs.setStringList(
              entry.key,
              val.whereType<String>().toList(),
            );
            prefsCount++;
        }
      }
    }

    var favsAdded = 0;
    final rawFavs = decoded['favorites'];
    if (rawFavs is List) {
      for (final item in rawFavs) {
        if (item is! BackupJsonMap) continue;
        try {
          final track = YoinTrack.fromJson(item);
          if (!await YoinDb.isFavorite(track.path)) {
            await YoinDb.toggleFavorite(track);
            favsAdded++;
          }
        } catch (_) {}
      }
    }

    var plsRestored = 0;
    final rawPls = decoded['playlists'];
    if (rawPls is List) {
      final existing = await YoinDb.getPlaylists();
      final byName = {for (final pl in existing) pl.name.toLowerCase(): pl};

      for (final item in rawPls) {
        if (item is! BackupJsonMap) continue;
        final name = (item['name'] as String?)?.trim() ?? '';
        final rawTracks = item['tracks'];
        if (name.isEmpty || rawTracks is! List) continue;
        final tracks = rawTracks
            .whereType<BackupJsonMap>()
            .map(YoinTrack.fromJson)
            .toList();
        if (tracks.isEmpty) continue;

        final match = byName[name.toLowerCase()];
        await YoinDb.savePlaylist(
          name,
          tracks,
          existingId: match?.id,
        );
        plsRestored++;
      }
    }

    return BackupRestoreReport(
      prefsRestored: prefsCount,
      favoritesAdded: favsAdded,
      playlistsRestored: plsRestored,
    );
  }
}
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

class CustomFoldersStore {
  static const _prefKey = 'yoin_custom_folders_v1';
  static const _pickerChannel = MethodChannel('dev.yoin/folder_picker');
  static final ValueNotifier<List<String>> foldersNotifier =
      ValueNotifier<List<String>>(const []);
  static bool _loaded = false;

  static Future<List<String>> load() async {
    if (_loaded) return foldersNotifier.value;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefKey);
    final list = <String>[];
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is String && item.trim().isNotEmpty) {
              final normalized = item.trim();
              if (!list.contains(normalized)) list.add(normalized);
            }
          }
        }
      } catch (_) {}
    }
    foldersNotifier.value = List.unmodifiable(list);
    _loaded = true;
    return foldersNotifier.value;
  }

  static Future<void> addFolder(String path) async {
    final clean = path.trim();
    if (clean.isEmpty) return;
    final current = List<String>.from(await load());
    if (current.any((p) => p.toLowerCase() == clean.toLowerCase())) return;
    current.add(clean);
    await _save(current);
  }

  static Future<void> removeFolder(String path) async {
    final current = List<String>.from(await load());
    current.removeWhere((p) => p.toLowerCase() == path.trim().toLowerCase());
    await _save(current);
  }

  static Future<void> _save(List<String> paths) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefKey, jsonEncode(paths));
    foldersNotifier.value = List.unmodifiable(paths);
  }

  static Future<String?> pickFolderNative() async {
    if (kIsWeb) return null;

    if (Platform.isAndroid) {
      try {
        final picked = await _pickerChannel.invokeMethod<String>('pickFolder');
        final clean = picked?.trim() ?? '';
        if (clean.isNotEmpty && Directory(clean).existsSync()) {
          return clean;
        }
      } catch (_) {}
      return null;
    }

    if (!Platform.isWindows) return null;
    try {
      const script = r'''
Add-Type -AssemblyName System.Windows.Forms
$dlg = New-Object System.Windows.Forms.FolderBrowserDialog
$dlg.Description = "Select a music folder for Yoin"
$dlg.ShowNewFolderButton = $false
if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
  [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
  Write-Output $dlg.SelectedPath
}
''';
      final result = await Process.run(
        'powershell',
        ['-NoProfile', '-STA', '-Command', script],
      );
      if (result.exitCode == 0) {
        final picked = (result.stdout as String?)?.trim() ?? '';
        if (picked.isNotEmpty && Directory(picked).existsSync()) {
          return picked;
        }
      }
    } catch (_) {}
    return null;
  }
}

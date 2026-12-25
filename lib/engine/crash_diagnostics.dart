import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class CrashDiagnostics {
  CrashDiagnostics._();
  static final CrashDiagnostics instance = CrashDiagnostics._();

  static const _prefOptIn = 'yoin_diag_opt_in_v1';
  static const _maxLogBytes = 256 * 1024; // 256 KB rolling cap

  bool _enabled = true;
  bool _initialized = false;
  File? _logFile;

  bool get enabled => _enabled;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      _enabled = prefs.getBool(_prefOptIn) ?? true;
      final dir = await getApplicationSupportDirectory();
      _logFile = File(p.join(dir.path, 'yoin_diagnostics.log'));
    } catch (_) {}
  }

  Future<void> setEnabled(bool value) async {
    _enabled = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefOptIn, value);
    } catch (_) {}
  }

  void attachGlobalErrorHooks() {
    final prevFlutter = FlutterError.onError;
    FlutterError.onError = (details) {
      log('FLUTTER_ERROR', '${details.exceptionAsString()}\n${details.stack ?? ''}');
      if (prevFlutter != null) prevFlutter(details);
    };
    final prevPlatform = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (error, stack) {
      log('PLATFORM_ERROR', '$error\n$stack');
      if (prevPlatform != null) return prevPlatform(error, stack);
      return false;
    };
  }

  Future<void> log(String category, String message) async {
    if (!_enabled) return;
    if (!_initialized) await init();
    final f = _logFile;
    if (f == null) return;
    try {
      final ts = DateTime.now().toIso8601String();
      final line = '[$ts][$category] ${message.trim().replaceAll('\r\n', ' | ').replaceAll('\n', ' | ')}\n';
      if (f.existsSync() && f.lengthSync() > _maxLogBytes) {
        final existing = await f.readAsString();
        final trimmed = existing.length > 65536
            ? existing.substring(existing.length - 65536)
            : existing;
        await f.writeAsString(trimmed + line);
      } else {
        await f.writeAsString(line, mode: FileMode.append);
      }
    } catch (_) {}
  }

  Future<String> readRecentLogs({int maxChars = 16000}) async {
    if (!_initialized) await init();
    final f = _logFile;
    if (f == null || !f.existsSync()) return 'No diagnostic events recorded yet.';
    try {
      final raw = await f.readAsString();
      if (raw.trim().isEmpty) return 'No diagnostic events recorded yet.';
      if (raw.length <= maxChars) return raw;
      return raw.substring(raw.length - maxChars);
    } catch (_) {
      return 'Unable to read diagnostics log.';
    }
  }

  Future<void> clearLogs() async {
    if (!_initialized) await init();
    final f = _logFile;
    if (f != null && f.existsSync()) {
      try {
        await f.writeAsString('');
      } catch (_) {}
    }
  }
}

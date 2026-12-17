import 'package:shared_preferences/shared_preferences.dart';

class FolderBlacklistStore {
  static const _pathsKey = 'yoin_hidden_folder_paths_v1';
  static const _noisyKey = 'yoin_hide_noisy_defaults_v1';

  static const defaultNoisyNames = <String>{
    'WhatsApp Audio',
    'WhatsApp Voice Notes',
    'WhatsApp Video',
    'Call',
    'Call Recordings',
    'Recordings',
    'Voice Recorder',
    'SoundRecorder',
    'Telegram Audio',
  };

  static Future<Set<String>> getHiddenPaths() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList(_pathsKey) ?? const <String>[]).toSet();
  }

  static Future<bool> isHideNoisyEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_noisyKey) ?? false;
  }

  static Future<void> setHideNoisy(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_noisyKey, enabled);
  }

  static Future<void> hidePath(String folderPath) async {
    final prefs = await SharedPreferences.getInstance();
    final set = (prefs.getStringList(_pathsKey) ?? const <String>[]).toSet();
    set.add(folderPath);
    await prefs.setStringList(_pathsKey, set.toList());
  }

  static Future<void> unhidePath(String folderPath) async {
    final prefs = await SharedPreferences.getInstance();
    final set = (prefs.getStringList(_pathsKey) ?? const <String>[]).toSet();
    set.remove(folderPath);
    await prefs.setStringList(_pathsKey, set.toList());
  }
}
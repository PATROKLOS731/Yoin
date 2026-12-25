import 'dart:io';
import 'package:flutter/services.dart';

class AndroidAudioOutputInfo {
  const AndroidAudioOutputInfo({
    required this.id,
    required this.name,
    required this.typeLabel,
    required this.isUsbDac,
    required this.isBluetooth,
    required this.sampleRates,
    required this.encodings,
    required this.supportsBitPerfect,
  });

  final int id;
  final String name;
  final String typeLabel;
  final bool isUsbDac;
  final bool isBluetooth;
  final List<int> sampleRates;
  final List<String> encodings;
  final bool supportsBitPerfect;

  int get maxSampleRate => sampleRates.isEmpty
      ? 48000
      : sampleRates.reduce((a, b) => a > b ? a : b);

  String get summaryLine {
    final rates = sampleRates.isEmpty
        ? 'OS Managed'
        : '${(maxSampleRate / 1000.0).toStringAsFixed(maxSampleRate % 1000 == 0 ? 0 : 1)} kHz max';
    final enc = encodings.isEmpty ? 'PCM' : encodings.take(3).join('/');
    final bp = supportsBitPerfect ? ' · BIT-PERFECT READY' : '';
    return '$typeLabel · $rates · $enc$bp';
  }

  factory AndroidAudioOutputInfo.fromMap(Map<dynamic, dynamic> m) {
    return AndroidAudioOutputInfo(
      id: (m['id'] as num?)?.toInt() ?? 0,
      name: (m['name'] as String?) ?? 'Audio Output',
      typeLabel: (m['typeLabel'] as String?) ?? 'Output',
      isUsbDac: (m['isUsbDac'] as bool?) ?? false,
      isBluetooth: (m['isBluetooth'] as bool?) ?? false,
      sampleRates: ((m['sampleRates'] as List?) ?? const [])
          .map((e) => (e as num).toInt())
          .toList(),
      encodings: ((m['encodings'] as List?) ?? const [])
          .map((e) => e.toString())
          .toList(),
      supportsBitPerfect: (m['supportsBitPerfect'] as bool?) ?? false,
    );
  }
}

class BitPerfectUsbResult {
  const BitPerfectUsbResult({
    required this.supported,
    required this.active,
    required this.deviceName,
    required this.sampleRate,
    required this.message,
  });

  final bool supported;
  final bool active;
  final String deviceName;
  final int sampleRate;
  final String message;

  factory BitPerfectUsbResult.fromMap(Map<dynamic, dynamic> m) =>
      BitPerfectUsbResult(
        supported: (m['supported'] as bool?) ?? false,
        active: (m['active'] as bool?) ?? false,
        deviceName: (m['deviceName'] as String?) ?? '',
        sampleRate: (m['sampleRate'] as num?)?.toInt() ?? 0,
        message: (m['message'] as String?) ?? '',
      );
}

/// Bridges to Android AudioManager for USB-C DAC hardware inspection and
/// official Android 14+ (API 34+) MIXER_BEHAVIOR_BIT_PERFECT USB audio lock.
class AndroidUsbDacEngine {
  static const _channel = MethodChannel('dev.yoin/usb_dac');

  static Future<List<AndroidAudioOutputInfo>> inspectOutputs() async {
    if (!Platform.isAndroid) return const [];
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>('inspectOutputs');
      if (raw == null) return const [];
      return raw
          .whereType<Map>()
          .map(AndroidAudioOutputInfo.fromMap)
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  static Future<BitPerfectUsbResult> setBitPerfectUsbDac({
    required bool enable,
    int sampleRate = 0,
  }) async {
    if (!Platform.isAndroid) {
      return const BitPerfectUsbResult(
        supported: false,
        active: false,
        deviceName: '',
        sampleRate: 0,
        message: 'Windows uses native WASAPI Exclusive for Bit-Perfect output.',
      );
    }
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'setBitPerfectUsbDac',
        {'enable': enable, 'sampleRate': sampleRate},
      );
      if (raw == null) {
        return const BitPerfectUsbResult(
          supported: false,
          active: false,
          deviceName: '',
          sampleRate: 0,
          message: 'No response from Android USB audio subsystem.',
        );
      }
      return BitPerfectUsbResult.fromMap(raw);
    } catch (e) {
      return BitPerfectUsbResult(
        supported: false,
        active: false,
        deviceName: '',
        sampleRate: 0,
        message: 'USB DAC bridge error: $e',
      );
    }
  }
}

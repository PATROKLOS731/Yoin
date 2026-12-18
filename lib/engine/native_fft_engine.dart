import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

class NativeFftEngine {
  NativeFftEngine._();
  static final NativeFftEngine instance = NativeFftEngine._();

  static const _channel = EventChannel('dev.yoin/fft');

  final ValueNotifier<Float64List> bands = ValueNotifier(Float64List(64));
  final ValueNotifier<double> bassEnergy = ValueNotifier(0.0);
  final ValueNotifier<bool> isLive = ValueNotifier(false);

  StreamSubscription<dynamic>? _sub;
  bool _starting = false;
  bool _permissionDeclined = false;

  Future<void> ensureStarted() async {
    if (!Platform.isAndroid || _sub != null || _starting || _permissionDeclined) {
      return;
    }
    _starting = true;
    try {
      var status = await Permission.microphone.status;
      if (status.isPermanentlyDenied) {
        _permissionDeclined = true;
        isLive.value = false;
        return;
      }
      if (!status.isGranted) {
        status = await Permission.microphone.request();
      }
      if (!status.isGranted) {
        _permissionDeclined = true;
        isLive.value = false;
        return;
      }

      _sub = _channel.receiveBroadcastStream().listen(
        (event) {
          if (event is Float64List && event.length >= 64) {
            _ingest(event);
          } else if (event is List && event.length >= 64) {
            final arr = Float64List(64);
            for (var i = 0; i < 64; i++) {
              arr[i] = (event[i] as num).toDouble();
            }
            _ingest(arr);
          }
        },
        onError: (_) => isLive.value = false,
      );
    } catch (_) {
      isLive.value = false;
    } finally {
      _starting = false;
    }
  }

  void _ingest(Float64List raw) {
    // Compute sub-bass energy from lowest 8 bands
    var bass = 0.0;
    for (var i = 0; i < 8; i++) {
      bass += raw[i];
    }
    bass /= 8.0;
    if (!isLive.value) isLive.value = true;
    bassEnergy.value = bass.clamp(0.0, 1.0);
    bands.value = raw;
  }

  void stop() {
    _sub?.cancel();
    _sub = null;
    isLive.value = false;
  }
}
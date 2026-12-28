import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'native_fft_engine.dart';

class YoinAudioFft extends ChangeNotifier {
  YoinAudioFft._();
  static final YoinAudioFft instance = YoinAudioFft._();

  static const _channel = MethodChannel('yoin/fft');
  static const int bandCount = 64;
  static const int waveCount = 64;
  static const int _expectedFloats = bandCount + waveCount + 6;

  final Float32List bands = Float32List(bandCount);
  final Float32List peaks = Float32List(bandCount);
  final Float32List wave = Float32List(waveCount);

  double bass = 0.0;
  double mid = 0.0;
  double treble = 0.0;
  double vuLeft = 0.0;
  double vuRight = 0.0;
  bool isLive = false;

  int _listeners = 0;
  bool _engineStarted = false;
  bool _isPlaying = false;
  bool _inFlight = false;
  int _idlePolls = 0;
  Timer? _timer;
  double _phase = 0.0;

  bool get isWindows =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
  bool get isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  bool get isSupported => isWindows || isAndroid;

  void attach({bool? isPlaying}) {
    _listeners++;
    if (isPlaying != null) _isPlaying = isPlaying;
    if (!isSupported) return;
    _syncRunning();
  }

  void detach() {
    if (_listeners > 0) _listeners--;
    if (_listeners == 0) {
      _stopTimer();
      _stopNative();
    }
  }

  void setPlaying(bool playing) {
    _isPlaying = playing;
    if (!isSupported) return;
    _idlePolls = 0;
    _syncRunning();
  }

  void _syncRunning() {
    if (_listeners <= 0) return;
    if (isAndroid) {
      NativeFftEngine.instance.ensureStarted();
      _engineStarted = true;
      _startTimer();
      return;
    }
    _startNative();
    _startTimer();
  }

  void _startNative() {
    if (_engineStarted || !isWindows) return;
    _engineStarted = true;
    _channel.invokeMethod<void>('start').catchError((_) {});
  }

  void _stopNative() {
    if (!_engineStarted) return;
    _engineStarted = false;
    if (isWindows) {
      _channel.invokeMethod<void>('stop').catchError((_) {});
    }
    isLive = false;
  }

  void _startTimer() {
    _timer ??= Timer.periodic(
      Duration(milliseconds: isAndroid ? 24 : 16),
      (_) => isAndroid ? _pollAndroid() : _pollWindows(),
    );
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
  }

  void _pollAndroid() {
    final nativeLive = NativeFftEngine.instance.isLive.value;
    final raw = NativeFftEngine.instance.bands.value;

    double rawMax = 0.0;
    if (raw.isNotEmpty) {
      final checkLen = math.min(raw.length, bandCount);
      for (var i = 0; i < checkLen; i++) {
        final v = raw[i];
        if (v > rawMax) rawMax = v;
      }
    }

    final hasRealSignal = nativeLive && raw.isNotEmpty && rawMax > 0.015;
    isLive = hasRealSignal;

    if (hasRealSignal) {
      double bSum = 0.0;
      double mSum = 0.0;
      double hSum = 0.0;
      double maxBand = 0.0;
      final n = raw.length;

      for (var i = 0; i < bandCount; i++) {
        final v = (i < n ? raw[i] : 0.0).clamp(0.0, 1.0);
        final prev = bands[i];
        bands[i] =
            v > prev ? (0.72 * v + 0.28 * prev) : (0.24 * v + 0.76 * prev);
        if (bands[i] > maxBand) maxBand = bands[i];
        if (bands[i] >= peaks[i]) {
          peaks[i] = bands[i];
        } else {
          peaks[i] = (peaks[i] - 0.020).clamp(0.0, 1.0);
        }
        if (i < 10) {
          bSum += bands[i];
        } else if (i < 34) {
          mSum += bands[i];
        } else if (i < 58) {
          hSum += bands[i];
        }
      }

      bass = (bSum / 10.0).clamp(0.0, 1.0);
      mid = (mSum / 24.0).clamp(0.0, 1.0);
      treble = (hSum / 24.0).clamp(0.0, 1.0);

      final targetL = (bass * 0.62 + mid * 0.38).clamp(0.0, 1.0);
      final targetR =
          (bass * 0.45 + mid * 0.35 + treble * 0.20).clamp(0.0, 1.0);
      vuLeft = 0.45 * targetL + 0.55 * vuLeft;
      vuRight = 0.45 * targetR + 0.55 * vuRight;

      _phase += 0.22;
      for (var w = 0; w < waveCount; w++) {
        final norm = w / (waveCount - 1);
        final v = math.sin(_phase * 2.0 + norm * 14.0) * (0.25 + bass * 0.85) +
            math.cos(_phase * 3.1 - norm * 22.0) * (mid * 0.45) +
            math.sin(_phase * 4.5 + norm * 36.0) * (treble * 0.28);
        wave[w] = v.clamp(-1.0, 1.0);
      }

      notifyListeners();

      if (!_isPlaying && maxBand < 0.005) {
        _idlePolls++;
        if (_idlePolls > 60) _stopTimer();
      } else {
        _idlePolls = 0;
      }
    } else if (_isPlaying) {
      // Smooth reactive envelope when Android Visualizer returns silent/zero frames
      _phase += 0.14;
      double bSum = 0.0;
      double mSum = 0.0;
      double hSum = 0.0;
      for (var i = 0; i < bandCount; i++) {
        final env = math.sin((i / (bandCount - 1)) * math.pi);
        final v = ((0.22 +
                    0.42 * (0.5 + 0.5 * math.sin(_phase * 1.9 + i * 0.35)) +
                    0.24 * (0.5 + 0.5 * math.cos(_phase * 3.1 - i * 0.22))) *
                (0.45 + 0.55 * env))
            .clamp(0.08, 0.92);
        bands[i] = 0.35 * bands[i] + 0.65 * v;
        if (bands[i] >= peaks[i]) {
          peaks[i] = bands[i];
        } else {
          peaks[i] = (peaks[i] - 0.015).clamp(0.0, 1.0);
        }
        if (i < 10) {
          bSum += bands[i];
        } else if (i < 34) {
          mSum += bands[i];
        } else if (i < 58) {
          hSum += bands[i];
        }
      }
      bass = (bSum / 10.0).clamp(0.0, 1.0);
      mid = (mSum / 24.0).clamp(0.0, 1.0);
      treble = (hSum / 24.0).clamp(0.0, 1.0);
      vuLeft = (0.45 + 0.35 * math.sin(_phase * 1.7)).clamp(0.0, 1.0);
      vuRight = (0.45 + 0.35 * math.cos(_phase * 1.5)).clamp(0.0, 1.0);
      for (var w = 0; w < waveCount; w++) {
        final norm = w / (waveCount - 1);
        wave[w] = (math.sin(_phase * 2.2 + norm * 12.0) * 0.55 +
                math.cos(_phase * 3.4 - norm * 18.0) * 0.25)
            .clamp(-1.0, 1.0);
      }
      notifyListeners();
    } else {
      for (var i = 0; i < bandCount; i++) {
        bands[i] *= 0.86;
        peaks[i] = (peaks[i] - 0.02).clamp(0.0, 1.0);
      }
      for (var w = 0; w < waveCount; w++) {
        wave[w] *= 0.80;
      }
      bass *= 0.86;
      mid *= 0.86;
      treble *= 0.86;
      vuLeft *= 0.88;
      vuRight *= 0.88;
      notifyListeners();
    }
  }

  Future<void> _pollWindows() async {
    if (_inFlight || !_engineStarted) return;
    _inFlight = true;
    try {
      final raw = await _channel.invokeMethod<Uint8List>('getFrame');
      if (raw == null || raw.length < _expectedFloats * 4) return;
      final bd = ByteData.sublistView(raw);

      double maxBand = 0.0;
      for (var i = 0; i < bandCount; i++) {
        final v = bd.getFloat32(i * 4, Endian.host);
        bands[i] = v;
        if (v > maxBand) maxBand = v;
        if (v >= peaks[i]) {
          peaks[i] = v;
        } else {
          peaks[i] = (peaks[i] - 0.016).clamp(0.0, 1.0);
        }
      }
      for (var w = 0; w < waveCount; w++) {
        wave[w] = bd.getFloat32((bandCount + w) * 4, Endian.host);
      }

      bass = bd.getFloat32((bandCount + waveCount + 0) * 4, Endian.host);
      mid = bd.getFloat32((bandCount + waveCount + 1) * 4, Endian.host);
      treble = bd.getFloat32((bandCount + waveCount + 2) * 4, Endian.host);
      vuLeft = bd.getFloat32((bandCount + waveCount + 3) * 4, Endian.host);
      vuRight = bd.getFloat32((bandCount + waveCount + 4) * 4, Endian.host);
      final rawLive =
          bd.getFloat32((bandCount + waveCount + 5) * 4, Endian.host) > 0.5;
      isLive = rawLive && maxBand > 0.012;

      notifyListeners();

      if (!_isPlaying && !isLive && maxBand < 0.005) {
        _idlePolls++;
        if (_idlePolls > 90) {
          _stopTimer();
        }
      } else {
        _idlePolls = 0;
      }
    } catch (_) {
      isLive = false;
    } finally {
      _inFlight = false;
    }
  }
}

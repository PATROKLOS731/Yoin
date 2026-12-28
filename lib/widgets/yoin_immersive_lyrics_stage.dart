import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../core/theme/yoin_visual_settings.dart';
import '../engine/folder_scanner.dart';
import '../features/lyrics/lyric_quote_card_sheet.dart';
import '../features/lyrics/lyrics_engine.dart';
import 'track_thumbnail.dart';
import 'yoin_tactile_chrome.dart';
import 'yoin_window_titlebar.dart';

class YoinImmersiveLyricsStage extends StatefulWidget {
  const YoinImmersiveLyricsStage({
    super.key,
    required this.track,
    required this.title,
    required this.subtitle,
    required this.artBytes,
    required this.shaderColors,
    required this.visual,
    required this.accent,
    required this.isPlaying,
    required this.isFavorite,
    required this.isDesktop,
    required this.lines,
    required this.isSynced,
    required this.isFetching,
    required this.offsetMs,
    required this.positionListenable,
    required this.durationListenable,
    required this.onSeek,
    required this.onTogglePlay,
    required this.onNext,
    required this.onPrev,
    required this.onToggleFavorite,
    required this.onCycleSkin,
    required this.onRetryFetch,
    required this.onExit,
    this.onAdjustOffset,
    this.onResetOffset,
    this.onPickCandidate,
    this.onClearLyrics,
    this.volumeStream,
    this.initialVolume,
    this.onVolumeChanged,
  });

  final YoinTrack track;
  final String title;
  final String subtitle;
  final Uint8List? artBytes;
  final List<Color> shaderColors;
  final YoinVisualSettings visual;
  final Color accent;
  final bool isPlaying;
  final bool isFavorite;
  final bool isDesktop;
  final List<LyricLine> lines;
  final bool isSynced;
  final bool isFetching;
  final int offsetMs;
  final ValueListenable<Duration> positionListenable;
  final ValueListenable<Duration> durationListenable;
  final ValueChanged<Duration> onSeek;
  final VoidCallback onTogglePlay;
  final VoidCallback onNext;
  final VoidCallback onPrev;
  final VoidCallback onToggleFavorite;
  final VoidCallback onCycleSkin;
  final VoidCallback onRetryFetch;
  final VoidCallback onExit;
  final ValueChanged<int>? onAdjustOffset;
  final VoidCallback? onResetOffset;
  final Future<void> Function(LyricSearchCandidate)? onPickCandidate;
  final VoidCallback? onClearLyrics;
  final Stream<double>? volumeStream;
  final double? initialVolume;
  final ValueChanged<double>? onVolumeChanged;

  @override
  State<YoinImmersiveLyricsStage> createState() =>
      _YoinImmersiveLyricsStageState();
}

class _YoinImmersiveLyricsStageState extends State<YoinImmersiveLyricsStage> {
  final ScrollController _scrollCtrl = ScrollController();
  final FocusNode _focusNode = FocusNode();
  List<GlobalKey> _lineKeys = const [];
  int _lastActive = -1;
  bool _userDragging = false;
  Timer? _resumeAutoScrollTimer;

  bool _splitView = true; // Desktop: Apple-Music Split Cinema vs Centered Focus
  bool _autoGlidePlain = true;
  bool _showOffsetBar = false;
  bool _translationOn = false;
  bool _translating = false;
  String _targetLang = 'en';
  String? _translatedCacheKey;
  List<String> _translatedLines = const [];
  int _sizeStep = 1; // 0 = S, 1 = M, 2 = L

  static const _langs = [
    ('en', 'EN'),
    ('hi', 'HI'),
    ('mr', 'MR'),
    ('ur', 'UR'),
    ('es', 'ES'),
    ('ja', 'JA'),
  ];

  void _rebuildKeys() {
    _lineKeys = List<GlobalKey>.generate(
      widget.lines.length,
      (_) => GlobalKey(),
    );
  }

  Duration _effectivePosition(Duration rawPos) {
    final ms = rawPos.inMilliseconds + widget.offsetMs;
    return Duration(milliseconds: ms < 0 ? 0 : ms);
  }

  int _computeActiveIndex(Duration rawPos, Duration totalDur) {
    if (widget.lines.isEmpty) return -1;
    if (widget.isSynced) {
      return LyricsEngine.activeIndexFor(
        widget.lines,
        _effectivePosition(rawPos),
      );
    }
    if (!_autoGlidePlain || !widget.isPlaying) return -1;
    final totMs = totalDur.inMilliseconds;
    if (totMs <= 0 || rawPos.inMilliseconds < 80) return -1;
    final frac = (rawPos.inMilliseconds / totMs).clamp(0.0, 0.999);
    return (frac * widget.lines.length)
        .floor()
        .clamp(0, widget.lines.length - 1);
  }

  void _onPositionTick() {
    if (!mounted || widget.lines.isEmpty) return;
    final active = _computeActiveIndex(
      widget.positionListenable.value,
      widget.durationListenable.value,
    );
    if (active != _lastActive && active >= 0) {
      _lastActive = active;
      if (!_userDragging) {
        _scrollToLine(active);
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _rebuildKeys();
    widget.positionListenable.addListener(_onPositionTick);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.lines.isEmpty) return;
      final active = _computeActiveIndex(
        widget.positionListenable.value,
        widget.durationListenable.value,
      );
      if (active >= 0) {
        _lastActive = active;
        _scrollToLine(active, instant: true);
      }
    });
  }

  @override
  void didUpdateWidget(covariant YoinImmersiveLyricsStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.positionListenable != widget.positionListenable) {
      oldWidget.positionListenable.removeListener(_onPositionTick);
      widget.positionListenable.addListener(_onPositionTick);
    }
    final trackChanged = oldWidget.track.path != widget.track.path ||
        oldWidget.lines.length != widget.lines.length ||
        !identical(oldWidget.lines, widget.lines);
    if (trackChanged) {
      _rebuildKeys();
      _lastActive = -1;
      _userDragging = false;
      _resumeAutoScrollTimer?.cancel();
      _translatedCacheKey = null;
      _translatedLines = const [];
      if (_translationOn && widget.lines.isNotEmpty) {
        _translateLyrics();
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || widget.lines.isEmpty) return;
        final active = _computeActiveIndex(
          widget.positionListenable.value,
          widget.durationListenable.value,
        );
        if (active >= 0) {
          _lastActive = active;
          _scrollToLine(active, instant: true);
        } else if (_scrollCtrl.hasClients) {
          _scrollCtrl.jumpTo(0);
        }
      });
    }
  }

  @override
  void dispose() {
    widget.positionListenable.removeListener(_onPositionTick);
    _resumeAutoScrollTimer?.cancel();
    _scrollCtrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _scrollToLine(int idx, {bool instant = false}) {
    if (idx < 0 || idx >= _lineKeys.length) return;
    final ctx = _lineKeys[idx].currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      alignment: 0.34,
      duration: instant ? Duration.zero : const Duration(milliseconds: 460),
      curve: Curves.easeOutCubic,
    );
  }

  void _pauseAutoScrollBriefly() {
    if (!_userDragging) {
      setState(() => _userDragging = true);
    }
    _resumeAutoScrollTimer?.cancel();
    _resumeAutoScrollTimer = Timer(const Duration(milliseconds: 3400), () {
      if (!mounted) return;
      setState(() => _userDragging = false);
      if (_lastActive >= 0) _scrollToLine(_lastActive);
    });
  }

  Future<void> _translateLyrics() async {
    if (widget.lines.isEmpty || _translating) return;
    final cacheKey = '${widget.title}_${widget.lines.length}_$_targetLang';
    if (_translatedCacheKey == cacheKey && _translatedLines.isNotEmpty) return;

    setState(() => _translating = true);
    final out = List<String>.filled(widget.lines.length, '');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);

    try {
      const chunkSize = 20;
      for (var start = 0; start < widget.lines.length; start += chunkSize) {
        final end = (start + chunkSize).clamp(0, widget.lines.length);
        final chunk = widget.lines
            .sublist(start, end)
            .map((l) => l.text.replaceAll('\n', ' '))
            .toList();
        final uri =
            Uri.https('translate.googleapis.com', '/translate_a/single', {
          'client': 'gtx',
          'sl': 'auto',
          'tl': _targetLang,
          'dt': 't',
          'q': chunk.join('\n'),
        });
        final req = await client.getUrl(uri);
        req.headers.set('User-Agent', 'Mozilla/5.0');
        final res = await req.close().timeout(const Duration(seconds: 8));
        if (res.statusCode != 200) continue;

        final body = await res.transform(utf8.decoder).join();
        final decoded = jsonDecode(body);
        if (decoded is List && decoded.isNotEmpty && decoded.first is List) {
          final buf = StringBuffer();
          for (final seg in decoded.first as List) {
            if (seg is List && seg.isNotEmpty && seg.first is String) {
              buf.write(seg.first);
            }
          }
          final parts = buf.toString().split('\n');
          for (var i = 0; i < chunk.length && i < parts.length; i++) {
            out[start + i] = parts[i].trim();
          }
        }
      }
      if (!mounted) return;
      setState(() {
        _translatedLines = out;
        _translatedCacheKey = cacheKey;
        _translating = false;
      });
    } catch (_) {
      if (mounted) setState(() => _translating = false);
    } finally {
      client.close(force: true);
    }
  }

  void _openLyricsSearchSheet() {
    if (widget.onPickCandidate == null) return;
    HapticFeedback.selectionClick();
    final ctrl = TextEditingController(text: widget.title);
    var results = <LyricSearchCandidate>[];
    var searching = true;
    var initialized = false;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0E121D),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          Future<void> runSearch() async {
            final q = ctrl.text.trim();
            if (q.length < 2) return;
            setSheetState(() => searching = true);
            final found = await LyricsEngine.searchCandidates(
              q,
              duration: widget.durationListenable.value,
            );
            if (!ctx.mounted) return;
            setSheetState(() {
              results = found;
              searching = false;
            });
          }

          if (!initialized) {
            initialized = true;
            Future<void>.microtask(runSearch);
          }

          String fmtSec(int s) {
            if (s <= 0) return '';
            final m = s ~/ 60;
            final r = (s % 60).toString().padLeft(2, '0');
            return '$m:$r';
          }

          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                14,
                16,
                MediaQuery.viewInsetsOf(ctx).bottom + 16,
              ),
              child: SizedBox(
                height: MediaQuery.sizeOf(ctx).height * 0.68,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.lyrics_rounded,
                            color: widget.accent, size: 20),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'Pick Exact Lyrics',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        if (widget.onClearLyrics != null &&
                            widget.lines.isNotEmpty)
                          TextButton(
                            onPressed: () {
                              Navigator.pop(ctx);
                              widget.onClearLyrics?.call();
                            },
                            child: const Text(
                              'Clear',
                              style: TextStyle(
                                color: Colors.redAccent,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: ctrl,
                            textInputAction: TextInputAction.search,
                            onSubmitted: (_) => runSearch(),
                            style: const TextStyle(color: Colors.white),
                            decoration: InputDecoration(
                              hintText: 'Song name + singer',
                              hintStyle: TextStyle(
                                color: Colors.white.withValues(alpha: 0.42),
                                fontSize: 13,
                              ),
                              filled: true,
                              fillColor: Colors.white.withValues(alpha: 0.07),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: BorderSide.none,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: searching ? null : runSearch,
                          style: FilledButton.styleFrom(
                            backgroundColor: widget.accent,
                            foregroundColor: Colors.black,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 13,
                            ),
                          ),
                          child: const Text(
                            'Go',
                            style: TextStyle(fontWeight: FontWeight.w900),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: searching
                          ? Center(
                              child: CircularProgressIndicator(
                                color: widget.accent,
                              ),
                            )
                          : results.isEmpty
                              ? Center(
                                  child: Text(
                                    'No matches — add singer name & tap Go',
                                    style: TextStyle(
                                      color:
                                          Colors.white.withValues(alpha: 0.58),
                                    ),
                                  ),
                                )
                              : ListView.separated(
                                  itemCount: results.length,
                                  separatorBuilder: (_, _) => Divider(
                                    height: 1,
                                    color:
                                        Colors.white.withValues(alpha: 0.08),
                                  ),
                                  itemBuilder: (_, i) {
                                    final c = results[i];
                                    final durTxt = fmtSec(c.durationSec);
                                    return ListTile(
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                        horizontal: 4,
                                        vertical: 2,
                                      ),
                                      title: Text(
                                        c.trackName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          color: Colors.white,
                                        ),
                                      ),
                                      subtitle: Text(
                                        '${c.artistName}${durTxt.isNotEmpty ? ' • $durTxt' : ''} • ${c.source}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: Colors.white
                                              .withValues(alpha: 0.60),
                                        ),
                                      ),
                                      trailing: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: c.isSynced
                                              ? widget.accent
                                                  .withValues(alpha: 0.22)
                                              : Colors.white
                                                  .withValues(alpha: 0.08),
                                          borderRadius:
                                              BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          c.isSynced ? 'SYNCED' : 'PLAIN',
                                          style: TextStyle(
                                            fontFamily: 'monospace',
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w900,
                                            color: c.isSynced
                                                ? widget.accent
                                                : Colors.white60,
                                          ),
                                        ),
                                      ),
                                      onTap: () async {
                                        Navigator.pop(ctx);
                                        await widget.onPickCandidate!(c);
                                      },
                                    );
                                  },
                                ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _openQuoteCard(int initialIndex) {
    if (widget.lines.isEmpty) return;
    HapticFeedback.mediumImpact();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => LyricQuoteCardSheet(
        lines: widget.lines,
        initialIndex: initialIndex,
        trackTitle: widget.title,
        artistName: widget.subtitle,
        accentColor: widget.accent,
        artBytes: widget.artBytes,
        translations: _translationOn ? _translatedLines : null,
      ),
    );
  }

  double get _activeFontSize {
    final base = widget.isDesktop ? (_splitView ? 32.0 : 34.0) : 25.0;
    return switch (_sizeStep) {
      0 => base - 5.0,
      2 => base + 6.0,
      _ => base,
    };
  }

  double get _inactiveFontSize {
    final base = widget.isDesktop ? (_splitView ? 23.0 : 24.0) : 19.0;
    return switch (_sizeStep) {
      0 => base - 3.5,
      2 => base + 4.5,
      _ => base,
    };
  }

  List<Shadow> _crispShadows(Color accent, double intensity) {
    return [
      const Shadow(
        color: Color(0x8A000000),
        blurRadius: 10,
        offset: Offset(0, 2),
      ),
      if (intensity > 0.05)
        Shadow(
          color: accent.withValues(alpha: 0.22 * intensity),
          blurRadius: 12,
        ),
    ];
  }

  Widget _buildActiveText(
    int index,
    LyricLine line,
    Duration effPos,
    YoinHardwareSpec spec,
    TextAlign align,
  ) {
    final fontSize = _activeFontSize;
    final accent = spec.accent;

    if (!widget.isSynced) {
      return Text(
        line.text,
        textAlign: align,
        style: TextStyle(
          fontFamily: spec.titleFontFamily,
          fontSize: fontSize,
          height: 1.26,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.35,
          color: Colors.white,
          shadows: _crispShadows(accent, 0.7),
        ),
      );
    }

    if (line.words.isNotEmpty) {
      return RichText(
        textAlign: align,
        text: TextSpan(
          style: TextStyle(
            fontFamily: spec.titleFontFamily,
            fontSize: fontSize,
            height: 1.25,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.35,
          ),
          children: line.words.map((w) {
            final sung = effPos >= w.start;
            return TextSpan(
              text: w.text,
              style: TextStyle(
                color: sung
                    ? Colors.white
                    : Colors.white.withValues(alpha: 0.36),
                shadows: sung ? _crispShadows(accent, 1.0) : null,
              ),
            );
          }).toList(),
        ),
      );
    }

    final words =
        line.text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.length <= 1) {
      return Text(
        line.text,
        textAlign: align,
        style: TextStyle(
          fontFamily: spec.titleFontFamily,
          fontSize: fontSize,
          height: 1.25,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.35,
          color: Colors.white,
          shadows: _crispShadows(accent, 0.9),
        ),
      );
    }

    final nextStart = (index + 1 < widget.lines.length)
        ? widget.lines[index + 1].start
        : line.start + const Duration(seconds: 4);
    final lineDurMs = (nextStart - line.start).inMilliseconds.clamp(900, 8500);
    final elapsedMs = (effPos - line.start).inMilliseconds.clamp(0, lineDurMs);
    final lineProgress = (elapsedMs / lineDurMs).clamp(0.0, 1.0);

    final totalChars = words.fold<int>(0, (sum, w) => sum + w.length + 1);
    var runningChars = 0;

    final spans = <TextSpan>[];
    for (var i = 0; i < words.length; i++) {
      final w = words[i];
      final wStart = runningChars / totalChars;
      runningChars += w.length + 1;
      final wEnd = runningChars / totalChars;
      final wordFill =
          ((lineProgress - wStart) / (wEnd - wStart).clamp(0.01, 1.0))
              .clamp(0.0, 1.0);
      final wordColor = Color.lerp(
        Colors.white.withValues(alpha: 0.36),
        Colors.white,
        wordFill,
      )!;
      spans.add(
        TextSpan(
          text: i == words.length - 1 ? w : '$w ',
          style: TextStyle(
            color: wordColor,
            shadows: wordFill > 0.35 ? _crispShadows(accent, wordFill) : null,
          ),
        ),
      );
    }

    return RichText(
      textAlign: align,
      text: TextSpan(
        style: TextStyle(
          fontFamily: spec.titleFontFamily,
          fontSize: fontSize,
          height: 1.25,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.35,
        ),
        children: spans,
      ),
    );
  }

  Widget _buildPill({
    required IconData icon,
    required String label,
    required YoinHardwareSpec spec,
    required VoidCallback onTap,
    bool active = false,
  }) {
    final isMono = spec.skin == YoinSkin.monolith;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: active
                ? (isMono
                    ? Colors.white
                    : spec.accent.withValues(alpha: 0.20))
                : Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(spec.controlRadius),
            border: Border.all(
              color: active
                  ? spec.accent.withValues(alpha: 0.72)
                  : Colors.white.withValues(alpha: 0.12),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 13.5,
                color: active
                    ? (isMono ? Colors.black : spec.accent)
                    : spec.textPrimary.withValues(alpha: 0.80),
              ),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 9.8,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.7,
                  color: active
                      ? (isMono ? Colors.black : spec.textPrimary)
                      : spec.textPrimary.withValues(alpha: 0.85),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSplitArtColumn(YoinHardwareSpec spec) {
    final isMono = spec.skin == YoinSkin.monolith;
    final artR = spec.skin == YoinSkin.warm ? 999.0 : (isMono ? 0.0 : 16.0);
    return LayoutBuilder(
      builder: (_, box) {
        final dim = (box.maxWidth * 0.74).clamp(200.0, 310.0);
        return Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: dim,
                  height: dim,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(artR),
                    border: Border.all(
                      color: isMono
                          ? Colors.white.withValues(alpha: 0.28)
                          : Colors.white.withValues(alpha: 0.16),
                      width: 1.0,
                    ),
                    boxShadow: [
                      if (!isMono)
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.65),
                          blurRadius: 34,
                          offset: const Offset(0, 18),
                        ),
                      if (!isMono && widget.isPlaying)
                        BoxShadow(
                          color: spec.accent.withValues(alpha: 0.22),
                          blurRadius: 42,
                          spreadRadius: -4,
                        ),
                    ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: widget.artBytes != null
                      ? Image.memory(
                          widget.artBytes!,
                          fit: BoxFit.cover,
                          gaplessPlayback: true,
                        )
                      : TrackThumbnail(
                          track: widget.track,
                          size: dim,
                          radius: artR,
                        ),
                ),
                const SizedBox(height: 22),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: dim + 30),
                  child: Column(
                    children: [
                      Text(
                        spec.uppercaseHeaders
                            ? widget.title.toUpperCase()
                            : widget.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: spec.titleFontFamily,
                          fontSize: 20,
                          height: 1.2,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -0.3,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        widget.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: spec.fontFamily,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: Colors.white.withValues(alpha: 0.62),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(isMono ? 0 : 99),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.12),
                          ),
                        ),
                        child: Text(
                          widget.isSynced
                              ? 'SYNCED LYRICS · ${widget.track.extension.toUpperCase()}'
                              : 'PLAIN LYRICS · ${widget.track.extension.toUpperCase()}',
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 9.2,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.0,
                            color: spec.accent.withValues(alpha: 0.88),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildLyricsBody(YoinHardwareSpec spec, {required bool leftAligned}) {
    if (widget.isFetching && widget.lines.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: spec.accent),
            const SizedBox(height: 14),
            Text(
              'Matching synced lyrics...',
              style: TextStyle(
                fontFamily: spec.fontFamily,
                color: Colors.white.withValues(alpha: 0.76),
                fontSize: 14,
              ),
            ),
          ],
        ),
      );
    }

    if (widget.lines.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.lyrics_outlined,
              size: 48,
              color: Colors.white.withValues(alpha: 0.30),
            ),
            const SizedBox(height: 14),
            const Text(
              'No lyrics found for this track',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                if (widget.onPickCandidate != null)
                  FilledButton.tonalIcon(
                    onPressed: _openLyricsSearchSheet,
                    icon: const Icon(Icons.search_rounded, size: 17),
                    label: const Text('Search Song & Artist'),
                  ),
                OutlinedButton.icon(
                  onPressed: widget.onRetryFetch,
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: const Text('Retry Fetch'),
                ),
              ],
            ),
          ],
        ),
      );
    }

    final align = leftAligned ? TextAlign.left : TextAlign.center;
    final crossAlign =
        leftAligned ? CrossAxisAlignment.start : CrossAxisAlignment.center;

    return LayoutBuilder(
      builder: (_, box) {
        final vPad = (box.maxHeight * 0.32).clamp(64.0, 210.0);
        return ShaderMask(
          shaderCallback: (bounds) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: [0.0, 0.14, 0.84, 1.0],
            colors: [
              Colors.transparent,
              Colors.white,
              Colors.white,
              Colors.transparent,
            ],
          ).createShader(bounds),
          blendMode: BlendMode.dstIn,
          child: NotificationListener<UserScrollNotification>(
            onNotification: (_) {
              _pauseAutoScrollBriefly();
              return false;
            },
            child: ValueListenableBuilder<Duration>(
              valueListenable: widget.durationListenable,
              builder: (_, totalDur, _) => ValueListenableBuilder<Duration>(
                valueListenable: widget.positionListenable,
                builder: (_, rawPos, _) {
                  final effPos = _effectivePosition(rawPos);
                  final activeIdx = _computeActiveIndex(rawPos, totalDur);
                  final useBlur = !_userDragging &&
                      activeIdx >= 0 &&
                      spec.skin != YoinSkin.monolith;

                  return Align(
                    alignment:
                        leftAligned ? Alignment.centerLeft : Alignment.center,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: leftAligned ? 720 : 760,
                      ),
                      child: SingleChildScrollView(
                        controller: _scrollCtrl,
                        physics: const BouncingScrollPhysics(),
                        padding: EdgeInsets.symmetric(
                          horizontal: widget.isDesktop
                              ? (leftAligned ? 28 : 40)
                              : 22,
                          vertical: vPad,
                        ),
                        child: Column(
                          crossAxisAlignment: crossAlign,
                          children: List.generate(widget.lines.length, (i) {
                            final line = widget.lines[i];
                            final isActive = i == activeIdx;
                            final dist =
                                activeIdx >= 0 ? (i - activeIdx).abs() : 0;
                            final isPast = activeIdx >= 0 && i < activeIdx;
                            final hasTrans = _translationOn &&
                                i < _translatedLines.length &&
                                _translatedLines[i].isNotEmpty;

                            final double opacity;
                            if (activeIdx < 0) {
                              opacity = 0.86;
                            } else if (isActive) {
                              opacity = 1.0;
                            } else if (_userDragging) {
                              opacity = 0.72;
                            } else if (dist == 1) {
                              opacity = isPast ? 0.36 : 0.48;
                            } else if (dist == 2) {
                              opacity = isPast ? 0.22 : 0.30;
                            } else {
                              opacity = isPast ? 0.14 : 0.18;
                            }

                            final blurSigma = (useBlur && !isActive && dist >= 2)
                                ? (dist >= 4 ? 1.6 : 0.85)
                                : 0.0;

                            Widget textCol = Column(
                              crossAxisAlignment: crossAlign,
                              children: [
                                isActive
                                    ? _buildActiveText(
                                        i, line, effPos, spec, align)
                                    : Text(
                                        line.text,
                                        textAlign: align,
                                        style: TextStyle(
                                          fontFamily: spec.titleFontFamily,
                                          fontSize: _inactiveFontSize,
                                          height: 1.34,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: -0.2,
                                          color: Colors.white
                                              .withValues(alpha: opacity),
                                        ),
                                      ),
                                if (hasTrans) ...[
                                  const SizedBox(height: 5),
                                  Text(
                                    _translatedLines[i],
                                    textAlign: align,
                                    style: TextStyle(
                                      fontFamily: spec.fontFamily,
                                      fontSize: isActive ? 15.5 : 13.0,
                                      height: 1.30,
                                      fontWeight: isActive
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: spec.accent.withValues(
                                        alpha: isActive ? 0.90 : opacity * 0.85,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            );

                            if (blurSigma > 0) {
                              textCol = ImageFiltered(
                                imageFilter: ImageFilter.blur(
                                  sigmaX: blurSigma,
                                  sigmaY: blurSigma,
                                ),
                                child: textCol,
                              );
                            }

                            // Subtle active indicator bar in left-aligned mode
                            final Widget rowContent = leftAligned
                                ? IntrinsicHeight(
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        AnimatedContainer(
                                          duration:
                                              const Duration(milliseconds: 260),
                                          width: isActive ? 3.0 : 0.0,
                                          margin: EdgeInsets.only(
                                            right: isActive ? 14.0 : 0.0,
                                            top: 4,
                                            bottom: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            color: spec.accent,
                                            borderRadius:
                                                BorderRadius.circular(99),
                                          ),
                                        ),
                                        Expanded(child: textCol),
                                      ],
                                    ),
                                  )
                                : textCol;

                            return KeyedSubtree(
                              key: i < _lineKeys.length ? _lineKeys[i] : null,
                              child: MouseRegion(
                                cursor: widget.isSynced
                                    ? SystemMouseCursors.click
                                    : SystemMouseCursors.basic,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () {
                                    if (widget.isSynced) {
                                      HapticFeedback.selectionClick();
                                      final seekMs = line.start.inMilliseconds -
                                          widget.offsetMs;
                                      widget.onSeek(
                                        Duration(
                                          milliseconds: seekMs < 0 ? 0 : seekMs,
                                        ),
                                      );
                                      setState(() {
                                        _userDragging = false;
                                        _lastActive = i;
                                      });
                                      _scrollToLine(i);
                                    }
                                  },
                                  onLongPress: () => _openQuoteCard(i),
                                  child: AnimatedScale(
                                    scale: isActive ? 1.0 : 0.95,
                                    duration:
                                        const Duration(milliseconds: 280),
                                    curve: Curves.easeOutCubic,
                                    alignment: leftAligned
                                        ? Alignment.centerLeft
                                        : Alignment.center,
                                    child: Padding(
                                      padding: EdgeInsets.symmetric(
                                        vertical: isActive ? 15 : 10,
                                      ),
                                      child: rowContent,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final spec = YoinHardwareSpec.of(
      widget.visual,
      widget.accent,
      widget.shaderColors,
    );
    final isMono = spec.skin == YoinSkin.monolith;
    final artR = spec.skin == YoinSkin.warm ? 999.0 : spec.controlRadius;
    final useSplit = widget.isDesktop && _splitView;

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): widget.onExit,
      },
      child: Focus(
        focusNode: _focusNode,
        autofocus: widget.isDesktop,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // 1. Clean Cinema Backdrop (heavily blurred cover art + deep veil, hides busy stripes)
            if (isMono)
              const ColoredBox(color: Colors.black)
            else ...[
              const ColoredBox(color: Color(0xFF07080E)),
              if (widget.artBytes != null)
                Positioned.fill(
                  child: IgnorePointer(
                    child: Opacity(
                      opacity: 0.42,
                      child: ImageFiltered(
                        imageFilter: ImageFilter.blur(sigmaX: 52, sigmaY: 52),
                        child: Transform.scale(
                          scale: 1.18,
                          child: Image.memory(
                            widget.artBytes!,
                            fit: BoxFit.cover,
                            gaplessPlayback: true,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: useSplit
                            ? const Alignment(-0.45, -0.1)
                            : Alignment.center,
                        radius: 1.15,
                        colors: [
                          spec.accent.withValues(alpha: 0.14),
                          const Color(0xC806070C),
                          const Color(0xEE05060A),
                        ],
                        stops: const [0.0, 0.55, 1.0],
                      ),
                    ),
                  ),
                ),
              ),
            ],

            SafeArea(
              child: Column(
                children: [
                  // 2. MINIMAL IMMERSIVE TOP BAR
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      widget.isDesktop ? 16 : 12,
                      widget.isDesktop ? 10 : 6,
                      widget.isDesktop ? 14 : 12,
                      6,
                    ),
                    child: Row(
                      children: [
                        _buildPill(
                          icon: Icons.close_fullscreen_rounded,
                          label: 'STAGE',
                          spec: spec,
                          active: true,
                          onTap: widget.onExit,
                        ),
                        const SizedBox(width: 12),
                        if (!useSplit) ...[
                          ClipRRect(
                            borderRadius: BorderRadius.circular(artR),
                            child: SizedBox(
                              width: 32,
                              height: 32,
                              child: widget.artBytes != null
                                  ? Image.memory(
                                      widget.artBytes!,
                                      fit: BoxFit.cover,
                                      gaplessPlayback: true,
                                    )
                                  : TrackThumbnail(
                                      track: widget.track,
                                      size: 32,
                                      radius: artR,
                                    ),
                            ),
                          ),
                          const SizedBox(width: 10),
                        ],
                        Expanded(
                          child: widget.isDesktop
                              ? GestureDetector(
                                  behavior: HitTestBehavior.translucent,
                                  onPanStart: (_) =>
                                      YoinWindowController.instance.startDrag(),
                                  child: useSplit
                                      ? const SizedBox(height: 28)
                                      : Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              spec.uppercaseHeaders
                                                  ? widget.title.toUpperCase()
                                                  : widget.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontFamily:
                                                    spec.titleFontFamily,
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w900,
                                                color: spec.textPrimary,
                                              ),
                                            ),
                                            Text(
                                              widget.subtitle,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontFamily: spec.fontFamily,
                                                fontSize: 11.0,
                                                color: spec.textMuted,
                                              ),
                                            ),
                                          ],
                                        ),
                                )
                              : Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      widget.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: spec.titleFontFamily,
                                        fontSize: 13.0,
                                        fontWeight: FontWeight.w900,
                                        color: spec.textPrimary,
                                      ),
                                    ),
                                    Text(
                                      widget.subtitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: spec.fontFamily,
                                        fontSize: 10.5,
                                        color: spec.textMuted,
                                      ),
                                    ),
                                  ],
                                ),
                        ),
                        const SizedBox(width: 8),
                        if (widget.isDesktop) ...[
                          _buildPill(
                            icon: _splitView
                                ? Icons.vertical_split_rounded
                                : Icons.format_align_center_rounded,
                            label: _splitView ? 'SPLIT' : 'CENTER',
                            spec: spec,
                            active: _splitView,
                            onTap: () =>
                                setState(() => _splitView = !_splitView),
                          ),
                          const SizedBox(width: 6),
                          if (widget.onPickCandidate != null) ...[
                            _buildPill(
                              icon: Icons.search_rounded,
                              label: 'PICK',
                              spec: spec,
                              onTap: _openLyricsSearchSheet,
                            ),
                            const SizedBox(width: 6),
                          ],
                          _buildPill(
                            icon: Icons.translate_rounded,
                            label: _translating
                                ? '...'
                                : (_translationOn
                                    ? _targetLang.toUpperCase()
                                    : 'TRANS'),
                            spec: spec,
                            active: _translationOn,
                            onTap: () {
                              setState(() => _translationOn = !_translationOn);
                              if (_translationOn) _translateLyrics();
                            },
                          ),
                          const SizedBox(width: 6),
                          _buildPill(
                            icon: widget.isSynced
                                ? Icons.timer_outlined
                                : Icons.auto_awesome_motion_rounded,
                            label: widget.isSynced
                                ? (widget.offsetMs == 0
                                    ? 'SYNC'
                                    : '${widget.offsetMs > 0 ? '+' : ''}${(widget.offsetMs / 1000).toStringAsFixed(1)}s')
                                : (_autoGlidePlain ? 'GLIDE ON' : 'GLIDE OFF'),
                            spec: spec,
                            active: widget.isSynced
                                ? _showOffsetBar
                                : _autoGlidePlain,
                            onTap: () {
                              if (widget.isSynced) {
                                setState(
                                    () => _showOffsetBar = !_showOffsetBar);
                              } else {
                                setState(
                                  () => _autoGlidePlain = !_autoGlidePlain,
                                );
                              }
                            },
                          ),
                          const SizedBox(width: 6),
                          _buildPill(
                            icon: Icons.text_fields_rounded,
                            label: _sizeStep == 0
                                ? 'S'
                                : (_sizeStep == 1 ? 'M' : 'L'),
                            spec: spec,
                            onTap: () =>
                                setState(() => _sizeStep = (_sizeStep + 1) % 3),
                          ),
                          const SizedBox(width: 6),
                          YoinMechanicalButton(
                            icon: Icons.auto_awesome_rounded,
                            spec: spec,
                            size: 32,
                            iconSize: 15,
                            tooltip: 'Switch Theme',
                            onTap: widget.onCycleSkin,
                          ),
                          const SizedBox(width: 8),
                          Container(
                            width: 1,
                            height: 18,
                            color: spec.borderColor.withValues(alpha: 0.45),
                          ),
                          const SizedBox(width: 4),
                          YoinWindowControlButtons(spec: spec, compact: true),
                        ] else ...[
                          YoinMechanicalButton(
                            icon: Icons.text_fields_rounded,
                            spec: spec,
                            size: 34,
                            iconSize: 16,
                            tooltip: 'Text Size',
                            onTap: () =>
                                setState(() => _sizeStep = (_sizeStep + 1) % 3),
                          ),
                          const SizedBox(width: 6),
                          YoinMechanicalButton(
                            icon: Icons.translate_rounded,
                            active: _translationOn,
                            spec: spec,
                            size: 34,
                            iconSize: 16,
                            tooltip: 'Translate',
                            onTap: () {
                              setState(() => _translationOn = !_translationOn);
                              if (_translationOn) _translateLyrics();
                            },
                          ),
                          if (widget.onPickCandidate != null) ...[
                            const SizedBox(width: 6),
                            YoinMechanicalButton(
                              icon: Icons.search_rounded,
                              spec: spec,
                              size: 34,
                              iconSize: 16,
                              tooltip: 'Pick Lyrics',
                              onTap: _openLyricsSearchSheet,
                            ),
                          ],
                        ],
                      ],
                    ),
                  ),

                  // Optional Language / Timing Offset Micro-Strip
                  if (_translationOn || (_showOffsetBar && widget.isSynced))
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        alignment: WrapAlignment.center,
                        children: [
                          if (_translationOn)
                            for (final lang in _langs)
                              GestureDetector(
                                onTap: () {
                                  if (_targetLang == lang.$1) return;
                                  setState(() => _targetLang = lang.$1);
                                  _translateLyrics();
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _targetLang == lang.$1
                                        ? spec.accent.withValues(alpha: 0.25)
                                        : Colors.white.withValues(alpha: 0.06),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: _targetLang == lang.$1
                                          ? spec.accent
                                          : Colors.transparent,
                                    ),
                                  ),
                                  child: Text(
                                    lang.$2,
                                    style: TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      color: _targetLang == lang.$1
                                          ? spec.accent
                                          : Colors.white70,
                                    ),
                                  ),
                                ),
                              ),
                          if (_showOffsetBar &&
                              widget.isSynced &&
                              widget.onAdjustOffset != null) ...[
                            _buildPill(
                              icon: Icons.remove_rounded,
                              label: '0.2s',
                              spec: spec,
                              onTap: () => widget.onAdjustOffset!(-200),
                            ),
                            _buildPill(
                              icon: Icons.restore_rounded,
                              label:
                                  '${widget.offsetMs >= 0 ? '+' : ''}${widget.offsetMs}ms',
                              spec: spec,
                              onTap: () => widget.onResetOffset?.call(),
                            ),
                            _buildPill(
                              icon: Icons.add_rounded,
                              label: '0.2s',
                              spec: spec,
                              onTap: () => widget.onAdjustOffset!(200),
                            ),
                          ],
                        ],
                      ),
                    ),

                  // 3. MAIN CINEMA LYRICS STAGE (Split on Desktop / Left-Aligned on Mobile)
                  Expanded(
                    child: useSplit
                        ? Center(
                            child: ConstrainedBox(
                              constraints:
                                  const BoxConstraints(maxWidth: 1320),
                              child: Row(
                                children: [
                                  Expanded(
                                    flex: 4,
                                    child: _buildSplitArtColumn(spec),
                                  ),
                                  Expanded(
                                    flex: 6,
                                    child: _buildLyricsBody(
                                      spec,
                                      leftAligned: true,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : _buildLyricsBody(
                            spec,
                            leftAligned: !widget.isDesktop,
                          ),
                  ),

                  // 4. SLEEK FROSTED TRANSPORT CAPSULE
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      widget.isDesktop ? 24 : 14,
                      4,
                      widget.isDesktop ? 24 : 14,
                      widget.isDesktop ? 16 : 10,
                    ),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 740),
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(18, 10, 18, 10),
                          decoration: BoxDecoration(
                            color: isMono
                                ? Colors.black
                                : const Color(0x990A0C14),
                            borderRadius: BorderRadius.circular(
                              isMono ? 0 : 18,
                            ),
                            border: Border.all(
                              color: Colors.white.withValues(
                                alpha: isMono ? 0.28 : 0.12,
                              ),
                            ),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              YoinWaveformScrubber(
                                positionListenable: widget.positionListenable,
                                durationListenable: widget.durationListenable,
                                accent: spec.accent,
                                secondary: spec.secondary,
                                skin: spec.skin,
                                seed: widget.track.path,
                                onSeek: widget.onSeek,
                                height: 20,
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  YoinMechanicalButton(
                                    icon: widget.isFavorite
                                        ? Icons.favorite_rounded
                                        : Icons.favorite_border_rounded,
                                    active: widget.isFavorite,
                                    spec: spec,
                                    size: 34,
                                    iconSize: 17,
                                    tooltip: 'Favorite',
                                    onTap: widget.onToggleFavorite,
                                  ),
                                  const Spacer(),
                                  YoinMechanicalButton(
                                    icon: Icons.skip_previous_rounded,
                                    spec: spec,
                                    size: 36,
                                    iconSize: 21,
                                    tooltip: 'Previous',
                                    onTap: widget.onPrev,
                                  ),
                                  const SizedBox(width: 14),
                                  YoinMechanicalButton(
                                    icon: widget.isPlaying
                                        ? Icons.pause_rounded
                                        : Icons.play_arrow_rounded,
                                    primary: true,
                                    spec: spec,
                                    size: 44,
                                    iconSize: 24,
                                    tooltip: 'Play / Pause',
                                    onTap: widget.onTogglePlay,
                                  ),
                                  const SizedBox(width: 14),
                                  YoinMechanicalButton(
                                    icon: Icons.skip_next_rounded,
                                    spec: spec,
                                    size: 36,
                                    iconSize: 21,
                                    tooltip: 'Next',
                                    onTap: widget.onNext,
                                  ),
                                  const Spacer(),
                                  if (widget.isDesktop &&
                                      widget.volumeStream != null &&
                                      widget.onVolumeChanged != null)
                                    StreamBuilder<double>(
                                      stream: widget.volumeStream,
                                      initialData: widget.initialVolume ?? 100,
                                      builder: (_, snap) =>
                                          YoinRotaryVolumeKnob(
                                        volume: (snap.data ??
                                                widget.initialVolume ??
                                                100)
                                            .clamp(0.0, 100.0),
                                        spec: spec,
                                        onChanged: widget.onVolumeChanged!,
                                        size: 32,
                                      ),
                                    )
                                  else
                                    YoinMechanicalButton(
                                      icon: Icons.close_fullscreen_rounded,
                                      spec: spec,
                                      size: 34,
                                      iconSize: 16,
                                      tooltip: 'Exit Immersive',
                                      onTap: widget.onExit,
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

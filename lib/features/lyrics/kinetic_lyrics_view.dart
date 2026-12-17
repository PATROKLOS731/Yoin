import 'dart:convert';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'lyric_quote_card_sheet.dart';
import 'lyrics_engine.dart';

class KineticLyricsView extends StatefulWidget {
  const KineticLyricsView({
    super.key,
    required this.lines,
    required this.isSynced,
    required this.position,
    required this.onSeek,
    required this.onRetryFetch,
    this.isFetching = false,
    this.trackTitle = 'Now Playing',
    this.artistName = 'Yoin',
    this.accentColor = Colors.cyanAccent,
    this.artBytes,
    this.offsetMs = 0,
    this.onAdjustOffset,
    this.onResetOffset,
  });

  final List<LyricLine> lines;
  final bool isSynced;
  final Duration position;
  final ValueChanged<Duration> onSeek;
  final VoidCallback onRetryFetch;
  final bool isFetching;
  final String trackTitle;
  final String artistName;
  final Color accentColor;
  final Uint8List? artBytes;
  final int offsetMs;
  final ValueChanged<int>? onAdjustOffset;
  final VoidCallback? onResetOffset;

  @override
  State<KineticLyricsView> createState() => _KineticLyricsViewState();
}

class _KineticLyricsViewState extends State<KineticLyricsView> {
  final _scrollCtrl = ScrollController();
  int _lastActive = -1;

  bool _translationOn = false;
  bool _translating = false;
  bool _showOffsetBar = false;
  String _targetLang = 'en';
  String? _translatedCacheKey;
  List<String> _translatedLines = const [];

  static const _langs = [
    ('en', 'EN'),
    ('hi', 'HI'),
    ('mr', 'MR'),
    ('ur', 'UR'),
    ('es', 'ES'),
    ('ja', 'JA'),
  ];

  Duration get _effectivePosition {
    final ms = widget.position.inMilliseconds + widget.offsetMs;
    return Duration(milliseconds: ms < 0 ? 0 : ms);
  }

  @override
  void didUpdateWidget(covariant KineticLyricsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trackTitle != widget.trackTitle ||
        oldWidget.lines.length != widget.lines.length) {
      _translatedCacheKey = null;
      _translatedLines = const [];
      if (_translationOn && widget.lines.isNotEmpty) {
        _translateLyrics();
      }
    }

    if (!widget.isSynced || widget.lines.isEmpty) return;
    final active = LyricsEngine.activeIndexFor(widget.lines, _effectivePosition);
    if (active != _lastActive && active >= 0) {
      _lastActive = active;
      _scrollToLine(active);
    }
  }

  void _scrollToLine(int idx) {
    if (!_scrollCtrl.hasClients) return;
    final itemExtent = _translationOn ? 84.0 : 62.0;
    final target = (idx * itemExtent - 130).clamp(
      0.0,
      _scrollCtrl.position.maxScrollExtent,
    );
    _scrollCtrl.animateTo(
      target,
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _translateLyrics() async {
    if (widget.lines.isEmpty || _translating) return;
    final cacheKey = '${widget.trackTitle}_${widget.lines.length}_$_targetLang';
    if (_translatedCacheKey == cacheKey && _translatedLines.isNotEmpty) {
      return;
    }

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
        final joined = chunk.join('\n');

        final uri = Uri.https('translate.googleapis.com', '/translate_a/single', {
          'client': 'gtx',
          'sl': 'auto',
          'tl': _targetLang,
          'dt': 't',
          'q': joined,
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
        trackTitle: widget.trackTitle,
        artistName: widget.artistName,
        accentColor: widget.accentColor,
        artBytes: widget.artBytes,
        translations: _translationOn ? _translatedLines : null,
      ),
    );
  }

  Widget _buildKaraokeActiveLine(int index, LyricLine line) {
    final accent = widget.accentColor;
    final effPos = _effectivePosition;

    if (line.words.isNotEmpty) {
      return RichText(
        text: TextSpan(
          style: const TextStyle(
            fontSize: 24,
            height: 1.28,
            fontWeight: FontWeight.w900,
            letterSpacing: -0.4,
          ),
          children: line.words.map((w) {
            final sung = effPos >= w.start;
            return TextSpan(
              text: w.text,
              style: TextStyle(
                color: sung ? Colors.white : Colors.white.withValues(alpha: 0.34),
                shadows: sung
                    ? [
                        Shadow(
                          color: accent.withValues(alpha: 0.65),
                          blurRadius: 14,
                        ),
                      ]
                    : null,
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
        style: TextStyle(
          fontSize: 24,
          height: 1.28,
          fontWeight: FontWeight.w900,
          letterSpacing: -0.4,
          color: Colors.white,
          shadows: [Shadow(color: accent.withValues(alpha: 0.6), blurRadius: 14)],
        ),
      );
    }

    final nextStart = (index + 1 < widget.lines.length)
        ? widget.lines[index + 1].start
        : line.start + const Duration(seconds: 4);
    final lineDurMs =
        (nextStart - line.start).inMilliseconds.clamp(1100, 8500);
    final elapsedMs =
        (effPos - line.start).inMilliseconds.clamp(0, lineDurMs);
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
        Colors.white.withValues(alpha: 0.34),
        Colors.white,
        wordFill,
      )!;

      spans.add(
        TextSpan(
          text: i == words.length - 1 ? w : '$w ',
          style: TextStyle(
            color: wordColor,
            shadows: wordFill > 0.35
                ? [
                    Shadow(
                      color: accent.withValues(alpha: 0.55 * wordFill),
                      blurRadius: 14,
                    ),
                  ]
                : null,
          ),
        ),
      );
    }

    return RichText(
      text: TextSpan(
        style: const TextStyle(
          fontSize: 24,
          height: 1.28,
          fontWeight: FontWeight.w900,
          letterSpacing: -0.4,
        ),
        children: spans,
      ),
    );
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isFetching && widget.lines.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: widget.accentColor),
            const SizedBox(height: 12),
            Text(
              'Fetching synced lyrics...',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.72),
                fontSize: 13,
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
            Icon(Icons.lyrics_outlined,
                size: 46, color: Colors.white.withValues(alpha: 0.35)),
            const SizedBox(height: 12),
            const Text(
              'No lyrics found yet',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            FilledButton.tonalIcon(
              onPressed: widget.onRetryFetch,
              icon: const Icon(Icons.refresh_rounded, size: 17),
              label: const Text('Fetch Online Lyrics'),
            ),
          ],
        ),
      );
    }

    final activeIdx = widget.isSynced
        ? LyricsEngine.activeIndexFor(widget.lines, _effectivePosition)
        : -1;
    final offsetSec = widget.offsetMs / 1000.0;
    final offsetStr =
        '${offsetSec > 0 ? '+' : ''}${offsetSec.toStringAsFixed(1)}s';

    return Column(
      children: [
        // Stage Controls: Translate | Sync Offset | Quote Card
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            children: [
              GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _translationOn = !_translationOn);
                  if (_translationOn) _translateLyrics();
                },
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: _translationOn
                        ? widget.accentColor.withValues(alpha: 0.2)
                        : Colors.white.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(
                      color: _translationOn
                          ? widget.accentColor
                          : Colors.white.withValues(alpha: 0.16),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_translating)
                        SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: widget.accentColor,
                          ),
                        )
                      else
                        Icon(
                          Icons.translate_rounded,
                          size: 13,
                          color: _translationOn
                              ? widget.accentColor
                              : Colors.white70,
                        ),
                      const SizedBox(width: 5),
                      Text(
                        _translationOn ? _targetLang.toUpperCase() : 'Translate',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: _translationOn
                              ? widget.accentColor
                              : Colors.white70,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (_translationOn) ...[
                const SizedBox(width: 4),
                PopupMenuButton<String>(
                  initialValue: _targetLang,
                  onSelected: (lang) {
                    setState(() => _targetLang = lang);
                    _translateLyrics();
                  },
                  itemBuilder: (_) => _langs
                      .map((l) => PopupMenuItem(value: l.$1, child: Text(l.$2)))
                      .toList(),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: const Icon(Icons.expand_more_rounded, size: 14),
                  ),
                ),
              ],
              if (widget.isSynced && widget.onAdjustOffset != null) ...[
                const SizedBox(width: 6),
                GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _showOffsetBar = !_showOffsetBar);
                  },
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      color: (_showOffsetBar || widget.offsetMs != 0)
                          ? widget.accentColor.withValues(alpha: 0.2)
                          : Colors.white.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(
                        color: (_showOffsetBar || widget.offsetMs != 0)
                            ? widget.accentColor
                            : Colors.white.withValues(alpha: 0.16),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.tune_rounded,
                          size: 12,
                          color: (_showOffsetBar || widget.offsetMs != 0)
                              ? widget.accentColor
                              : Colors.white70,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          widget.offsetMs == 0 ? 'Offset' : offsetStr,
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: (_showOffsetBar || widget.offsetMs != 0)
                                ? widget.accentColor
                                : Colors.white70,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const Spacer(),
              GestureDetector(
                onTap: () => _openQuoteCard(activeIdx >= 0 ? activeIdx : 0),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(
                        color: Colors.white.withValues(alpha: 0.18)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.auto_stories_rounded,
                          size: 13, color: widget.accentColor),
                      const SizedBox(width: 5),
                      const Text(
                        'Quote',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),

        // Per-Track Timing Delay Offset Strip
        if (widget.isSynced &&
            widget.onAdjustOffset != null &&
            (_showOffsetBar || widget.offsetMs != 0))
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                  color: widget.accentColor.withValues(alpha: 0.32)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _OffsetBtn(
                  label: '-0.5s',
                  onTap: () => widget.onAdjustOffset!(-500),
                ),
                _OffsetBtn(
                  label: '-0.1s',
                  onTap: () => widget.onAdjustOffset!(-100),
                ),
                GestureDetector(
                  onTap: () {
                    HapticFeedback.lightImpact();
                    widget.onResetOffset?.call();
                  },
                  child: Text(
                    'SYNC $offsetStr',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 10.5,
                      fontWeight: FontWeight.w900,
                      color: widget.accentColor,
                    ),
                  ),
                ),
                _OffsetBtn(
                  label: '+0.1s',
                  onTap: () => widget.onAdjustOffset!(100),
                ),
                _OffsetBtn(
                  label: '+0.5s',
                  onTap: () => widget.onAdjustOffset!(500),
                ),
              ],
            ),
          ),

        // Editorial Karaoke Scroll List
        Expanded(
          child: ShaderMask(
            shaderCallback: (bounds) => const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.transparent,
                Colors.white,
                Colors.white,
                Colors.transparent,
              ],
              stops: [0.0, 0.08, 0.88, 1.0],
            ).createShader(bounds),
            blendMode: BlendMode.dstIn,
            child: ListView.builder(
              controller: _scrollCtrl,
              padding: const EdgeInsets.symmetric(vertical: 42),
              itemCount: widget.lines.length,
              itemBuilder: (_, i) {
                final line = widget.lines[i];
                final isActive = i == activeIdx;
                final isPast = activeIdx >= 0 && i < activeIdx;
                final tr = (_translationOn && i < _translatedLines.length)
                    ? _translatedLines[i]
                    : null;

                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.isSynced
                      ? () {
                          HapticFeedback.selectionClick();
                          final targetMs =
                              line.start.inMilliseconds - widget.offsetMs;
                          widget.onSeek(
                            Duration(milliseconds: targetMs < 0 ? 0 : targetMs),
                          );
                        }
                      : null,
                  onLongPress: () => _openQuoteCard(i),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 240),
                    padding: EdgeInsets.symmetric(
                      vertical: isActive ? 12 : 8,
                      horizontal: 4,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (isActive && widget.isSynced)
                          _buildKaraokeActiveLine(i, line)
                        else
                          Text(
                            line.text,
                            style: TextStyle(
                              fontSize: widget.isSynced ? 19 : 17,
                              height: 1.32,
                              fontWeight: widget.isSynced
                                  ? FontWeight.w700
                                  : FontWeight.w600,
                              color: widget.isSynced
                                  ? Colors.white.withValues(
                                      alpha: isPast ? 0.34 : 0.48,
                                    )
                                  : Colors.white.withValues(alpha: 0.88),
                            ),
                          ),
                        if (tr != null &&
                            tr.isNotEmpty &&
                            tr.toLowerCase() != line.text.toLowerCase()) ...[
                          const SizedBox(height: 4),
                          Text(
                            tr,
                            style: TextStyle(
                              fontSize: isActive ? 14 : 12.5,
                              fontWeight:
                                  isActive ? FontWeight.w700 : FontWeight.w500,
                              color: isActive
                                  ? widget.accentColor
                                  : Colors.white.withValues(alpha: 0.42),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _OffsetBtn extends StatelessWidget {
  const _OffsetBtn({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: const TextStyle(
            fontFamily: 'monospace',
            fontSize: 10,
            fontWeight: FontWeight.w800,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}
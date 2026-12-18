import 'dart:async';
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
    this.trackDuration,
    this.onPickCandidate,
    this.onClearLyrics,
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
  final Duration? trackDuration;
  final Future<void> Function(LyricSearchCandidate)? onPickCandidate;
  final VoidCallback? onClearLyrics;

  @override
  State<KineticLyricsView> createState() => _KineticLyricsViewState();
}

class _KineticLyricsViewState extends State<KineticLyricsView> {
  final _scrollCtrl = ScrollController();
  List<GlobalKey> _lineKeys = const [];
  int _lastActive = -1;
  bool _userDragging = false;
  Timer? _resumeAutoScrollTimer;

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

  void _rebuildKeys() {
    _lineKeys = List<GlobalKey>.generate(
      widget.lines.length,
      (_) => GlobalKey(),
    );
  }

  @override
  void initState() {
    super.initState();
    _rebuildKeys();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.isSynced || widget.lines.isEmpty) return;
      final active =
          LyricsEngine.activeIndexFor(widget.lines, _effectivePosition);
      if (active >= 0) {
        _lastActive = active;
        _scrollToLine(active, instant: true);
      }
    });
  }

  @override
  void didUpdateWidget(covariant KineticLyricsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final trackChanged = oldWidget.trackTitle != widget.trackTitle ||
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
        if (!mounted || !widget.isSynced || widget.lines.isEmpty) return;
        final active =
            LyricsEngine.activeIndexFor(widget.lines, _effectivePosition);
        if (active >= 0) {
          _lastActive = active;
          _scrollToLine(active, instant: true);
        } else if (_scrollCtrl.hasClients) {
          _scrollCtrl.jumpTo(0);
        }
      });
      return;
    }

    if (!widget.isSynced || widget.lines.isEmpty) return;
    final active =
        LyricsEngine.activeIndexFor(widget.lines, _effectivePosition);
    if (active != _lastActive && active >= 0) {
      _lastActive = active;
      if (!_userDragging) {
        _scrollToLine(active);
      }
    }
  }

  void _scrollToLine(int idx, {bool instant = false}) {
    if (idx < 0 || idx >= _lineKeys.length) return;
    final ctx = _lineKeys[idx].currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      alignment: 0.36,
      duration: instant ? Duration.zero : const Duration(milliseconds: 380),
      curve: Curves.easeOutCubic,
    );
  }

  void _pauseAutoScrollBriefly() {
    _userDragging = true;
    _resumeAutoScrollTimer?.cancel();
    _resumeAutoScrollTimer = Timer(const Duration(milliseconds: 3500), () {
      if (!mounted) return;
      _userDragging = false;
      if (_lastActive >= 0) _scrollToLine(_lastActive);
    });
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

        final uri =
            Uri.https('translate.googleapis.com', '/translate_a/single', {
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

  void _openLyricsSearchSheet() {
    if (widget.onPickCandidate == null) return;
    HapticFeedback.selectionClick();
    final ctrl = TextEditingController(text: widget.trackTitle);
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
              duration: widget.trackDuration,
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
                            color: widget.accentColor, size: 20),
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
                              hintText: 'Song name + singer (e.g. Warning Masoom Sharma)',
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
                            backgroundColor: widget.accentColor,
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
                                color: widget.accentColor,
                              ),
                            )
                          : results.isEmpty
                              ? Center(
                                  child: Text(
                                    'No matches — add the singer name & tap Go',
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
                                              ? widget.accentColor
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
                                                ? widget.accentColor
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
            fontSize: 25,
            height: 1.30,
            fontWeight: FontWeight.w900,
            letterSpacing: -0.45,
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
                          blurRadius: 16,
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
          fontSize: 25,
          height: 1.30,
          fontWeight: FontWeight.w900,
          letterSpacing: -0.45,
          color: Colors.white,
          shadows: [Shadow(color: accent.withValues(alpha: 0.6), blurRadius: 16)],
        ),
      );
    }

    final nextStart = (index + 1 < widget.lines.length)
        ? widget.lines[index + 1].start
        : line.start + const Duration(seconds: 4);
    final lineDurMs =
        (nextStart - line.start).inMilliseconds.clamp(900, 8500);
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
        Colors.white.withValues(alpha: 0.38),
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
                      blurRadius: 16,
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
          fontSize: 25,
          height: 1.30,
          fontWeight: FontWeight.w900,
          letterSpacing: -0.45,
        ),
        children: spans,
      ),
    );
  }

  @override
  void dispose() {
    _resumeAutoScrollTimer?.cancel();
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
              'Matching synced lyrics...',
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
            Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                FilledButton.tonalIcon(
                  onPressed: _openLyricsSearchSheet,
                  icon: const Icon(Icons.search_rounded, size: 17),
                  label: const Text('Search Song & Artist'),
                ),
                OutlinedButton.icon(
                  onPressed: widget.onRetryFetch,
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: const Text('Auto-Fetch'),
                ),
              ],
            ),
          ],
        ),
      );
    }

    if (_lineKeys.length != widget.lines.length) {
      _rebuildKeys();
    }

    final activeIdx = widget.isSynced
        ? LyricsEngine.activeIndexFor(widget.lines, _effectivePosition)
        : -1;
    final offsetSec = widget.offsetMs / 1000.0;
    final offsetStr =
        '${offsetSec > 0 ? '+' : ''}${offsetSec.toStringAsFixed(1)}s';
    final edgePad =
        (MediaQuery.sizeOf(context).height * 0.24).clamp(110.0, 220.0);

    return Column(
      children: [
        // Compact Utility Strip: Sync Offset | Translate | Re-fetch | Quote
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(
            children: [
              if (widget.isSynced && widget.onAdjustOffset != null) ...[
                _LyricChip(
                  icon: Icons.tune_rounded,
                  label: widget.offsetMs == 0 ? 'Sync' : offsetStr,
                  active: _showOffsetBar || widget.offsetMs != 0,
                  accent: widget.accentColor,
                  mono: true,
                  onTap: () => setState(() => _showOffsetBar = !_showOffsetBar),
                ),
                const SizedBox(width: 6),
              ],
              if (widget.onPickCandidate != null) ...[
                _LyricChip(
                  icon: Icons.search_rounded,
                  label: 'Pick',
                  active: false,
                  accent: widget.accentColor,
                  onTap: _openLyricsSearchSheet,
                ),
                const SizedBox(width: 6),
              ],
              _LyricChip(
                icon: Icons.translate_rounded,
                label: _translationOn ? _targetLang.toUpperCase() : 'Translate',
                active: _translationOn,
                accent: widget.accentColor,
                busy: _translating,
                onTap: () {
                  setState(() => _translationOn = !_translationOn);
                  if (_translationOn) _translateLyrics();
                },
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
                        const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: const Icon(Icons.expand_more_rounded, size: 14),
                  ),
                ),
              ],
              const Spacer(),
              // 1-tap Re-fetch to clear bad cached lyrics and pull fresh duration-matched LRC
              IconButton(
                tooltip: 'Re-fetch synced lyrics',
                visualDensity: VisualDensity.compact,
                onPressed: widget.isFetching ? null : widget.onRetryFetch,
                icon: widget.isFetching
                    ? SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: widget.accentColor,
                        ),
                      )
                    : Icon(
                        Icons.refresh_rounded,
                        size: 17,
                        color: Colors.white.withValues(alpha: 0.62),
                      ),
              ),
              IconButton(
                tooltip: 'Share Lyric Quote Card',
                visualDensity: VisualDensity.compact,
                onPressed: () => _openQuoteCard(activeIdx >= 0 ? activeIdx : 0),
                icon: Icon(
                  Icons.auto_stories_rounded,
                  size: 17,
                  color: widget.accentColor,
                ),
              ),
            ],
          ),
        ),

        // Per-Track Timing Offset Bar (supports instant Bluetooth or file drift tuning)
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
                color: widget.accentColor.withValues(alpha: 0.35),
              ),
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

        // True Center-Locked Editorial Karaoke Stage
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
              stops: [0.0, 0.10, 0.86, 1.0],
            ).createShader(bounds),
            blendMode: BlendMode.dstIn,
            child: NotificationListener<ScrollNotification>(
              onNotification: (n) {
                if (n is ScrollStartNotification && n.dragDetails != null) {
                  _pauseAutoScrollBriefly();
                }
                return false;
              },
              child: SingleChildScrollView(
                controller: _scrollCtrl,
                physics: const BouncingScrollPhysics(),
                padding: EdgeInsets.fromLTRB(4, edgePad * 0.75, 4, edgePad),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: List.generate(widget.lines.length, (i) {
                    final line = widget.lines[i];
                    final isActive = i == activeIdx;
                    final isPast = activeIdx >= 0 && i < activeIdx;
                    final tr = (_translationOn && i < _translatedLines.length)
                        ? _translatedLines[i]
                        : null;

                    return GestureDetector(
                      key: _lineKeys[i],
                      behavior: HitTestBehavior.opaque,
                      onTap: widget.isSynced
                          ? () {
                              HapticFeedback.selectionClick();
                              _userDragging = false;
                              final targetMs =
                                  line.start.inMilliseconds - widget.offsetMs;
                              widget.onSeek(
                                Duration(
                                    milliseconds: targetMs < 0 ? 0 : targetMs),
                              );
                            }
                          : null,
                      onLongPress: () => _openQuoteCard(i),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 240),
                        curve: Curves.easeOutCubic,
                        padding: EdgeInsets.symmetric(
                          vertical: isActive ? 13 : 9,
                          horizontal: 2,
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
                                  fontSize: widget.isSynced ? 19.5 : 17.5,
                                  height: 1.32,
                                  fontWeight: widget.isSynced
                                      ? FontWeight.w700
                                      : FontWeight.w600,
                                  color: widget.isSynced
                                      ? Colors.white.withValues(
                                          alpha: isPast ? 0.26 : 0.48,
                                        )
                                      : Colors.white.withValues(alpha: 0.88),
                                ),
                              ),
                            if (tr != null &&
                                tr.isNotEmpty &&
                                tr.toLowerCase() !=
                                    line.text.toLowerCase()) ...[
                              const SizedBox(height: 4),
                              Text(
                                tr,
                                style: TextStyle(
                                  fontSize: isActive ? 14 : 12.5,
                                  fontWeight: isActive
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: isActive
                                      ? widget.accentColor
                                      : Colors.white.withValues(alpha: 0.40),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  }),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _LyricChip extends StatelessWidget {
  const _LyricChip({
    required this.icon,
    required this.label,
    required this.active,
    required this.accent,
    required this.onTap,
    this.mono = false,
    this.busy = false,
  });

  final IconData icon;
  final String label;
  final bool active;
  final Color accent;
  final VoidCallback onTap;
  final bool mono;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: active
              ? accent.withValues(alpha: 0.22)
              : Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(99),
          border: Border.all(
            color: active ? accent : Colors.white.withValues(alpha: 0.16),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (busy)
              SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: accent,
                ),
              )
            else
              Icon(icon, size: 12.5, color: active ? accent : Colors.white70),
            const SizedBox(width: 4.5),
            Text(
              label,
              style: TextStyle(
                fontFamily: mono ? 'monospace' : null,
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                color: active ? accent : Colors.white70,
              ),
            ),
          ],
        ),
      ),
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
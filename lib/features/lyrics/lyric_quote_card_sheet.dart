import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/yoin_theme.dart';
import '../../core/theme/yoin_visual_settings.dart';
import 'lyrics_engine.dart';

class LyricQuoteCardSheet extends ConsumerStatefulWidget {
  const LyricQuoteCardSheet({
    super.key,
    required this.lines,
    required this.initialIndex,
    required this.trackTitle,
    required this.artistName,
    required this.accentColor,
    this.artBytes,
    this.translations,
  });

  final List<LyricLine> lines;
  final int initialIndex;
  final String trackTitle;
  final String artistName;
  final Color accentColor;
  final Uint8List? artBytes;
  final List<String>? translations;

  @override
  ConsumerState<LyricQuoteCardSheet> createState() =>
      _LyricQuoteCardSheetState();
}

class _LyricQuoteCardSheetState extends ConsumerState<LyricQuoteCardSheet> {
  static const _sysChannel = MethodChannel('dev.yoin/system_ui');
  final _cardKey = GlobalKey();
  late final Set<int> _selectedIndices;
  late YoinSkin _cardSkin;
  bool _includeTranslation = false;
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    final safeIdx = widget.initialIndex.clamp(0, widget.lines.length - 1);
    _selectedIndices = {safeIdx};
    if (safeIdx + 1 < widget.lines.length) {
      _selectedIndices.add(safeIdx + 1);
    }
    _cardSkin = ref.read(yoinVisualSettingsProvider).skin;
    _includeTranslation =
        widget.translations != null && widget.translations!.isNotEmpty;
  }

  void _toggleLine(int idx) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_selectedIndices.contains(idx)) {
        if (_selectedIndices.length > 1) _selectedIndices.remove(idx);
      } else if (_selectedIndices.length < 4) {
        _selectedIndices.add(idx);
      }
    });
  }

  Future<void> _exportPng() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final boundary =
          _cardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;
      final img = await boundary.toImage(pixelRatio: 3.0);
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      if (bytes == null) return;

      final filename = 'Yoin_Lyric_${DateTime.now().millisecondsSinceEpoch}.png';
      final saved = await _sysChannel.invokeMethod<String>(
        'saveImageToGallery',
        {'bytes': bytes.buffer.asUint8List(), 'filename': filename},
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(saved != null
                ? 'Saved Lyric Poster PNG to Gallery ($saved)'
                : 'Could not save PNG on this device'),
          ),
        );
        if (saved != null) Navigator.pop(context);
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sorted = _selectedIndices.toList()..sort();
    final isMono = _cardSkin == YoinSkin.monolith;
    final isHifi = _cardSkin == YoinSkin.hifi;
    final accent = isHifi
        ? YoinTheme.hifiOrange
        : (isMono ? Colors.white : widget.accentColor);

    final startWindow = (sorted.first - 2).clamp(0, widget.lines.length - 1);
    final endWindow = (sorted.last + 3).clamp(0, widget.lines.length - 1);

    final BoxDecoration posterDeco = isMono
        ? BoxDecoration(
            color: Colors.black,
            border: Border.all(color: Colors.white, width: 1.5),
          )
        : (isHifi
            ? BoxDecoration(
                color: const Color(0xFF14161C),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    color: accent.withValues(alpha: 0.75), width: 1.4),
              )
            : BoxDecoration(
                borderRadius: BorderRadius.circular(26),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color.lerp(const Color(0xFF15192D), accent, 0.34)!,
                    const Color(0xFF0A0D18),
                  ],
                ),
                border: Border.all(color: accent.withValues(alpha: 0.45)),
              ));

    return DraggableScrollableSheet(
      initialChildSize: 0.88,
      maxChildSize: 0.96,
      minChildSize: 0.6,
      expand: false,
      builder: (ctx, scrollCtrl) => Container(
        decoration: const BoxDecoration(
          color: Color(0xFF0B0E18),
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: ListView(
          controller: scrollCtrl,
          padding: EdgeInsets.fromLTRB(
            20,
            14,
            20,
            MediaQuery.paddingOf(ctx).bottom + 24,
          ),
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            Row(
              children: [
                Icon(Icons.auto_stories_rounded, color: accent),
                const SizedBox(width: 8),
                const Text(
                  'Lyric Quote Card',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
                ),
                const Spacer(),
                for (final s in const [
                  (YoinSkin.hifi, 'HI-FI'),
                  (YoinSkin.editorial, 'LUX'),
                  (YoinSkin.monolith, 'MONO'),
                  (YoinSkin.cyber, 'CYBER'),
                  (YoinSkin.warm, 'WARM'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: GestureDetector(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() => _cardSkin = s.$1);
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 9, vertical: 5),
                        decoration: BoxDecoration(
                          color: _cardSkin == s.$1
                              ? accent
                              : Colors.white.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          s.$2,
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 10,
                            fontWeight: FontWeight.w900,
                            color: _cardSkin == s.$1
                                ? Colors.black
                                : Colors.white70,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),

            const SizedBox(height: 16),

            // Live Exportable Poster Preview
            RepaintBoundary(
              key: _cardKey,
              child: Container(
                padding: const EdgeInsets.all(22),
                decoration: posterDeco,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (widget.artBytes != null)
                          ClipRRect(
                            borderRadius: BorderRadius.circular(
                                isMono ? 0 : (isHifi ? 5 : 12)),
                            child: Image.memory(
                              widget.artBytes!,
                              width: 48,
                              height: 48,
                              fit: BoxFit.cover,
                            ),
                          ),
                        if (widget.artBytes != null) const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isMono
                                    ? widget.trackTitle.toUpperCase()
                                    : widget.trackTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: isMono ? 'monospace' : null,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w900,
                                  color: Colors.white,
                                ),
                              ),
                              Text(
                                (isHifi || isMono)
                                    ? widget.artistName.toUpperCase()
                                    : widget.artistName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily:
                                      (isHifi || isMono) ? 'monospace' : null,
                                  fontSize: 11,
                                  color: Colors.white.withValues(alpha: 0.65),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    ...sorted.map((idx) {
                      final line = widget.lines[idx].text;
                      final tr = (_includeTranslation &&
                              widget.translations != null &&
                              idx < widget.translations!.length)
                          ? widget.translations![idx]
                          : null;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isMono ? line.toUpperCase() : line,
                              style: TextStyle(
                                fontFamily: isMono ? 'monospace' : null,
                                fontSize: 21,
                                height: 1.28,
                                fontWeight: FontWeight.w900,
                                letterSpacing: isMono ? 0.4 : -0.3,
                                color: Colors.white,
                              ),
                            ),
                            if (tr != null &&
                                tr.trim().isNotEmpty &&
                                tr.toLowerCase() != line.toLowerCase()) ...[
                              const SizedBox(height: 3),
                              Text(
                                tr,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: accent.withValues(alpha: 0.9),
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    }),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'YOIN 余韻',
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 10,
                            letterSpacing: 1.6,
                            fontWeight: FontWeight.w900,
                            color: accent,
                          ),
                        ),
                        Text(
                          isHifi
                              ? 'HI-FI INSTRUMENT'
                              : (isMono ? 'CYBER-MONOLITH' : 'EDITORIAL'),
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 9,
                            letterSpacing: 1.3,
                            color: Colors.white.withValues(alpha: 0.45),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 14),
            SizedBox(
              height: 46,
              child: FilledButton.icon(
                onPressed: _exporting ? null : _exportPng,
                style: FilledButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: Colors.black,
                ),
                icon: _exporting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.black),
                      )
                    : const Icon(Icons.download_rounded, size: 18),
                label: Text(
                  _exporting ? 'Exporting 3x PNG...' : 'Save Poster PNG to Gallery',
                  style: const TextStyle(fontWeight: FontWeight.w900),
                ),
              ),
            ),

            if (widget.translations != null &&
                widget.translations!.isNotEmpty) ...[
              const SizedBox(height: 8),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Include Translation on Card',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                value: _includeTranslation,
                activeThumbColor: accent,
                onChanged: (v) => setState(() => _includeTranslation = v),
              ),
            ],

            const SizedBox(height: 12),
            Text(
              'PICK UP TO 4 LINES',
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 10,
                letterSpacing: 1.3,
                fontWeight: FontWeight.w800,
                color: Colors.white.withValues(alpha: 0.55),
              ),
            ),
            const SizedBox(height: 8),
            for (var i = startWindow; i <= endWindow; i++)
              GestureDetector(
                onTap: () => _toggleLine(i),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: _selectedIndices.contains(i)
                        ? accent.withValues(alpha: 0.16)
                        : Colors.white.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _selectedIndices.contains(i)
                          ? accent
                          : Colors.white.withValues(alpha: 0.08),
                    ),
                  ),
                  child: Text(
                    widget.lines[i].text,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: _selectedIndices.contains(i)
                          ? FontWeight.w800
                          : FontWeight.w500,
                      color: _selectedIndices.contains(i)
                          ? Colors.white
                          : Colors.white70,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
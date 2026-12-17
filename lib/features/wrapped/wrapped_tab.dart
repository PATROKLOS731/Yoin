import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/yoin_theme.dart';
import '../../core/theme/yoin_visual_settings.dart';
import '../../engine/media_name_cleaner.dart';
import '../../engine/yoin_db.dart';
import '../../engine/yoin_player.dart';

class WrappedTab extends ConsumerStatefulWidget {
  const WrappedTab({super.key});

  @override
  ConsumerState<WrappedTab> createState() => _WrappedTabState();
}

class _WrappedTabState extends ConsumerState<WrappedTab> {
  static const _sysChannel = MethodChannel('dev.yoin/system_ui');
  final _cardKey = GlobalKey();
  WrappedSnapshot _stats = const WrappedSnapshot();
  bool _loading = true;
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = await YoinDb.getWrappedStats();
    if (!mounted) return;
    setState(() {
      _stats = s;
      _loading = false;
    });
  }

  Future<void> _exportCardPng() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final boundary =
          _cardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;
      final img = await boundary.toImage(pixelRatio: 3.0);
      final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      if (byteData == null) return;

      final filename =
          'Yoin_Wrapped_${DateTime.now().millisecondsSinceEpoch}.png';
      final savedPath = await _sysChannel.invokeMethod<String>(
        'saveImageToGallery',
        {
          'bytes': byteData.buffer.asUint8List(),
          'filename': filename,
        },
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(savedPath != null
                ? 'Saved PNG card to Gallery ($savedPath)'
                : 'Could not export card on this platform'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  String _fmtDuration(int sec) {
    if (sec < 60) return '${sec}s';
    final mins = sec ~/ 60;
    if (mins < 60) return '${mins}m';
    final h = mins ~/ 60;
    final rem = mins % 60;
    return '${h}h ${rem}m';
  }

  @override
  Widget build(BuildContext context) {
    final playerState = ref.watch(yoinPlayerProvider);
    final visual = ref.watch(yoinVisualSettingsProvider);
    final accent = YoinTheme.skinAccent(visual, playerState.shaderColors);
    final isMonoFont = visual.isHifi || visual.isMonolith;

    if (_loading) return Center(child: CircularProgressIndicator(color: accent));

    final topFolderMax = _stats.topFolders.isNotEmpty
        ? _stats.topFolders.first.value.clamp(1, 1 << 30)
        : 1;
    final topTrackClean = _stats.topTracks.isNotEmpty
        ? MediaNameCleaner.parse(_stats.topTracks.first.title).title
        : null;

    final heroDecoration = visual.isEditorial
        ? BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color(0xFF3730A3),
                Color(0xFF0284C7),
                Color(0xFFDB2777),
              ],
            ),
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: Colors.white.withValues(alpha: 0.3)),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF0284C7).withValues(alpha: 0.35),
                blurRadius: 32,
                offset: const Offset(0, 14),
              ),
            ],
          )
        : (visual.isHifi
            ? BoxDecoration(
                color: const Color(0xFF14161C),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                    color: accent.withValues(alpha: 0.7), width: 1.4),
              )
            : BoxDecoration(
                color: Colors.black,
                borderRadius: BorderRadius.circular(0),
                border: Border.all(color: Colors.white, width: 1.5),
              ));

    return RefreshIndicator(
      color: accent,
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 185),
        children: [
          RepaintBoundary(
            key: _cardKey,
            child: Container(
              padding: const EdgeInsets.all(22),
              decoration: heroDecoration,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'YOIN WRAPPED · ${visual.skinShortLabel}',
                        style: TextStyle(
                          fontFamily: isMonoFont ? 'monospace' : null,
                          fontSize: 10,
                          letterSpacing: 1.6,
                          fontWeight: FontWeight.w800,
                          color: visual.isHifi ? accent : Colors.white70,
                        ),
                      ),
                      const Text(
                        'Yoin 余韻',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    visual.isMonolith
                        ? _stats.auraTitle.toUpperCase()
                        : _stats.auraTitle,
                    style: TextStyle(
                      fontFamily: visual.isMonolith ? 'monospace' : null,
                      fontSize: 25,
                      fontWeight: FontWeight.w900,
                      letterSpacing: visual.isMonolith ? 0.8 : -0.5,
                      height: 1.1,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      _StatPill(
                        label: 'LISTENING TIME',
                        value: _fmtDuration(_stats.totalListenSeconds),
                        visual: visual,
                        accent: accent,
                      ),
                      const SizedBox(width: 12),
                      _StatPill(
                        label: 'TRACK PLAYS',
                        value: '${_stats.totalPlays}',
                        visual: visual,
                        accent: accent,
                      ),
                    ],
                  ),
                  if (topTrackClean != null) ...[
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: visual.isMonolith
                            ? Colors.white
                            : Colors.black.withValues(alpha: 0.3),
                        borderRadius: BorderRadius.circular(
                            visual.isMonolith ? 0 : (visual.isHifi ? 6 : 12)),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.bolt_rounded,
                            size: 16,
                            color: visual.isMonolith
                                ? Colors.black
                                : (visual.isHifi ? accent : Colors.amberAccent),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'TOP TRACK: $topTrackClean',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: isMonoFont ? 'monospace' : null,
                                fontSize: 11,
                                fontWeight: FontWeight.w900,
                                color: visual.isMonolith
                                    ? Colors.black
                                    : Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),

          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 46,
            child: FilledButton.tonalIcon(
              onPressed: _exporting ? null : _exportCardPng,
              style: FilledButton.styleFrom(
                backgroundColor: visual.isMonolith
                    ? Colors.white
                    : (visual.isHifi
                        ? accent.withValues(alpha: 0.18)
                        : Colors.white.withValues(alpha: 0.12)),
                foregroundColor: visual.isMonolith
                    ? Colors.black
                    : (visual.isHifi ? accent : Colors.white),
                shape: RoundedRectangleBorder(
                  borderRadius:
                      BorderRadius.circular(YoinTheme.controlRadius(visual)),
                ),
              ),
              icon: _exporting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.download_rounded, size: 18),
              label: Text(
                _exporting
                    ? 'Exporting 3x PNG...'
                    : (visual.isMonolith
                        ? 'SAVE PNG CARD TO GALLERY'
                        : 'Save Shareable PNG Card to Gallery'),
                style: TextStyle(
                  fontFamily: isMonoFont ? 'monospace' : null,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),

          const SizedBox(height: 22),
          Text(
            'TOP FOLDERS',
            style: TextStyle(
              fontFamily: isMonoFont ? 'monospace' : null,
              fontSize: 11,
              letterSpacing: 1.4,
              fontWeight: FontWeight.w800,
              color: Colors.white.withValues(alpha: 0.55),
            ),
          ),
          const SizedBox(height: 10),
          if (_stats.topFolders.isEmpty)
            Text(
              'Play a few songs to start building your offline Yoin Wrapped.',
              style: TextStyle(color: Colors.white.withValues(alpha: 0.55)),
            )
          else
            ..._stats.topFolders.map((e) {
              final ratio = (e.value / topFolderMax).clamp(0.08, 1.0);
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: YoinTheme.skinCard(visual),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Icon(Icons.folder_rounded, color: accent, size: 18),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            visual.isMonolith
                                ? YoinTheme.cleanFolderLabel(e.key)
                                    .toUpperCase()
                                : YoinTheme.cleanFolderLabel(e.key),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        Text(
                          _fmtDuration(e.value),
                          style: YoinTheme.tabular(
                              color: accent, weight: FontWeight.w800),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius:
                          BorderRadius.circular(visual.isMonolith ? 0 : 99),
                      child: LinearProgressIndicator(
                        value: ratio,
                        minHeight: 5,
                        backgroundColor: Colors.white.withValues(alpha: 0.08),
                        valueColor: AlwaysStoppedAnimation<Color>(accent),
                      ),
                    ),
                  ],
                ),
              );
            }),

          const SizedBox(height: 16),
          Text(
            'MOST PLAYED TRACKS',
            style: TextStyle(
              fontFamily: isMonoFont ? 'monospace' : null,
              fontSize: 11,
              letterSpacing: 1.4,
              fontWeight: FontWeight.w800,
              color: Colors.white.withValues(alpha: 0.55),
            ),
          ),
          const SizedBox(height: 8),
          ..._stats.topTracks.asMap().entries.map((entry) {
            final rank = entry.key + 1;
            final t = entry.value;
            final cleanTitle = MediaNameCleaner.parse(t.title).title;
            return Container(
              margin: const EdgeInsets.only(bottom: 6),
              decoration: YoinTheme.skinCard(visual),
              child: ListTile(
                dense: true,
                leading: Container(
                  width: 32,
                  height: 32,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius:
                        BorderRadius.circular(visual.isMonolith ? 0 : 99),
                    color: accent.withValues(alpha: 0.14),
                    border: visual.isMonolith
                        ? Border.all(color: Colors.white.withValues(alpha: 0.3))
                        : null,
                  ),
                  child: Text(
                    '#$rank',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                      color: accent,
                    ),
                  ),
                ),
                title: Text(
                  visual.isMonolith ? cleanTitle.toUpperCase() : cleanTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  '${YoinTheme.cleanFolderLabel(t.folderName)} • ${t.playCount} plays',
                  style: TextStyle(
                    fontFamily: isMonoFont ? 'monospace' : null,
                    fontSize: 11,
                    color: Colors.white.withValues(alpha: 0.55),
                  ),
                ),
                trailing: Text(_fmtDuration(t.listenSeconds),
                    style: YoinTheme.tabular()),
              ),
            );
          }),
        ],
      ),
    );
  }
}

class _StatPill extends StatelessWidget {
  const _StatPill({
    required this.label,
    required this.value,
    required this.visual,
    required this.accent,
  });

  final String label;
  final String value;
  final YoinVisualSettings visual;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final isMonoFont = visual.isHifi || visual.isMonolith;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: visual.isMonolith
              ? Colors.black
              : Colors.black.withValues(alpha: 0.28),
          borderRadius: BorderRadius.circular(
              visual.isMonolith ? 0 : (visual.isHifi ? 6 : 18)),
          border: visual.isMonolith
              ? Border.all(color: Colors.white.withValues(alpha: 0.35))
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(
                fontFamily: isMonoFont ? 'monospace' : null,
                fontSize: 9.5,
                letterSpacing: 1.1,
                color: Colors.white70,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              value,
              style: TextStyle(
                fontFamily: isMonoFont ? 'monospace' : null,
                fontSize: 22,
                fontWeight: FontWeight.w900,
                color: visual.isHifi ? accent : Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
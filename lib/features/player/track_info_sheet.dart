import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/yoin_theme.dart';
import '../../core/theme/yoin_visual_settings.dart';
import '../../engine/folder_scanner.dart';
import '../../engine/media_name_cleaner.dart';
import '../../engine/metadata_enricher.dart';
import '../../engine/yoin_db.dart';
import '../../engine/yoin_player.dart';
import '../../widgets/yoin_skin_studio.dart';

class TrackInfoSheet extends ConsumerStatefulWidget {
  const TrackInfoSheet({super.key, required this.track});
  final YoinTrack track;

  @override
  ConsumerState<TrackInfoSheet> createState() => _TrackInfoSheetState();
}

class _TrackInfoSheetState extends ConsumerState<TrackInfoSheet> {
  TrackMetadata? _meta;
  bool _loading = true;
  String? _fileSize;

  @override
  void initState() {
    super.initState();
    _load(force: false);
  }

  Future<void> _load({required bool force}) async {
    setState(() => _loading = true);
    if (!widget.track.isStream) {
      try {
        final f = File(widget.track.path);
        if (f.existsSync()) {
          final bytes = f.lengthSync();
          _fileSize = '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
        }
      } catch (_) {}
    }

    TrackMetadata? meta = await YoinDb.getTrackMetadata(widget.track.path);
    final isStaleBad = meta != null &&
        !MetadataEnricher.isCachedMetadataValid(widget.track, meta);

    if (force || meta == null || !meta.hasDetails || isStaleBad) {
      final fetched = await MetadataEnricher.fetchAndSave(
        widget.track,
        forceRefresh: force || isStaleBad,
      );
      if (fetched != null) {
        meta = fetched;
      } else if (isStaleBad) {
        meta = null;
      }
    }

    if (mounted) {
      setState(() {
        _meta = meta;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final visual = ref.watch(yoinVisualSettingsProvider);
    final colors = ref.watch(yoinPlayerProvider).shaderColors;
    final accent = YoinTheme.skinAccent(visual, colors);
    final bg = yoinSkinBaseBg(visual);
    final radius = visual.isMonolith ? 0.0 : (visual.isCyber ? 6.0 : 24.0);
    final parsed = MediaNameCleaner.parse(
      widget.track.title,
      knownArtist: widget.track.artistOverride,
    );
    final m = (_meta != null &&
            MetadataEnricher.isCachedMetadataValid(widget.track, _meta!))
        ? _meta
        : null;

    return Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.vertical(top: Radius.circular(radius)),
        border: Border(
          top: BorderSide(color: accent.withValues(alpha: 0.6), width: 1.3),
        ),
      ),
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          22,
          16,
          22,
          MediaQuery.paddingOf(context).bottom + 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.info_outline_rounded, color: accent, size: 20),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Track Info & Liner Notes',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
                  ),
                ),
                TextButton.icon(
                  onPressed: _loading ? null : () => _load(force: true),
                  icon: _loading
                      ? SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: accent,
                          ),
                        )
                      : Icon(Icons.refresh_rounded, size: 16, color: accent),
                  label: Text(
                    _loading ? 'Fetching' : 'Refresh',
                    style: TextStyle(
                      color: accent,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _InfoRow('Title', m?.officialTitle ?? parsed.title),
            _InfoRow(
              'Artist',
              m?.officialArtist ??
                  widget.track.artistOverride ??
                  parsed.artist ??
                  'Unknown',
            ),
            _InfoRow('Album', m?.album ?? '—'),
            _InfoRow('Release Date', m?.releaseDate ?? '—', highlight: accent),
            _InfoRow('Genre', m?.genre ?? '—'),
            if (m?.trackNumber != null) _InfoRow('Track #', '${m!.trackNumber}'),
            _InfoRow(
              'Format',
              '${widget.track.extension.toUpperCase()}${_fileSize != null ? ' • $_fileSize' : ''}',
            ),
            _InfoRow('Source', m?.source ?? 'Local File'),
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow(this.label, this.value, {this.highlight});
  final String label;
  final String value;
  final Color? highlight;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 102,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Colors.white.withValues(alpha: 0.52),
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: highlight ?? Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

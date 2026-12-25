import '../../engine/file_tag_writer.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../engine/folder_scanner.dart';
import '../../engine/media_name_cleaner.dart';
import '../../engine/thumbnail_cache.dart';
import '../../engine/yoin_db.dart';
import '../../engine/yoin_player.dart';

class TagCoverEditorSheet extends ConsumerStatefulWidget {
  const TagCoverEditorSheet({
    super.key,
    required this.track,
    this.existingOverride,
  });

  final YoinTrack track;
  final TrackOverride? existingOverride;

  @override
  ConsumerState<TagCoverEditorSheet> createState() =>
      _TagCoverEditorSheetState();
}

class _TagCoverEditorSheetState extends ConsumerState<TagCoverEditorSheet> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _artistCtrl;
  final _coverUrlCtrl = TextEditingController();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final parsed = MediaNameCleaner.parse(widget.track.title);
    _titleCtrl = TextEditingController(
      text: widget.existingOverride?.customTitle ?? parsed.title,
    );
    _artistCtrl = TextEditingController(
      text: widget.existingOverride?.customArtist ??
          widget.track.artistOverride ??
          parsed.artist ??
          '',
    );
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _artistCtrl.dispose();
    _coverUrlCtrl.dispose();
    super.dispose();
  }

  Future<void> _save({bool autoFetchCover = false}) async {
    setState(() => _saving = true);
    final title = _titleCtrl.text.trim();
    final artist = _artistCtrl.text.trim();

    await YoinDb.saveOverride(TrackOverride(
      path: widget.track.path,
      customTitle: title.isEmpty ? null : title,
      customArtist: artist.isEmpty ? null : artist,
    ));

    if (!widget.track.isStream &&
        !widget.track.isCueTrack &&
        FileTagWriter.supportsOnDiskWrite(widget.track.path)) {
      await FileTagWriter.writeTags(
        widget.track.path,
        FileTagWritePayload(
          title: title.isEmpty ? null : title,
          artist: artist.isEmpty ? null : artist,
        ),
      );
    }

    final customUrl = _coverUrlCtrl.text.trim();
    if (customUrl.isNotEmpty) {
      await ThumbnailCache.saveCustomCoverFromUrl(widget.track.path, customUrl);
    } else if (autoFetchCover) {
      final probe = YoinTrack(
        path: widget.track.path,
        title: title.isNotEmpty ? title : widget.track.title,
        extension: widget.track.extension,
        isVideo: widget.track.isVideo,
        folderPath: widget.track.folderPath,
        artistOverride: artist.isNotEmpty ? artist : null,
      );
      await ThumbnailCache.fetchOnlineCover(probe, forceRetry: true);
    }

    await ref.read(yoinPlayerProvider.notifier).refreshCurrentMetadata();
    if (mounted) {
      Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(
        22,
        20,
        22,
        MediaQuery.viewInsetsOf(context).bottom + 24,
      ),
      decoration: const BoxDecoration(
        color: Color(0xFF0E101B),
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            FileTagWriter.supportsOnDiskWrite(widget.track.path) ? 'Tag & Cover Editor (Writes to File)' : 'Tag & Cover Editor',
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _titleCtrl,
            decoration: InputDecoration(
              labelText: 'Track Title',
              filled: true,
              fillColor: Colors.white.withValues(alpha: 0.07),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _artistCtrl,
            decoration: InputDecoration(
              labelText: 'Artist',
              filled: true,
              fillColor: Colors.white.withValues(alpha: 0.07),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _coverUrlCtrl,
            decoration: InputDecoration(
              labelText: 'Custom Cover Image URL (optional)',
              hintText: 'https://...',
              filled: true,
              fillColor: Colors.white.withValues(alpha: 0.07),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _saving ? null : () => _save(autoFetchCover: true),
                  icon: const Icon(Icons.auto_awesome_rounded, size: 16),
                  label: const Text('Save + Auto Cover'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: _saving ? null : () => _save(autoFetchCover: false),
                  child: Text(_saving ? 'Saving...' : 'Save Changes'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
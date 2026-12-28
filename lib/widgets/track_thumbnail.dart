import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import '../engine/folder_scanner.dart';
import '../engine/thumbnail_cache.dart';

class TrackThumbnail extends StatefulWidget {
  const TrackThumbnail({
    super.key,
    required this.track,
    this.size = 46,
    this.radius = 12,
    this.isActive = false,
  });

  final YoinTrack track;
  final double size;
  final double radius;
  final bool isActive;

  @override
  State<TrackThumbnail> createState() => _TrackThumbnailState();
}

class _TrackThumbnailState extends State<TrackThumbnail> {
  Uint8List? _bytes;
  String? _loadedPath;

  @override
  void initState() {
    super.initState();
    ThumbnailCache.cacheVersion.addListener(_onCacheUpdated);
    _load();
  }

  @override
  void didUpdateWidget(covariant TrackThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.track.path != widget.track.path) {
      _bytes = null;
      _load();
    }
  }

  @override
  void dispose() {
    ThumbnailCache.cacheVersion.removeListener(_onCacheUpdated);
    super.dispose();
  }

  void _onCacheUpdated() {
    final updated = ThumbnailCache.lastUpdatedPath;
    if (updated != null && updated != widget.track.path) return;
    _load();
  }

  Future<void> _load() async {
    final path = widget.track.path;
    _loadedPath = path;
    final data = await ThumbnailCache.getThumbnail(
      widget.track,
      maxSize: 220,
      autoFetchOnline: !widget.track.isVideo,
    );
    if (!mounted || _loadedPath != path) return;
    if (!identical(_bytes, data)) {
      setState(() => _bytes = data);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(widget.radius),
        color: widget.isActive
            ? Colors.cyanAccent.withValues(alpha: 0.22)
            : Colors.white.withValues(alpha: 0.08),
        border: widget.isActive
            ? Border.all(
                color: Colors.cyanAccent.withValues(alpha: 0.7),
                width: 1.5,
              )
            : null,
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 240),
            child: _bytes != null
                ? Image.memory(
                    _bytes!,
                    key: ValueKey(
                      '${widget.track.path}_img_${_bytes!.length}_${identityHashCode(_bytes)}',
                    ),
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    cacheWidth: (widget.size * 2.5).round(),
                  )
                : Icon(
                    widget.track.isVideo
                        ? Icons.videocam_rounded
                        : Icons.music_note_rounded,
                    key: ValueKey('${widget.track.path}_icon'),
                    size: widget.size * 0.44,
                    color: widget.isActive ? Colors.cyanAccent : Colors.white70,
                  ),
          ),
          if (widget.track.isVideo && _bytes != null)
            Align(
              alignment: Alignment.bottomRight,
              child: Container(
                margin: const EdgeInsets.all(3),
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: const Icon(
                  Icons.play_arrow_rounded,
                  size: 11,
                  color: Colors.white,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

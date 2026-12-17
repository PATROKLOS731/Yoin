import 'dart:io';
import 'package:material_ui/material_ui.dart';
import '../engine/folder_scanner.dart';
import 'track_thumbnail.dart';

class FolderMosaicArt extends StatelessWidget {
  const FolderMosaicArt({
    super.key,
    required this.folder,
    required this.accent,
    this.size = 160,
    this.overrideCoverPath,
  });

  final YoinFolder folder;
  final Color accent;
  final double size;
  final String? overrideCoverPath;

  @override
  Widget build(BuildContext context) {
    if (overrideCoverPath != null && File(overrideCoverPath!).existsSync()) {
      return Image.file(
        File(overrideCoverPath!),
        fit: BoxFit.cover,
        cacheWidth: (size * 2).round(),
      );
    }

    if (folder.coverImagePath != null) {
      return Image.file(
        File(folder.coverImagePath!),
        fit: BoxFit.cover,
        cacheWidth: (size * 2).round(),
      );
    }

    final all = folder.allTracksRecursive;
    if (all.isEmpty) {
      return ColoredBox(
        color: const Color(0xFF121628),
        child: Center(
          child: Icon(Icons.folder_rounded, size: size * 0.32, color: accent),
        ),
      );
    }

    if (all.length < 4) {
      return TrackThumbnail(
        track: all.first,
        size: size,
        radius: 0,
      );
    }

    final step = (all.length / 4).floor().clamp(1, all.length);
    final picks = [
      all[0],
      all[(step).clamp(0, all.length - 1)],
      all[(step * 2).clamp(0, all.length - 1)],
      all[(step * 3).clamp(0, all.length - 1)],
    ];

    return Column(
      children: [
        Expanded(
          child: Row(
            children: [
              Expanded(
                  child: TrackThumbnail(track: picks[0], size: size / 2, radius: 0)),
              const SizedBox(width: 1.5),
              Expanded(
                  child: TrackThumbnail(track: picks[1], size: size / 2, radius: 0)),
            ],
          ),
        ),
        const SizedBox(height: 1.5),
        Expanded(
          child: Row(
            children: [
              Expanded(
                  child: TrackThumbnail(track: picks[2], size: size / 2, radius: 0)),
              const SizedBox(width: 1.5),
              Expanded(
                  child: TrackThumbnail(track: picks[3], size: size / 2, radius: 0)),
            ],
          ),
        ),
      ],
    );
  }
}
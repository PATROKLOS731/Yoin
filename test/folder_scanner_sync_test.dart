import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yoin/engine/folder_scanner.dart';

void main() {
  late Directory tmpDir;

  setUp(() {
    tmpDir = Directory.systemTemp.createTempSync('yoin_tree_sync_');
  });

  tearDown(() {
    if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
  });

  test('inserts a newly downloaded track into nested folders without rescanning', () {
    final dlDir = Directory(p.join(tmpDir.path, 'Music', 'Yoin Downloads'))
      ..createSync(recursive: true);
    final newFile = File(p.join(dlDir.path, 'Drake - Legend.m4a'))
      ..writeAsBytesSync(List<int>.filled(64, 0));

    final emptyRoot = YoinFolder(
      name: 'Storage',
      path: tmpDir.path,
      subfolders: const [],
      tracks: const [],
      totalTracks: 0,
    );

    final updated = FolderScanner.insertTrackIntoTree(emptyRoot, newFile.path);
    expect(updated, isNotNull);
    expect(updated!.totalTracks, 1);
    expect(updated.subfolders.length, 1);
    expect(updated.subfolders.first.name, 'Music');
    expect(updated.subfolders.first.subfolders.first.name, 'Yoin Downloads');
    expect(updated.allTracksRecursive.single.path, newFile.path);

    // Re-inserting the same file replaces it cleanly without duplicating
    final updatedAgain = FolderScanner.insertTrackIntoTree(updated, newFile.path);
    expect(updatedAgain!.totalTracks, 1);
    expect(updatedAgain.allTracksRecursive.length, 1);
  });
}
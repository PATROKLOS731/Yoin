import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../engine/yoin_player.dart';
import 'lyrics_engine.dart';

class LyricsSyncEditor extends ConsumerStatefulWidget {
  const LyricsSyncEditor({super.key});

  @override
  ConsumerState<LyricsSyncEditor> createState() => _LyricsSyncEditorState();
}

class _LyricsSyncEditorState extends ConsumerState<LyricsSyncEditor> {
  late final TextEditingController _textCtrl;
  bool _syncMode = false;
  List<String> _rawLines = [];
  List<Duration?> _stamps = [];
  int _cursor = 0;

  @override
  void initState() {
    super.initState();
    final existing = ref.read(yoinPlayerProvider).lyrics;
    final initialText = existing.map((e) => e.text).join('\n');
    _textCtrl = TextEditingController(text: initialText);
  }

  @override
  void dispose() {
    _textCtrl.dispose();
    super.dispose();
  }

  String _fmt(Duration d) {
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    final cs = (d.inMilliseconds.remainder(1000) ~/ 10).toString().padLeft(2, '0');
    return '$m:$s.$cs';
  }

  void _enterSyncMode() {
    final lines = _textCtrl.text
        .split(RegExp(r'\r?\n'))
        .map((l) => l.replaceAll(RegExp(r'\[\d{1,3}:\d{2}(?:[.:]\d{1,3})?\]'), '').trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Paste some lyric lines first!')),
      );
      return;
    }
    setState(() {
      _rawLines = lines;
      _stamps = List<Duration?>.filled(lines.length, null);
      _cursor = 0;
      _syncMode = true;
    });
    final notifier = ref.read(yoinPlayerProvider.notifier);
    notifier.seek(Duration.zero);
    if (!ref.read(yoinPlayerProvider).isPlaying) {
      notifier.togglePlayPause();
    }
  }

  void _stampCurrentLine() {
    if (_cursor >= _rawLines.length) return;
    final pos = ref.read(yoinPlayerProvider.notifier).positionNotifier.value;
    setState(() {
      _stamps[_cursor] = pos;
      if (_cursor < _rawLines.length) _cursor++;
    });
  }

  void _undoLast() {
    if (_cursor <= 0) return;
    setState(() {
      _cursor--;
      _stamps[_cursor] = null;
    });
  }

  Future<void> _saveSynced() async {
    final synced = <LyricLine>[];
    for (var i = 0; i < _rawLines.length; i++) {
      final ts = _stamps[i];
      if (ts != null) {
        synced.add(LyricLine(start: ts, text: _rawLines[i]));
      }
    }
    if (synced.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Tap at least one line to sync first.')),
      );
      return;
    }
    await ref.read(yoinPlayerProvider.notifier).saveSyncedLyrics(synced);
    if (mounted) {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Saved ${synced.length} synced .lrc lines offline!')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(yoinPlayerProvider);
    final notifier = ref.read(yoinPlayerProvider.notifier);

    return Scaffold(
      backgroundColor: const Color(0xFF0A0C16),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Text('Tap-to-Sync .lrc Editor',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        actions: [
          if (_syncMode)
            TextButton(
              onPressed: _saveSynced,
              child: const Text('Save .lrc',
                  style: TextStyle(
                      color: Colors.cyanAccent, fontWeight: FontWeight.w800)),
            )
          else
            TextButton(
              onPressed: _enterSyncMode,
              child: const Text('Start Sync →',
                  style: TextStyle(
                      color: Colors.cyanAccent, fontWeight: FontWeight.w800)),
            ),
        ],
      ),
      body: SafeArea(
        child: !_syncMode
            ? Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Paste plain lyrics below (one line per lyric), then hit "Start Sync".',
                      style: TextStyle(
                          fontSize: 13,
                          color: Colors.white.withValues(alpha: 0.65)),
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: TextField(
                        controller: _textCtrl,
                        maxLines: null,
                        expands: true,
                        textAlignVertical: TextAlignVertical.top,
                        decoration: InputDecoration(
                          hintText: 'Paste lyrics here...',
                          filled: true,
                          fillColor: Colors.white.withValues(alpha: 0.06),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(18),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              )
            : Column(
                children: [
                  // Mini transport strip
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
                    child: Row(
                      children: [
                        Text(
                          _fmt(notifier.positionNotifier.value),
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: Colors.cyanAccent,
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: 'Rewind 3s',
                          onPressed: () {
                            final back = notifier.positionNotifier.value - const Duration(seconds: 3);
                            notifier.seek(back.isNegative ? Duration.zero : back);
                          },
                          icon: const Icon(Icons.replay_5_rounded),
                        ),
                        IconButton(
                          onPressed: notifier.togglePlayPause,
                          icon: Icon(state.isPlaying
                              ? Icons.pause_circle_filled_rounded
                              : Icons.play_circle_filled_rounded,
                              size: 34),
                        ),
                        IconButton(
                          tooltip: 'Undo Line',
                          onPressed: _undoLast,
                          icon: const Icon(Icons.undo_rounded),
                        ),
                      ],
                    ),
                  ),

                  // Scrollable line list
                  Expanded(
                    child: ListView.builder(
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                      itemCount: _rawLines.length,
                      itemBuilder: (_, i) {
                        final isCurrent = i == _cursor;
                        final stamp = _stamps[i];
                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(
                            color: isCurrent
                                ? Colors.cyanAccent.withValues(alpha: 0.16)
                                : Colors.white.withValues(alpha: 0.05),
                            borderRadius: BorderRadius.circular(14),
                            border: isCurrent
                                ? Border.all(color: Colors.cyanAccent, width: 1.5)
                                : null,
                          ),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 68,
                                child: Text(
                                  stamp != null ? _fmt(stamp) : '--:--.--',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: stamp != null
                                        ? Colors.cyanAccent
                                        : Colors.white38,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  _rawLines[i],
                                  style: TextStyle(
                                    fontSize: isCurrent ? 16 : 14,
                                    fontWeight: isCurrent
                                        ? FontWeight.w800
                                        : FontWeight.w500,
                                    color: isCurrent
                                        ? Colors.white
                                        : Colors.white70,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),

                  // Big Tap-on-Beat Button
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
                    child: SizedBox(
                      width: double.infinity,
                      height: 62,
                      child: FilledButton.icon(
                        onPressed: _cursor < _rawLines.length
                            ? _stampCurrentLine
                            : _saveSynced,
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.cyanAccent,
                          foregroundColor: Colors.black,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20),
                          ),
                        ),
                        icon: Icon(_cursor < _rawLines.length
                            ? Icons.touch_app_rounded
                            : Icons.check_rounded),
                        label: Text(
                          _cursor < _rawLines.length
                              ? 'TAP TO SYNC LINE (${_cursor + 1}/${_rawLines.length})'
                              : 'ALL SYNCED — SAVE .LRC',
                          style: const TextStyle(
                              fontWeight: FontWeight.w900, fontSize: 15),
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
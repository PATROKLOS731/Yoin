import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'wifi_drop_server.dart';

class WifiDropSheet extends StatefulWidget {
  const WifiDropSheet({
    super.key,
    required this.targetFolderName,
    required this.targetFolderPath,
  });

  final String targetFolderName;
  final String targetFolderPath;

  @override
  State<WifiDropSheet> createState() => _WifiDropSheetState();
}

class _WifiDropSheetState extends State<WifiDropSheet> {
  final _server = WifiDropServer();
  String? _url;
  String? _error;
  final _recent = <String>[];
  int _count = 0;

  @override
  void initState() {
    super.initState();
    _boot();
  }

  Future<void> _boot() async {
    try {
      final url = await _server.start(
        targetDirPath: widget.targetFolderPath,
        onFileReceived: (rel, total) {
          if (!mounted) return;
          setState(() {
            _count = total;
            _recent.insert(0, rel);
            if (_recent.length > 6) _recent.removeLast();
          });
        },
      );
      if (!mounted) return;
      if (url == null) {
        setState(() => _error = 'Connect your phone & PC to the same Wi-Fi first.');
      } else {
        setState(() => _url = url);
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not start Wi-Fi server: $e');
    }
  }

  @override
  void dispose() {
    _server.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(
        24,
        18,
        24,
        MediaQuery.paddingOf(context).bottom + 24,
      ),
      decoration: const BoxDecoration(
        color: Color(0xFF0E101B),
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              const Icon(Icons.wifi_tethering_rounded, color: Colors.cyanAccent),
              const SizedBox(width: 10),
              const Text(
                'Wi-Fi Folder Drop',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
              ),
              const Spacer(),
              TextButton(
                onPressed: () => Navigator.pop(context, _count > 0),
                child: const Text('Done'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Drop entire folders from your PC browser straight into "${widget.targetFolderName}".',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.65), fontSize: 13),
          ),
          const SizedBox(height: 18),
          if (_error != null)
            Text(_error!, style: const TextStyle(color: Colors.redAccent))
          else if (_url == null)
            const Center(child: Padding(
              padding: EdgeInsets.all(20),
              child: CircularProgressIndicator(),
            ))
          else
            GestureDetector(
              onTap: () {
                Clipboard.setData(ClipboardData(text: _url!));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Copied URL to clipboard')),
                );
              },
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.cyanAccent.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: Colors.cyanAccent.withValues(alpha: 0.4)),
                ),
                child: Column(
                  children: [
                    Text(
                      'OPEN THIS ON YOUR PC BROWSER',
                      style: TextStyle(
                        fontSize: 10,
                        letterSpacing: 1.4,
                        fontWeight: FontWeight.w700,
                        color: Colors.cyanAccent.withValues(alpha: 0.85),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _url!,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (_count > 0) ...[
            const SizedBox(height: 16),
            Text(
              'Received $_count files:',
              style: const TextStyle(
                color: Colors.cyanAccent,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 6),
            ..._recent.map((f) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(
                    '✓ $f',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.white.withValues(alpha: 0.75),
                    ),
                  ),
                )),
          ],
        ],
      ),
    );
  }
}
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/custom_sets_store.dart';
import '../theme.dart';

/// Allows downloading/importing someone else's custom set using a Share Code
/// (`VECNASET1:...` / JSON) or a direct URL.
class UseAnotherSetScreen extends StatefulWidget {
  const UseAnotherSetScreen({super.key, required this.store});

  final CustomSetsStore store;

  @override
  State<UseAnotherSetScreen> createState() => _UseAnotherSetScreenState();
}

class _UseAnotherSetScreenState extends State<UseAnotherSetScreen> {
  final TextEditingController _input = TextEditingController();
  bool _busy = false;
  String? _error;
  CustomSet? _preview;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    if (text == null || text.isEmpty) return;
    _input.text = text;
    setState(() => _error = null);
  }

  Future<void> _loadSet() async {
    final raw = _input.text.trim();
    if (raw.isEmpty) {
      setState(() => _error = 'Set Share Code ya Download URL daalo.');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
      _preview = null;
    });

    try {
      CustomSet? parsed;
      if (raw.startsWith('http://') || raw.startsWith('https://')) {
        parsed = await widget.store.downloadFromUrl(raw);
      } else {
        parsed = CustomSet.tryDecode(raw);
      }

      if (!mounted) return;
      if (parsed == null) {
        setState(() {
          _busy = false;
          _error = 'Invalid set code ya URL. Valid VECNASET1 code ya JSON link daalo.';
        });
        return;
      }
      setState(() {
        _preview = parsed;
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Download fail hua: $e';
      });
    }
  }

  Future<void> _saveToPanel() async {
    final set = _preview;
    if (set == null) return;
    await widget.store.addOrReplace(set);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '"${set.name}" download hokar aapke draggable red panel me add ho gaya!',
        ),
      ),
    );
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    return Scaffold(
      backgroundColor: vecnaBg,
      appBar: AppBar(
        backgroundColor: vecnaBg,
        surfaceTintColor: Colors.transparent,
        title: const Text(
          'Use Another Set',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          const Text(
            'Kisi doosre ka Loud Set download karein',
            style: TextStyle(
              color: vecnaText,
              fontSize: 17,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Apne dost ka VECNASET1 Share Code ya preset JSON URL neeche paste karein. '
            'Save karte hi ye aapke draggable red panel me add ho jayega.',
            style: TextStyle(color: vecnaMuted, fontSize: 13, height: 1.45),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _input,
            minLines: 3,
            maxLines: 5,
            decoration: InputDecoration(
              labelText: 'Share Code ya Preset URL',
              hintText: 'VECNASET1:... ya https://.../preset.json',
              errorText: _error,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : _paste,
                  icon: const Icon(Icons.content_paste_rounded, size: 18),
                  label: const Text('Paste'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: vecnaText,
                    minimumSize: const Size.fromHeight(48),
                    side: const BorderSide(color: Color(0xFF3A3D44)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  onPressed: _busy ? null : _loadSet,
                  icon: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.download_rounded, size: 18),
                  label: const Text('Download / Load Set'),
                ),
              ),
            ],
          ),
          if (preview != null) ...[
            const SizedBox(height: 22),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF14090C),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFA8152C)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    preview.name,
                    style: const TextStyle(
                      color: vecnaText,
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Mic ${(preview.mic * 100).round()}% · Drive ${(preview.makeup * 100).round()}% · '
                    'Bass ${preview.bass >= 0 ? '+' : ''}${preview.bass.round()} dB · '
                    'Clarity +${preview.clarity.toStringAsFixed(1)} dB',
                    style: const TextStyle(
                      color: Color(0xFFD89AA4),
                      fontSize: 12.5,
                    ),
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: _saveToPanel,
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFE11D38),
                    ),
                    icon: const Icon(Icons.check_circle_outline_rounded),
                    label: const Text('Add to My Draggable Panel'),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

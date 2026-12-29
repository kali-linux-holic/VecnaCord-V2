import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/custom_sets_store.dart';
import '../services/discord_api.dart';
import '../theme.dart';
import 'set_added_animation.dart';
import 'set_editor_live_preview.dart';

class UpgradeSetsScreen extends StatefulWidget {
  const UpgradeSetsScreen({
    super.key,
    required this.store,
    this.token,
  });

  final CustomSetsStore store;
  final String? token;

  @override
  State<UpgradeSetsScreen> createState() => _UpgradeSetsScreenState();
}

class _UpgradeSetsScreenState extends State<UpgradeSetsScreen> {
  List<CustomSet> _sets = <CustomSet>[];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final sets = await widget.store.readAll();
    if (!mounted) return;
    setState(() {
      _sets = sets;
      _loading = false;
    });
  }

  Future<void> _openEditor([CustomSet? existing]) async {
    final saved = await Navigator.of(context).push<CustomSet>(
      MaterialPageRoute<CustomSet>(
        builder: (_) => _SetEditorScreen(existing: existing),
      ),
    );
    if (saved == null) return;
    final updated = await widget.store.addOrReplace(saved);
    if (!mounted) return;
    setState(() => _sets = updated);

    showSetAddedAnimation(
      context,
      setName: saved.name,
      isSpecial: saved.isSpecial,
    );

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('"${saved.name}" added to your draggable panel!'),
        action: SnackBarAction(
          label: 'Download Set',
          onPressed: () => _downloadSet(saved),
        ),
      ),
    );
  }

  Future<void> _downloadSet(CustomSet set) async {
    try {
      final path = await widget.store.downloadSetToFile(set);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogCtx) => AlertDialog(
          backgroundColor: vecnaSurface,
          title: const Text('Set Downloaded'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '"${set.name}" has been saved to:',
                style: const TextStyle(color: vecnaMuted, fontSize: 13),
              ),
              const SizedBox(height: 10),
              SelectableText(
                path,
                style: const TextStyle(
                  color: vecnaText,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: path));
                if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('File path copied!')),
                  );
                }
              },
              child: const Text('Copy Path'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogCtx).pop(),
              style: FilledButton.styleFrom(minimumSize: const Size(80, 40)),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to download set: $e')),
      );
    }
  }

  Future<void> _sendToDm(CustomSet set) async {
    final tok = widget.token;
    if (tok == null || tok.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Please log into Discord first (via Go to Discord or Token Login) to send a DM.',
          ),
        ),
      );
      return;
    }

    final idController = TextEditingController();
    final userId = await showDialog<String>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: vecnaSurface,
        title: const Text('Send Set to DM'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Enter the Discord User ID to send "${set.name}" directly to their DM:',
              style: const TextStyle(color: vecnaMuted, fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: idController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Discord User ID',
                hintText: '123456789012345678',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogCtx).pop(idController.text.trim()),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFE11D38),
              minimumSize: const Size(90, 40),
            ),
            child: const Text('Send'),
          ),
        ],
      ),
    );
    idController.dispose();

    if (userId == null || userId.isEmpty) return;

    final api = DiscordApi(tok);
    try {
      final dm = await api.createDm(userId);
      final channelId = dm['id']?.toString() ?? '';
      if (channelId.isEmpty) {
        throw Exception('DM channel ID not returned.');
      }
      final msg = '**VecnaCord Set: ${set.name}**\n'
          'Mic ${(set.mic * 100).round()}% | Drive ${(set.makeup * 100).round()}% | '
          'Bass ${set.bass >= 0 ? '+' : ''}${set.bass.round()} dB | '
          'Clarity +${set.clarity.toStringAsFixed(1)} dB\n'
          'Import in VecnaCord → Use Another Set:\n'
          '```${set.encodeShareCode()}```';
      await api.sendMessage(channelId, msg);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('"${set.name}" sent to user $userId DM!')),
      );
    } on DiscordApiException catch (e) {
      if (!mounted) return;
      final err = e.statusCode == 403
          ? 'Cannot DM this user (DMs closed or not friends/shared server).'
          : 'Discord error (${e.statusCode}): check the User ID.';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to send DM: $e')),
      );
    } finally {
      api.dispose();
    }
  }

  Future<void> _delete(CustomSet set) async {
    final updated = await widget.store.deleteById(set.id);
    if (!mounted) return;
    setState(() => _sets = updated);
  }

  Future<void> _copyShareCode(CustomSet set) async {
    await Clipboard.setData(ClipboardData(text: set.encodeShareCode()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Set Share Code copied! You can send it to anyone.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: vecnaBg,
      appBar: AppBar(
        backgroundColor: vecnaBg,
        surfaceTintColor: Colors.transparent,
        title: const Text(
          'Upgrade Sets',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: const Color(0xFFE11D38),
        foregroundColor: Colors.white,
        onPressed: () => _openEditor(),
        icon: const Icon(Icons.add_rounded),
        label: const Text(
          'Create Set',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _sets.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.tune_rounded,
                          size: 48,
                          color: Color(0xFFE11D38),
                        ),
                        const SizedBox(height: 14),
                        const Text(
                          'Create Your Own Loud Set',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: vecnaText,
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Tune Gain, Bass, Clarity EQ, and FX then save — '
                          'it will be added straight to your draggable red panel.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: vecnaMuted,
                            fontSize: 13,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 20),
                        FilledButton.icon(
                          onPressed: () => _openEditor(),
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFFE11D38),
                            minimumSize: const Size(210, 48),
                          ),
                          icon: const Icon(Icons.add_rounded),
                          label: const Text('Create New Set'),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 90),
                  itemCount: _sets.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final s = _sets[index];
                    return Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFF14090C),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: s.isSpecial
                              ? const Color(0xFF2347E8)
                              : const Color(0xFF4A1520),
                        ),
                      ),
                      child: ListTile(
                        contentPadding: const EdgeInsets.fromLTRB(14, 6, 4, 6),
                        title: Row(
                          children: [
                            if (s.isSpecial) ...[
                              const Icon(
                                Icons.bolt_rounded,
                                color: Color(0xFFFF4D6D),
                                size: 17,
                              ),
                              const SizedBox(width: 4),
                            ],
                            Expanded(
                              child: Text(
                                s.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: vecnaText,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 15,
                                ),
                              ),
                            ),
                          ],
                        ),
                        subtitle: Text(
                          'Mic ${(s.mic * 100).round()}% · Drive ${(s.makeup * 100).round()}% · '
                          'Bass ${s.bass >= 0 ? '+' : ''}${s.bass.round()}dB · '
                          'Clarity +${s.clarity.toStringAsFixed(1)}dB',
                          style: const TextStyle(
                            color: Color(0xFFD89AA4),
                            fontSize: 11.5,
                          ),
                        ),
                        onTap: () => _openEditor(s),
                        trailing: PopupMenuButton<String>(
                          icon: const Icon(
                            Icons.more_vert_rounded,
                            color: vecnaMuted,
                          ),
                          color: vecnaSurface,
                          onSelected: (action) {
                            switch (action) {
                              case 'download':
                                _downloadSet(s);
                              case 'dm':
                                _sendToDm(s);
                              case 'copy':
                                _copyShareCode(s);
                              case 'edit':
                                _openEditor(s);
                              case 'delete':
                                _delete(s);
                            }
                          },
                          itemBuilder: (_) => const [
                            PopupMenuItem(
                              value: 'download',
                              child: Row(
                                children: [
                                  Icon(Icons.download_rounded, size: 18),
                                  SizedBox(width: 10),
                                  Text('Download Set'),
                                ],
                              ),
                            ),
                            PopupMenuItem(
                              value: 'dm',
                              child: Row(
                                children: [
                                  Icon(Icons.send_rounded, size: 18),
                                  SizedBox(width: 10),
                                  Text('Send to DM'),
                                ],
                              ),
                            ),
                            PopupMenuItem(
                              value: 'copy',
                              child: Row(
                                children: [
                                  Icon(Icons.copy_rounded, size: 18),
                                  SizedBox(width: 10),
                                  Text('Copy Share Code'),
                                ],
                              ),
                            ),
                            PopupMenuItem(
                              value: 'edit',
                              child: Row(
                                children: [
                                  Icon(Icons.edit_rounded, size: 18),
                                  SizedBox(width: 10),
                                  Text('Edit Set'),
                                ],
                              ),
                            ),
                            PopupMenuItem(
                              value: 'delete',
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.delete_outline_rounded,
                                    size: 18,
                                    color: vecnaRed,
                                  ),
                                  SizedBox(width: 10),
                                  Text(
                                    'Delete Set',
                                    style: TextStyle(color: vecnaRed),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
    );
  }
}

class _SetEditorScreen extends StatefulWidget {
  const _SetEditorScreen({this.existing});

  final CustomSet? existing;

  @override
  State<_SetEditorScreen> createState() => _SetEditorScreenState();
}

class _SetEditorScreenState extends State<_SetEditorScreen> {
  late final TextEditingController _name = TextEditingController(
    text: widget.existing?.name ?? 'MY ULTRA SET',
  );
  late double _mic = widget.existing?.mic ?? 12.0;
  late double _makeup = widget.existing?.makeup ?? 2.8;
  late double _bass = widget.existing?.bass ?? 7.0;
  late double _clarity = widget.existing?.clarity ?? 9.0;
  late double _gateDb = widget.existing?.gateDb ?? -50.0;
  late double _out = widget.existing?.out ?? 2.8;

  late bool _vecnaOg = widget.existing?.vecnaOg ?? true;
  late bool _godmode = widget.existing?.godmode ?? true;
  late bool _clarityEq = widget.existing?.clarityEq ?? true;
  late bool _noiseGate = widget.existing?.noiseGate ?? true;
  late bool _deEsser = widget.existing?.deEsser ?? true;
  late bool _studioAir = widget.existing?.studioAir ?? true;
  late bool _wider = widget.existing?.wider ?? false;
  late bool _quickHaas = widget.existing?.quickHaas ?? false;
  late bool _bassPunch = widget.existing?.bassPunch ?? true;
  late bool _subBass = widget.existing?.subBass ?? false;
  late bool _megaphone = widget.existing?.megaphone ?? false;
  late bool _pitchProof = widget.existing?.pitchProof ?? false;
  late bool _reverb = widget.existing?.reverb ?? false;
  late bool _limiter = widget.existing?.limiter ?? true;
  late final Map<String, dynamic> _extra = Map<String, dynamic>.from(
    widget.existing?.extra ?? const <String, dynamic>{},
  );
  String _search = '';

  @override
  void initState() {
    super.initState();
    for (final opt in kStudioDspOptions) {
      _extra.putIfAbsent(opt.key, () => opt.isBool ? opt.defaultBool : opt.defaultVal);
    }
  }

  Map<String, dynamic> _currentPreviewParams() => <String, dynamic>{
        'mic': _mic,
        'makeup': _makeup,
        'bass': _bass,
        'clarity': _clarity,
        'gateDb': _gateDb,
        'out': _out,
        'vecnaOg': _vecnaOg,
        'godmode': _godmode,
        'clarityEq': _clarityEq,
        'noiseGate': _noiseGate,
        'deEsser': _deEsser,
        'studioAir': _studioAir,
        'wider': _wider,
        'quickHaas': _quickHaas,
        'bassPunch': _bassPunch,
        'subBass': _subBass,
        'megaphone': _megaphone,
        'pitchProof': _pitchProof,
        'reverb': _reverb,
        'limiter': _limiter,
        ..._extra,
      };

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim().isEmpty ? 'MY ULTRA SET' : _name.text.trim();
    final set = CustomSet(
      id: widget.existing?.id ?? 'usr_${DateTime.now().microsecondsSinceEpoch}',
      name: name,
      author: widget.existing?.author ?? 'You',
      mic: _mic,
      makeup: _makeup,
      bass: _bass,
      clarity: _clarity,
      gateDb: _gateDb,
      out: _out,
      vecnaOg: _vecnaOg,
      godmode: _godmode,
      clarityEq: _clarityEq,
      noiseGate: _noiseGate,
      deEsser: _deEsser,
      studioAir: _studioAir,
      wider: _wider,
      quickHaas: _quickHaas,
      bassPunch: _bassPunch,
      subBass: _subBass,
      megaphone: _megaphone,
      pitchProof: _pitchProof,
      reverb: _reverb,
      limiter: _limiter,
      isSpecial: widget.existing?.isSpecial ?? false,
      extra: _extra,
    );
    Navigator.of(context).pop(set);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: vecnaBg,
      appBar: AppBar(
        backgroundColor: vecnaBg,
        surfaceTintColor: Colors.transparent,
        title: Text(
          widget.existing == null ? 'Create Custom Set' : 'Edit Custom Set',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          TextButton(
            onPressed: _save,
            child: const Text(
              'SAVE',
              style: TextStyle(
                color: Color(0xFFFF4D6D),
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 30),
        children: [
          LiveSetPreviewBar(params: _currentPreviewParams()),
          const SizedBox(height: 14),
          TextField(
            controller: _name,
            decoration: const InputDecoration(
              labelText: 'Set Name',
              hintText: 'e.g. BRUTAL CLEAR 3600%',
            ),
          ),
          const SizedBox(height: 16),
          _slider('MIC GAIN BOOST', '${(_mic * 100).round()}%', _mic, 0.5, 36.0,
              (v) => setState(() => _mic = v)),
          _slider('RMS MAXIMIZER DRIVE', '${(_makeup * 100).round()}%', _makeup,
              1.0, 6.0, (v) => setState(() => _makeup = v)),
          _slider('BASS PUNCH', '${_bass >= 0 ? '+' : ''}${_bass.round()} dB',
              _bass, -6.0, 16.0, (v) => setState(() => _bass = v)),
          _slider('VOCAL CLARITY', '+${_clarity.toStringAsFixed(1)} dB',
              _clarity, 0.0, 12.0, (v) => setState(() => _clarity = v)),
          _slider('NOISE GATE', '${_gateDb.round()} dB', _gateDb, -65.0, -22.0,
              (v) => setState(() => _gateDb = v)),
          _slider('INCOMING VC BOOST', '${(_out * 100).round()}%', _out, 1.0,
              5.0, (v) => setState(() => _out = v)),
          const SizedBox(height: 10),
          const Text(
            'DSP MODULES',
            style: TextStyle(
              color: vecnaMuted,
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 1,
            ),
          ),
          const SizedBox(height: 8),
          _toggle('VECNA OG', _vecnaOg, (v) => setState(() => _vecnaOg = v)),
          _toggle('GODMODE 2400%', _godmode, (v) => setState(() => _godmode = v)),
          _toggle('VOICE CLARITY EQ', _clarityEq,
              (v) => setState(() => _clarityEq = v)),
          _toggle('NOISE GATE', _noiseGate, (v) => setState(() => _noiseGate = v)),
          _toggle('DE-ESSER', _deEsser, (v) => setState(() => _deEsser = v)),
          _toggle('STUDIO AIR', _studioAir, (v) => setState(() => _studioAir = v)),
          _toggle('BASS PUNCH', _bassPunch, (v) => setState(() => _bassPunch = v)),
          _toggle('SUB-BASS 808', _subBass, (v) => setState(() => _subBass = v)),
          _toggle('REVERB ARENA', _reverb, (v) => setState(() => _reverb = v)),
          _toggle('WIDER', _wider, (v) => setState(() => _wider = v)),
          _toggle('QUICK HAAS', _quickHaas, (v) => setState(() => _quickHaas = v)),
          _toggle('PITCHPROOF', _pitchProof, (v) => setState(() => _pitchProof = v)),
          _toggle('MEGAPHONE', _megaphone, (v) => setState(() => _megaphone = v)),
          _toggle('SAFETY LIMITER', _limiter, (v) => setState(() => _limiter = v)),
          const SizedBox(height: 18),
          Text(
            'PRO STUDIO DSP RACK (${kStudioDspOptions.length} OPTIONS)',
            style: const TextStyle(
              color: Color(0xFFFF4D6D),
              fontSize: 12,
              fontWeight: FontWeight.w900,
              letterSpacing: 1,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            onChanged: (v) => setState(() => _search = v.trim().toLowerCase()),
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search_rounded, size: 18),
              hintText: 'Search 130+ EQ, Compressor, Gate, Reverb options...',
              isDense: true,
            ),
          ),
          const SizedBox(height: 8),
          ..._buildGroupedDspOptions(),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: _save,
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFE11D38),
            ),
            child: const Text('Save & Add to Draggable Panel'),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildGroupedDspOptions() {
    final grouped = <String, List<DspOptionSpec>>{};
    for (final opt in kStudioDspOptions) {
      if (_search.isNotEmpty &&
          !opt.label.toLowerCase().contains(_search) &&
          !opt.category.toLowerCase().contains(_search)) {
        continue;
      }
      grouped.putIfAbsent(opt.category, () => <DspOptionSpec>[]).add(opt);
    }
    return grouped.entries.map((entry) {
      return Card(
        color: vecnaSurface,
        margin: const EdgeInsets.only(bottom: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: ExpansionTile(
          initiallyExpanded: _search.isNotEmpty,
          title: Text(
            '${entry.key} (${entry.value.length})',
            style: const TextStyle(
              color: vecnaText,
              fontSize: 13,
              fontWeight: FontWeight.w800,
            ),
          ),
          childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
          children: entry.value.map((opt) {
            if (opt.isBool) {
              final cur = _extra[opt.key] is bool
                  ? _extra[opt.key] as bool
                  : opt.defaultBool;
              return _toggle(opt.label, cur, (v) => setState(() => _extra[opt.key] = v));
            }
            final cur = (_extra[opt.key] is num
                    ? (_extra[opt.key] as num).toDouble()
                    : opt.defaultVal)
                .clamp(opt.min, opt.max);
            final valStr = opt.unit == '%' || opt.unit == 'Hz' || opt.unit == 'ms'
                ? '${cur.round()} ${opt.unit}'
                : '${cur.toStringAsFixed(1)} ${opt.unit}';
            return _slider(
              opt.label,
              valStr,
              cur,
              opt.min,
              opt.max,
              (v) => setState(() => _extra[opt.key] = v),
            );
          }).toList(),
        ),
      );
    }).toList();
  }

  Widget _slider(
    String label,
    String valLabel,
    double value,
    double min,
    double max,
    ValueChanged<double> onChanged,
  ) {
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: const TextStyle(
                color: vecnaText,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              valLabel,
              style: const TextStyle(
                color: Color(0xFFFF4D6D),
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          activeColor: const Color(0xFFE11D38),
          onChanged: onChanged,
        ),
      ],
    );
  }

  Widget _toggle(String label, bool val, ValueChanged<bool> onChanged) {
    return SwitchListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text(
        label,
        style: const TextStyle(
          color: vecnaText,
          fontSize: 13.5,
          fontWeight: FontWeight.w700,
        ),
      ),
      activeColor: Colors.white,
      activeTrackColor: const Color(0xFF9E1328),
      value: val,
      onChanged: onChanged,
    );
  }
}

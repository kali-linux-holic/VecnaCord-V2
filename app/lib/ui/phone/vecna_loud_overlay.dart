import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../services/custom_sets_store.dart';
import '../set_added_animation.dart';
import 'discord_web_screen.dart';

/// Persistent draggable red side button + VECNA // CORD loud control panel
/// for the native Android mobile UI.
class VecnaLoudOverlay extends StatefulWidget {
  const VecnaLoudOverlay({
    super.key,
    required this.token,
    required this.onLogout,
  });

  final String token;
  final Future<void> Function() onLogout;

  @override
  State<VecnaLoudOverlay> createState() => _VecnaLoudOverlayState();
}

class _VecnaLoudOverlayState extends State<VecnaLoudOverlay> {
  static const _storageKey = 'vecnacord_loud_settings_v4';
  final FlutterSecureStorage _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );
  final CustomSetsStore _customSetsStore = CustomSetsStore();
  List<CustomSet> _customSets = <CustomSet>[];
  String? _activeCustomSetId;

  double? _fabX;
  double? _fabY;
  bool _open = false;
  bool _tuningOpen = false;

  // 16 modules + sliders (mobile-boosted defaults)
  double _mic = 10.0;
  double _makeup = 2.8;
  double _bass = 6.0;
  double _clarity = 9.0;
  double _gateDb = -50.0;
  double _out = 2.5;

  final Map<String, bool> _modules = <String, bool>{
    'vecnaOg': true,
    'godmode': true,
    'clarityEq': true,
    'noiseGate': true,
    'deEsser': true,
    'studioAir': true,
    'wider': false,
    'pitchProof': false,
    'quickHaas': false,
    'bassPunch': true,
    'subBass': false,
    'megaphone': false,
    'reverb': false,
    'talky': false,
    'limiter': true,
    'remoteBoost': true,
    'monitor': false,
  };

  static const _sections = <({
    String title,
    String sub,
    List<({String key, String name, String tag, String desc})> items,
  })>[
    (
      title: '✦ 121 / LOUD & CLARITY',
      sub: 'high-output studio voice chain',
      items: [
        (key: 'vecnaOg', name: 'VECNA OG', tag: '[DSP PRESET]', desc: 'loud + broadcast compression'),
        (key: 'godmode', name: 'GODMODE 2400%', tag: '[MAX MAXIMIZER]', desc: '2400% preamp + 4x soft-clip drive'),
        (key: 'clarityEq', name: 'VOICE CLARITY EQ', tag: '[3-BAND CRYSTAL]', desc: '120Hz cut, -4.5dB mud, +5.2kHz bite'),
        (key: 'noiseGate', name: 'NOISE GATE', tag: '[SILENCE GUARD]', desc: 'mutes room hiss between words'),
        (key: 'deEsser', name: 'DE-ESSER', tag: '[HARSH GUARD]', desc: 'tames sharp S/T hiss at max gain'),
        (key: 'studioAir', name: 'STUDIO AIR', tag: '[9.5KHZ CRISP]', desc: 'adds clean condenser sparkle'),
      ],
    ),
    (
      title: '✦ SPATIAL / VOICE FX',
      sub: 'wider · pitchproof · quickhaas · bass',
      items: [
        (key: 'wider', name: 'WIDER', tag: '[STEREO FX]', desc: 'stereo width expansion'),
        (key: 'pitchProof', name: 'PITCHPROOF', tag: '[TONE SHAPER]', desc: 'thickens thin mic mid-range'),
        (key: 'quickHaas', name: 'QUICK HAAS', tag: '[3D HAAS]', desc: '18ms stereo presence layer'),
        (key: 'bassPunch', name: 'BASS PUNCH', tag: '[LOW SHELF]', desc: 'deep heavy voice punch'),
        (key: 'subBass', name: 'SUB-BASS 808', tag: '[+5DB SUB]', desc: 'extra heavy chest bass boost'),
        (key: 'reverb', name: 'REVERB ARENA', tag: '[STUDIO ROOM]', desc: 'clean arena depth without mud'),
        (key: 'megaphone', name: 'MEGAPHONE', tag: '[MID CUT]', desc: 'aggressive midrange shout'),
      ],
    ),
    (
      title: '✦ TALK SET & SAFETY',
      sub: 'clean vocal talk preset & remote boost',
      items: [
        (key: 'talky', name: 'TALKY', tag: '[CLEAN TALK]', desc: 'clear natural talk preset'),
        (key: 'limiter', name: 'SAFETY LIMITER', tag: '[ANTI-CLIP]', desc: 'stops crackling at max gain'),
        (key: 'remoteBoost', name: 'VC VOICE BOOST', tag: '[REMOTE GAIN]', desc: 'boosts incoming VC up to 500%'),
        (key: 'monitor', name: 'MIC MONITOR', tag: '[HEADPHONES]', desc: 'hear your processed mic live'),
      ],
    ),
  ];

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    try {
      final sets = await _customSetsStore.readAll();
      if (mounted) {
        setState(() => _customSets = sets);
      }
    } catch (_) {}
    try {
      final raw = await _storage.read(key: _storageKey);
      if (raw == null || raw.isEmpty) return;
      final map = jsonDecode(raw);
      if (map is! Map) return;
      if (!mounted) return;
      setState(() {
        if (map['mic'] is num) _mic = (map['mic'] as num).toDouble().clamp(0.5, 24.0);
        if (map['makeup'] is num) _makeup = (map['makeup'] as num).toDouble().clamp(1.0, 4.5);
        if (map['bass'] is num) _bass = (map['bass'] as num).toDouble().clamp(-6.0, 16.0);
        if (map['clarity'] is num) _clarity = (map['clarity'] as num).toDouble().clamp(0.0, 12.0);
        if (map['gateDb'] is num) _gateDb = (map['gateDb'] as num).toDouble().clamp(-65.0, -22.0);
        if (map['out'] is num) _out = (map['out'] as num).toDouble().clamp(1.0, 5.0);
        for (final k in _modules.keys.toList()) {
          if (map[k] is bool) _modules[k] = map[k] as bool;
        }
      });
    } catch (_) {}
  }

  Future<void> _saveSettings() async {
    try {
      final payload = <String, dynamic>{
        'updatedAt': DateTime.now().millisecondsSinceEpoch,
        'mic': _mic,
        'makeup': _makeup,
        'bass': _bass,
        'clarity': _clarity,
        'gateDb': _gateDb,
        'out': _out,
        ..._modules,
      };
      await _storage.write(key: _storageKey, value: jsonEncode(payload));
    } catch (_) {}
  }

  int get _activeCount => _modules.values.where((v) => v).length;

  void _applyUltraLoud() {
    setState(() {
      _modules['vecnaOg'] = true;
      _modules['godmode'] = true;
      _modules['clarityEq'] = true;
      _modules['noiseGate'] = true;
      _modules['deEsser'] = true;
      _modules['studioAir'] = true;
      _modules['bassPunch'] = true;
      _modules['limiter'] = true;
      _modules['remoteBoost'] = true;
      _modules['talky'] = false;
      _mic = 18.0;
      _makeup = 3.8;
      _bass = 8.0;
      _clarity = 10.0;
      _out = 4.0;
    });
    _saveSettings();
  }

  void _killAll() {
    setState(() {
      for (final k in _modules.keys.toList()) {
        _modules[k] = false;
      }
      _mic = 1.0;
      _makeup = 1.0;
      _bass = 0.0;
      _clarity = 0.0;
      _out = 1.0;
    });
    _saveSettings();
  }

  void _openVoiceWeb() {
    setState(() => _open = false);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DiscordWebScreen(
          token: widget.token,
          title: 'VECNA // CORD VC',
          initialUrl: 'https://discord.com/channels/@me',
          onLogout: widget.onLogout,
          customSets: _customSets.map((s) => s.toJson()).toList(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    final maxX = (size.width - 60).clamp(8.0, size.width);
    final maxY = (size.height - pad.bottom - 140).clamp(pad.top + 8, size.height);
    final fabX = (_fabX ?? maxX - 6).clamp(8.0, maxX);
    final fabY = (_fabY ?? size.height * 0.48).clamp(pad.top + 8, maxY);

    return Stack(
      children: [
        if (_open)
          Positioned.fill(
            child: GestureDetector(
              onTap: () => setState(() => _open = false),
              child: ColoredBox(color: Colors.black.withValues(alpha: 0.55)),
            ),
          ),
        if (_open)
          Center(
            child: RepaintBoundary(
              child: SafeArea(
              child: Container(
                width: (size.width - 24).clamp(280.0, 360.0),
                height: (size.height * 0.78).clamp(360.0, 620.0),
                decoration: BoxDecoration(
                  color: const Color(0xFF0C0608),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0xFF8F1123), width: 1.2),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFFE11D38).withValues(alpha: 0.25),
                      blurRadius: 32,
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    // Titlebar
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: const BoxDecoration(
                        color: Color(0xFF14080B),
                        border: Border(bottom: BorderSide(color: Color(0xFF3D121A))),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(
                              color: Color(0xFFE11D38),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 8),
                          const Text(
                            'VECNA // CORD',
                            style: TextStyle(
                              color: Color(0xFFB88C94),
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.5,
                            ),
                          ),
                          const Spacer(),
                          GestureDetector(
                            onTap: () => setState(() => _open = false),
                            child: const Padding(
                              padding: EdgeInsets.all(4),
                              child: Icon(Icons.close, color: Color(0xFF9C7980), size: 18),
                            ),
                          ),
                        ],
                      ),
                    ),
                    // Hero
                    Container(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                      decoration: const BoxDecoration(
                        color: Color(0xFF12070A),
                        border: Border(bottom: BorderSide(color: Color(0xFF2B1016))),
                      ),
                      child: Column(
                        children: [
                          const Text(
                            'VECNA CORD',
                            style: TextStyle(
                              color: Color(0xFFE11D38),
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 4.5,
                            ),
                          ),
                          const SizedBox(height: 8),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton(
                              onPressed: _applyUltraLoud,
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF8B0F22),
                                minimumSize: const Size.fromHeight(38),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(4),
                                  side: const BorderSide(color: Color(0xFFB91C34)),
                                ),
                              ),
                              child: const Text(
                                '⚡ MAX LOUD + CRYSTAL VOICE',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 1.1,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton(
                              onPressed: _openVoiceWeb,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFFF3C4CB),
                                minimumSize: const Size.fromHeight(34),
                                side: const BorderSide(color: Color(0xFF4A1C25)),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                              child: const Text(
                                '🎙 OPEN DM / GC / SERVER VC (LOUD)',
                                style: TextStyle(
                                  fontSize: 10.2,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.7,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 7),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                '[ $_activeCount / 17 ACTIVE ]',
                                style: const TextStyle(
                                  color: Color(0xFF9C7980),
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const Text(
                                '● MOBILE 1.8X PREAMP READY',
                                style: TextStyle(
                                  color: Color(0xFF22C55E),
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    // Scrollable modules + tuning
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.all(10),
                        children: [
                          InkWell(
                            onTap: () => setState(() => _tuningOpen = !_tuningOpen),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              decoration: BoxDecoration(
                                color: const Color(0xFF170A0E),
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(color: const Color(0xFF4A1520)),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text(
                                    '⚙ FINE-TUNE GAIN / DRIVE / EQ',
                                    style: TextStyle(
                                      color: Color(0xFFF3C4CB),
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  Text(
                                    _tuningOpen ? '▲' : '▼',
                                    style: const TextStyle(
                                      color: Color(0xFFF3C4CB),
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (_tuningOpen)
                            Container(
                              margin: const EdgeInsets.only(top: 6),
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: const Color(0xFF13080B),
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(color: const Color(0xFF3A121A)),
                              ),
                              child: Column(
                                children: [
                                  _sliderRow('MIC GAIN BOOST', '${(_mic * 100).round()}%', _mic, 0.5, 24.0, (v) => setState(() => _mic = v)),
                                  _sliderRow('RMS MAXIMIZER DRIVE', '${(_makeup * 100).round()}%', _makeup, 1.0, 4.5, (v) => setState(() => _makeup = v)),
                                  _sliderRow('BASS PUNCH', '${_bass >= 0 ? '+' : ''}${_bass.round()} dB', _bass, -6.0, 16.0, (v) => setState(() => _bass = v)),
                                  _sliderRow('VOCAL CLARITY', '+${_clarity.toStringAsFixed(1)} dB', _clarity, 0.0, 12.0, (v) => setState(() => _clarity = v)),
                                  _sliderRow('NOISE GATE', '${_gateDb.round()} dB', _gateDb, -65.0, -22.0, (v) => setState(() => _gateDb = v)),
                                  _sliderRow('INCOMING VC BOOST', '${(_out * 100).round()}%', _out, 1.0, 5.0, (v) => setState(() => _out = v)),
                                ],
                              ),
                            ),
                          for (final sec in _sections) ...[
                            Padding(
                              padding: const EdgeInsets.only(top: 10, bottom: 4),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    sec.title,
                                    style: const TextStyle(
                                      color: Color(0xFFE9D2D6),
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 1,
                                    ),
                                  ),
                                  Text(
                                    sec.sub,
                                    style: const TextStyle(
                                      color: Color(0xFF7E5A62),
                                      fontSize: 9.8,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            for (final item in sec.items)
                              _moduleCard(item.key, item.name, item.tag, item.desc),
                          ],
                          if (_customSets.isNotEmpty) ...[
                            const Padding(
                              padding: EdgeInsets.only(top: 10, bottom: 4),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '✦ CUSTOM & DOWNLOADED SETS',
                                    style: TextStyle(
                                      color: Color(0xFFE9D2D6),
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 1,
                                    ),
                                  ),
                                  Text(
                                    'your saved & imported loud presets',
                                    style: TextStyle(
                                      color: Color(0xFF7E5A62),
                                      fontSize: 9.8,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            for (final cs in _customSets)
                              _customSetCard(cs),
                          ],
                        ],
                      ),
                    ),
                    // Bottom bar
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: const BoxDecoration(
                        color: Color(0xFF12070A),
                        border: Border(top: BorderSide(color: Color(0xFF3D121A))),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: FilledButton(
                              onPressed: _killAll,
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF990F24),
                                minimumSize: const Size.fromHeight(34),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                              child: const Text(
                                '⚠ KILL ALL',
                                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => setState(() => _open = false),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFFE2B8BF),
                                minimumSize: const Size.fromHeight(34),
                                side: const BorderSide(color: Color(0xFF4A1C25)),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                              child: const Text(
                                'DONE',
                                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        // Draggable RED side button
        Positioned(
          left: fabX,
          top: fabY,
          child: RepaintBoundary(
            child: GestureDetector(
            onPanUpdate: (details) {
              setState(() {
                _fabX = ((_fabX ?? fabX) + details.delta.dx).clamp(8.0, maxX);
                _fabY = ((_fabY ?? fabY) + details.delta.dy).clamp(pad.top + 8, maxY);
              });
            },
            onTap: () => setState(() => _open = !_open),
            child: Container(
              width: 50,
              height: 50,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFFE11D38), Color(0xFF8F0C20)],
                ),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFFF4D6D), width: 1.5),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFFE11D38).withValues(alpha: 0.55),
                    blurRadius: 16,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: const Icon(
                Icons.graphic_eq_rounded,
                color: Colors.white,
                size: 26,
              ),
            ),
          ),
        ),
        ),
      ],
    );
  }

  Widget _sliderRow(
    String label,
    String valueLabel,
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
                color: Color(0xFFE2B8BF),
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              valueLabel,
              style: const TextStyle(
                color: Color(0xFFFF4764),
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: const Color(0xFFE11D38),
            inactiveTrackColor: const Color(0xFF3A121A),
            thumbColor: const Color(0xFFFF4D6D),
            trackHeight: 3,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
          ),
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            onChanged: (v) {
              onChanged(v);
              _saveSettings();
            },
          ),
        ),
      ],
    );
  }

  Widget _moduleCard(String key, String name, String tag, String desc) {
    final on = _modules[key] ?? false;
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: on ? const Color(0xFF1C0A10) : const Color(0xFF14090C),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: on ? const Color(0xFFA8152C) : const Color(0xFF301118),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: const TextStyle(
                    color: Color(0xFFF5E9EC),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.7,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${on ? '● ACTIVE' : '○ STANDBY'} $tag · $desc',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: on ? const Color(0xFFD89AA4) : const Color(0xFF8C666E),
                    fontSize: 9.5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Switch(
            value: on,
            activeColor: Colors.white,
            activeTrackColor: const Color(0xFF9E1328),
            inactiveThumbColor: const Color(0xFF8C5A63),
            inactiveTrackColor: const Color(0xFF261015),
            onChanged: (val) {
              setState(() {
                _modules[key] = val;
                if (key == 'talky' && val) {
                  _modules['godmode'] = false;
                  _modules['wider'] = false;
                  _modules['quickHaas'] = false;
                  _modules['pitchProof'] = false;
                  _modules['clarityEq'] = true;
                  _modules['noiseGate'] = true;
                  _modules['limiter'] = true;
                  _mic = 2.4;
                  _clarity = 6.0;
                  _bass = 2.0;
                } else if (key == 'godmode' && val) {
                  _modules['talky'] = false;
                  _modules['limiter'] = true;
                  if (_mic < 12.0) _mic = 14.0;
                }
              });
              _saveSettings();
            },
          ),
        ],
      ),
    );
  }

  Widget _customSetCard(CustomSet cs) {
    final on = _activeCustomSetId == cs.id;
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: on ? const Color(0xFF1C0A10) : const Color(0xFF14090C),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: on ? const Color(0xFFA8152C) : const Color(0xFF301118),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  cs.name,
                  style: const TextStyle(
                    color: Color(0xFFF5E9EC),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.7,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${on ? '● ACTIVE' : '○ TAP TO APPLY'} · Mic ${(cs.mic * 100).round()}% · Drive ${(cs.makeup * 100).round()}%',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: on ? const Color(0xFFD89AA4) : const Color(0xFF8C666E),
                    fontSize: 9.5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Switch(
            value: on,
            activeColor: Colors.white,
            activeTrackColor: const Color(0xFF9E1328),
            inactiveThumbColor: const Color(0xFF8C5A63),
            inactiveTrackColor: const Color(0xFF261015),
            onChanged: (_) {
              setState(() {
                _activeCustomSetId = cs.id;
                _mic = cs.mic;
                _makeup = cs.makeup;
                _bass = cs.bass;
                _clarity = cs.clarity;
                _gateDb = cs.gateDb;
                _out = cs.out;
                _modules['vecnaOg'] = cs.vecnaOg;
                _modules['godmode'] = cs.godmode;
                _modules['clarityEq'] = cs.clarityEq;
                _modules['noiseGate'] = cs.noiseGate;
                _modules['deEsser'] = cs.deEsser;
                _modules['studioAir'] = cs.studioAir;
                _modules['wider'] = cs.wider;
                _modules['quickHaas'] = cs.quickHaas;
                _modules['bassPunch'] = cs.bassPunch;
                _modules['subBass'] = cs.subBass;
                _modules['megaphone'] = cs.megaphone;
                _modules['pitchProof'] = cs.pitchProof;
                _modules['reverb'] = cs.reverb;
                _modules['limiter'] = cs.limiter;
                _modules['talky'] = false;
              });
              _saveSettings();
              showSetAddedAnimation(
                context,
                setName: cs.name,
                isSpecial: cs.isSpecial,
              );
            },
          ),
        ],
      ),
    );
  }
}

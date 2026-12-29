import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../theme.dart';

class DspOptionSpec {
  const DspOptionSpec({
    required this.key,
    required this.category,
    required this.label,
    required this.isBool,
    this.defaultBool = false,
    this.defaultVal = 0.0,
    this.min = -12.0,
    this.max = 12.0,
    this.unit = 'dB',
  });

  final String key;
  final String category;
  final String label;
  final bool isBool;
  final bool defaultBool;
  final double defaultVal;
  final double min;
  final double max;
  final String unit;
}

/// 130+ Studio DSP parameters organized by category for custom set creation.
final List<DspOptionSpec> kStudioDspOptions = _buildStudioDspOptions();

List<DspOptionSpec> _buildStudioDspOptions() {
  final list = <DspOptionSpec>[];

  // 1. 1V1 & Loudness Core (16)
  for (final item in const [
    ('preamp_trim', 'Preamp Trim', 0.0, -12.0, 18.0, 'dB'),
    ('input_pad', 'Input Pad Attenuation', 0.0, -20.0, 0.0, 'dB'),
    ('rms_target', 'RMS Loudness Target', -10.0, -24.0, -2.0, 'dBFS'),
    ('soft_clip_drive', 'Analog Soft-Clip Drive', 2.2, 0.0, 8.0, 'x'),
    ('tube_warmth', 'Tube Harmonic Warmth', 1.2, 0.0, 6.0, 'x'),
    ('peak_punch', 'Transient Punch Boost', 2.5, 0.0, 10.0, 'dB'),
    ('vocal_density', '1v1 Vocal Density', 65.0, 0.0, 100.0, '%'),
    ('loud_test_boost', 'Loud Test Extra Gain', 4.0, 0.0, 12.0, 'dB'),
  ]) {
    list.add(DspOptionSpec(
      key: item.$1,
      category: '1V1 & Loudness Core',
      label: item.$2,
      isBool: false,
      defaultVal: item.$3,
      min: item.$4,
      max: item.$5,
      unit: item.$6,
    ));
  }
  for (final b in const [
    ('mode_1v1_pure', '1v1 Pure Loud Mode', true),
    ('mode_loud_test', 'Loud Test Max Mode', false),
    ('mode_death_3600', 'Death 3600% Mode', false),
    ('mode_ultra_3600', 'Ultra Loud 3600% Mode', false),
    ('anti_echo_aec', 'Anti-Echo (AEC) Guard', true),
    ('dc_offset_cut', 'DC Offset Blocker', true),
    ('auto_leveler', 'Auto Broadcast Leveler', true),
    ('zero_clip_protect', 'Zero-Clip Brickwall', true),
  ]) {
    list.add(DspOptionSpec(
      key: b.$1,
      category: '1V1 & Loudness Core',
      label: b.$2,
      isBool: true,
      defaultBool: b.$3,
    ));
  }

  // 2. 31-Band Graphic / Parametric EQ (31)
  const bands = [
    '20 Hz', '25 Hz', '31 Hz', '40 Hz', '50 Hz', '63 Hz', '80 Hz', '100 Hz',
    '125 Hz', '160 Hz', '200 Hz', '250 Hz', '315 Hz', '400 Hz', '500 Hz', '630 Hz',
    '800 Hz', '1 kHz', '1.25 kHz', '1.6 kHz', '2 kHz', '2.5 kHz', '3.15 kHz', '4 kHz',
    '5 kHz', '6.3 kHz', '8 kHz', '10 kHz', '12.5 kHz', '16 kHz', '20 kHz',
  ];
  for (var i = 0; i < bands.length; i++) {
    final hz = bands[i];
    double def = 0.0;
    if (i <= 6) def = -4.0;
    if (hz == '250 Hz') def = -3.5;
    if (hz == '2.5 kHz' || hz == '3.15 kHz') def = 4.5;
    if (hz == '6.3 kHz') def = -2.5;
    list.add(DspOptionSpec(
      key: 'eq_band_$i',
      category: '31-Band Equalizer APO EQ',
      label: 'EQ Band $hz',
      isBool: false,
      defaultVal: def,
      min: -15.0,
      max: 15.0,
      unit: 'dB',
    ));
  }

  // 3. Dynamics, Compressor & Limiter (16)
  for (final item in const [
    ('comp_thresh', 'Compressor Threshold', -28.0, -50.0, 0.0, 'dB'),
    ('comp_ratio', 'Compressor Ratio', 10.0, 1.0, 20.0, ':1'),
    ('comp_knee', 'Compressor Soft Knee', 10.0, 0.0, 30.0, 'dB'),
    ('comp_attack', 'Compressor Attack', 2.0, 0.5, 50.0, 'ms'),
    ('comp_release', 'Compressor Release', 120.0, 20.0, 500.0, 'ms'),
    ('comp_mix', 'Parallel Comp Mix', 100.0, 0.0, 100.0, '%'),
    ('lim_ceiling', 'Limiter Ceiling', -0.3, -6.0, 0.0, 'dB'),
    ('lim_release', 'Limiter Release', 50.0, 10.0, 250.0, 'ms'),
    ('multiband_low', 'Multiband Low Drive', 3.0, -6.0, 12.0, 'dB'),
    ('multiband_mid', 'Multiband Mid Drive', 5.0, -6.0, 12.0, 'dB'),
    ('multiband_high', 'Multiband High Drive', 2.0, -6.0, 12.0, 'dB'),
  ]) {
    list.add(DspOptionSpec(
      key: item.$1,
      category: 'Dynamics & Compressor',
      label: item.$2,
      isBool: false,
      defaultVal: item.$3,
      min: item.$4,
      max: item.$5,
      unit: item.$6,
    ));
  }
  for (final b in const [
    ('comp_enable', 'Enable Broadcast Compressor', true),
    ('comp_auto_makeup', 'Auto Makeup Gain', true),
    ('lim_lookahead', 'Lookahead Limiter', true),
    ('multiband_enable', '3-Band Multiband Mode', true),
    ('transient_shaper', 'Crisp Attack Shaper', false),
  ]) {
    list.add(DspOptionSpec(
      key: b.$1,
      category: 'Dynamics & Compressor',
      label: b.$2,
      isBool: true,
      defaultBool: b.$3,
    ));
  }

  // 4. Noise Gate & Anti-Echo (14)
  for (final item in const [
    ('gate_attack', 'Gate Open Attack', 8.0, 1.0, 50.0, 'ms'),
    ('gate_hold', 'Gate Hold Time', 300.0, 50.0, 1000.0, 'ms'),
    ('gate_release', 'Gate Close Release', 80.0, 15.0, 400.0, 'ms'),
    ('gate_floor', 'Gate Noise Floor', -45.0, -80.0, -10.0, 'dB'),
    ('hp_freq', 'Highpass Rumble Cut', 100.0, 40.0, 350.0, 'Hz'),
    ('lp_freq', 'Lowpass Hiss Cut', 18000.0, 4000.0, 20000.0, 'Hz'),
    ('deess_freq', 'De-Esser Center Freq', 6600.0, 4000.0, 9500.0, 'Hz'),
    ('deess_cut', 'De-Esser Attenuation', -3.5, -12.0, 0.0, 'dB'),
  ]) {
    list.add(DspOptionSpec(
      key: item.$1,
      category: 'Noise Gate & Clarity',
      label: item.$2,
      isBool: false,
      defaultVal: item.$3,
      min: item.$4,
      max: item.$5,
      unit: item.$6,
    ));
  }
  for (final b in const [
    ('fan_hum_cut', 'AC / Fan Hum Suppressor', true),
    ('notch_50hz', '50Hz Mains Hum Notch', false),
    ('notch_60hz', '60Hz Mains Hum Notch', false),
    ('plosive_guard', 'P/B Pop Filter', true),
    ('breath_tamer', 'Breath & Click Reducer', true),
    ('smooth_expander', 'Smooth Expander Curve', true),
  ]) {
    list.add(DspOptionSpec(
      key: b.$1,
      category: 'Noise Gate & Clarity',
      label: b.$2,
      isBool: true,
      defaultBool: b.$3,
    ));
  }

  // 5. Reverb & Spatial Room (16)
  for (final item in const [
    ('rev_wet', 'Reverb Wet Mix', 22.0, 0.0, 80.0, '%'),
    ('rev_fb', 'Reverb Feedback Tail', 16.0, 0.0, 45.0, '%'),
    ('rev_delay', 'Reverb Room Size', 55.0, 15.0, 220.0, 'ms'),
    ('rev_damp', 'Reverb High-Cut Damp', 4200.0, 1000.0, 10000.0, 'Hz'),
    ('rev_predelay', 'Reverb Pre-Delay', 12.0, 0.0, 80.0, 'ms'),
    ('echo_wet', 'Echo Slapback Wet', 0.0, 0.0, 50.0, '%'),
    ('echo_time', 'Echo Delay Time', 180.0, 40.0, 500.0, 'ms'),
    ('haas_delay', 'Haas Stereo Delay', 18.0, 5.0, 35.0, 'ms'),
    ('haas_mix', 'Haas Stereo Mix', 0.0, 0.0, 100.0, '%'),
    ('stereo_width', 'Stereo Width Spread', 100.0, 0.0, 200.0, '%'),
  ]) {
    list.add(DspOptionSpec(
      key: item.$1,
      category: 'Reverb & Spatial FX',
      label: item.$2,
      isBool: false,
      defaultVal: item.$3,
      min: item.$4,
      max: item.$5,
      unit: item.$6,
    ));
  }
  for (final b in const [
    ('rev_room_mode', 'Reverb Room Preset', false),
    ('rev_arena_mode', 'Reverb Arena Preset', false),
    ('rev_plate_mode', 'Reverb Studio Plate', false),
    ('echo_enable', 'Enable Clean Echo', false),
    ('chorus_double', 'Vocal Doubler Thickener', false),
    ('spatial_3d', '3D Presence Widener', false),
  ]) {
    list.add(DspOptionSpec(
      key: b.$1,
      category: 'Reverb & Spatial FX',
      label: b.$2,
      isBool: true,
      defaultBool: b.$3,
    ));
  }

  // 6. Bass, Harmonics & Stereo Pan (16)
  for (final item in const [
    ('sub_bass_freq', 'Sub-Bass Shelf Freq', 110.0, 60.0, 220.0, 'Hz'),
    ('sub_bass_gain', 'Sub-Bass 808 Gain', 4.0, -6.0, 16.0, 'dB'),
    ('mud_cut_freq', 'Mud Cut Center Freq', 250.0, 150.0, 450.0, 'Hz'),
    ('mud_cut_gain', 'Mud Cut Depth', -3.5, -10.0, 0.0, 'dB'),
    ('presence_freq', 'Presence Peak Freq', 2600.0, 1500.0, 4500.0, 'Hz'),
    ('air_freq', 'Studio Air Shelf Freq', 10000.0, 6000.0, 15000.0, 'Hz'),
    ('air_gain', 'Studio Air Gain', 2.5, 0.0, 10.0, 'dB'),
    ('manual_pan', 'Stereo Pan (L / R)', 0.0, -100.0, 100.0, '%'),
    ('auto_pan_spd', 'Auto-Pan L/R Speed', 1.2, 0.2, 4.0, 'Hz'),
    ('exciter_mix', 'Harmonic Exciter Mix', 18.0, 0.0, 100.0, '%'),
  ]) {
    list.add(DspOptionSpec(
      key: item.$1,
      category: 'Tone, Bass & Stereo Pan',
      label: item.$2,
      isBool: false,
      defaultVal: item.$3,
      min: item.$4,
      max: item.$5,
      unit: item.$6,
    ));
  }
  for (final b in const [
    ('auto_pan_on', 'Auto-Pan L/R Sweep', false),
    ('phase_invert', 'Phase Polarity Flip', false),
    ('dual_mono', 'Dual-Mono Center Lock', true),
    ('harmonic_exciter', 'Crisp Harmonic Exciter', true),
    ('warm_analog', 'Analog Console Color', true),
    ('opus_510_target', 'Opus 510kbps Stereo Hint', true),
  ]) {
    list.add(DspOptionSpec(
      key: b.$1,
      category: 'Tone, Bass & Stereo Pan',
      label: b.$2,
      isBool: true,
      defaultBool: b.$3,
    ));
  }

  // 7. VC Output & Battle Routing (12)
  for (final item in const [
    ('vc_duck_pct', 'Auto-Duck Others %', 0.0, 0.0, 80.0, '%'),
    ('remote_eq_clarity', 'Remote Voice Clarity', 2.0, 0.0, 8.0, 'dB'),
    ('monitor_vol', 'Live Preview Monitor Vol', 55.0, 10.0, 100.0, '%'),
    ('mobile_preamp', 'Mobile Mic Preamp Mult', 2.0, 1.0, 3.0, 'x'),
    ('pc_preamp', 'PC Mic Preamp Mult', 1.2, 1.0, 2.5, 'x'),
    ('fade_in_ms', 'Mic Key-On Fade In', 10.0, 0.0, 100.0, 'ms'),
  ]) {
    list.add(DspOptionSpec(
      key: item.$1,
      category: 'VC Output & Routing',
      label: item.$2,
      isBool: false,
      defaultVal: item.$3,
      min: item.$4,
      max: item.$5,
      unit: item.$6,
    ));
  }
  for (final b in const [
    ('vc_remote_boost', 'Incoming VC Boost', true),
    ('auto_optimize_discord', 'Auto-Optimize Discord Mic', true),
    ('low_cpu_dsp', 'Low-End CPU Saver DSP', false),
    ('high_sample_48k', '48 kHz Studio Engine', true),
    ('battle_priority', '1v1 Priority Headroom', true),
    ('keep_awake_vc', 'Keep AudioContext Awake', true),
  ]) {
    list.add(DspOptionSpec(
      key: b.$1,
      category: 'VC Output & Routing',
      label: b.$2,
      isBool: true,
      defaultBool: b.$3,
    ));
  }

  return list;
}

class LiveSetPreviewBar extends StatefulWidget {
  const LiveSetPreviewBar({
    super.key,
    required this.params,
  });

  final Map<String, dynamic> params;

  @override
  State<LiveSetPreviewBar> createState() => _LiveSetPreviewBarState();
}

class _LiveSetPreviewBarState extends State<LiveSetPreviewBar> {
  InAppWebViewController? _ctrl;
  bool _active = false;
  bool _ready = false;
  String _status = 'Tap Live Preview to hear your custom set in real time';

  @override
  void didUpdateWidget(covariant LiveSetPreviewBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_active && _ready) {
      _pushParams();
    }
  }

  Future<void> _pushParams() async {
    final c = _ctrl;
    if (c == null) return;
    final jsonStr = jsonEncode(widget.params);
    try {
      await c.evaluateJavascript(
        source: 'window.updateSetPreview && window.updateSetPreview($jsonStr);',
      );
    } catch (_) {}
  }

  Future<void> _toggle() async {
    final c = _ctrl;
    if (c == null) return;
    final next = !_active;
    setState(() {
      _active = next;
      _status = next
          ? 'LIVE PREVIEW ON — Speak into mic to test!'
          : 'Tap Live Preview to hear your custom set in real time';
    });
    try {
      if (next) {
        final jsonStr = jsonEncode(widget.params);
        await c.evaluateJavascript(
          source: 'window.startSetPreview && window.startSetPreview($jsonStr);',
        );
      } else {
        await c.evaluateJavascript(
          source: 'window.stopSetPreview && window.stopSetPreview();',
        );
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _ctrl?.evaluateJavascript(
      source: 'window.stopSetPreview && window.stopSetPreview();',
    );
    super.dispose();
  }

  static const String _previewHtml = '''
<!doctype html><html><body style="margin:0;background:#14090c;overflow:hidden;">
<div id="vu" style="height:6px;width:0%;background:linear-gradient(90deg,#22c55e,#f59e0b,#ef4444);transition:width 40ms linear;"></div>
<script>
let ctx, stream, src, hp, mud, pres, deess, bass, gain, comp, makeup, revDelay, revFb, revWet, lim, an, timer;
function applyP(p){
  if(!ctx) return;
  const now = ctx.currentTime;
  const clarityOn = !!p.clarityEq;
  if(hp) hp.frequency.setTargetAtTime(p.hp_freq || 100, now, 0.02);
  if(mud) mud.gain.setTargetAtTime(clarityOn ? (p.mud_cut_gain || -3.5) : 0, now, 0.02);
  if(pres) pres.gain.setTargetAtTime(clarityOn ? (p.clarity || 8) : 0, now, 0.02);
  if(deess) deess.gain.setTargetAtTime(p.deEsser ? (p.deess_cut || -3.5) : 0, now, 0.02);
  if(bass) bass.gain.setTargetAtTime(p.bassPunch ? (p.bass || 5) : 0, now, 0.02);
  if(gain) gain.gain.setTargetAtTime(Math.min(20, Number(p.mic || 8)), now, 0.02);
  if(comp){
    comp.threshold.setTargetAtTime(Number(p.comp_thresh || -28), now, 0.02);
    comp.ratio.setTargetAtTime(Number(p.comp_ratio || 10), now, 0.02);
  }
  if(makeup) makeup.gain.setTargetAtTime(Math.min(4.5, Number(p.makeup || 2.5)) * 0.45, now, 0.02);
  if(revWet && revFb){
    const on = !!p.reverb || !!p.rev_room_mode || !!p.rev_arena_mode;
    revWet.gain.setTargetAtTime(on ? ((p.rev_wet || 24) / 100) : 0, now, 0.02);
    revFb.gain.setTargetAtTime(on ? Math.min(0.32, (p.rev_fb || 16) / 100) : 0, now, 0.02);
  }
}
window.updateSetPreview = applyP;
window.startSetPreview = async function(p){
  try{
    if(!ctx) ctx = new (window.AudioContext || window.webkitAudioContext)();
    if(ctx.state === 'suspended') await ctx.resume();
    stream = await navigator.mediaDevices.getUserMedia({audio:{echoCancellation:true,noiseSuppression:false,autoGainControl:false},video:false});
    src = ctx.createMediaStreamSource(stream);
    hp = ctx.createBiquadFilter(); hp.type='highpass';
    mud = ctx.createBiquadFilter(); mud.type='peaking'; mud.frequency.value=250;
    pres = ctx.createBiquadFilter(); pres.type='peaking'; pres.frequency.value=2600;
    deess = ctx.createBiquadFilter(); deess.type='peaking'; deess.frequency.value=6600;
    bass = ctx.createBiquadFilter(); bass.type='lowshelf'; bass.frequency.value=160;
    gain = ctx.createGain();
    comp = ctx.createDynamicsCompressor();
    makeup = ctx.createGain();
    revDelay = ctx.createDelay(0.25); revDelay.delayTime.value = 0.055;
    revFb = ctx.createGain();
    revWet = ctx.createGain();
    lim = ctx.createDynamicsCompressor(); lim.threshold.value = -0.3; lim.ratio.value = 20;
    an = ctx.createAnalyser(); an.fftSize = 256;
    src.connect(hp); hp.connect(mud); mud.connect(pres); pres.connect(deess);
    deess.connect(bass); bass.connect(gain); gain.connect(comp); comp.connect(makeup);
    makeup.connect(lim);
    makeup.connect(revDelay); revDelay.connect(revFb); revFb.connect(revDelay);
    revDelay.connect(revWet); revWet.connect(lim);
    lim.connect(an); an.connect(ctx.destination);
    applyP(p);
    const buf = new Uint8Array(an.fftSize);
    timer = setInterval(()=>{
      if(!an) return;
      an.getByteTimeDomainData(buf);
      let s=0; for(let i=0;i<buf.length;i++){const v=(buf[i]-128)/128; s+=v*v;}
      const db = 20*Math.log10(Math.max(Math.sqrt(s/buf.length), 1e-4));
      const pct = Math.max(0, Math.min(100, ((db+60)/55)*100));
      document.getElementById('vu').style.width = pct.toFixed(0)+'%';
    }, 50);
  }catch(e){}
};
window.stopSetPreview = function(){
  if(timer){clearInterval(timer); timer=null;}
  if(stream){try{stream.getTracks().forEach(t=>t.stop());}catch(e){} stream=null;}
  if(ctx){try{ctx.close();}catch(e){} ctx=null;}
  document.getElementById('vu').style.width='0%';
};
</script></body></html>
''';

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: vecnaSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: _active ? vecnaGreen : const Color(0xFF8F1123),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'LIVE SET PREVIEW',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 12.5,
                        color: vecnaText,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _status,
                      style: const TextStyle(color: vecnaMuted, fontSize: 11),
                    ),
                  ],
                ),
              ),
              FilledButton.icon(
                onPressed: _toggle,
                style: FilledButton.styleFrom(
                  backgroundColor: _active ? vecnaGreen : const Color(0xFFE11D38),
                  minimumSize: const Size(116, 40),
                ),
                icon: Icon(_active ? Icons.stop_rounded : Icons.mic_rounded, size: 18),
                label: Text(_active ? 'STOP' : 'LIVE TEST'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 8,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: InAppWebView(
                initialData: InAppWebViewInitialData(data: _previewHtml),
                initialSettings: InAppWebViewSettings(
                  javaScriptEnabled: true,
                  mediaPlaybackRequiresUserGesture: false,
                ),
                onWebViewCreated: (c) {
                  _ctrl = c;
                  _ready = true;
                },
                onPermissionRequest: (controller, request) async {
                  return PermissionResponse(
                    resources: request.resources,
                    action: PermissionResponseAction.GRANT,
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

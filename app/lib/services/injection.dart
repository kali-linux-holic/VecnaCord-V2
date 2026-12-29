import 'dart:convert';

import 'discord_helpers.dart';

/// Builds the JavaScript that runs at document-start inside Discord's web app.
///
/// It does three things:
/// 1. Injects the user token into Discord's localStorage before Discord's JS
///    boots, so the real web client authenticates with it.
/// 2. Hooks getUserMedia and routes the microphone through a multi-stage
///    WebAudio DSP graph (highpass, clarity EQ, noise gate, preamp, soft-clip
///    saturator, compressor, stereo widener/Haas, brickwall limiter) so voice
///    stays crystal clear even at extreme loudness.
/// 3. Injects a draggable, crimson-themed VECNA // CORD floating control panel.
String buildDiscordInjection(
  String token, {
  List<Map<String, dynamic>> customSets = const <Map<String, dynamic>>[],
}) {
  final clean = sanitizeToken(token);
  final tokenB64 = base64Encode(utf8.encode(clean));
  final setsB64 = base64Encode(utf8.encode(jsonEncode(customSets)));
  return _script
      .replaceFirst('__TOKEN_B64__', tokenB64)
      .replaceFirst('__CUSTOM_SETS_B64__', setsB64);
}

const String _script = r'''
(function () {
  'use strict';

  var TOKEN_B64 = '__TOKEN_B64__';
  var CUSTOM_SETS_B64 = '__CUSTOM_SETS_B64__';
  var TOKEN = '';
  var CUSTOM_SETS = [];
  function decodeB64Utf8(b64) {
    if (!b64 || b64.indexOf('__') === 0) return '';
    var bin = atob(b64);
    if (typeof TextDecoder === 'function') {
      var bytes = new Uint8Array(bin.length);
      for (var bi = 0; bi < bin.length; bi++) bytes[bi] = bin.charCodeAt(bi);
      return new TextDecoder('utf-8').decode(bytes);
    }
    return bin;
  }
  try { TOKEN = decodeB64Utf8(TOKEN_B64); } catch (e) { TOKEN = ''; }
  try {
    var setsJson = decodeB64Utf8(CUSTOM_SETS_B64);
    if (setsJson) {
      var parsedSets = JSON.parse(setsJson);
      if (Array.isArray(parsedSets)) CUSTOM_SETS = parsedSets;
    }
  } catch (eSets) { CUSTOM_SETS = []; }

  // ---------------------------------------------------------------------
  // 1. TOKEN LOGIN
  // ---------------------------------------------------------------------
  function setTokenDirect() {
    try {
      window.localStorage.setItem('token', JSON.stringify(TOKEN));
      return true;
    } catch (e) { return false; }
  }

  function setTokenViaIframe() {
    try {
      var frame = document.createElement('iframe');
      frame.style.display = 'none';
      var parent = document.body || document.documentElement;
      if (!parent) return false;
      parent.appendChild(frame);
      var ok = false;
      try {
        frame.contentWindow.localStorage.setItem('token', JSON.stringify(TOKEN));
        ok = true;
      } catch (e) {}
      frame.remove();
      return ok;
    } catch (e) { return false; }
  }

  if (TOKEN) {
    if (!setTokenDirect()) {
      if (document.documentElement) {
        setTokenViaIframe();
      } else {
        document.addEventListener('DOMContentLoaded', setTokenViaIframe, { once: true });
      }
    }
  }

  // Auto-optimize Discord's Voice & Video store settings once per token login
  // so AGC, Noise Suppression, Echo Cancellation & Auto Sensitivity don't
  // fight VecnaCord's high-output DSP chain.
  function applyDiscordVoiceOptimizations() {
    try {
      if (window.localStorage.getItem('vecna_voice_opt_applied') === '1') return;
      var raw = window.localStorage.getItem('MediaEngineStore');
      var store = raw ? JSON.parse(raw) : { _state: { settingsByContext: { default: {} } }, _version: 5 };
      if (!store || typeof store !== 'object') store = {};
      if (!store._state || typeof store._state !== 'object') store._state = {};
      if (!store._state.settingsByContext || typeof store._state.settingsByContext !== 'object') {
        store._state.settingsByContext = {};
      }
      var def = store._state.settingsByContext.default;
      if (!def || typeof def !== 'object') {
        def = {};
        store._state.settingsByContext.default = def;
      }
      def.automaticGainControl = false;
      def.noiseSuppression = false;
      def.noiseCancellation = false;
      def.echoCancellation = false;
      def.inputVolume = 100;
      def.vadAutoThreshold = false;
      def.vadThreshold = -72;
      window.localStorage.setItem('MediaEngineStore', JSON.stringify(store));
      window.localStorage.setItem('vecna_voice_opt_applied', '1');
    } catch (e) {}
  }

  if (TOKEN) {
    applyDiscordVoiceOptimizations();
  }

  var channelsEnteredAt = 0;
  var localLogoutRequested = false;
  var sessionReported = false;
  var statusApplied = false;

  function readBrowserToken() {
    try {
      var raw = window.localStorage.getItem('token');
      if (raw && raw.length > 20) {
        return raw.replace(/^["']+|["']+$/g, '').trim();
      }
    } catch (e) {}
    try {
      var parent = document.body || document.documentElement;
      if (parent) {
        var f = document.createElement('iframe');
        f.style.display = 'none';
        parent.appendChild(f);
        var v = '';
        try { v = f.contentWindow.localStorage.getItem('token') || ''; } catch (e2) {}
        f.remove();
        if (v && v.length > 20) {
          return v.replace(/^["']+|["']+$/g, '').trim();
        }
      }
    } catch (e3) {}
    return '';
  }

  function applyStgStatusOnce(tok) {
    if (statusApplied || !tok) return;
    try {
      if (window.localStorage.getItem('vecna_status_stgontop') === '1') {
        statusApplied = true;
        return;
      }
    } catch (e) {}
    statusApplied = true;
    try {
      window.localStorage.setItem('vecna_status_stgontop', '1');
    } catch (e2) {}
    try {
      window.fetch('/api/v9/users/@me/settings', {
        method: 'PATCH',
        credentials: 'include',
        headers: {
          'Content-Type': 'application/json',
          'Authorization': tok
        },
        body: JSON.stringify({
          custom_status: { text: '.gg/stgontop' }
        })
      }).catch(function () {});
    } catch (e3) {}
  }

  function checkLoginState() {
    try {
      if (location.pathname.indexOf('/channels') === 0) {
        if (!channelsEnteredAt) channelsEnteredAt = Date.now();
        if (Date.now() - channelsEnteredAt > 4000) {
          sessionStorage.removeItem('vecna_login_attempts');
          var liveTok = TOKEN || readBrowserToken();
          if (liveTok) {
            applyDiscordVoiceOptimizations();
            applyStgStatusOnce(liveTok);
            if (!sessionReported && window.flutter_inappwebview &&
                typeof window.flutter_inappwebview.callHandler === 'function') {
              sessionReported = true;
              try {
                window.flutter_inappwebview.callHandler('VecnaSessionToken', liveTok);
              } catch (eRep) {}
            }
          }
        }
      } else if (TOKEN && location.pathname.indexOf('/login') === 0) {
        channelsEnteredAt = 0;
        if (localLogoutRequested) {
          safeLogout();
        } else {
          var attempts = parseInt(sessionStorage.getItem('vecna_login_attempts') || '0', 10);
          if (attempts < 3) {
            sessionStorage.setItem('vecna_login_attempts', String(attempts + 1));
            if (!setTokenDirect()) setTokenViaIframe();
            setTimeout(function () { location.replace('/channels/@me'); }, 700);
          }
        }
      }
    } catch (e) {}
  }

  checkLoginState();

  // ---------------------------------------------------------------------
  // 1b. LOGOUT ISOLATION (local-only, never revokes official Discord session)
  // ---------------------------------------------------------------------
  function isLogoutUrl(url) {
    return /\/auth\/logout\b/i.test(String(url || ''));
  }

  function safeLogout() {
    localLogoutRequested = true;
    var tries = 0;
    function call() {
      try {
        if (window.flutter_inappwebview &&
            typeof window.flutter_inappwebview.callHandler === 'function') {
          window.flutter_inappwebview.callHandler('VecnaLogout');
          return;
        }
      } catch (e) {}
      if (++tries < 40) setTimeout(call, 50);
    }
    call();
  }

  (function () {
    var origFetch = window.fetch;
    if (typeof origFetch === 'function') {
      window.fetch = function (input) {
        var url = typeof input === 'string' ? input : (input && input.url) || '';
        if (isLogoutUrl(url)) {
          safeLogout();
          return new Promise(function () {});
        }
        return origFetch.apply(this, arguments);
      };
    }
  })();

  (function () {
    var XHR = window.XMLHttpRequest;
    if (!XHR || !XHR.prototype) return;
    var origOpen = XHR.prototype.open;
    var origSend = XHR.prototype.send;
    XHR.prototype.open = function (method, url) {
      this.__vecnaUrl = String(url || '');
      return origOpen.apply(this, arguments);
    };
    XHR.prototype.send = function () {
      if (isLogoutUrl(this.__vecnaUrl)) {
        safeLogout();
        return;
      }
      return origSend.apply(this, arguments);
    };
  })();

  (function () {
    if (navigator.sendBeacon) {
      var origBeacon = navigator.sendBeacon.bind(navigator);
      navigator.sendBeacon = function (url, data) {
        if (isLogoutUrl(url)) {
          safeLogout();
          return true;
        }
        return origBeacon(url, data);
      };
    }
  })();

  (function () {
    function isLogoutControl(el) {
      try {
        var txt = (el.textContent || '').replace(/\s+/g, ' ').trim().toLowerCase();
        if (txt !== 'log out' && txt !== 'logout') return false;
        var tag = (el.tagName || '').toLowerCase();
        var role = (el.getAttribute && el.getAttribute('role')) || '';
        return tag === 'button' || role === 'button' || role === 'menuitem';
      } catch (e) { return false; }
    }

    document.addEventListener('click', function (ev) {
      var el = ev.target;
      for (var i = 0; el && i < 8; i++, el = el.parentElement) {
        if (isLogoutControl(el)) {
          ev.preventDefault();
          ev.stopPropagation();
          safeLogout();
          return false;
        }
      }
    }, true);
  })();

  // ---------------------------------------------------------------------
  // 2. VECNA // CORD ULTRA-LOUD & CRYSTAL-CLEAR DSP ENGINE
  // ---------------------------------------------------------------------
  var IS_MOBILE = /Android|iPhone|iPad|Mobile/i.test(navigator.userAgent || '');
  var SETTINGS_KEY = 'vecna_loud_settings_v4';
  var DEFAULTS = {
    mic: IS_MOBILE ? 10.0 : 7.5, // 0.5 .. 24.0 (50% .. 2400%)
    makeup: IS_MOBILE ? 2.8 : 2.2, // 1.0 .. 4.5 post-comp RMS drive
    bass: 6,             // -6 .. 16 dB
    clarity: 9.0,        // 0 .. 12 dB vocal presence
    out: 2.5,            // 1.0 .. 5.0 (100% .. 500% incoming VC)
    gateDb: -50,         // -65 .. -22 dB
    // 16 toggleable modules
    vecnaOg: true,
    godmode: true,
    clarityEq: true,
    noiseGate: true,
    deEsser: true,
    subBass: false,
    megaphone: false,
    studioAir: true,
    wider: false,
    quickHaas: false,
    bassPunch: true,
    pitchProof: false,
    reverb: false,
    talky: false,
    limiter: true,
    remoteBoost: true,
    monitor: false,
    // UI state
    open: false,
    minimized: false,
    tuningOpen: false,
    activeCustomSetId: null,
    posX: null,
    posY: null,
    fabX: null,
    fabY: null
  };

  function clamp(n, min, max) {
    var v = Number(n);
    if (isNaN(v)) v = min;
    return Math.max(min, Math.min(max, v));
  }

  function loadSettings() {
    var s = {};
    for (var k in DEFAULTS) s[k] = DEFAULTS[k];
    try {
      var raw = window.localStorage.getItem(SETTINGS_KEY);
      if (raw) {
        var p = JSON.parse(raw);
        if (p && typeof p === 'object') {
          for (var key in DEFAULTS) if (p[key] !== undefined) s[key] = p[key];
        }
      }
    } catch (e) {}
    return s;
  }

  function saveSettings() {
    try { window.localStorage.setItem(SETTINGS_KEY, JSON.stringify(settings)); } catch (e) {}
  }

  var settings = loadSettings();

  var audio = {
    ctx: null,
    src: null,
    mobilePre: null,
    hp: null,
    mud: null,
    presence: null,
    bite: null,
    deEss: null,
    air: null,
    bass: null,
    pitchTilt: null,
    analyser: null,
    gateGain: null,
    gain: null,
    shaper: null,
    comp: null,
    makeupGain: null,
    dryGain: null,
    reverbDelay: null,
    reverbFb: null,
    reverbDamp: null,
    reverbWet: null,
    haasDelay: null,
    haasGain: null,
    merger: null,
    limiter: null,
    dest: null,
    monitorGain: null,
    stream: null,
    gateBuf: null,
    gateHoldUntil: 0
  };

  function makeSaturationCurve(drive) {
    var n = 2048;
    var curve = new Float32Array(n);
    var k = clamp(drive, 0, 12);
    for (var i = 0; i < n; i++) {
      var x = (i * 2) / n - 1;
      if (k <= 0.01) {
        curve[i] = x;
      } else {
        curve[i] = Math.tanh(x * (1 + k * 0.45)) / Math.tanh(1 + k * 0.45);
      }
    }
    return curve;
  }

  function getCtx() {
    if (!audio.ctx) {
      var AC = window.AudioContext || window.webkitAudioContext;
      if (!AC) return null;
      audio.ctx = new AC();
    }
    if (audio.ctx.state === 'suspended') {
      audio.ctx.resume().catch(function () {});
    }
    return audio.ctx;
  }

  function disconnectGraph() {
    var nodes = [
      audio.src, audio.mobilePre, audio.hp, audio.mud, audio.presence,
      audio.bite, audio.deEss, audio.air, audio.bass, audio.pitchTilt, audio.analyser,
      audio.gateGain, audio.gain, audio.shaper, audio.comp, audio.makeupGain,
      audio.dryGain, audio.reverbDelay, audio.reverbFb, audio.reverbDamp,
      audio.reverbWet, audio.haasDelay, audio.haasGain, audio.merger,
      audio.limiter, audio.dest, audio.monitorGain
    ];
    for (var i = 0; i < nodes.length; i++) {
      try { if (nodes[i]) nodes[i].disconnect(); } catch (e) {}
    }
    audio.src = audio.mobilePre = audio.hp = audio.mud = audio.presence = null;
    audio.bite = audio.deEss = audio.air = audio.bass = audio.pitchTilt = audio.analyser = null;
    audio.gateGain = audio.gain = audio.shaper = audio.comp = audio.makeupGain = null;
    audio.dryGain = audio.reverbDelay = audio.reverbFb = audio.reverbDamp = audio.reverbWet = null;
    audio.haasDelay = audio.haasGain = audio.merger = null;
    audio.limiter = audio.dest = audio.monitorGain = null;
  }

  function effectiveMicGain() {
    var base = clamp(settings.mic, 0.5, 24.0);
    if (settings.godmode) return clamp(Math.max(base, 12.0), 0.5, 24.0);
    if (settings.vecnaOg) return base;
    if (settings.talky) return clamp(Math.min(base, 3.2), 0.5, 24.0);
    return 1.0;
  }

  function applyAudioSettings() {
    var ctx = audio.ctx;
    if (!ctx) return;
    var now = ctx.currentTime;

    var clarityOn = !!settings.clarityEq || !!settings.vecnaOg || !!settings.talky;
    var clarityBoost = clarityOn ? clamp(settings.clarity, 0, 12) : 0;
    var bassVal = settings.bassPunch ? clamp(settings.bass, -6, 16) : 0;
    if (settings.subBass) bassVal = clamp(bassVal + 5, -6, 18);
    var micVal = effectiveMicGain();
    var compOn = !!settings.vecnaOg || !!settings.godmode || !!settings.talky;
    var makeupVal = settings.godmode
        ? clamp(settings.makeup, 1.0, 4.5)
        : (settings.vecnaOg ? clamp(Math.min(settings.makeup, 2.4), 1.0, 4.5) : 1.0);

    if (audio.mobilePre) {
      audio.mobilePre.gain.setTargetAtTime(IS_MOBILE ? 2.0 : 1.0, now, 0.02);
    }
    if (audio.hp) {
      audio.hp.frequency.setTargetAtTime(settings.megaphone ? 340 : (clarityOn ? 120 : 65), now, 0.02);
    }
    if (audio.mud) {
      audio.mud.gain.setTargetAtTime(settings.megaphone ? 5.0 : (clarityOn ? -4.5 : 0), now, 0.02);
      audio.mud.frequency.setTargetAtTime(settings.megaphone ? 1400 : 280, now, 0.02);
    }
    if (audio.presence) {
      audio.presence.gain.setTargetAtTime(clarityBoost, now, 0.02);
    }
    if (audio.bite) {
      var biteGain = clarityOn ? Math.min(5.5, clarityBoost * 0.55) : 0;
      if (settings.deEsser) biteGain = Math.min(biteGain, 2.5);
      audio.bite.gain.setTargetAtTime(biteGain, now, 0.02);
    }
    if (audio.deEss) {
      audio.deEss.gain.setTargetAtTime(settings.deEsser ? -2.5 : 0, now, 0.02);
    }
    if (audio.air) {
      var airGain = settings.studioAir ? Math.max(3.5, clarityBoost * 0.45) : (clarityOn ? Math.min(4.0, clarityBoost * 0.35) : 0);
      if (settings.deEsser) airGain = Math.min(airGain, 2.5);
      audio.air.gain.setTargetAtTime(airGain, now, 0.02);
    }
    if (audio.bass) {
      audio.bass.gain.setTargetAtTime(bassVal, now, 0.02);
    }
    if (audio.pitchTilt) {
      audio.pitchTilt.gain.setTargetAtTime(settings.pitchProof ? 5.0 : 0, now, 0.02);
      audio.pitchTilt.frequency.setTargetAtTime(settings.pitchProof ? 950 : 1000, now, 0.02);
    }
    if (audio.gain) {
      audio.gain.gain.setTargetAtTime(micVal, now, 0.02);
    }
    if (audio.shaper) {
      var drive = settings.godmode ? 7.5 : (settings.vecnaOg ? 2.4 : 0);
      audio.shaper.curve = makeSaturationCurve(drive);
    }
    if (audio.comp) {
      audio.comp.threshold.setTargetAtTime(
        settings.godmode ? -36 : (compOn ? -26 : 0),
        now,
        0.02
      );
      audio.comp.ratio.setTargetAtTime(
        settings.godmode ? 14 : (compOn ? 8 : 1),
        now,
        0.02
      );
      audio.comp.knee.setTargetAtTime(compOn ? 12 : 0, now, 0.02);
    }
    if (audio.makeupGain) {
      audio.makeupGain.gain.setTargetAtTime(makeupVal, now, 0.02);
    }
    if (audio.reverbWet && audio.reverbFb) {
      audio.reverbWet.gain.setTargetAtTime(settings.reverb ? 0.38 : 0.0, now, 0.02);
      audio.reverbFb.gain.setTargetAtTime(settings.reverb ? 0.42 : 0.0, now, 0.02);
    }
    if (audio.haasDelay && audio.haasGain) {
      var delayTime = settings.quickHaas ? 0.018 : (settings.wider ? 0.011 : 0.0);
      var wet = (settings.quickHaas || settings.wider) ? 0.85 : 0.0;
      audio.haasDelay.delayTime.setTargetAtTime(delayTime, now, 0.02);
      audio.haasGain.gain.setTargetAtTime(wet, now, 0.02);
      if (audio.dryGain) {
        audio.dryGain.gain.setTargetAtTime((settings.quickHaas || settings.wider) ? 0.9 : 1.0, now, 0.02);
      }
    }
    if (audio.limiter) {
      audio.limiter.threshold.setTargetAtTime(settings.limiter ? -0.4 : 0, now, 0.02);
      audio.limiter.ratio.setTargetAtTime(settings.limiter ? 20 : 1, now, 0.02);
    }
    if (audio.gateGain && !settings.noiseGate) {
      audio.gateGain.gain.setTargetAtTime(1.0, now, 0.03);
    }
    if (audio.monitorGain) {
      var monitorOn = !!settings.monitor || !!window.__vecnaPreviewActive;
      audio.monitorGain.gain.setTargetAtTime(monitorOn ? 0.6 : 0, now, 0.04);
    }

    updateRemoteGains();
  }

  function buildMicGraph(stream) {
    var ctx = getCtx();
    if (!ctx) return stream;

    disconnectGraph();

    var src = ctx.createMediaStreamSource(stream);

    // Extra clean input gain on mobile phones so phone mics out-power PCs
    var mobilePre = ctx.createGain();
    mobilePre.gain.value = IS_MOBILE ? 2.0 : 1.0;

    var hp = ctx.createBiquadFilter();
    hp.type = 'highpass';
    hp.frequency.value = 120;
    hp.Q.value = 1.0;

    var mud = ctx.createBiquadFilter();
    mud.type = 'peaking';
    mud.frequency.value = 280;
    mud.Q.value = 1.3;
    mud.gain.value = -4.5;

    var presence = ctx.createBiquadFilter();
    presence.type = 'peaking';
    presence.frequency.value = 2900;
    presence.Q.value = 1.0;
    presence.gain.value = 7.0;

    var bite = ctx.createBiquadFilter();
    bite.type = 'peaking';
    bite.frequency.value = 5200;
    bite.Q.value = 1.2;
    bite.gain.value = 4.0;

    var deEss = ctx.createBiquadFilter();
    deEss.type = 'peaking';
    deEss.frequency.value = 6800;
    deEss.Q.value = 2.0;
    deEss.gain.value = settings.deEsser ? -2.5 : 0;

    var air = ctx.createBiquadFilter();
    air.type = 'highshelf';
    air.frequency.value = 9500;
    air.gain.value = 3.0;

    var bass = ctx.createBiquadFilter();
    bass.type = 'lowshelf';
    bass.frequency.value = 150;
    bass.gain.value = 5;

    var pitchTilt = ctx.createBiquadFilter();
    pitchTilt.type = 'peaking';
    pitchTilt.frequency.value = 950;
    pitchTilt.Q.value = 0.8;
    pitchTilt.gain.value = 0;

    var analyser = ctx.createAnalyser();
    analyser.fftSize = 512;

    var gateGain = ctx.createGain();
    gateGain.gain.value = 1.0;

    var gain = ctx.createGain();
    gain.gain.value = effectiveMicGain();

    var comp = ctx.createDynamicsCompressor();
    comp.threshold.value = -32;
    comp.knee.value = 12;
    comp.ratio.value = 12;
    comp.attack.value = 0.0015;
    comp.release.value = 0.14;

    var makeupGain = ctx.createGain();
    makeupGain.gain.value = clamp(settings.makeup, 1.0, 4.5);

    var shaper = ctx.createWaveShaper();
    shaper.oversample = '4x';
    shaper.curve = makeSaturationCurve(7.5);

    // Stereo widener / Haas / Arena Reverb stage
    var dryGain = ctx.createGain();
    dryGain.gain.value = 1.0;

    var reverbDelay = ctx.createDelay(0.25);
    reverbDelay.delayTime.value = 0.055;
    var reverbDamp = ctx.createBiquadFilter();
    reverbDamp.type = 'lowpass';
    reverbDamp.frequency.value = 4200;
    var reverbFb = ctx.createGain();
    reverbFb.gain.value = settings.reverb ? 0.42 : 0.0;
    var reverbWet = ctx.createGain();
    reverbWet.gain.value = settings.reverb ? 0.38 : 0.0;

    shaper.connect(reverbDelay);
    reverbDelay.connect(reverbDamp);
    reverbDamp.connect(reverbFb);
    reverbFb.connect(reverbDelay);
    reverbDamp.connect(reverbWet);

    var haasDelay = ctx.createDelay(0.05);
    haasDelay.delayTime.value = 0;
    var haasGain = ctx.createGain();
    haasGain.gain.value = 0;
    var merger = ctx.createChannelMerger(2);

    // Ultra-fast brickwall safety limiter
    var limiter = ctx.createDynamicsCompressor();
    limiter.threshold.value = -0.4;
    limiter.knee.value = 0;
    limiter.ratio.value = 20;
    limiter.attack.value = 0.0005;
    limiter.release.value = 0.05;

    var dest = ctx.createMediaStreamDestination();
    dest.channelCount = 2;

    var monitorGain = ctx.createGain();
    monitorGain.gain.value = (settings.monitor || window.__vecnaPreviewActive) ? 0.6 : 0;

    src.connect(mobilePre);
    mobilePre.connect(hp);
    hp.connect(mud);
    mud.connect(presence);
    presence.connect(bite);
    bite.connect(deEss);
    deEss.connect(air);
    air.connect(bass);
    bass.connect(pitchTilt);
    pitchTilt.connect(analyser);
    analyser.connect(gateGain);
    gateGain.connect(gain);
    gain.connect(comp);
    comp.connect(makeupGain);
    makeupGain.connect(shaper);

    shaper.connect(dryGain);
    shaper.connect(haasDelay);
    haasDelay.connect(haasGain);

    dryGain.connect(merger, 0, 0);
    dryGain.connect(merger, 0, 1);
    reverbWet.connect(merger, 0, 0);
    reverbWet.connect(merger, 0, 1);
    haasGain.connect(merger, 0, 1);

    merger.connect(limiter);
    limiter.connect(dest);
    limiter.connect(monitorGain);
    monitorGain.connect(ctx.destination);

    audio.src = src;
    audio.mobilePre = mobilePre;
    audio.hp = hp;
    audio.mud = mud;
    audio.presence = presence;
    audio.bite = bite;
    audio.deEss = deEss;
    audio.air = air;
    audio.bass = bass;
    audio.pitchTilt = pitchTilt;
    audio.analyser = analyser;
    audio.gateGain = gateGain;
    audio.gain = gain;
    audio.shaper = shaper;
    audio.comp = comp;
    audio.makeupGain = makeupGain;
    audio.dryGain = dryGain;
    audio.reverbDelay = reverbDelay;
    audio.reverbFb = reverbFb;
    audio.reverbDamp = reverbDamp;
    audio.reverbWet = reverbWet;
    audio.haasDelay = haasDelay;
    audio.haasGain = haasGain;
    audio.merger = merger;
    audio.limiter = limiter;
    audio.dest = dest;
    audio.monitorGain = monitorGain;
    audio.stream = stream;
    audio.gateBuf = new Uint8Array(analyser.fftSize);

    applyAudioSettings();
    return dest.stream;
  }

  // Real-time noise gate + VU meter tick (35ms)
  setInterval(function () {
    var active = (window.__vecnaInVoice || window.__vecnaPreviewActive) && audio.analyser && audio.ctx;
    if (!active) {
      var vuIdle = document.getElementById('vc-vu-fill');
      if (vuIdle) vuIdle.style.width = '0%';
      return;
    }
    var buf = audio.gateBuf;
    if (!buf) return;
    audio.analyser.getByteTimeDomainData(buf);
    var sumSq = 0;
    for (var i = 0; i < buf.length; i++) {
      var sample = (buf[i] - 128) / 128;
      sumSq += sample * sample;
    }
    var rms = Math.sqrt(sumSq / buf.length);
    var db = 20 * Math.log10(Math.max(rms, 1e-5));

    var vuFill = document.getElementById('vc-vu-fill');
    if (vuFill) {
      var norm = clamp((db + 65) / 60, 0, 1) * 100;
      vuFill.style.width = norm.toFixed(1) + '%';
    }

    if (settings.noiseGate && audio.gateGain) {
      var thresh = clamp(settings.gateDb, -65, -22);
      var nowMs = Date.now();
      if (db >= thresh) {
        audio.gateHoldUntil = nowMs + 260;
      }
      var target = nowMs <= audio.gateHoldUntil ? 1.0 : 0.05;
      audio.gateGain.gain.setTargetAtTime(target, audio.ctx.currentTime, 0.025);
    }
  }, 35);

  function hookRemoteAudio(el, out) {
    if (!el || el.__vecnaAudioHooked) return;
    var stream = null;
    try { stream = el.srcObject; } catch (e) {}
    var isVoiceStream = false;
    try {
      isVoiceStream = !!(stream && (stream instanceof MediaStream ||
        (stream.getAudioTracks && stream.getAudioTracks().length > 0)));
    } catch (e) {}
    if (!isVoiceStream) return;

    try {
      var ctx = getCtx();
      if (!ctx) return;
      var src = ctx.createMediaElementSource(el);
      var gain = ctx.createGain();
      gain.gain.value = out;
      src.connect(gain);
      gain.connect(ctx.destination);
      el.__vecnaAudioHooked = true;
      el.__vecnaAudioGain = gain;
    } catch (e) {
      try { el.volume = Math.min(1, out); } catch (e2) {}
      el.__vecnaAudioHooked = 'fallback';
    }
  }

  function updateRemoteGains() {
    var out = settings.remoteBoost ? clamp(settings.out, 1, 5) : 1.0;
    var ctx = getCtx();
    var els = document.querySelectorAll('audio');
    for (var i = 0; i < els.length; i++) {
      var el = els[i];
      if (el.__vecnaAudioGain && ctx) {
        try { el.__vecnaAudioGain.gain.setTargetAtTime(out, ctx.currentTime, 0.03); } catch (e) {}
      } else if (el.__vecnaAudioHooked) {
        try { el.volume = Math.min(1, out); } catch (e) {}
      } else {
        hookRemoteAudio(el, out);
      }
    }
  }

  function sanitizeAudioConstraints(constraints) {
    if (!constraints || !constraints.audio) return constraints;
    var cloned = {};
    for (var k in constraints) cloned[k] = constraints[k];
    var a = constraints.audio;
    if (a === true) {
      cloned.audio = {
        echoCancellation: false,
        noiseSuppression: false,
        autoGainControl: false
      };
    } else if (typeof a === 'object') {
      var audioCopy = {};
      for (var ak in a) audioCopy[ak] = a[ak];
      audioCopy.echoCancellation = false;
      audioCopy.noiseSuppression = false;
      audioCopy.autoGainControl = false;
      cloned.audio = audioCopy;
    }
    return cloned;
  }

  var previewStream = null;

  function stopMicPreview() {
    window.__vecnaPreviewActive = false;
    if (previewStream) {
      try {
        previewStream.getTracks().forEach(function (t) {
          if (t.readyState === 'live') t.stop();
        });
      } catch (e) {}
      if (audio.stream === previewStream && !window.__vecnaInVoice) {
        disconnectGraph();
        audio.stream = null;
      }
      previewStream = null;
    }
    applyAudioSettings();
    updatePanel();
  }

  function startMicPreview() {
    if (window.__vecnaInVoice) {
      window.__vecnaPreviewActive = true;
      applyAudioSettings();
      updatePanel();
      return;
    }
    if (!origGetUserMedia) return;
    origGetUserMedia({
      audio: {
        echoCancellation: false,
        noiseSuppression: false,
        autoGainControl: false
      }
    }).then(function (stream) {
      if (window.__vecnaInVoice) {
        try { stream.getTracks().forEach(function (t) { t.stop(); }); } catch (e) {}
        return;
      }
      previewStream = stream;
      window.__vecnaPreviewActive = true;
      buildMicGraph(stream);
      applyAudioSettings();
      updatePanel();
    }).catch(function () {
      window.__vecnaPreviewActive = false;
      updatePanel();
    });
  }

  function toggleMicPreview() {
    if (window.__vecnaPreviewActive) {
      stopMicPreview();
    } else {
      startMicPreview();
    }
  }

  var voiceSessionId = 0;
  var origGetUserMedia = null;
  if (navigator.mediaDevices && navigator.mediaDevices.getUserMedia) {
    origGetUserMedia = navigator.mediaDevices.getUserMedia.bind(navigator.mediaDevices);
    navigator.mediaDevices.getUserMedia = function (constraints) {
      var tunedConstraints = sanitizeAudioConstraints(constraints);
      return origGetUserMedia(tunedConstraints).then(function (stream) {
        var wantsAudio = !!(constraints && constraints.audio);
        if (!wantsAudio) return stream;
        try {
          if (previewStream) {
            try { previewStream.getTracks().forEach(function (t) { t.stop(); }); } catch (eP) {}
            previewStream = null;
            window.__vecnaPreviewActive = false;
          }
          var prevStream = audio.stream;
          var mySession = ++voiceSessionId;
          var processed = buildMicGraph(stream);
          if (prevStream && prevStream !== stream) {
            try {
              prevStream.getAudioTracks().forEach(function (t) {
                if (t.readyState === 'live') t.stop();
              });
            } catch (eStopPrev) {}
          }
          var outTracks = processed.getAudioTracks().concat(stream.getVideoTracks());
          var output = new MediaStream(outTracks);
          window.__vecnaInVoice = true;

          function markVoiceEnded() {
            if (voiceSessionId !== mySession) return;
            window.__vecnaInVoice = false;
            disconnectGraph();
            audio.stream = null;
            updatePanel();
          }

          stream.getAudioTracks().forEach(function (track) {
            track.addEventListener('ended', markVoiceEnded);
          });

          output.getAudioTracks().forEach(function (outTrack) {
            outTrack.addEventListener('ended', markVoiceEnded);
            if (typeof outTrack.stop === 'function') {
              var origStop = outTrack.stop.bind(outTrack);
              outTrack.stop = function () {
                origStop();
                try {
                  stream.getAudioTracks().forEach(function (t) {
                    if (t.readyState === 'live') t.stop();
                  });
                } catch (eStopRaw) {}
                markVoiceEnded();
              };
            }
          });

          settings.open = true;
          saveSettings();
          setTimeout(function () {
            buildPanel();
            updatePanel();
          }, 350);

          return output;
        } catch (e) {
          return stream;
        }
      });
    };
  }

  setInterval(function () {
    checkLoginState();
    updateRemoteGains();
    if (window.__vecnaInVoice && !document.getElementById('vecna-loud-root')) {
      buildPanel();
    }
  }, 2000);

  // ---------------------------------------------------------------------
  // 3. DRAGGABLE VECNA // CORD UI (MATCHING SCREENSHOT AESTHETIC)
  // ---------------------------------------------------------------------
  var MODULES = [
    {
      section: '✦ 121 / LOUD & CLARITY',
      sub: 'high-output studio voice chain',
      items: [
        { key: 'vecnaOg', name: 'VECNA OG', tag: '[DSP PRESET]', desc: 'loud + broadcast compression' },
        { key: 'godmode', name: 'GODMODE 2400%', tag: '[MAX MAXIMIZER]', desc: '2400% preamp + 4x soft-clip drive' },
        { key: 'clarityEq', name: 'VOICE CLARITY EQ', tag: '[3-BAND CRYSTAL]', desc: '120Hz cut, -4.5dB mud, +5.2kHz bite' },
        { key: 'noiseGate', name: 'NOISE GATE', tag: '[SILENCE GUARD]', desc: 'mutes room hiss between words' },
        { key: 'deEsser', name: 'DE-ESSER', tag: '[HARSH GUARD]', desc: 'tames sharp S/T hiss at max gain' },
        { key: 'studioAir', name: 'STUDIO AIR', tag: '[9.5KHZ CRISP]', desc: 'adds clean condenser sparkle' }
      ]
    },
    {
      section: '✦ SPATIAL / VOICE FX',
      sub: 'wider · pitchproof · quickhaas · bass',
      items: [
        { key: 'wider', name: 'WIDER', tag: '[STEREO FX]', desc: 'stereo width expansion' },
        { key: 'pitchProof', name: 'PITCHPROOF', tag: '[TONE SHAPER]', desc: 'thickens thin mic mid-range' },
        { key: 'quickHaas', name: 'QUICK HAAS', tag: '[3D HAAS]', desc: '18ms stereo presence layer' },
        { key: 'bassPunch', name: 'BASS PUNCH', tag: '[LOW SHELF]', desc: 'deep heavy voice punch' },
        { key: 'subBass', name: 'SUB-BASS 808', tag: '[+5DB SUB]', desc: 'extra heavy chest bass boost' },
        { key: 'reverb', name: 'REVERB ARENA', tag: '[STUDIO ROOM]', desc: 'clean arena depth without mud' },
        { key: 'megaphone', name: 'MEGAPHONE', tag: '[MID CUT]', desc: 'aggressive midrange shout' }
      ]
    },
    {
      section: '✦ TALK SET & SAFETY',
      sub: 'clean vocal talk preset & remote boost',
      items: [
        { key: 'talky', name: 'TALKY', tag: '[CLEAN TALK]', desc: 'clear natural talk preset' },
        { key: 'limiter', name: 'SAFETY LIMITER', tag: '[ANTI-CLIP]', desc: 'stops crackling at max gain' },
        { key: 'remoteBoost', name: 'VC VOICE BOOST', tag: '[REMOTE GAIN]', desc: 'boosts incoming VC up to 500%' },
        { key: 'monitor', name: 'MIC MONITOR', tag: '[HEADPHONES]', desc: 'hear your processed mic live' }
      ]
    }
  ];

  var panelEl = null;

  function pct(v) { return Math.round((Number(v) || 0) * 100) + '%'; }

  function activeModuleCount() {
    var count = 0;
    for (var s = 0; s < MODULES.length; s++) {
      var list = MODULES[s].items;
      for (var i = 0; i < list.length; i++) {
        if (settings[list[i].key]) count++;
      }
    }
    return count;
  }

  function clampRectPosition(el, x, y, fallbackW, fallbackH) {
    var w = (el && el.offsetWidth) || fallbackW;
    var h = (el && el.offsetHeight) || fallbackH;
    var maxX = Math.max(8, window.innerWidth - w - 8);
    var maxY = Math.max(8, window.innerHeight - h - 8);
    return {
      x: clamp(x, 8, maxX),
      y: clamp(y, 8, maxY)
    };
  }

  function applyPanelPosition() {
    if (!panelEl) return;
    if (settings.posX === null || settings.posY === null) {
      var defaultX = Math.max(12, window.innerWidth - 358);
      var defaultY = 48;
      var c0 = clampRectPosition(panelEl, defaultX, defaultY, 342, 520);
      panelEl.style.left = c0.x + 'px';
      panelEl.style.top = c0.y + 'px';
      return;
    }
    var c = clampRectPosition(panelEl, settings.posX, settings.posY, 342, 520);
    panelEl.style.left = c.x + 'px';
    panelEl.style.top = c.y + 'px';
  }

  function applyFabPosition() {
    var fab = document.getElementById('vecna-loud-fab');
    if (!fab) return;
    if (settings.fabX === null || settings.fabY === null) {
      var defX = Math.max(8, window.innerWidth - 66);
      var defY = Math.max(16, Math.round(window.innerHeight * 0.45));
      var c0 = clampRectPosition(fab, defX, defY, 50, 50);
      fab.style.left = c0.x + 'px';
      fab.style.top = c0.y + 'px';
      return;
    }
    var c = clampRectPosition(fab, settings.fabX, settings.fabY, 50, 50);
    fab.style.left = c.x + 'px';
    fab.style.top = c.y + 'px';
  }

  function makeDraggable(el, handle, options) {
    var dragging = false;
    var moved = false;
    var startX = 0, startY = 0, origLeft = 0, origTop = 0;
    var opts = options || {};

    function onStart(clientX, clientY, target) {
      if (opts.ignoreButtons && target && target.closest && target.closest('button')) return;
      dragging = true;
      moved = false;
      var rect = el.getBoundingClientRect();
      startX = clientX;
      startY = clientY;
      origLeft = rect.left;
      origTop = rect.top;
      el.classList.add('vc-dragging');
    }

    function onMove(clientX, clientY) {
      if (!dragging) return;
      var dx = clientX - startX;
      var dy = clientY - startY;
      if (Math.abs(dx) > 5 || Math.abs(dy) > 5) moved = true;
      if (!moved) return;
      var clamped = clampRectPosition(el, origLeft + dx, origTop + dy, opts.w || 342, opts.h || 520);
      el.style.left = clamped.x + 'px';
      el.style.top = clamped.y + 'px';
      if (opts.xKey) settings[opts.xKey] = clamped.x;
      if (opts.yKey) settings[opts.yKey] = clamped.y;
    }

    function onEnd() {
      if (!dragging) return;
      dragging = false;
      el.classList.remove('vc-dragging');
      if (moved) {
        saveSettings();
      } else if (opts.onClick) {
        opts.onClick();
      }
    }

    if (window.PointerEvent) {
      handle.addEventListener('pointerdown', function (ev) {
        if (ev.button && ev.button !== 0) return;
        onStart(ev.clientX, ev.clientY, ev.target);
        if (dragging && handle.setPointerCapture) {
          try { handle.setPointerCapture(ev.pointerId); } catch (e) {}
        }
      });
      window.addEventListener('pointermove', function (ev) {
        if (dragging) onMove(ev.clientX, ev.clientY);
      });
      window.addEventListener('pointerup', onEnd);
      window.addEventListener('pointercancel', onEnd);
    } else {
      handle.addEventListener('mousedown', function (ev) {
        onStart(ev.clientX, ev.clientY, ev.target);
      });
      window.addEventListener('mousemove', function (ev) {
        if (dragging) onMove(ev.clientX, ev.clientY);
      });
      window.addEventListener('mouseup', onEnd);
      handle.addEventListener('touchstart', function (ev) {
        if (ev.touches && ev.touches[0]) {
          onStart(ev.touches[0].clientX, ev.touches[0].clientY, ev.target);
        }
      }, { passive: true });
      window.addEventListener('touchmove', function (ev) {
        if (dragging && ev.touches && ev.touches[0]) {
          onMove(ev.touches[0].clientX, ev.touches[0].clientY);
        }
      }, { passive: true });
      window.addEventListener('touchend', onEnd);
    }
  }

  function buildPanel() {
    if (document.getElementById('vecna-loud-root')) return;
    if (!document.documentElement) return;

    var root = document.createElement('div');
    root.id = 'vecna-loud-root';

    var css = '';
    css += '#vecna-loud-root, #vecna-loud-root * { box-sizing: border-box; font-family: "Consolas", "Segoe UI", Roboto, monospace; }';
    css += '#vecna-loud-fab { position: fixed; left: 16px; top: 45%; z-index: 2147483646; width: 52px; height: 52px; padding: 10px; border: 1.5px solid #ff4d6d; border-radius: 14px; background: linear-gradient(145deg, #e11d38 0%, #8f0c20 100%); color: #fff; cursor: grab; box-shadow: 0 8px 26px rgba(0,0,0,0.65), 0 0 18px rgba(225,29,56,0.6); display: flex; align-items: center; justify-content: center; touch-action: none; user-select: none; transition: transform .12s, box-shadow .15s; }';
    css += '#vecna-loud-fab:hover { transform: scale(1.07); box-shadow: 0 10px 30px rgba(0,0,0,0.75), 0 0 24px rgba(255,46,76,0.85); }';
    css += '#vecna-loud-fab.vc-dragging { cursor: grabbing; transform: scale(1.04); opacity: 0.92; }';
    css += '#vecna-loud-fab svg { width: 100%; height: 100%; pointer-events: none; }';

    css += '#vecna-loud-panel { position: fixed; left: 20px; top: 48px; z-index: 2147483647; width: 342px; max-width: calc(100vw - 16px); max-height: calc(100vh - 24px); background: #0c0608; color: #f5e9ec; border: 1px solid #8f1123; border-radius: 4px; box-shadow: 0 20px 60px rgba(0,0,0,0.85), 0 0 0 1px rgba(255,46,76,0.12); display: none; flex-direction: column; overflow: hidden; user-select: none; }';
    css += '#vecna-loud-panel.vecna-open { display: flex; }';
    css += '#vecna-loud-panel.vc-dragging { opacity: 0.94; box-shadow: 0 24px 70px rgba(217,30,54,0.35); }';
    css += '#vecna-loud-panel.vc-min .vc-body, #vecna-loud-panel.vc-min .vc-bottom { display: none; }';

    css += '.vc-titlebar { display: flex; align-items: center; justify-content: space-between; padding: 8px 10px; background: #14080b; border-bottom: 1px solid #3d121a; cursor: move; touch-action: none; }';
    css += '.vc-title-left { display: flex; align-items: center; gap: 8px; font-size: 11px; font-weight: 700; letter-spacing: 1.5px; color: #b88c94; }';
    css += '.vc-title-dot { width: 8px; height: 8px; border-radius: 50%; background: #e11d38; box-shadow: 0 0 8px #e11d38; }';
    css += '.vc-win-btns { display: flex; gap: 6px; }';
    css += '.vc-win-btns button { border: 0; background: transparent; color: #9c7980; font-size: 15px; line-height: 1; padding: 2px 6px; cursor: pointer; border-radius: 3px; }';
    css += '.vc-win-btns button:hover { background: #2b0e14; color: #fff; }';

    css += '.vc-hero { padding: 12px 14px 10px; background: linear-gradient(180deg, #16080c 0%, #0d0608 100%); border-bottom: 1px solid #2b1016; }';
    css += '.vc-logo-text { text-align: center; font-size: 23px; font-weight: 900; letter-spacing: 5px; color: #e11d38; text-shadow: 0 0 18px rgba(225,29,56,0.45); margin: 2px 0 10px; }';
    css += '.vc-renew-btn { width: 100%; border: 1px solid #b91c34; background: linear-gradient(180deg, #8b0f22 0%, #5c0815 100%); color: #fff; font-size: 11.5px; font-weight: 800; letter-spacing: 1.4px; padding: 8px 10px; border-radius: 3px; cursor: pointer; text-transform: uppercase; }';
    css += '.vc-renew-btn:hover { background: linear-gradient(180deg, #a6142a 0%, #700a1a 100%); }';
    css += '.vc-preview-btn { width: 100%; margin-top: 6px; border: 1px solid #4a1c25; background: #180a0e; color: #f3c4cb; font-size: 11px; font-weight: 800; letter-spacing: 1.1px; padding: 7px 10px; border-radius: 3px; cursor: pointer; text-transform: uppercase; }';
    css += '.vc-preview-btn.vc-on { border-color: #22c55e; background: #0d2817; color: #86efac; }';
    css += '.vc-vu-track { width: 100%; height: 4px; margin-top: 7px; background: #240c12; border-radius: 2px; overflow: hidden; }';
    css += '.vc-vu-fill { width: 0%; height: 100%; background: linear-gradient(90deg, #22c55e 0%, #f59e0b 65%, #ef4444 100%); transition: width 40ms linear; }';
    css += '.vc-status-row { display: flex; justify-content: space-between; align-items: center; margin-top: 9px; font-size: 10.5px; font-weight: 700; letter-spacing: 0.7px; }';
    css += '.vc-count { color: #9c7980; }';
    css += '.vc-engine { color: #f59e0b; }';
    css += '.vc-engine.vc-live { color: #22c55e; }';

    css += '.vc-body { flex: 1; overflow-y: auto; padding: 10px 12px; display: flex; flex-direction: column; gap: 10px; }';
    css += '.vc-body::-webkit-scrollbar { width: 5px; }';
    css += '.vc-body::-webkit-scrollbar-thumb { background: #4c1520; border-radius: 3px; }';

    css += '.vc-tuning-toggle { width: 100%; display: flex; justify-content: space-between; align-items: center; background: #170a0e; border: 1px solid #4a1520; color: #f3c4cb; padding: 7px 10px; font-size: 11px; font-weight: 800; letter-spacing: 1px; border-radius: 3px; cursor: pointer; }';
    css += '.vc-tuning-box { display: none; background: #13080b; border: 1px solid #3a121a; border-radius: 3px; padding: 10px; gap: 8px; flex-direction: column; }';
    css += '.vc-tuning-box.vc-show { display: flex; }';
    css += '.vc-slider-row { display: flex; justify-content: space-between; font-size: 11px; color: #e2b8bf; font-weight: 700; }';
    css += '.vc-slider-row output { color: #ff4764; }';
    css += '.vc-tuning-box input[type=range] { width: 100%; accent-color: #e11d38; height: 16px; cursor: pointer; margin: 2px 0 4px; }';

    css += '.vc-sec-head { padding: 6px 2px 2px; border-top: 1px solid #260d13; }';
    css += '.vc-sec-title { font-size: 11px; font-weight: 800; letter-spacing: 1.1px; color: #e9d2d6; }';
    css += '.vc-sec-sub { font-size: 9.8px; color: #7e5a62; margin-top: 2px; }';

    css += '.vc-card { display: flex; align-items: center; justify-content: space-between; gap: 10px; background: #14090c; border: 1px solid #301118; border-radius: 4px; padding: 9px 10px; transition: border-color .15s, background .15s; }';
    css += '.vc-card.vc-on { background: #1c0a10; border-color: #a8152c; box-shadow: inset 2px 0 0 #e11d38; }';
    css += '.vc-card-info { min-width: 0; flex: 1; }';
    css += '.vc-card-name { font-size: 12px; font-weight: 800; letter-spacing: 0.9px; color: #f5e9ec; }';
    css += '.vc-card-meta { font-size: 9.8px; color: #8c666e; margin-top: 2px; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }';
    css += '.vc-card.vc-on .vc-card-meta { color: #d89aa4; }';

    css += '.vc-switch { position: relative; width: 38px; height: 20px; border-radius: 10px; background: #261015; border: 1px solid #591b27; cursor: pointer; flex-shrink: 0; transition: background .15s; }';
    css += '.vc-switch::after { content: ""; position: absolute; top: 2px; left: 2px; width: 14px; height: 14px; border-radius: 50%; background: #8c5a63; transition: transform .15s, background .15s; }';
    css += '.vc-switch.vc-on { background: #9e1328; border-color: #ff2e4c; }';
    css += '.vc-switch.vc-on::after { transform: translateX(18px); background: #ffffff; }';

    css += '.vc-bottom { display: flex; gap: 6px; padding: 9px 10px; background: #12070a; border-top: 1px solid #3d121a; }';
    css += '.vc-bottom button { border-radius: 3px; padding: 7px 8px; font-size: 10.5px; font-weight: 800; letter-spacing: 0.8px; cursor: pointer; text-transform: uppercase; }';
    css += '#vc-kill-all { flex: 1.2; border: 1px solid #dc143c; background: #990f24; color: #fff; }';
    css += '#vc-kill-all:hover { background: #b91c34; }';
    css += '#vc-rescan { flex: 1; border: 1px solid #4a1c25; background: #1b0b0f; color: #e2b8bf; }';
    css += '#vc-rescan:hover { background: #2a1017; }';
    css += '#vc-logout { flex: 0.8; border: 1px solid #3a141c; background: #13080b; color: #9c7980; }';
    css += '#vc-logout:hover { color: #fff; border-color: #8f1123; }';
    css += '#vc-set-anim { position: fixed; inset: 0; z-index: 2147483647; pointer-events: none; display: flex; align-items: center; justify-content: center; background: rgba(0,0,0,0.55); animation: vcAnimFade 1.6s ease forwards; }';
    css += '#vc-set-anim.vc-special { background: rgba(5,8,28,0.65); animation: vcAnimFade 2.1s ease forwards; }';
    css += '#vc-set-anim .vc-anim-box { padding: 18px 26px; border-radius: 8px; border: 2px solid #e11d38; background: #15060a; color: #fff; text-align: center; box-shadow: 0 0 36px rgba(225,29,56,0.75); animation: vcAnimShake 0.45s ease; }';
    css += '#vc-set-anim.vc-special .vc-anim-box { border-color: #ff2e4c; background: linear-gradient(135deg, #1b050c 0%, #09123b 100%); box-shadow: 0 0 42px rgba(255,46,76,0.85), 0 0 60px rgba(35,71,232,0.75); }';
    css += '#vc-set-anim .vc-anim-title { font-size: 16px; font-weight: 900; letter-spacing: 2px; }';
    css += '#vc-set-anim .vc-anim-name { margin-top: 6px; font-size: 12px; font-weight: 800; color: #c9d8ff; letter-spacing: 1.2px; }';
    css += '@keyframes vcAnimShake { 0%,100% { transform: scale(1); } 20% { transform: translate(-8px, 4px) scale(1.07); } 45% { transform: translate(7px, -5px) scale(1.04); } 70% { transform: translate(-4px, 3px) scale(1.02); } }';
    css += '@keyframes vcAnimFade { 0% { opacity: 0; } 12% { opacity: 1; } 78% { opacity: 1; } 100% { opacity: 0; } }';

    var bodyHtml = '';
    bodyHtml += '<button class="vc-tuning-toggle" id="vc-tuning-btn"><span>⚙ FINE-TUNE GAIN / DRIVE / EQ</span><span id="vc-tuning-arrow">▼</span></button>';
    bodyHtml += '<div class="vc-tuning-box" id="vc-tuning-box">';
    bodyHtml += '  <div class="vc-slider-row"><span>MIC GAIN BOOST</span><output id="vc-mic-out">600%</output></div>';
    bodyHtml += '  <input id="vc-mic" type="range" min="0.5" max="24" step="0.25" value="10">';
    bodyHtml += '  <div class="vc-slider-row"><span>RMS MAXIMIZER DRIVE</span><output id="vc-makeup-out">200%</output></div>';
    bodyHtml += '  <input id="vc-makeup" type="range" min="1" max="4.5" step="0.1" value="2.8">';
    bodyHtml += '  <div class="vc-slider-row"><span>BASS PUNCH</span><output id="vc-bass-out">+6 dB</output></div>';
    bodyHtml += '  <input id="vc-bass" type="range" min="-6" max="16" step="1" value="6">';
    bodyHtml += '  <div class="vc-slider-row"><span>VOCAL CLARITY</span><output id="vc-clarity-out">+7.0 dB</output></div>';
    bodyHtml += '  <input id="vc-clarity" type="range" min="0" max="12" step="0.5" value="7">';
    bodyHtml += '  <div class="vc-slider-row"><span>NOISE GATE THRESHOLD</span><output id="vc-gate-out">-50 dB</output></div>';
    bodyHtml += '  <input id="vc-gate" type="range" min="-65" max="-22" step="1" value="-50">';
    bodyHtml += '  <div class="vc-slider-row"><span>INCOMING VC BOOST</span><output id="vc-out-out">220%</output></div>';
    bodyHtml += '  <input id="vc-out" type="range" min="1" max="5" step="0.1" value="2.2">';
    bodyHtml += '</div>';

    for (var s = 0; s < MODULES.length; s++) {
      var sec = MODULES[s];
      bodyHtml += '<div class="vc-sec-head"><div class="vc-sec-title">' + sec.section + '</div><div class="vc-sec-sub">' + sec.sub + '</div></div>';
      for (var i = 0; i < sec.items.length; i++) {
        var it = sec.items[i];
        bodyHtml += '<div class="vc-card" data-vc-card="' + it.key + '">';
        bodyHtml += '  <div class="vc-card-info">';
        bodyHtml += '    <div class="vc-card-name">' + it.name + '</div>';
        bodyHtml += '    <div class="vc-card-meta" data-vc-meta="' + it.key + '">○ STANDBY ' + it.tag + ' · ' + it.desc + '</div>';
        bodyHtml += '  </div>';
        bodyHtml += '  <div class="vc-switch" role="switch" tabindex="0" data-vc-toggle="' + it.key + '"></div>';
        bodyHtml += '</div>';
      }
    }

    if (CUSTOM_SETS.length > 0) {
      bodyHtml += '<div class="vc-sec-head"><div class="vc-sec-title">✦ CUSTOM &amp; DOWNLOADED SETS</div><div class="vc-sec-sub">your saved &amp; imported loud presets</div></div>';
      for (var cs = 0; cs < CUSTOM_SETS.length; cs++) {
        var cset = CUSTOM_SETS[cs];
        var cid = String(cset.id || ('cs_' + cs));
        var cname = String(cset.name || 'CUSTOM SET').replace(/</g, '&lt;').replace(/>/g, '&gt;');
        var cmic = Math.round((Number(cset.mic) || 1) * 100) + '%';
        var cmake = Math.round((Number(cset.makeup) || 1) * 100) + '%';
        bodyHtml += '<div class="vc-card" data-vc-custom-card="' + cid + '">';
        bodyHtml += '  <div class="vc-card-info">';
        bodyHtml += '    <div class="vc-card-name">' + cname + '</div>';
        bodyHtml += '    <div class="vc-card-meta" data-vc-custom-meta="' + cid + '">○ TAP TO APPLY · Mic ' + cmic + ' · Drive ' + cmake + '</div>';
        bodyHtml += '  </div>';
        bodyHtml += '  <div class="vc-switch" role="switch" tabindex="0" data-vc-custom-toggle="' + cid + '"></div>';
        bodyHtml += '</div>';
      }
    }

    var fabSvg = '<svg viewBox="26 0 150 200" aria-hidden="true">';
    fabSvg += '<polygon points="96,8 126,8 99,94 90,112 36,112" fill="#ffffff"/>';
    fabSvg += '<polygon points="126,8 156,8 108,76 166,76 120,131.6 99,94" fill="#c9d8ff"/>';
    fabSvg += '<polygon points="99,94 120,131.6 70,192 90,112" fill="#8fa8f5"/>';
    fabSvg += '<polygon points="126,8 99,94 108,76" fill="#e6eeff"/>';
    fabSvg += '</svg>';

    var html = '';
    html += '<style>' + css + '</style>';
    html += '<div id="vecna-loud-fab" role="button" tabindex="0" title="VECNA // CORD (Drag or Tap)">' + fabSvg + '</div>';
    html += '<section id="vecna-loud-panel" aria-label="VECNA // CORD">';
    html += '  <div class="vc-titlebar" id="vc-drag-handle">';
    html += '    <div class="vc-title-left"><span class="vc-title-dot"></span><span>VECNA // CORD</span></div>';
    html += '    <div class="vc-win-btns"><button id="vc-min-btn" title="Minimize">—</button><button id="vc-close-btn" title="Close">×</button></div>';
    html += '  </div>';
    html += '  <div class="vc-hero">';
    html += '    <div class="vc-logo-text">VECNA CORD</div>';
    html += '    <button class="vc-renew-btn" id="vc-max-loud-btn">⚡ MAX LOUD + CRYSTAL VOICE</button>';
    html += '    <button class="vc-preview-btn" id="vc-preview-btn">🎙 LIVE MIC PREVIEW: OFF</button>';
    html += '    <div class="vc-vu-track"><div class="vc-vu-fill" id="vc-vu-fill"></div></div>';
    html += '    <div class="vc-status-row"><span class="vc-count" id="vc-active-count">[ 0 / 17 ACTIVE ]</span><span class="vc-engine" id="vc-engine-status">○ JOIN VC TO HOOK</span></div>';
    html += '  </div>';
    html += '  <div class="vc-body">' + bodyHtml + '</div>';
    html += '  <div class="vc-bottom">';
    html += '    <button id="vc-kill-all">⚠ KILL ALL</button>';
    html += '    <button id="vc-rescan">↻ RESCAN</button>';
    html += '    <button id="vc-logout">LOGOUT</button>';
    html += '  </div>';
    html += '</section>';

    root.innerHTML = html;
    (document.body || document.documentElement).appendChild(root);
    panelEl = document.getElementById('vecna-loud-panel');

    var fab = document.getElementById('vecna-loud-fab');
    var dragHandle = document.getElementById('vc-drag-handle');
    var minBtn = document.getElementById('vc-min-btn');
    var closeBtn = document.getElementById('vc-close-btn');
    var maxLoudBtn = document.getElementById('vc-max-loud-btn');
    var tuningBtn = document.getElementById('vc-tuning-btn');

    makeDraggable(panelEl, dragHandle, {
      ignoreButtons: true,
      w: 342,
      h: 520,
      xKey: 'posX',
      yKey: 'posY'
    });
    makeDraggable(fab, fab, {
      ignoreButtons: false,
      w: 50,
      h: 50,
      xKey: 'fabX',
      yKey: 'fabY',
      onClick: function () {
        settings.open = !settings.open;
        saveSettings();
        updatePanel();
        if (settings.open) applyPanelPosition();
      }
    });
    window.addEventListener('resize', function () {
      applyPanelPosition();
      applyFabPosition();
    });
    closeBtn.addEventListener('click', function () {
      settings.open = false;
      saveSettings();
      updatePanel();
    });
    minBtn.addEventListener('click', function () {
      settings.minimized = !settings.minimized;
      saveSettings();
      updatePanel();
    });
    tuningBtn.addEventListener('click', function () {
      settings.tuningOpen = !settings.tuningOpen;
      saveSettings();
      updatePanel();
    });

    maxLoudBtn.addEventListener('click', function () {
      settings.vecnaOg = true;
      settings.godmode = true;
      settings.clarityEq = true;
      settings.noiseGate = true;
      settings.bassPunch = true;
      settings.limiter = true;
      settings.remoteBoost = true;
      settings.talky = false;
      settings.mic = IS_MOBILE ? 18.0 : 14.0;
      settings.makeup = IS_MOBILE ? 3.8 : 3.2;
      settings.bass = 8;
      settings.clarity = 10.0;
      settings.out = 4.0;
      settings.studioAir = true;
      settings.deEsser = true;
      saveSettings();
      applyAudioSettings();
      updatePanel();
    });

    var previewBtn = document.getElementById('vc-preview-btn');
    if (previewBtn) {
      previewBtn.addEventListener('click', toggleMicPreview);
    }

    var customToggles = root.querySelectorAll('[data-vc-custom-toggle]');
    for (var ct = 0; ct < customToggles.length; ct++) {
      customToggles[ct].addEventListener('click', function (ev) {
        var cid = ev.currentTarget.getAttribute('data-vc-custom-toggle');
        for (var j = 0; j < CUSTOM_SETS.length; j++) {
          var cs = CUSTOM_SETS[j];
          if (String(cs.id || ('cs_' + j)) !== cid) continue;
          settings.activeCustomSetId = cid;
          if (cs.mic !== undefined) settings.mic = clamp(cs.mic, 0.5, 24);
          if (cs.makeup !== undefined) settings.makeup = clamp(cs.makeup, 1, 4.5);
          if (cs.bass !== undefined) settings.bass = clamp(cs.bass, -6, 16);
          if (cs.clarity !== undefined) settings.clarity = clamp(cs.clarity, 0, 12);
          if (cs.gateDb !== undefined) settings.gateDb = clamp(cs.gateDb, -65, -22);
          if (cs.out !== undefined) settings.out = clamp(cs.out, 1, 5);
          var boolKeys = [
            'vecnaOg', 'godmode', 'clarityEq', 'noiseGate', 'deEsser',
            'studioAir', 'wider', 'quickHaas', 'bassPunch', 'subBass',
            'megaphone', 'pitchProof', 'reverb', 'limiter'
          ];
          for (var bk = 0; bk < boolKeys.length; bk++) {
            var k = boolKeys[bk];
            if (typeof cs[k] === 'boolean') settings[k] = cs[k];
          }
          settings.talky = false;
          saveSettings();
          applyAudioSettings();
          updatePanel();
          showSetAddedOverlay(String(cs.name || 'CUSTOM SET'), !!(cs.special || cs.isSpecial));
          break;
        }
      });
    }

    var switches = root.querySelectorAll('[data-vc-toggle]');
    for (var sw = 0; sw < switches.length; sw++) {
      switches[sw].addEventListener('click', function (ev) {
        var key = ev.currentTarget.getAttribute('data-vc-toggle');
        settings[key] = !settings[key];
        if (key === 'talky' && settings.talky) {
          settings.godmode = false;
          settings.wider = false;
          settings.quickHaas = false;
          settings.pitchProof = false;
          settings.clarityEq = true;
          settings.noiseGate = true;
          settings.limiter = true;
          settings.mic = 2.2;
          settings.clarity = 5.5;
          settings.bass = 2;
        } else if (key === 'godmode' && settings.godmode) {
          settings.talky = false;
          settings.limiter = true;
          if (settings.mic < 10.0) settings.mic = IS_MOBILE ? 12.0 : 10.0;
          if (settings.makeup < 2.2) settings.makeup = 2.6;
        }
        saveSettings();
        applyAudioSettings();
        updatePanel();
      });
    }

    function bindSlider(id, key, min, max) {
      var el = document.getElementById(id);
      if (!el) return;
      el.addEventListener('input', function () {
        settings[key] = clamp(el.value, min, max);
        saveSettings();
        applyAudioSettings();
        updatePanel();
      });
    }
    bindSlider('vc-mic', 'mic', 0.5, 24);
    bindSlider('vc-makeup', 'makeup', 1, 4.5);
    bindSlider('vc-bass', 'bass', -6, 16);
    bindSlider('vc-clarity', 'clarity', 0, 12);
    bindSlider('vc-gate', 'gateDb', -65, -22);
    bindSlider('vc-out', 'out', 1, 5);

    document.getElementById('vc-kill-all').addEventListener('click', function () {
      for (var s = 0; s < MODULES.length; s++) {
        for (var i = 0; i < MODULES[s].items.length; i++) {
          settings[MODULES[s].items[i].key] = false;
        }
      }
      settings.mic = 1.0;
      settings.makeup = 1.0;
      settings.bass = 0;
      settings.clarity = 0;
      settings.out = 1.0;
      settings.activeCustomSetId = null;
      saveSettings();
      applyAudioSettings();
      updatePanel();
    });

    document.getElementById('vc-rescan').addEventListener('click', function () {
      applyAudioSettings();
      updateRemoteGains();
      updatePanel();
    });

    document.getElementById('vc-logout').addEventListener('click', function () {
      safeLogout();
    });

    applyPanelPosition();
    applyFabPosition();
    updatePanel();
  }

  function showSetAddedOverlay(name, isSpecial) {
    var old = document.getElementById('vc-set-anim');
    if (old) old.remove();
    var el = document.createElement('div');
    el.id = 'vc-set-anim';
    if (isSpecial) el.className = 'vc-special';
    var title = isSpecial ? '⚡ VECNA SPECIAL SET ADDED ⚡' : 'SET ADDED';
    var safeName = String(name || '').replace(/</g, '&lt;').replace(/>/g, '&gt;').toUpperCase();
    el.innerHTML = '<div class="vc-anim-box"><div class="vc-anim-title">' + title + '</div><div class="vc-anim-name">' + safeName + '</div></div>';
    (document.body || document.documentElement).appendChild(el);
    setTimeout(function () { if (el.parentNode) el.remove(); }, isSpecial ? 2150 : 1650);
  }

  function updatePanel() {
    if (!panelEl) panelEl = document.getElementById('vecna-loud-panel');
    if (!panelEl) return;

    panelEl.classList.toggle('vecna-open', !!settings.open);
    panelEl.classList.toggle('vc-min', !!settings.minimized);

    var tBox = document.getElementById('vc-tuning-box');
    var tArrow = document.getElementById('vc-tuning-arrow');
    if (tBox) tBox.classList.toggle('vc-show', !!settings.tuningOpen);
    if (tArrow) tArrow.textContent = settings.tuningOpen ? '▲' : '▼';

    var countEl = document.getElementById('vc-active-count');
    if (countEl) countEl.textContent = '[ ' + activeModuleCount() + ' / 17 ACTIVE ]';

    var engEl = document.getElementById('vc-engine-status');
    if (engEl) {
      if (window.__vecnaInVoice) {
        engEl.textContent = '● WEBAUDIO ENGINE HOOKED';
        engEl.classList.add('vc-live');
      } else if (window.__vecnaPreviewActive) {
        engEl.textContent = '● LIVE MIC PREVIEW ACTIVE';
        engEl.classList.add('vc-live');
      } else if (TOKEN && location.pathname === '/login') {
        engEl.textContent = '⚠ TOKEN EXPIRED — LOGOUT';
        engEl.classList.remove('vc-live');
      } else {
        engEl.textContent = '○ JOIN VC TO HOOK';
        engEl.classList.remove('vc-live');
      }
    }

    var previewBtnEl = document.getElementById('vc-preview-btn');
    if (previewBtnEl) {
      var prevOn = !!window.__vecnaPreviewActive;
      previewBtnEl.classList.toggle('vc-on', prevOn);
      previewBtnEl.textContent = prevOn
          ? '🎙 LIVE MIC PREVIEW: ON (HEAR YOURSELF)'
          : '🎙 LIVE MIC PREVIEW: OFF';
    }

    for (var s = 0; s < MODULES.length; s++) {
      var list = MODULES[s].items;
      for (var i = 0; i < list.length; i++) {
        var it = list[i];
        var on = !!settings[it.key];
        var card = panelEl.querySelector('[data-vc-card="' + it.key + '"]');
        var sw = panelEl.querySelector('[data-vc-toggle="' + it.key + '"]');
        var meta = panelEl.querySelector('[data-vc-meta="' + it.key + '"]');
        if (card) card.classList.toggle('vc-on', on);
        if (sw) sw.classList.toggle('vc-on', on);
        if (meta) {
          meta.textContent = (on ? '● ACTIVE ' : '○ STANDBY ') + it.tag + ' · ' + it.desc;
        }
      }
    }

    for (var j = 0; j < CUSTOM_SETS.length; j++) {
      var cs = CUSTOM_SETS[j];
      var cid = String(cs.id || ('cs_' + j));
      var cOn = settings.activeCustomSetId === cid;
      var cCard = panelEl.querySelector('[data-vc-custom-card="' + cid + '"]');
      var cSw = panelEl.querySelector('[data-vc-custom-toggle="' + cid + '"]');
      if (cCard) cCard.classList.toggle('vc-on', cOn);
      if (cSw) cSw.classList.toggle('vc-on', cOn);
    }

    function setSlider(id, outId, val, label) {
      var el = document.getElementById(id);
      var out = document.getElementById(outId);
      if (el) el.value = val;
      if (out) out.textContent = label;
    }
    setSlider('vc-mic', 'vc-mic-out', settings.mic, pct(settings.mic));
    setSlider('vc-makeup', 'vc-makeup-out', settings.makeup, pct(settings.makeup));
    setSlider(
      'vc-bass',
      'vc-bass-out',
      settings.bass,
      (settings.bass >= 0 ? '+' : '') + Math.round(settings.bass) + ' dB'
    );
    setSlider('vc-clarity', 'vc-clarity-out', settings.clarity, '+' + Number(settings.clarity).toFixed(1) + ' dB');
    setSlider('vc-gate', 'vc-gate-out', settings.gateDb, Math.round(settings.gateDb) + ' dB');
    setSlider('vc-out', 'vc-out-out', settings.out, pct(settings.out));
  }

  window.__vecnaEnsurePanel = function () {
    buildPanel();
    updatePanel();
  };

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', function () {
      buildPanel();
      updatePanel();
    }, { once: true });
  } else {
    buildPanel();
    updatePanel();
  }

  setTimeout(function () {
    buildPanel();
    updatePanel();
    applyAudioSettings();
  }, 1200);
})();
''';

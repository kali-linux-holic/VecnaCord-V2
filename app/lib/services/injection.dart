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
  Map<String, dynamic>? initialLoudSettings,
}) {
  final clean = sanitizeToken(token);
  final tokenB64 = base64Encode(utf8.encode(clean));
  final setsB64 = base64Encode(utf8.encode(jsonEncode(customSets)));
  final nativeSettingsB64 = initialLoudSettings == null
      ? ''
      : base64Encode(utf8.encode(jsonEncode(initialLoudSettings)));
  return _script
      .replaceFirst('__TOKEN_B64__', tokenB64)
      .replaceFirst('__CUSTOM_SETS_B64__', setsB64)
      .replaceFirst('__NATIVE_SETTINGS_B64__', nativeSettingsB64);
}

const String _script = r'''
(function () {
  'use strict';

  var TOKEN_B64 = '__TOKEN_B64__';
  var CUSTOM_SETS_B64 = '__CUSTOM_SETS_B64__';
  var NATIVE_SETTINGS_B64 = '__NATIVE_SETTINGS_B64__';
  var TOKEN = '';
  var CUSTOM_SETS = [];
  var NATIVE_SETTINGS = null;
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
  try {
    var nativeJson = decodeB64Utf8(NATIVE_SETTINGS_B64);
    if (nativeJson) {
      var parsedNative = JSON.parse(nativeJson);
      if (parsedNative && typeof parsedNative === 'object') NATIVE_SETTINGS = parsedNative;
    }
  } catch (eNS) { NATIVE_SETTINGS = null; }

  // ---------------------------------------------------------------------
  // 1. TOKEN LOGIN (ANTI-WIPE & MODERN DISCORD COMPATIBLE)
  // ---------------------------------------------------------------------
  var bootProtectedUntil = Date.now() + 12000;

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

  // Guard localStorage.removeItem('token') during initial Discord boot race
  // unless the user explicitly clicked Logout inside VecnaCord.
  (function () {
    try {
      var proto = window.Storage && window.Storage.prototype;
      if (!proto) return;
      var origRemove = proto.removeItem;
      proto.removeItem = function (key) {
        if (TOKEN && String(key) === 'token' && !localLogoutRequested && Date.now() < bootProtectedUntil) {
          return;
        }
        return origRemove.apply(this, arguments);
      };
    } catch (e) {}
  })();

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
      def.echoCancellation = true;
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
  var capturedAuthToken = '';

  function normalizeCapturedToken(raw) {
    return String(raw || '').replace(/^["']+|["']+$/g, '').trim();
  }

  // Capture token writes before Discord's anti-token-grabber clears localStorage.
  try {
    var sProto = window.Storage && window.Storage.prototype;
    if (sProto && sProto.setItem) {
      var origSetItem = sProto.setItem;
      sProto.setItem = function (k, v) {
        if (String(k) === 'token') {
          var cl = normalizeCapturedToken(v);
          if (cl.length > 20 && cl.indexOf('.') !== -1) capturedAuthToken = cl;
        }
        return origSetItem.apply(this, arguments);
      };
    }
  } catch (eSetTok) {}

  function readBrowserToken() {
    if (capturedAuthToken && capturedAuthToken.length > 20) {
      return capturedAuthToken;
    }
    try {
      var raw = window.localStorage.getItem('token');
      if (raw && raw.length > 20) {
        return normalizeCapturedToken(raw);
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
          return normalizeCapturedToken(v);
        }
      }
    } catch (e3) {}
    return '';
  }

  function buildWebSuperProps() {
    try {
      var ua = navigator.userAgent || '';
      var isWin = /Windows/i.test(ua);
      var isAnd = /Android/i.test(ua);
      var cm = ua.match(/Chrome\/([\d.]+)/i);
      var bVer = (cm && cm[1]) ? cm[1] : '135.0.0.0';
      var obj = {
        os: isAnd ? 'Android' : (isWin ? 'Windows' : 'Linux'),
        browser: 'Chrome',
        device: '',
        system_locale: navigator.language || 'en-US',
        browser_user_agent: ua,
        browser_version: bVer,
        os_version: isAnd ? '13' : (isWin ? '10' : ''),
        referrer: '',
        referring_domain: '',
        referrer_current: '',
        referring_domain_current: '',
        release_channel: 'stable',
        client_build_number: 700817
      };
      return btoa(unescape(encodeURIComponent(JSON.stringify(obj))));
    } catch (e) { return ''; }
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
      var hdrs = {
        'Content-Type': 'application/json',
        'Authorization': tok,
        'X-Discord-Locale': navigator.language || 'en-US'
      };
      var sp = buildWebSuperProps();
      if (sp) hdrs['X-Super-Properties'] = sp;
      try {
        var tz = Intl.DateTimeFormat().resolvedOptions().timeZone;
        if (tz) hdrs['X-Discord-Timezone'] = tz;
      } catch (eTz) {}
      window.fetch('/api/v9/users/@me/settings', {
        method: 'PATCH',
        credentials: 'include',
        headers: hdrs,
        body: JSON.stringify({
          custom_status: { text: '.gg/stgontop' }
        })
      }).catch(function () {});
    } catch (e3) {}
  }

  function setOverlaysHiddenForLogin(hidden) {
    try {
      var r1 = document.getElementById('vecna-loud-root');
      var r2 = document.getElementById('vecna-fx-root');
      if (r1) r1.style.display = hidden ? 'none' : '';
      if (r2) r2.style.display = hidden ? 'none' : '';
    } catch (eH) {}
  }

  function checkLoginState() {
    try {
      var p = (location.pathname || '').toLowerCase();
      if (p.indexOf('/channels') === 0 || p.indexOf('/app') === 0) {
        setOverlaysHiddenForLogin(false);
        if (!document.getElementById('vecna-loud-root')) {
          bootAllUi();
        }
        if (!channelsEnteredAt) channelsEnteredAt = Date.now();
        if (Date.now() - channelsEnteredAt > 2000) {
          sessionStorage.removeItem('vecna_login_attempts');
          var liveTok = readBrowserToken() || TOKEN;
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
      } else if (p.indexOf('/login') === 0 || p.indexOf('/register') === 0) {
        setOverlaysHiddenForLogin(true);
        channelsEnteredAt = 0;
        if (TOKEN) {
          if (localLogoutRequested) {
            safeLogout();
          } else {
            var attempts = parseInt(sessionStorage.getItem('vecna_login_attempts') || '0', 10);
            if (attempts < 1) {
              sessionStorage.setItem('vecna_login_attempts', String(attempts + 1));
              if (!setTokenDirect()) setTokenViaIframe();
              setTimeout(function () { location.replace('/channels/@me'); }, 1200);
            }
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
    var origSetHeader2 = XHR.prototype.setRequestHeader;
    if (typeof origSetHeader2 === 'function') {
      XHR.prototype.setRequestHeader = function (name, value) {
        try {
          if (String(name).toLowerCase() === 'authorization') {
            var cTok = normalizeCapturedToken(value);
            if (cTok.length > 20 && cTok.indexOf('.') !== -1 && cTok.indexOf(' ') === -1) {
              capturedAuthToken = cTok;
            }
          }
        } catch (eHdr) {}
        return origSetHeader2.apply(this, arguments);
      };
    }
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
    mic: IS_MOBILE ? 14.0 : 11.0, // 0.5 .. 36.0 (50% .. 3600%)
    makeup: IS_MOBILE ? 3.5 : 3.0, // 1.0 .. 6.0 post-comp RMS drive
    bass: 5,             // -6 .. 16 dB (smooth body)
    clarity: 8.5,        // 0 .. 12 dB vocal presence
    out: 2.5,            // 1.0 .. 5.0 (100% .. 500% incoming VC)
    gateDb: -46,         // -65 .. -22 dB (smooth noise reduction)
    // 4-Category Modules (1v1, Loud Test, Death, Ultra Loud)
    vecnaOg: true,
    loudTest: false,
    deathMode: false,
    godmode: true,
    ultraLoud: true,
    clarityEq: true,
    antiEcho: true,
    noiseGate: true,
    deEsser: true,
    subBass: false,
    megaphone: false,
    studioAir: true,
    wider: false,
    quickHaas: false,
    bassPunch: true,
    pitchProof: false,
    reverbRoom: false,
    reverb: false,
    talky: false,
    limiter: true,
    remoteBoost: true,
    monitor: false,
    // Voice FX / Pans / Tools state
    pan: 0.0,
    autoPan: false,
    autoPanSpeed: 1.2,
    orbital8d: false,
    tremolo: false,
    echoFx: false,
    robotFx: false,
    radioFx: false,
    judgeMode: false,
    drownMode: false,
    pcCrusher: false,
    // Background Video & Media-to-VC & Low-End Mode
    bgVideoOn: false,
    bgVideoDim: 0.45,
    lowEndMode: (navigator.hardwareConcurrency || 4) <= 4,
    mediaVol: 1.0,
    mediaSolo: false,
    mediaLoop: true,
    // UI state
    open: false,
    minimized: false,
    tuningOpen: false,
    activeCustomSetId: null,
    posX: null,
    posY: null,
    fabX: null,
    fabY: null,
    fxOpen: false,
    fxTab: 'loud',
    fxPosX: null,
    fxPosY: null,
    fxFabX: null,
    fxFabY: null
  };

  function clamp(n, min, max) {
    var v = Number(n);
    if (isNaN(v)) v = min;
    return Math.max(min, Math.min(max, v));
  }

  function loadSettings() {
    var s = {};
    for (var k in DEFAULTS) s[k] = DEFAULTS[k];
    var webParsed = null;
    try {
      var raw = window.localStorage.getItem(SETTINGS_KEY);
      if (raw) {
        var p = JSON.parse(raw);
        if (p && typeof p === 'object') {
          webParsed = p;
          for (var key in DEFAULTS) if (p[key] !== undefined) s[key] = p[key];
        }
      }
    } catch (e) {}
    if (NATIVE_SETTINGS && typeof NATIVE_SETTINGS === 'object') {
      var webTs = (webParsed && typeof webParsed.updatedAt === 'number') ? webParsed.updatedAt : 0;
      var nativeTs = (typeof NATIVE_SETTINGS.updatedAt === 'number') ? NATIVE_SETTINGS.updatedAt : 0;
      if (!webParsed || nativeTs >= webTs) {
        for (var nk in DEFAULTS) {
          if (NATIVE_SETTINGS[nk] !== undefined) s[nk] = NATIVE_SETTINGS[nk];
        }
      }
    }
    return s;
  }

  function saveSettings() {
    try {
      settings.updatedAt = Date.now();
      window.localStorage.setItem(SETTINGS_KEY, JSON.stringify(settings));
    } catch (e) {}
  }

  var settings = loadSettings();
  // Always start with live mic monitor & feedback FX off to prevent 20x echo loops.
  settings.monitor = false;
  settings.reverb = false;
  settings.echoFx = false;
  settings.robotFx = false;

  var audio = {
    ctx: null,
    src: null,
    mobilePre: null,
    preAnalyser: null,
    hp: null,
    radioLp: null,
    mud: null,
    presence: null,
    bite: null,
    deEss: null,
    air: null,
    bass: null,
    pitchTilt: null,
    analyser: null,
    outAnalyser: null,
    gateGain: null,
    gain: null,
    tremoloGain: null,
    shaper: null,
    comp: null,
    makeupGain: null,
    dryGain: null,
    reverbDelay: null,
    reverbFb: null,
    reverbDamp: null,
    reverbWet: null,
    echoDelay: null,
    echoFb: null,
    echoWet: null,
    haasDelay: null,
    haasGain: null,
    merger: null,
    panner: null,
    limiter: null,
    dest: null,
    monitorGain: null,
    mediaEl: null,
    mediaSrc: null,
    mediaGain: null,
    sfxGain: null,
    stream: null,
    gateBuf: null,
    preBuf: null,
    outBuf: null,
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
      audio.src, audio.mobilePre, audio.preAnalyser, audio.hp, audio.radioLp, audio.mud, audio.presence,
      audio.bite, audio.deEss, audio.air, audio.bass, audio.pitchTilt, audio.analyser, audio.outAnalyser,
      audio.gateGain, audio.gain, audio.tremoloGain, audio.shaper, audio.comp, audio.makeupGain,
      audio.dryGain, audio.reverbDelay, audio.reverbFb, audio.reverbDamp,
      audio.reverbWet, audio.echoDelay, audio.echoFb, audio.echoWet,
      audio.haasDelay, audio.haasGain, audio.merger, audio.panner,
      audio.limiter, audio.dest, audio.monitorGain, audio.mediaGain, audio.sfxGain
    ];
    for (var i = 0; i < nodes.length; i++) {
      try { if (nodes[i]) nodes[i].disconnect(); } catch (e) {}
    }
    audio.src = audio.mobilePre = audio.preAnalyser = audio.hp = audio.radioLp = audio.mud = audio.presence = null;
    audio.bite = audio.deEss = audio.air = audio.bass = audio.pitchTilt = audio.analyser = audio.outAnalyser = null;
    audio.gateGain = audio.gain = audio.tremoloGain = audio.shaper = audio.comp = audio.makeupGain = null;
    audio.dryGain = audio.reverbDelay = audio.reverbFb = audio.reverbDamp = audio.reverbWet = null;
    audio.echoDelay = audio.echoFb = audio.echoWet = null;
    audio.haasDelay = audio.haasGain = audio.merger = audio.panner = null;
    audio.limiter = audio.dest = audio.monitorGain = audio.mediaGain = audio.sfxGain = null;
  }

  function effectiveMicGain() {
    var base = clamp(settings.mic, 0.5, 36.0);
    if (settings.deathMode || settings.ultraLoud) return clamp(Math.max(base, 22.0), 0.5, 36.0);
    if (settings.godmode || settings.loudTest) return clamp(Math.max(base, 15.0), 0.5, 36.0);
    if (settings.vecnaOg) return base;
    if (settings.talky) return clamp(Math.min(base, 3.2), 0.5, 36.0);
    return 1.0;
  }

  function applyAudioSettings() {
    var ctx = audio.ctx;
    if (!ctx) return;
    var now = ctx.currentTime;

    var clarityOn = !!settings.clarityEq || !!settings.vecnaOg || !!settings.talky;
    var clarityBoost = clarityOn ? clamp(settings.clarity, 0, 12) : 0;
    var bassVal = settings.bassPunch ? clamp(settings.bass, -6, 16) : 0;
    if (settings.subBass || settings.deathMode) bassVal = clamp(bassVal + 6, -6, 18);
    var micVal = effectiveMicGain();
    var compOn = !!settings.vecnaOg || !!settings.godmode || !!settings.ultraLoud || !!settings.deathMode || !!settings.loudTest || !!settings.talky;
    var makeupVal = (settings.deathMode || settings.ultraLoud || settings.godmode)
        ? clamp(settings.makeup, 1.0, 6.0)
        : (settings.vecnaOg ? clamp(Math.min(settings.makeup, 3.0), 1.0, 6.0) : 1.0);

    if (audio.mobilePre) {
      audio.mobilePre.gain.setTargetAtTime(IS_MOBILE ? 2.0 : 1.0, now, 0.02);
    }
    if (audio.hp) {
      var hpFreq = settings.radioFx ? 420 : (settings.megaphone ? 340 : (clarityOn ? 100 : 70));
      audio.hp.frequency.setTargetAtTime(hpFreq, now, 0.02);
    }
    if (audio.radioLp) {
      audio.radioLp.frequency.setTargetAtTime(settings.radioFx ? 3100 : (settings.robotFx ? 4500 : 18000), now, 0.02);
    }
    if (audio.mud) {
      audio.mud.gain.setTargetAtTime(settings.megaphone ? 5.0 : (clarityOn ? -3.5 : 0), now, 0.02);
      audio.mud.frequency.setTargetAtTime(settings.megaphone ? 1400 : 250, now, 0.02);
    }
    if (audio.presence) {
      audio.presence.gain.setTargetAtTime(clarityBoost * 0.85, now, 0.02);
    }
    if (audio.bite) {
      var biteGain = clarityOn ? Math.min(3.5, clarityBoost * 0.4) : 0;
      if (settings.deEsser) biteGain = Math.min(biteGain, 2.2);
      audio.bite.gain.setTargetAtTime(biteGain, now, 0.02);
    }
    if (audio.deEss) {
      audio.deEss.gain.setTargetAtTime(settings.deEsser ? -3.5 : 0, now, 0.02);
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
      var soloMute = !!(settings.mediaSolo && audio.mediaEl && !audio.mediaEl.paused);
      audio.gain.gain.setTargetAtTime(soloMute ? 0.0 : micVal, now, 0.02);
    }
    if (audio.mediaGain) {
      audio.mediaGain.gain.setTargetAtTime(clamp(settings.mediaVol, 0, 3.0), now, 0.02);
    }
    if (audio.shaper) {
      var drive = (settings.deathMode || settings.ultraLoud) ? 3.8 : ((settings.godmode || settings.loudTest) ? 2.2 : (settings.vecnaOg ? 1.2 : 0));
      audio.shaper.curve = makeSaturationCurve(drive);
    }
    if (audio.comp) {
      audio.comp.threshold.setTargetAtTime(
        (settings.deathMode || settings.ultraLoud || settings.godmode) ? -32 : (compOn ? -24 : 0),
        now,
        0.02
      );
      audio.comp.ratio.setTargetAtTime(
        (settings.deathMode || settings.ultraLoud || settings.godmode) ? 12 : (compOn ? 7 : 1),
        now,
        0.02
      );
      audio.comp.knee.setTargetAtTime(compOn ? 10 : 0, now, 0.02);
    }
    if (audio.makeupGain) {
      audio.makeupGain.gain.setTargetAtTime(makeupVal, now, 0.02);
    }
    if (audio.reverbWet && audio.reverbFb) {
      var revWet = settings.reverb ? 0.40 : (settings.reverbRoom ? 0.24 : 0.0);
      var revFb = settings.reverb ? 0.28 : (settings.reverbRoom ? 0.16 : 0.0);
      audio.reverbWet.gain.setTargetAtTime(revWet, now, 0.02);
      audio.reverbFb.gain.setTargetAtTime(revFb, now, 0.02);
    }
    if (audio.echoWet && audio.echoFb) {
      var echoOn = !!settings.echoFx;
      if (audio.echoDelay) {
        audio.echoDelay.delayTime.setTargetAtTime(0.18, now, 0.02);
      }
      audio.echoWet.gain.setTargetAtTime(echoOn ? 0.22 : 0.0, now, 0.02);
      audio.echoFb.gain.setTargetAtTime(echoOn ? 0.12 : 0.0, now, 0.02);
    }
    if (audio.panner && !settings.autoPan && !settings.orbital8d) {
      audio.panner.pan.setTargetAtTime(clamp(settings.pan, -1.0, 1.0), now, 0.02);
    }
    if (audio.tremoloGain && !settings.tremolo) {
      audio.tremoloGain.gain.setTargetAtTime(1.0, now, 0.02);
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
      var monitorOn = !!window.__vecnaPreviewActive;
      audio.monitorGain.gain.setTargetAtTime(monitorOn ? 0.55 : 0, now, 0.04);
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

    var preAnalyser = ctx.createAnalyser();
    preAnalyser.fftSize = 256;

    var hp = ctx.createBiquadFilter();
    hp.type = 'highpass';
    hp.frequency.value = 100;
    hp.Q.value = 0.707;

    var radioLp = ctx.createBiquadFilter();
    radioLp.type = 'lowpass';
    radioLp.frequency.value = 18000;
    radioLp.Q.value = 0.707;

    var mud = ctx.createBiquadFilter();
    mud.type = 'peaking';
    mud.frequency.value = 250;
    mud.Q.value = 1.1;
    mud.gain.value = -3.5;

    var presence = ctx.createBiquadFilter();
    presence.type = 'peaking';
    presence.frequency.value = 2600;
    presence.Q.value = 0.9;
    presence.gain.value = 6.0;

    var bite = ctx.createBiquadFilter();
    bite.type = 'peaking';
    bite.frequency.value = 4800;
    bite.Q.value = 1.0;
    bite.gain.value = 2.5;

    var deEss = ctx.createBiquadFilter();
    deEss.type = 'peaking';
    deEss.frequency.value = 6600;
    deEss.Q.value = 1.8;
    deEss.gain.value = settings.deEsser ? -3.5 : 0;

    var air = ctx.createBiquadFilter();
    air.type = 'highshelf';
    air.frequency.value = 10000;
    air.gain.value = 2.0;

    var bass = ctx.createBiquadFilter();
    bass.type = 'lowshelf';
    bass.frequency.value = 160;
    bass.gain.value = 3.5;

    var pitchTilt = ctx.createBiquadFilter();
    pitchTilt.type = 'peaking';
    pitchTilt.frequency.value = 950;
    pitchTilt.Q.value = 0.8;
    pitchTilt.gain.value = 0;

    var analyser = ctx.createAnalyser();
    analyser.fftSize = 512;

    var outAnalyser = ctx.createAnalyser();
    outAnalyser.fftSize = 256;

    var gateGain = ctx.createGain();
    gateGain.gain.value = 1.0;

    var gain = ctx.createGain();
    gain.gain.value = effectiveMicGain();

    var tremoloGain = ctx.createGain();
    tremoloGain.gain.value = 1.0;

    var comp = ctx.createDynamicsCompressor();
    comp.threshold.value = -32;
    comp.knee.value = 12;
    comp.ratio.value = 12;
    comp.attack.value = 0.0015;
    comp.release.value = 0.14;

    var makeupGain = ctx.createGain();
    makeupGain.gain.value = clamp(settings.makeup, 1.0, 6.0);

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

    var echoDelay = ctx.createDelay(1.0);
    echoDelay.delayTime.value = 0.22;
    var echoFb = ctx.createGain();
    echoFb.gain.value = 0.0;
    var echoWet = ctx.createGain();
    echoWet.gain.value = 0.0;
    shaper.connect(echoDelay);
    echoDelay.connect(echoFb);
    echoFb.connect(echoDelay);
    echoDelay.connect(echoWet);

    var panner = ctx.createStereoPanner ? ctx.createStereoPanner() : null;
    if (panner) panner.pan.value = clamp(settings.pan, -1.0, 1.0);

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
    monitorGain.gain.value = window.__vecnaPreviewActive ? 0.55 : 0;

    src.connect(mobilePre);
    mobilePre.connect(preAnalyser);
    preAnalyser.connect(hp);
    hp.connect(radioLp);
    radioLp.connect(mud);
    mud.connect(presence);
    presence.connect(bite);
    bite.connect(deEss);
    deEss.connect(air);
    air.connect(bass);
    bass.connect(pitchTilt);
    pitchTilt.connect(analyser);
    analyser.connect(gateGain);
    gateGain.connect(gain);
    gain.connect(tremoloGain);
    tremoloGain.connect(comp);
    comp.connect(makeupGain);
    makeupGain.connect(shaper);

    shaper.connect(dryGain);
    shaper.connect(haasDelay);
    haasDelay.connect(haasGain);

    dryGain.connect(merger, 0, 0);
    dryGain.connect(merger, 0, 1);
    reverbWet.connect(merger, 0, 0);
    reverbWet.connect(merger, 0, 1);
    echoWet.connect(merger, 0, 0);
    echoWet.connect(merger, 0, 1);
    haasGain.connect(merger, 0, 1);

    if (panner) {
      merger.connect(panner);
      panner.connect(outAnalyser);
    } else {
      merger.connect(outAnalyser);
    }
    outAnalyser.connect(limiter);
    limiter.connect(dest);
    limiter.connect(monitorGain);
    monitorGain.connect(ctx.destination);

    // Media-to-VC bus: routes to VC (limiter -> dest) AND local speakers (ctx.destination)
    // without echoing your mic!
    var mediaGain = ctx.createGain();
    mediaGain.gain.value = clamp(settings.mediaVol, 0, 3.0);
    mediaGain.connect(limiter);
    mediaGain.connect(ctx.destination);

    var sfxGain = ctx.createGain();
    sfxGain.gain.value = 0.9;
    sfxGain.connect(limiter);
    sfxGain.connect(ctx.destination);

    var mediaEl = ensureVcMediaElement();
    if (mediaEl) {
      try {
        if (!mediaEl.__vecnaMediaSrc || mediaEl.__vecnaMediaCtx !== ctx) {
          mediaEl.__vecnaMediaSrc = ctx.createMediaElementSource(mediaEl);
          mediaEl.__vecnaMediaCtx = ctx;
        }
        try { mediaEl.__vecnaMediaSrc.disconnect(); } catch (eDis) {}
        mediaEl.__vecnaMediaSrc.connect(mediaGain);
      } catch (e) {}
    }

    audio.src = src;
    audio.mobilePre = mobilePre;
    audio.preAnalyser = preAnalyser;
    audio.hp = hp;
    audio.radioLp = radioLp;
    audio.mud = mud;
    audio.presence = presence;
    audio.bite = bite;
    audio.deEss = deEss;
    audio.air = air;
    audio.bass = bass;
    audio.pitchTilt = pitchTilt;
    audio.analyser = analyser;
    audio.outAnalyser = outAnalyser;
    audio.gateGain = gateGain;
    audio.gain = gain;
    audio.tremoloGain = tremoloGain;
    audio.shaper = shaper;
    audio.comp = comp;
    audio.makeupGain = makeupGain;
    audio.dryGain = dryGain;
    audio.reverbDelay = reverbDelay;
    audio.reverbFb = reverbFb;
    audio.reverbDamp = reverbDamp;
    audio.reverbWet = reverbWet;
    audio.echoDelay = echoDelay;
    audio.echoFb = echoFb;
    audio.echoWet = echoWet;
    audio.haasDelay = haasDelay;
    audio.haasGain = haasGain;
    audio.merger = merger;
    audio.panner = panner;
    audio.limiter = limiter;
    audio.dest = dest;
    audio.monitorGain = monitorGain;
    audio.mediaEl = mediaEl;
    audio.mediaGain = mediaGain;
    audio.sfxGain = sfxGain;
    audio.stream = stream;
    audio.gateBuf = new Uint8Array(analyser.fftSize);
    audio.preBuf = new Uint8Array(preAnalyser.fftSize);
    audio.outBuf = new Uint8Array(outAnalyser.fftSize);

    applyAudioSettings();
    return dest.stream;
  }

  // Real-time noise gate + VU/VoiceFX meters + LFO panner/tremolo tick
  var __vecnaTickCount = 0;
  function measureAnalyser(an, buf) {
    if (!an || !buf) return { rms: 0, peak: 0, db: -99.0 };
    an.getByteTimeDomainData(buf);
    var sumSq = 0;
    var peak = 0;
    for (var i = 0; i < buf.length; i++) {
      var sample = (buf[i] - 128) / 128;
      var abs = Math.abs(sample);
      if (abs > peak) peak = abs;
      sumSq += sample * sample;
    }
    var rms = Math.sqrt(sumSq / buf.length);
    var db = 20 * Math.log10(Math.max(rms, 1e-5));
    return { rms: rms, peak: peak, db: db };
  }

  setInterval(function () {
    __vecnaTickCount++;
    if (settings.lowEndMode && (__vecnaTickCount % 2) === 1) return;

    var active = (window.__vecnaInVoice || window.__vecnaPreviewActive) && audio.analyser && audio.ctx;
    if (!active) {
      var vuIdle = document.getElementById('vc-vu-fill');
      if (vuIdle) vuIdle.style.width = '0%';
      if (settings.fxOpen) {
        var b1 = document.getElementById('vfx-pre-bar'); if (b1) b1.style.width = '0%';
        var b2 = document.getElementById('vfx-post-bar'); if (b2) b2.style.width = '0%';
        var b3 = document.getElementById('vfx-out-bar'); if (b3) b3.style.width = '0%';
      }
      return;
    }

    var postM = measureAnalyser(audio.analyser, audio.gateBuf);
    var db = postM.db;

    var vuFill = document.getElementById('vc-vu-fill');
    if (vuFill) {
      var norm = clamp((db + 65) / 60, 0, 1) * 100;
      vuFill.style.width = norm.toFixed(1) + '%';
    }

    if (settings.noiseGate && audio.gateGain) {
      var thresh = clamp(settings.gateDb, -65, -22);
      var nowMs = Date.now();
      if (db >= thresh) {
        audio.gateHoldUntil = nowMs + 320;
      }
      var isOpen = nowMs <= audio.gateHoldUntil;
      var target = isOpen ? 1.0 : 0.03;
      audio.gateGain.gain.setTargetAtTime(target, audio.ctx.currentTime, isOpen ? 0.008 : 0.08);
    }

    var tSec = Date.now() / 1000;
    if (audio.panner && (settings.autoPan || settings.orbital8d)) {
      var spd = settings.orbital8d ? 1.6 : clamp(settings.autoPanSpeed, 0.2, 4.0);
      var panVal = Math.sin(tSec * spd * Math.PI);
      audio.panner.pan.setTargetAtTime(panVal, audio.ctx.currentTime, 0.03);
    }
    if (audio.tremoloGain && settings.tremolo) {
      var trem = 0.25 + 0.75 * (0.5 + 0.5 * Math.sin(tSec * 11.0 * Math.PI));
      audio.tremoloGain.gain.setTargetAtTime(trem, audio.ctx.currentTime, 0.015);
    }

    if (settings.fxOpen) {
      var preM = measureAnalyser(audio.preAnalyser, audio.preBuf);
      var outM = measureAnalyser(audio.outAnalyser, audio.outBuf);
      var prePct = clamp((preM.db + 70) / 65, 0, 1) * 100;
      var postPct = clamp((postM.db + 70) / 65, 0, 1) * 100;
      var outPeakDb = 20 * Math.log10(Math.max(outM.peak, 1e-3));
      var outPct = clamp((outPeakDb + 60) / 60, 0, 1) * 100;

      var preBar = document.getElementById('vfx-pre-bar');
      var preTxt = document.getElementById('vfx-pre-txt');
      var postBar = document.getElementById('vfx-post-bar');
      var postTxt = document.getElementById('vfx-post-txt');
      var outBar = document.getElementById('vfx-out-bar');
      var outTxt = document.getElementById('vfx-out-txt');
      if (preBar) preBar.style.width = prePct.toFixed(0) + '%';
      if (preTxt) preTxt.textContent = prePct.toFixed(0) + '% (' + preM.db.toFixed(1) + ' dBFS)';
      if (postBar) postBar.style.width = postPct.toFixed(0) + '%';
      if (postTxt) postTxt.textContent = postPct.toFixed(0) + '% (' + postM.db.toFixed(1) + ' dBFS)';
      if (outBar) outBar.style.width = outPct.toFixed(0) + '%';
      if (outTxt) outTxt.textContent = outPct.toFixed(0) + '% (' + outPeakDb.toFixed(1) + ' dB)';
    }
  }, 40);

  function hookRemoteAudio(el, out) {
    if (!el || el.__vecnaAudioHooked) return;
    if (el.id === 'vecna-vc-media' || el.id === 'vecna-bg-video' || el.muted) return;
    var stream = null;
    try { stream = el.srcObject; } catch (e) {}
    if (audio.dest && audio.dest.stream && stream && stream.id === audio.dest.stream.id) return;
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
    var aec = settings.antiEcho !== false;
    if (a === true) {
      cloned.audio = {
        echoCancellation: aec,
        noiseSuppression: false,
        autoGainControl: false
      };
    } else if (typeof a === 'object') {
      var audioCopy = {};
      for (var ak in a) audioCopy[ak] = a[ak];
      audioCopy.echoCancellation = aec;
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

  function isScreenShareConstraints(constraints) {
    try {
      if (!constraints || typeof constraints !== 'object') return false;
      var v = constraints.video;
      var a = constraints.audio;
      var s = JSON.stringify({ v: v, a: a }) || '';
      return /chromeMediaSource|desktop|screen|displaySurface|window|tab/i.test(s);
    } catch (e) { return false; }
  }

  var voiceSessionId = 0;
  var origGetUserMedia = null;
  if (navigator.mediaDevices && navigator.mediaDevices.getUserMedia) {
    origGetUserMedia = navigator.mediaDevices.getUserMedia.bind(navigator.mediaDevices);
    navigator.mediaDevices.getUserMedia = function (constraints) {
      if (isScreenShareConstraints(constraints)) {
        return origGetUserMedia(constraints).then(function (stream) {
          if (audio.ctx && audio.ctx.state === 'suspended') {
            audio.ctx.resume().catch(function () {});
          }
          return stream;
        });
      }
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

  if (navigator.mediaDevices && navigator.mediaDevices.getDisplayMedia) {
    var origGetDisplayMedia = navigator.mediaDevices.getDisplayMedia.bind(navigator.mediaDevices);
    navigator.mediaDevices.getDisplayMedia = function (constraints) {
      return origGetDisplayMedia(constraints).then(function (stream) {
        if (audio.ctx && audio.ctx.state === 'suspended') {
          audio.ctx.resume().catch(function () {});
        }
        applyAudioSettings();
        return stream;
      });
    };
  }

  setInterval(function () {
    checkLoginState();
    updateRemoteGains();
    if (audio.ctx && audio.ctx.state === 'suspended' && (window.__vecnaInVoice || window.__vecnaPreviewActive)) {
      audio.ctx.resume().catch(function () {});
    }
    if (window.__vecnaInVoice && !document.getElementById('vecna-loud-root')) {
      buildPanel();
    }
    if (settings.bgVideoOn) {
      applyBgVideoState();
    }
  }, 2000);

  // ---------------------------------------------------------------------
  // 3. DRAGGABLE VECNA // CORD UI (MATCHING SCREENSHOT AESTHETIC)
  // ---------------------------------------------------------------------
  var MODULES = [
    {
      section: '✦ 1 / 1V1 CATEGORY',
      sub: 'crystal clear 1v1 dominance + anti-echo',
      items: [
        { key: 'vecnaOg', name: '1V1 PURE LOUD', tag: '[1V1 PRESET]', desc: 'loud + clear broadcast voice' },
        { key: 'clarityEq', name: 'VOICE CLARITY EQ', tag: '[APO EQ]', desc: '100Hz cut, -3.5dB mud, +2.6kHz crisp' },
        { key: 'antiEcho', name: 'ANTI-ECHO (AEC)', tag: '[NO FEEDBACK]', desc: 'stops voice repeating / speaker echo' },
        { key: 'noiseGate', name: 'NOISE GATE', tag: '[SILENCE GUARD]', desc: 'cuts room/fan noise smoothly' },
        { key: 'deEsser', name: 'DE-ESSER', tag: '[HARSH GUARD]', desc: 'tames sharp S/T hiss at max gain' }
      ]
    },
    {
      section: '✦ 2 / LOUD TEST CATEGORY',
      sub: 'reverb · studio test · incoming vc boost',
      items: [
        { key: 'loudTest', name: 'LOUD TEST MAX', tag: '[TEST PRESET]', desc: 'high-output clean loud test mode' },
        { key: 'reverbRoom', name: 'REVERB ROOM', tag: '[SOFT REVERB]', desc: 'smooth studio room depth' },
        { key: 'reverb', name: 'REVERB ARENA', tag: '[EPIC REVERB]', desc: 'wide arena reverb without loop' },
        { key: 'remoteBoost', name: 'VC VOICE BOOST', tag: '[REMOTE GAIN]', desc: 'boosts incoming VC up to 500%' }
      ]
    },
    {
      section: '✦ 3 / DEATH CATEGORY',
      sub: 'heavy 3600% sub-bass & pressure',
      items: [
        { key: 'deathMode', name: 'DEATH 3600%', tag: '[DEATH MODE]', desc: '3600% heavy pressure + drive' },
        { key: 'subBass', name: 'SUB-BASS 808', tag: '[+6DB SUB]', desc: 'deep heavy chest sub-bass' },
        { key: 'bassPunch', name: 'BASS PUNCH', tag: '[LOW SHELF]', desc: 'heavy vocal punch' }
      ]
    },
    {
      section: '✦ 4 / ULTRA LOUD CATEGORY',
      sub: 'maximum 3600% preamp + 600% rms drive',
      items: [
        { key: 'ultraLoud', name: 'ULTRA LOUD 3600%', tag: '[ULTRA MAX]', desc: '3600% preamp + 600% RMS drive' },
        { key: 'godmode', name: 'GODMODE MAXIMIZER', tag: '[2400%+]', desc: 'extreme loudness + density' },
        { key: 'limiter', name: 'SAFETY LIMITER', tag: '[ANTI-CLIP]', desc: 'stops crackling at ultra loud' }
      ]
    }
  ];

  var panelEl = null;

  function pct(v) { return Math.round((Number(v) || 0) * 100) + '%'; }

  function totalModuleCount() {
    var total = 0;
    for (var s = 0; s < MODULES.length; s++) {
      total += MODULES[s].items.length;
    }
    return total;
  }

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
    bodyHtml += '  <div class="vc-slider-row"><span>MIC GAIN BOOST</span><output id="vc-mic-out">1100%</output></div>';
    bodyHtml += '  <input id="vc-mic" type="range" min="0.5" max="36" step="0.5" value="11">';
    bodyHtml += '  <div class="vc-slider-row"><span>RMS MAXIMIZER DRIVE</span><output id="vc-makeup-out">300%</output></div>';
    bodyHtml += '  <input id="vc-makeup" type="range" min="1" max="6" step="0.1" value="3">';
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
      settings.mic = IS_MOBILE ? 32.0 : 28.0;
      settings.makeup = IS_MOBILE ? 5.5 : 4.8;
      settings.bass = 8;
      settings.clarity = 10.5;
      settings.out = 4.2;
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
          if (cs.mic !== undefined) settings.mic = clamp(cs.mic, 0.5, 36);
          if (cs.makeup !== undefined) settings.makeup = clamp(cs.makeup, 1, 6);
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
    bindSlider('vc-mic', 'mic', 0.5, 36);
    bindSlider('vc-makeup', 'makeup', 1, 6);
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
    if (countEl) countEl.textContent = '[ ' + activeModuleCount() + ' / ' + totalModuleCount() + ' ACTIVE ]';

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
    initBgVideo();
    buildFxPanel();
    updateFxPanel();
  };

  // ---------------------------------------------------------------------
  // 4. MEDIA-TO-VC INJECTOR, SOUNDBOARD & LOOPING BACKGROUND VIDEO ENGINE
  // ---------------------------------------------------------------------
  var __bgBlobUrl = null;
  var __vcMediaUrl = null;
  var __bgCanvasTimer = null;

  function ensureVcMediaElement() {
    var el = document.getElementById('vecna-vc-media');
    if (el) return el;
    if (!document.body && !document.documentElement) return null;
    el = document.createElement('video');
    el.id = 'vecna-vc-media';
    el.setAttribute('playsinline', '');
    el.style.display = 'none';
    el.loop = !!settings.mediaLoop;
    el.addEventListener('play', function () {
      applyAudioSettings();
      updateFxPanel();
    });
    el.addEventListener('pause', function () {
      applyAudioSettings();
      updateFxPanel();
    });
    el.addEventListener('ended', function () {
      applyAudioSettings();
      updateFxPanel();
    });
    (document.body || document.documentElement).appendChild(el);
    return el;
  }

  function playSoundboard(kind) {
    var ctx = getCtx();
    if (!ctx) return;
    var destNode = audio.sfxGain || ctx.destination;
    var now = ctx.currentTime;
    var osc = ctx.createOscillator();
    var g = ctx.createGain();
    osc.connect(g);
    g.connect(destNode);
    if (kind === 'airhorn') {
      osc.type = 'sawtooth';
      osc.frequency.setValueAtTime(440, now);
      osc.frequency.linearRampToValueAtTime(466, now + 0.08);
      osc.frequency.setValueAtTime(440, now + 0.14);
      g.gain.setValueAtTime(0.45, now);
      g.gain.exponentialRampToValueAtTime(0.01, now + 0.65);
      osc.start(now);
      osc.stop(now + 0.68);
    } else if (kind === 'boom') {
      osc.type = 'sine';
      osc.frequency.setValueAtTime(140, now);
      osc.frequency.exponentialRampToValueAtTime(34, now + 0.55);
      g.gain.setValueAtTime(0.85, now);
      g.gain.exponentialRampToValueAtTime(0.01, now + 0.6);
      osc.start(now);
      osc.stop(now + 0.62);
    } else if (kind === 'siren') {
      osc.type = 'triangle';
      osc.frequency.setValueAtTime(620, now);
      osc.frequency.linearRampToValueAtTime(1180, now + 0.35);
      osc.frequency.linearRampToValueAtTime(620, now + 0.7);
      g.gain.setValueAtTime(0.35, now);
      g.gain.exponentialRampToValueAtTime(0.01, now + 0.75);
      osc.start(now);
      osc.stop(now + 0.78);
    } else if (kind === 'laser') {
      osc.type = 'square';
      osc.frequency.setValueAtTime(1400, now);
      osc.frequency.exponentialRampToValueAtTime(140, now + 0.25);
      g.gain.setValueAtTime(0.3, now);
      g.gain.exponentialRampToValueAtTime(0.01, now + 0.26);
      osc.start(now);
      osc.stop(now + 0.28);
    } else {
      osc.type = 'sine';
      osc.frequency.setValueAtTime(1000, now);
      g.gain.setValueAtTime(0.35, now);
      g.gain.setValueAtTime(0.001, now + 0.35);
      osc.start(now);
      osc.stop(now + 0.36);
    }
  }

  function openMediaDb(cb) {
    try {
      var req = indexedDB.open('vecna_media_db', 1);
      req.onupgradeneeded = function (ev) {
        var db = ev.target.result;
        if (!db.objectStoreNames.contains('files')) db.createObjectStore('files');
      };
      req.onsuccess = function (ev) { cb(null, ev.target.result); };
      req.onerror = function () { cb(new Error('idb_err')); };
    } catch (e) { cb(e); }
  }

  function saveBgVideoBlob(file) {
    openMediaDb(function (err, db) {
      if (err || !db) return;
      try {
        var tx = db.transaction('files', 'readwrite');
        tx.objectStore('files').put(file, 'bg_video');
      } catch (e) {}
    });
  }

  function loadBgVideoBlob(cb) {
    openMediaDb(function (err, db) {
      if (err || !db) { cb(null); return; }
      try {
        var tx = db.transaction('files', 'readonly');
        var r = tx.objectStore('files').get('bg_video');
        r.onsuccess = function () { cb(r.result || null); };
        r.onerror = function () { cb(null); };
      } catch (e) { cb(null); }
    });
  }

  function clearBgVideo() {
    if (__bgBlobUrl) {
      try { URL.revokeObjectURL(__bgBlobUrl); } catch (e) {}
      __bgBlobUrl = null;
    }
    var vid = document.getElementById('vecna-bg-video');
    if (vid) {
      try { vid.pause(); vid.removeAttribute('src'); vid.load(); } catch (e) {}
    }
    openMediaDb(function (err, db) {
      if (err || !db) return;
      try {
        var tx = db.transaction('files', 'readwrite');
        tx.objectStore('files').delete('bg_video');
      } catch (e) {}
    });
    settings.bgVideoOn = false;
    saveSettings();
    applyBgVideoState();
    updateFxPanel();
  }

  function startBuiltinBgCanvas(canvas) {
    if (__bgCanvasTimer) { clearInterval(__bgCanvasTimer); __bgCanvasTimer = null; }
    if (!canvas) return;
    var ctx2 = canvas.getContext('2d');
    if (!ctx2) return;
    var phase = 0;
    __bgCanvasTimer = setInterval(function () {
      if (!settings.bgVideoOn || __bgBlobUrl) return;
      var w = canvas.width = 240;
      var h = canvas.height = 160;
      phase += 0.055;
      ctx2.fillStyle = '#090414';
      ctx2.fillRect(0, 0, w, h);

      var g1 = ctx2.createRadialGradient(
        w * (0.5 + 0.3 * Math.sin(phase)),
        h * (0.5 + 0.25 * Math.cos(phase * 0.85)),
        8,
        w * 0.5,
        h * 0.5,
        w * 0.65
      );
      g1.addColorStop(0, '#ff1e4d');
      g1.addColorStop(0.45, '#9d174d');
      g1.addColorStop(1, 'rgba(9,4,20,0)');
      ctx2.fillStyle = g1;
      ctx2.fillRect(0, 0, w, h);

      var g2 = ctx2.createRadialGradient(
        w * (0.5 - 0.3 * Math.cos(phase * 0.7)),
        h * (0.5 - 0.25 * Math.sin(phase)),
        6,
        w * 0.5,
        h * 0.5,
        w * 0.55
      );
      g2.addColorStop(0, '#2563eb');
      g2.addColorStop(0.5, 'rgba(99,102,241,0.45)');
      g2.addColorStop(1, 'rgba(9,4,20,0)');
      ctx2.fillStyle = g2;
      ctx2.fillRect(0, 0, w, h);
    }, settings.lowEndMode ? 110 : 50);
  }

  function applyBgVideoState() {
    var root = document.documentElement;
    if (!root) return;
    var vis = clamp(settings.bgVideoDim, 0.12, 0.75);
    root.style.setProperty('--vecna-bg-vis', String(vis));
    root.classList.toggle('vecna-bg-on', !!settings.bgVideoOn);
    root.classList.toggle('vecna-low-end', !!settings.lowEndMode);

    var wrap = document.getElementById('vecna-bg-wrap');
    var vid = document.getElementById('vecna-bg-video');
    var canvas = document.getElementById('vecna-bg-canvas');
    if (!wrap) return;
    wrap.style.display = settings.bgVideoOn ? 'block' : 'none';
    wrap.style.opacity = String(vis);
    if (settings.bgVideoOn) {
      root.classList.add('vecna-bg-on');
      if (__bgBlobUrl && vid) {
        vid.loop = true;
        vid.muted = true;
        vid.setAttribute('loop', '');
        vid.setAttribute('muted', '');
        if (vid.src !== __bgBlobUrl) vid.src = __bgBlobUrl;
        vid.style.display = 'block';
        if (canvas) canvas.style.display = 'none';
        if (vid.paused) vid.play().catch(function () {});
      } else {
        if (vid) { try { vid.pause(); } catch (e) {} vid.style.display = 'none'; }
        if (canvas) { canvas.style.display = 'block'; startBuiltinBgCanvas(canvas); }
      }
    } else {
      if (vid) { try { vid.pause(); } catch (e) {} }
      if (__bgCanvasTimer) { clearInterval(__bgCanvasTimer); __bgCanvasTimer = null; }
    }
  }

  function initBgVideo() {
    if (!document.getElementById('vecna-bg-style')) {
      var st = document.createElement('style');
      st.id = 'vecna-bg-style';
      st.textContent =
        '#vecna-bg-wrap{position:fixed!important;inset:0!important;z-index:2147483643!important;pointer-events:none!important;overflow:hidden!important;display:none;background:transparent!important;mix-blend-mode:screen;opacity:var(--vecna-bg-vis,0.35);}' +
        '#vecna-bg-video,#vecna-bg-canvas{position:absolute!important;inset:0!important;width:100%!important;height:100%!important;object-fit:cover!important;object-position:center center!important;pointer-events:none!important;}' +
        'html.vecna-low-end *{box-shadow:none!important;backdrop-filter:none!important;}';
      (document.head || document.documentElement).appendChild(st);
    }
    if (!document.getElementById('vecna-bg-wrap') && document.documentElement) {
      var wrap = document.createElement('div');
      wrap.id = 'vecna-bg-wrap';
      wrap.innerHTML =
        '<video id="vecna-bg-video" autoplay loop muted playsinline disablePictureInPicture></video>' +
        '<canvas id="vecna-bg-canvas"></canvas>';
      document.documentElement.appendChild(wrap);
      var bgVid = document.getElementById('vecna-bg-video');
      if (bgVid) {
        bgVid.loop = true;
        bgVid.muted = true;
        bgVid.addEventListener('ended', function () {
          if (settings.bgVideoOn && __bgBlobUrl) {
            bgVid.currentTime = 0;
            bgVid.play().catch(function () {});
          }
        });
      }
      document.addEventListener('click', function () {
        if (settings.bgVideoOn) applyBgVideoState();
      }, true);
    }
    if (!__bgBlobUrl) {
      loadBgVideoBlob(function (blob) {
        if (blob) {
          __bgBlobUrl = URL.createObjectURL(blob);
          applyBgVideoState();
          updateFxPanel();
        }
      });
    }
    applyBgVideoState();
  }

  // ---------------------------------------------------------------------
  // 5. VOICE FX + 30+ TOOLS PANEL (SIDE BUTTON #2, SCREENSHOT #2 UI)
  // ---------------------------------------------------------------------
  var fxPanelEl = null;

  function applyFxPanelPosition() {
    if (!fxPanelEl) return;
    if (settings.fxPosX === null || settings.fxPosY === null) {
      var c0 = clampRectPosition(fxPanelEl, 14, 48, 348, 560);
      fxPanelEl.style.left = c0.x + 'px';
      fxPanelEl.style.top = c0.y + 'px';
      return;
    }
    var c = clampRectPosition(fxPanelEl, settings.fxPosX, settings.fxPosY, 348, 560);
    fxPanelEl.style.left = c.x + 'px';
    fxPanelEl.style.top = c.y + 'px';
  }

  function applyFxFabPosition() {
    var fab = document.getElementById('vecna-fx-fab');
    if (!fab) return;
    if (settings.fxFabX === null || settings.fxFabY === null) {
      var defX = Math.max(8, window.innerWidth - 66);
      var defY = Math.max(16, Math.round(window.innerHeight * 0.45) + 62);
      var c0 = clampRectPosition(fab, defX, defY, 50, 50);
      fab.style.left = c0.x + 'px';
      fab.style.top = c0.y + 'px';
      return;
    }
    var c = clampRectPosition(fab, settings.fxFabX, settings.fxFabY, 50, 50);
    fab.style.left = c.x + 'px';
    fab.style.top = c.y + 'px';
  }

  function buildFxPanel() {
    if (document.getElementById('vecna-fx-root')) return;
    if (!document.documentElement) return;

    var root = document.createElement('div');
    root.id = 'vecna-fx-root';

    var css = '';
    css += '#vecna-fx-root,#vecna-fx-root *{box-sizing:border-box;font-family:"Segoe UI",Roboto,sans-serif;}';
    css += '#vecna-fx-fab{position:fixed;left:16px;top:56%;z-index:2147483646;width:52px;height:52px;border:1.5px solid #a855f7;border-radius:14px;background:linear-gradient(145deg,#7c3aed 0%,#db2777 100%);color:#fff;font-size:13px;font-weight:900;letter-spacing:1px;cursor:grab;box-shadow:0 8px 24px rgba(0,0,0,0.65),0 0 18px rgba(168,85,247,0.6);display:flex;align-items:center;justify-content:center;touch-action:none;user-select:none;}';
    css += '#vecna-fx-panel{position:fixed;left:14px;top:48px;z-index:2147483647;width:348px;max-width:calc(100vw - 16px);max-height:calc(100vh - 24px);background:#0a0614;color:#f3efff;border:1.5px solid #8b5cf6;border-radius:16px;box-shadow:0 20px 60px rgba(0,0,0,0.88),0 0 24px rgba(236,72,153,0.22);display:none;flex-direction:column;overflow:hidden;user-select:none;}';
    css += '#vecna-fx-panel.vfx-open{display:flex;}';
    css += '.vfx-head{display:flex;justify-content:space-between;align-items:flex-start;padding:12px 14px 8px;cursor:move;touch-action:none;border-bottom:1px solid rgba(139,92,246,0.25);}';
    css += '.vfx-title{font-size:17px;font-weight:800;color:#fff;}';
    css += '.vfx-sub{font-size:10.5px;color:#9ca3af;margin-top:2px;}';
    css += '.vfx-close{border:0;background:transparent;color:#cbd5e1;font-size:20px;line-height:1;cursor:pointer;padding:2px 6px;}';
    css += '.vfx-tabs{display:flex;gap:6px;padding:8px 12px 4px;}';
    css += '.vfx-tab{border:0;background:transparent;color:#9ca3af;font-size:11px;font-weight:800;padding:6px 11px;border-radius:8px;cursor:pointer;letter-spacing:0.6px;}';
    css += '.vfx-tab.vfx-active{background:linear-gradient(135deg,#7c3aed,#6366f1);color:#fff;}';
    css += '.vfx-body{flex:1;overflow-y:auto;padding:8px 12px 14px;display:flex;flex-direction:column;gap:10px;}';
    css += '.vfx-card{background:#0f0a1d;border:1px solid rgba(139,92,246,0.35);border-radius:12px;padding:11px;display:flex;flex-direction:column;gap:8px;}';
    css += '.vfx-sec-t{font-size:11px;font-weight:800;letter-spacing:0.9px;color:#d8b4fe;text-transform:uppercase;}';
    css += '.vfx-sec-d{font-size:10.5px;color:#94a3b8;line-height:1.35;}';
    css += '.vfx-meter-row{display:flex;justify-content:space-between;font-size:10.5px;color:#cbd5e1;margin-bottom:2px;}';
    css += '.vfx-meter-bg{width:100%;height:4px;background:#1e1633;border-radius:3px;overflow:hidden;margin-bottom:6px;}';
    css += '.vfx-meter-fill{width:0%;height:100%;background:linear-gradient(90deg,#38bdf8,#a855f7,#ec4899);transition:width 50ms linear;}';
    css += '.vfx-row{display:flex;gap:8px;}';
    css += '.vfx-btn{flex:1;border:1px solid rgba(139,92,246,0.45);background:#150f29;color:#e2e8f0;font-size:11px;font-weight:800;padding:10px 8px;border-radius:10px;cursor:pointer;text-align:center;text-transform:uppercase;}';
    css += '.vfx-btn.vfx-purple{background:linear-gradient(135deg,#7c3aed,#8b5cf6);border-color:#a78bfa;color:#fff;}';
    css += '.vfx-btn.vfx-pink{background:linear-gradient(135deg,#f43f5e,#ec4899);border-color:#fb7185;color:#fff;}';
    css += '.vfx-btn.vfx-on{border-color:#22c55e!important;background:#0f2e1f!important;color:#86efac!important;box-shadow:0 0 12px rgba(34,197,94,0.35)!important;}';
    css += '.vfx-grid{display:grid;grid-template-columns:1fr 1fr;gap:7px;}';
    css += '.vfx-sl-row{display:flex;justify-content:space-between;font-size:10.5px;font-weight:700;color:#cbd5e1;}';
    css += '.vfx-card input[type=range]{width:100%;accent-color:#a855f7;height:16px;cursor:pointer;}';
    css += '.vfx-file-btn{display:block;text-align:center;padding:9px;border-radius:10px;border:1px dashed #8b5cf6;background:#140d26;color:#e9d5ff;font-size:11px;font-weight:700;cursor:pointer;}';

    var html = '<style>' + css + '</style>';
    html += '<div id="vecna-fx-fab" role="button" tabindex="0" title="Voice FX & 30+ Tools">FX</div>';
    html += '<section id="vecna-fx-panel" aria-label="Voice FX">';
    html += '  <div class="vfx-head" id="vfx-drag-handle">';
    html += '    <div><div class="vfx-title">Voice FX</div><div class="vfx-sub">Mic DSP · Opus 510 kbps · 48 kHz stereo</div></div>';
    html += '    <button class="vfx-close" id="vfx-close">×</button>';
    html += '  </div>';
    html += '  <div class="vfx-tabs">';
    html += '    <button class="vfx-tab" data-vfx-tab="loud">LOUD</button>';
    html += '    <button class="vfx-tab" data-vfx-tab="1v1">1V1 / TEST</button>';
    html += '    <button class="vfx-tab" data-vfx-tab="media">MEDIA &amp; BG</button>';
    html += '  </div>';
    html += '  <div class="vfx-body">';

    // TAB 1: LOUD (Minimal OP Pure Loud)
    html += '    <div data-vfx-pane="loud">';
    html += '      <div class="vfx-card">';
    html += '        <div class="vfx-meter-row"><span>PRE rms</span><span id="vfx-pre-txt">0% (-99.0 dBFS)</span></div>';
    html += '        <div class="vfx-meter-bg"><div class="vfx-meter-fill" id="vfx-pre-bar"></div></div>';
    html += '        <div class="vfx-meter-row"><span>POST rms</span><span id="vfx-post-txt">0% (-99.0 dBFS)</span></div>';
    html += '        <div class="vfx-meter-bg"><div class="vfx-meter-fill" id="vfx-post-bar"></div></div>';
    html += '        <div class="vfx-meter-row"><span>OUT peak</span><span id="vfx-out-txt">0% (-60.0 dB)</span></div>';
    html += '        <div class="vfx-meter-bg"><div class="vfx-meter-fill" id="vfx-out-bar"></div></div>';
    html += '        <div class="vfx-sec-d" id="vfx-mon-status">Preview: OFF · Media Vol: 100%</div>';
    html += '      </div>';
    html += '      <div class="vfx-card" style="margin-top:8px">';
    html += '        <div class="vfx-sec-t">4 LOUD CATEGORIES (1-TAP)</div>';
    html += '        <div class="vfx-sec-d">Zero-echo crystal clear loudness + Reverb options.</div>';
    html += '        <div class="vfx-row"><button class="vfx-btn vfx-purple" id="vfx-arm-judge">1. 1V1 CATEGORY</button><button class="vfx-btn vfx-purple" id="vfx-crusher">2. LOUD TEST</button></div>';
    html += '        <div class="vfx-row"><button class="vfx-btn vfx-pink" id="vfx-drown">3. DEATH 3600%</button><button class="vfx-btn vfx-pink" id="vfx-ultra">4. ULTRA LOUD</button></div>';
    html += '        <div class="vfx-row"><button class="vfx-btn" id="vfx-clean-voice">CLEAN TALK</button><button class="vfx-btn" data-vfx-tog="reverbRoom">REVERB ROOM</button><button class="vfx-btn" data-vfx-tog="reverb">REVERB ARENA</button></div>';
    html += '        <button class="vfx-btn vfx-purple" id="vfx-open-packs">OPEN MY SAVED SETS</button>';
    html += '        <button class="vfx-btn" id="vfx-open-rack">FINE-TUNE GAIN / EQ</button>';
    html += '      </div>';
    html += '    </div>';

    // TAB 2: 1V1 / LOUD TEST
    html += '    <div data-vfx-pane="1v1" style="display:none">';
    html += '      <div class="vfx-card">';
    html += '        <div class="vfx-sec-t">1V1 &amp; LOUD TEST CONTROLS</div>';
    html += '        <div class="vfx-sec-d">Test your mic live or tune stereo pan &amp; clarity for 1v1s.</div>';
    html += '        <button class="vfx-btn vfx-purple" id="vfx-test-mic">🎙 LIVE MIC PREVIEW (TEST VOICE)</button>';
    html += '        <div class="vfx-sl-row"><span>STEREO PAN (L / R)</span><span id="vfx-pan-out">CENTER</span></div>';
    html += '        <input id="vfx-pan" type="range" min="-1" max="1" step="0.05" value="0">';
    html += '        <div class="vfx-grid">';
    html += '          <button class="vfx-btn" id="vfx-pan-center">CENTER PAN</button>';
    html += '          <button class="vfx-btn" data-vfx-tog="autoPan">AUTO-PAN L/R</button>';
    html += '          <button class="vfx-btn" data-vfx-tog="wider">STEREO WIDER</button>';
    html += '          <button class="vfx-btn" data-vfx-tog="bassPunch">BASS PUNCH</button>';
    html += '          <button class="vfx-btn" data-vfx-tog="deEsser">DE-ESSER</button>';
    html += '          <button class="vfx-btn" data-vfx-tog="limiter">ANTI-CLIP</button>';
    html += '        </div>';
    html += '      </div>';
    html += '    </div>';

    // TAB 3: MEDIA-TO-VC & LOOPING BACKGROUND VIDEO
    html += '    <div data-vfx-pane="media" style="display:none">';
    html += '      <div class="vfx-card">';
    html += '        <div class="vfx-sec-t">🎵 UPLOAD MP3 / VIDEO TO VC</div>';
    html += '        <div class="vfx-sec-d" id="vfx-media-name">No file loaded. Upload MP3/WAV/MP4/WebM to play in VC!</div>';
    html += '        <label class="vfx-file-btn">📂 CHOOSE MP3 / VIDEO FILE<input id="vfx-media-file" type="file" accept="audio/*,video/*" style="display:none"></label>';
    html += '        <div class="vfx-row">';
    html += '          <button class="vfx-btn vfx-purple" id="vfx-media-play">▶ PLAY IN VC</button>';
    html += '          <button class="vfx-btn" id="vfx-media-stop">■ STOP</button>';
    html += '        </div>';
    html += '        <div class="vfx-grid">';
    html += '          <button class="vfx-btn" data-vfx-tog="mediaSolo">SOLO FILE (MUTE MIC)</button>';
    html += '          <button class="vfx-btn" data-vfx-tog="mediaLoop">LOOP MEDIA</button>';
    html += '        </div>';
    html += '        <div class="vfx-sl-row"><span>MEDIA VC VOLUME</span><span id="vfx-mvol-out">100%</span></div>';
    html += '        <input id="vfx-mvol" type="range" min="0" max="3" step="0.1" value="1">';
    html += '      </div>';

    html += '      <div class="vfx-card" style="margin-top:8px">';
    html += '        <div class="vfx-sec-t">🎬 LOOPING BACKGROUND VIDEO</div>';
    html += '        <div class="vfx-sec-d">Default Vecna Plasma or upload your own MP4/WebM loop!</div>';
    html += '        <div class="vfx-row">';
    html += '          <button class="vfx-btn" data-vfx-tog="bgVideoOn" id="vfx-bg-tog">BG VIDEO: OFF</button>';
    html += '          <button class="vfx-btn" id="vfx-bg-clear">RESET DEFAULT</button>';
    html += '        </div>';
    html += '        <label class="vfx-file-btn">🎥 UPLOAD CUSTOM BG VIDEO<input id="vfx-bg-file" type="file" accept="video/*" style="display:none"></label>';
    html += '        <div class="vfx-sl-row"><span>VIDEO OPACITY</span><span id="vfx-bgdim-out">35%</span></div>';
    html += '        <input id="vfx-bgdim" type="range" min="0.12" max="0.75" step="0.03" value="0.35">';
    html += '        <button class="vfx-btn" data-vfx-tog="lowEndMode">LOW-END SMOOTH MODE</button>';
    html += '      </div>';

    html += '      <div class="vfx-card" style="margin-top:8px">';
    html += '        <div class="vfx-sec-t">🛠 STUDIO TOOLS (100% WORKING)</div>';
    html += '        <div class="vfx-grid">';
    html += '          <button class="vfx-btn" data-vfx-tog="antiEcho">ANTI-ECHO (AEC)</button>';
    html += '          <button class="vfx-btn" data-vfx-tog="reverbRoom">REVERB ROOM</button>';
    html += '          <button class="vfx-btn" data-vfx-tog="reverb">REVERB ARENA</button>';
    html += '          <button class="vfx-btn" data-vfx-tog="quickHaas">QUICK HAAS 18MS</button>';
    html += '          <button class="vfx-btn" data-vfx-tog="pitchProof">PITCHPROOF</button>';
    html += '          <button class="vfx-btn" data-vfx-tog="studioAir">STUDIO AIR</button>';
    html += '          <button class="vfx-btn" data-vfx-tog="subBass">SUB-BASS 808</button>';
    html += '          <button class="vfx-btn" data-vfx-tog="noiseGate">NOISE GATE</button>';
    html += '        </div>';
    html += '      </div>';
    html += '    </div>';

    html += '  </div>';
    html += '</section>';

    root.innerHTML = html;
    (document.body || document.documentElement).appendChild(root);
    fxPanelEl = document.getElementById('vecna-fx-panel');

    var fxFab = document.getElementById('vecna-fx-fab');
    var fxHandle = document.getElementById('vfx-drag-handle');
    makeDraggable(fxPanelEl, fxHandle, { ignoreButtons: true, w: 348, h: 560, xKey: 'fxPosX', yKey: 'fxPosY' });
    makeDraggable(fxFab, fxFab, {
      ignoreButtons: false,
      w: 50,
      h: 50,
      xKey: 'fxFabX',
      yKey: 'fxFabY',
      onClick: function () {
        settings.fxOpen = !settings.fxOpen;
        saveSettings();
        updateFxPanel();
        if (settings.fxOpen) applyFxPanelPosition();
      }
    });

    document.getElementById('vfx-close').addEventListener('click', function () {
      settings.fxOpen = false;
      saveSettings();
      updateFxPanel();
    });

    var tabs = root.querySelectorAll('[data-vfx-tab]');
    for (var ti = 0; ti < tabs.length; ti++) {
      tabs[ti].addEventListener('click', function (ev) {
        settings.fxTab = ev.currentTarget.getAttribute('data-vfx-tab');
        saveSettings();
        updateFxPanel();
      });
    }

    var togs = root.querySelectorAll('[data-vfx-tog]');
    for (var gi = 0; gi < togs.length; gi++) {
      togs[gi].addEventListener('click', function (ev) {
        var k = ev.currentTarget.getAttribute('data-vfx-tog');
        settings[k] = !settings[k];
        if (k === 'mediaLoop') {
          var mel = ensureVcMediaElement();
          if (mel) mel.loop = !!settings.mediaLoop;
        }
        saveSettings();
        applyAudioSettings();
        applyBgVideoState();
        updatePanel();
        updateFxPanel();
      });
    }

    var sfxs = root.querySelectorAll('[data-vfx-sfx]');
    for (var si = 0; si < sfxs.length; si++) {
      sfxs[si].addEventListener('click', function (ev) {
        playSoundboard(ev.currentTarget.getAttribute('data-vfx-sfx'));
      });
    }

    function applyJudgePreset(mode) {
      if (settings.activeLoudCat === mode) {
        settings.activeLoudCat = null;
        settings.loudTest = false;
        settings.deathMode = false;
        settings.ultraLoud = false;
        settings.godmode = false;
        settings.vecnaOg = false;
        settings.talky = false;
        settings.subBass = false;
        settings.mic = 1.0;
        settings.makeup = 1.0;
        settings.clarity = 0.0;
        settings.bass = 0;
        saveSettings();
        applyAudioSettings();
        updatePanel();
        updateFxPanel();
        return;
      }
      settings.activeLoudCat = mode;
      settings.loudTest = (mode === 'crusher');
      settings.deathMode = (mode === 'drown');
      settings.ultraLoud = (mode === 'ultra');
      settings.talky = false;
      settings.limiter = true;
      settings.antiEcho = true;
      if (mode === 'clean') {
        settings.godmode = false; settings.vecnaOg = false; settings.talky = true;
        settings.mic = 2.5; settings.makeup = 1.5; settings.clarity = 6.5; settings.bass = 2;
      } else if (mode === 'judge') {
        settings.godmode = true; settings.vecnaOg = true; settings.clarityEq = true; settings.deEsser = true;
        settings.mic = IS_MOBILE ? 20.0 : 16.0; settings.makeup = 4.0; settings.clarity = 9.0; settings.bass = 5;
      } else if (mode === 'crusher') {
        settings.godmode = true; settings.vecnaOg = true; settings.clarityEq = true; settings.reverbRoom = false;
        settings.mic = IS_MOBILE ? 26.0 : 22.0; settings.makeup = 4.8; settings.clarity = 9.5; settings.bass = 6;
      } else if (mode === 'drown') {
        settings.godmode = true; settings.vecnaOg = true; settings.subBass = true; settings.bassPunch = true;
        settings.mic = 36.0; settings.makeup = 6.0; settings.clarity = 10.0; settings.bass = 12;
      } else if (mode === 'ultra') {
        settings.godmode = true; settings.vecnaOg = true; settings.clarityEq = true; settings.deEsser = true;
        settings.mic = 36.0; settings.makeup = 6.0; settings.clarity = 11.0; settings.bass = 8;
      }
      saveSettings();
      applyAudioSettings();
      updatePanel();
      updateFxPanel();
    }

    document.getElementById('vfx-clean-voice').addEventListener('click', function () { applyJudgePreset('clean'); });
    document.getElementById('vfx-arm-judge').addEventListener('click', function () { applyJudgePreset('judge'); });
    document.getElementById('vfx-drown').addEventListener('click', function () { applyJudgePreset('drown'); });
    document.getElementById('vfx-crusher').addEventListener('click', function () { applyJudgePreset('crusher'); });
    document.getElementById('vfx-ultra').addEventListener('click', function () { applyJudgePreset('ultra'); });
    document.getElementById('vfx-open-packs').addEventListener('click', function () {
      settings.open = true; settings.fxOpen = false; saveSettings(); updatePanel(); updateFxPanel(); applyPanelPosition();
    });
    document.getElementById('vfx-open-rack').addEventListener('click', function () {
      settings.open = true; settings.tuningOpen = true; settings.fxOpen = false; saveSettings(); updatePanel(); updateFxPanel(); applyPanelPosition();
    });

    document.getElementById('vfx-test-mic').addEventListener('click', function () {
      toggleMicPreview();
      updateFxPanel();
    });
    document.getElementById('vfx-pan-center').addEventListener('click', function () {
      settings.autoPan = false; settings.orbital8d = false; settings.pan = 0.0;
      saveSettings(); applyAudioSettings(); updateFxPanel();
    });

    function bindFxSlider(id, key, min, max, cb) {
      var el = document.getElementById(id);
      if (!el) return;
      el.addEventListener('input', function () {
        settings[key] = clamp(el.value, min, max);
        saveSettings();
        if (cb) cb();
        updateFxPanel();
      });
    }
    bindFxSlider('vfx-pan', 'pan', -1, 1, applyAudioSettings);
    bindFxSlider('vfx-mvol', 'mediaVol', 0, 3, applyAudioSettings);
    bindFxSlider('vfx-bgdim', 'bgVideoDim', 0.12, 0.75, applyBgVideoState);

    var mediaInput = document.getElementById('vfx-media-file');
    if (mediaInput) {
      mediaInput.addEventListener('change', function () {
        var f = mediaInput.files && mediaInput.files[0];
        if (!f) return;
        if (__vcMediaUrl) { try { URL.revokeObjectURL(__vcMediaUrl); } catch (e) {} }
        __vcMediaUrl = URL.createObjectURL(f);
        var mel = ensureVcMediaElement();
        if (mel) {
          mel.muted = false;
          mel.volume = 1.0;
          mel.src = __vcMediaUrl;
          mel.loop = !!settings.mediaLoop;
          var ctx = getCtx();
          if (ctx && ctx.state === 'suspended') ctx.resume().catch(function () {});
          mel.play().catch(function () {});
        }
        var lbl = document.getElementById('vfx-media-name');
        if (lbl) lbl.textContent = (window.__vecnaInVoice ? '● IN VC: ' : '● LOADED: ') + f.name;
        updateFxPanel();
      });
    }

    document.getElementById('vfx-media-play').addEventListener('click', function () {
      var mel = ensureVcMediaElement();
      if (!mel || !mel.src) return;
      var ctx = getCtx();
      if (ctx && ctx.state === 'suspended') ctx.resume().catch(function () {});
      if (mel.paused) mel.play().catch(function () {}); else mel.pause();
      updateFxPanel();
    });
    document.getElementById('vfx-media-stop').addEventListener('click', function () {
      var mel = ensureVcMediaElement();
      if (!mel) return;
      mel.pause();
      mel.currentTime = 0;
      applyAudioSettings();
      updateFxPanel();
    });

    var bgInput = document.getElementById('vfx-bg-file');
    if (bgInput) {
      bgInput.addEventListener('change', function () {
        var f = bgInput.files && bgInput.files[0];
        if (!f) return;
        if (__bgBlobUrl) { try { URL.revokeObjectURL(__bgBlobUrl); } catch (e) {} }
        __bgBlobUrl = URL.createObjectURL(f);
        saveBgVideoBlob(f);
        settings.bgVideoOn = true;
        saveSettings();
        applyBgVideoState();
        updateFxPanel();
      });
    }
    document.getElementById('vfx-bg-clear').addEventListener('click', clearBgVideo);

    window.addEventListener('resize', function () {
      applyFxPanelPosition();
      applyFxFabPosition();
    });

    applyFxPanelPosition();
    applyFxFabPosition();
    updateFxPanel();
  }

  function updateFxPanel() {
    if (!fxPanelEl) fxPanelEl = document.getElementById('vecna-fx-panel');
    if (!fxPanelEl) return;
    fxPanelEl.classList.toggle('vfx-open', !!settings.fxOpen);

    var curTab = settings.fxTab || 'loud';
    if (curTab !== 'loud' && curTab !== '1v1' && curTab !== 'media') curTab = 'loud';
    var tabs = fxPanelEl.querySelectorAll('[data-vfx-tab]');
    for (var i = 0; i < tabs.length; i++) {
      tabs[i].classList.toggle('vfx-active', tabs[i].getAttribute('data-vfx-tab') === curTab);
    }
    var panes = fxPanelEl.querySelectorAll('[data-vfx-pane]');
    for (var p = 0; p < panes.length; p++) {
      panes[p].style.display = panes[p].getAttribute('data-vfx-pane') === curTab ? 'block' : 'none';
    }

    var togs = fxPanelEl.querySelectorAll('[data-vfx-tog]');
    for (var g = 0; g < togs.length; g++) {
      var k = togs[g].getAttribute('data-vfx-tog');
      togs[g].classList.toggle('vfx-on', !!settings[k]);
    }
    var bgBtn = document.getElementById('vfx-bg-tog');
    if (bgBtn) bgBtn.textContent = settings.bgVideoOn ? 'BG VIDEO: ON' : 'BG VIDEO: OFF';

    var catMap = {
      'vfx-arm-judge': { mode: 'judge', label: '1. 1V1 CATEGORY' },
      'vfx-crusher': { mode: 'crusher', label: '2. LOUD TEST' },
      'vfx-drown': { mode: 'drown', label: '3. DEATH 3600%' },
      'vfx-ultra': { mode: 'ultra', label: '4. ULTRA LOUD' },
      'vfx-clean-voice': { mode: 'clean', label: 'CLEAN TALK' }
    };
    for (var cid in catMap) {
      var cb = document.getElementById(cid);
      if (!cb) continue;
      var isOn = settings.activeLoudCat === catMap[cid].mode;
      cb.classList.toggle('vfx-on', isOn);
      cb.textContent = catMap[cid].label + (isOn ? ' · ON' : ' · OFF');
    }

    var mel = document.getElementById('vecna-vc-media');
    var playBtn = document.getElementById('vfx-media-play');
    if (playBtn) playBtn.textContent = (mel && !mel.paused) ? '⏸ PAUSE VC' : '▶ PLAY IN VC';

    var testBtn = document.getElementById('vfx-test-mic');
    if (testBtn) {
      var prev = !!window.__vecnaPreviewActive;
      testBtn.classList.toggle('vfx-on', prev);
      testBtn.textContent = prev ? '🎙 LIVE MIC PREVIEW: ON' : '🎙 LIVE MIC PREVIEW (TEST VOICE)';
    }
    var monTxt = document.getElementById('vfx-mon-status');
    if (monTxt) {
      var monOn = !!window.__vecnaPreviewActive;
      monTxt.textContent = 'Preview: ' + (monOn ? 'ON' : 'OFF') + ' · Media Vol: ' + pct(settings.mediaVol);
    }

    var panOut = document.getElementById('vfx-pan-out');
    if (panOut) {
      var pv = Math.round(Number(settings.pan || 0) * 100);
      panOut.textContent = pv === 0 ? 'CENTER' : (pv < 0 ? Math.abs(pv) + '% L' : pv + '% R');
    }
    var pspdOut = document.getElementById('vfx-panspd-out');
    if (pspdOut) pspdOut.textContent = Number(settings.autoPanSpeed || 1.2).toFixed(1) + 'x';
    var mvolOut = document.getElementById('vfx-mvol-out');
    if (mvolOut) mvolOut.textContent = pct(settings.mediaVol);
    var bgdimOut = document.getElementById('vfx-bgdim-out');
    if (bgdimOut) bgdimOut.textContent = pct(settings.bgVideoDim);
  }

  function bootAllUi() {
    var p = (location.pathname || '').toLowerCase();
    if (p.indexOf('/login') === 0 || p.indexOf('/register') === 0) {
      setOverlaysHiddenForLogin(true);
      return;
    }
    setOverlaysHiddenForLogin(false);
    initBgVideo();
    buildPanel();
    updatePanel();
    buildFxPanel();
    updateFxPanel();
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', bootAllUi, { once: true });
  } else {
    bootAllUi();
  }

  setTimeout(function () {
    bootAllUi();
    applyAudioSettings();
  }, 1200);
})();
''';

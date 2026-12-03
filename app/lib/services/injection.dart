import 'dart:convert';

/// Builds the JavaScript that runs at document-start inside Discord's web app.
///
/// It does three things:
/// 1. Injects the user token into Discord's localStorage before Discord's JS
///    boots, so the real web client authenticates with it.
/// 2. Hooks getUserMedia and routes the microphone through a WebAudio graph
///    (gain + compressor + limiter) so the "Loud" panel actually changes the
///    audio that Discord sends to the voice channel.
/// 3. Injects a floating Vecna Loud panel / button into Discord's UI.
String buildDiscordInjection(String token) {
  final tokenB64 = base64Encode(utf8.encode(token));
  return _script.replaceFirst('__TOKEN_B64__', tokenB64);
}

const String _script = r'''
(function () {
  'use strict';

  var TOKEN_B64 = '__TOKEN_B64__';
  var TOKEN = '';
  try { TOKEN = atob(TOKEN_B64); } catch (e) { TOKEN = ''; }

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

  // Discord's login page -> app. Retry at most twice to avoid a redirect loop
  // when the token itself is invalid/expired.
  try {
    if (location.pathname.indexOf('/channels') === 0) {
      sessionStorage.removeItem('vecna_login_attempts');
      sessionStorage.removeItem('vecna_logout_requested');
    } else if (TOKEN && location.pathname === '/login') {
      var requested = false;
      try { requested = sessionStorage.getItem('vecna_logout_requested') === '1'; } catch (e2) {}
      if (requested) {
        safeLogout();
      } else {
        var attempts = parseInt(sessionStorage.getItem('vecna_login_attempts') || '0', 10);
        if (attempts < 2) {
          sessionStorage.setItem('vecna_login_attempts', String(attempts + 1));
          setTimeout(function () { location.replace('/channels/@me'); }, 450);
        }
      }
    }
  } catch (e) {}

  // ---------------------------------------------------------------------
  // 1b. LOGOUT ISOLATION
  // Discord's own "Log Out" button calls /api/.../auth/logout. That would
  // revoke the real user session on the official Discord app/browser too.
  // Block that request and route it to VecnaCord's safe local logout so only
  // this app's token/session is cleared.
  // ---------------------------------------------------------------------
  function isLogoutUrl(url) {
    return /\/auth\/logout\b/i.test(String(url || ''));
  }

  function safeLogout() {
    try { sessionStorage.setItem('vecna_logout_requested', '1'); } catch (e) {}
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

  // Safety net: if Discord's Log Out is client-only (no /auth/logout call),
  // catch the click before React handles it and do the local-only logout.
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
  // 2. AUDIO ENGINE
  // ---------------------------------------------------------------------
  var SETTINGS_KEY = 'vecna_loud_settings';
  var DEFAULTS = {
    mic: 2.5,        // mic boost multiplier (0.5 .. 4.0)
    bass: 0,         // low-shelf dB (-6 .. 12)
    out: 1.0,        // remote voice boost multiplier (1.0 .. 4.0)
    compressor: true,
    monitor: false,
    open: false
  };

  function clamp(n, min, max) { return Math.max(min, Math.min(max, Number(n) || 0)); }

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
    hp: null,
    bass: null,
    gain: null,
    comp: null,
    limiter: null,
    dest: null,
    monitorGain: null,
    stream: null
  };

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

  function applyAudioSettings() {
    var ctx = audio.ctx;
    if (!ctx) return;
    var now = ctx.currentTime;
    var mic = clamp(settings.mic, 0.5, 4);
    var bass = clamp(settings.bass, -6, 12);
    var out = clamp(settings.out, 1, 4);

    if (audio.gain) audio.gain.gain.setTargetAtTime(mic, now, 0.02);
    if (audio.bass) audio.bass.gain.setTargetAtTime(bass, now, 0.02);
    if (audio.comp) {
      audio.comp.threshold.setTargetAtTime(settings.compressor ? -26 : 0, now, 0.02);
      audio.comp.ratio.setTargetAtTime(settings.compressor ? 8 : 1, now, 0.02);
      audio.comp.knee.setTargetAtTime(settings.compressor ? 18 : 0, now, 0.02);
    }
    if (audio.limiter) {
      audio.limiter.threshold.setTargetAtTime(-1.5, now, 0.02);
      audio.limiter.ratio.setTargetAtTime(20, now, 0.02);
    }
    if (audio.monitorGain) {
      audio.monitorGain.gain.setTargetAtTime(settings.monitor ? 0.65 : 0, now, 0.05);
    }

    // Remote voice elements (best effort). Discord may use <audio> or WebAudio.
    var els = document.querySelectorAll('audio');
    for (var i = 0; i < els.length; i++) {
      hookRemoteAudio(els[i], out);
    }
  }

  function disconnectGraph() {
    var nodes = [audio.src, audio.hp, audio.bass, audio.gain, audio.comp, audio.limiter, audio.dest, audio.monitorGain];
    for (var i = 0; i < nodes.length; i++) {
      try { if (nodes[i]) nodes[i].disconnect(); } catch (e) {}
    }
    audio.src = audio.hp = audio.bass = audio.gain = audio.comp = audio.limiter = audio.dest = audio.monitorGain = null;
  }

  function buildMicGraph(stream) {
    var ctx = getCtx();
    if (!ctx) return stream;

    disconnectGraph();

    var src = ctx.createMediaStreamSource(stream);

    var hp = ctx.createBiquadFilter();
    hp.type = 'highpass';
    hp.frequency.value = 75;

    var bass = ctx.createBiquadFilter();
    bass.type = 'lowshelf';
    bass.frequency.value = 180;

    var gain = ctx.createGain();
    gain.gain.value = clamp(settings.mic, 0.5, 4);

    var comp = ctx.createDynamicsCompressor();
    comp.threshold.value = settings.compressor ? -26 : 0;
    comp.knee.value = settings.compressor ? 18 : 0;
    comp.ratio.value = settings.compressor ? 8 : 1;
    comp.attack.value = 0.003;
    comp.release.value = 0.25;

    // Safety limiter so 400% boost does not hard-clip.
    var limiter = ctx.createDynamicsCompressor();
    limiter.threshold.value = -1.5;
    limiter.knee.value = 0;
    limiter.ratio.value = 20;
    limiter.attack.value = 0.001;
    limiter.release.value = 0.1;

    var dest = ctx.createMediaStreamDestination();

    // Optional local monitoring. Headphones only.
    var monitorGain = ctx.createGain();
    monitorGain.gain.value = settings.monitor ? 0.65 : 0;
    limiter.connect(monitorGain);
    monitorGain.connect(ctx.destination);

    src.connect(hp);
    hp.connect(bass);
    bass.connect(gain);
    gain.connect(comp);
    comp.connect(limiter);
    limiter.connect(dest);

    audio.src = src;
    audio.hp = hp;
    audio.bass = bass;
    audio.gain = gain;
    audio.comp = comp;
    audio.limiter = limiter;
    audio.dest = dest;
    audio.monitorGain = monitorGain;
    audio.stream = stream;

    applyAudioSettings();
    return dest.stream;
  }

  // Hook remote voice <audio> elements with a WebAudio gain node so the
  // "Voice" slider can boost incoming audio above 100%.
  function hookRemoteAudio(el, out) {
    if (!el || el.__vecnaAudioHooked) return;

    // Only hook real voice streams. Hooking a normal cross-origin <audio>
    // (notification sounds, music) through WebAudio can silence it.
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
      // Fallback: standard volume (max 100%).
      try { el.volume = Math.min(1, out); } catch (e2) {}
      el.__vecnaAudioHooked = 'fallback';
    }
  }

  function updateRemoteGains() {
    var out = clamp(settings.out, 1, 4);
    var els = document.querySelectorAll('audio');
    for (var i = 0; i < els.length; i++) {
      var el = els[i];
      if (el.__vecnaAudioGain) {
        try { el.__vecnaAudioGain.gain.setTargetAtTime(out, getCtx().currentTime, 0.03); } catch (e) {}
      } else if (el.__vecnaAudioHooked) {
        try { el.volume = Math.min(1, out); } catch (e) {}
      } else {
        hookRemoteAudio(el, out);
      }
    }
  }

  var origGetUserMedia = null;
  if (navigator.mediaDevices && navigator.mediaDevices.getUserMedia) {
    origGetUserMedia = navigator.mediaDevices.getUserMedia.bind(navigator.mediaDevices);
    navigator.mediaDevices.getUserMedia = function (constraints) {
      return origGetUserMedia(constraints).then(function (stream) {
        var wantsAudio = !!(constraints && constraints.audio);
        if (!wantsAudio) return stream;
        try {
          var processed = buildMicGraph(stream);
          var outTracks = processed.getAudioTracks().concat(stream.getVideoTracks());
          var output = new MediaStream(outTracks);
          window.__vecnaInVoice = true;

          stream.getAudioTracks().forEach(function (track) {
            track.addEventListener('ended', function () {
              window.__vecnaInVoice = false;
              updatePanel();
            });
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
    updateRemoteGains();
    if (window.__vecnaInVoice && !document.getElementById('vecna-loud-root')) {
      buildPanel();
    }
  }, 2000);

  // ---------------------------------------------------------------------
  // 3. LOUD PANEL UI
  // ---------------------------------------------------------------------
  var panelEl = null;

  function pct(v) { return Math.round((Number(v) || 0) * 100) + '%'; }

  function buildPanel() {
    if (document.getElementById('vecna-loud-root')) return;
    if (!document.documentElement) return;

    var root = document.createElement('div');
    root.id = 'vecna-loud-root';

    var css = '';
    css += '#vecna-loud-root, #vecna-loud-root * { box-sizing: border-box; }';
    css += '#vecna-loud-fab { position: fixed; right: 18px; bottom: 86px; z-index: 2147483646; width: 52px; height: 52px; border: 0; border-radius: 50%; background: #5865F2; color: #fff; font-size: 22px; cursor: pointer; box-shadow: 0 8px 24px rgba(0,0,0,.45); display: flex; align-items: center; justify-content: center; }';
    css += '#vecna-loud-fab:hover { background: #4752C4; }';
    css += '#vecna-loud-panel { position: fixed; right: 18px; bottom: 148px; z-index: 2147483647; width: 310px; max-width: calc(100vw - 24px); padding: 14px; border-radius: 14px; background: #1e1f22; color: #f2f3f5; font-family: "gg sans", "Segoe UI", Roboto, Arial, sans-serif; box-shadow: 0 16px 48px rgba(0,0,0,.6); border: 1px solid #3a3d44; display: none; }';
    css += '#vecna-loud-panel.vecna-open { display: block; }';
    css += '#vecna-loud-panel h3 { margin: 0; font-size: 15px; font-weight: 800; letter-spacing: .2px; display: flex; align-items: center; gap: 8px; }';
    css += '#vecna-loud-panel .vecna-head { display: flex; align-items: center; justify-content: space-between; margin-bottom: 10px; }';
    css += '#vecna-loud-close { border: 0; background: transparent; color: #b5bac1; font-size: 22px; line-height: 1; cursor: pointer; padding: 0 4px; }';
    css += '#vecna-loud-status { font-size: 11.5px; color: #b5bac1; background: #2b2d31; border: 1px solid #3a3d44; border-radius: 8px; padding: 7px 9px; margin-bottom: 12px; }';
    css += '#vecna-loud-status.vecna-active { color: #3ddc84; border-color: #1f6f43; }';
    css += '#vecna-loud-panel label.vecna-row { display: flex; justify-content: space-between; align-items: center; font-size: 12px; color: #dbdee1; margin: 10px 0 5px; font-weight: 600; }';
    css += '#vecna-loud-panel label.vecna-row output { color: #a9b0fa; font-weight: 700; }';
    css += '#vecna-loud-panel input[type=range] { width: 100%; accent-color: #5865F2; height: 18px; cursor: pointer; }';
    css += '#vecna-loud-panel .vecna-checks { display: flex; gap: 14px; margin: 10px 0 4px; flex-wrap: wrap; }';
    css += '#vecna-loud-panel .vecna-checks label { font-size: 12px; color: #dbdee1; display: flex; gap: 6px; align-items: center; cursor: pointer; }';
    css += '#vecna-loud-panel .vecna-presets { display: flex; gap: 8px; margin: 12px 0 8px; }';
    css += '#vecna-loud-panel .vecna-presets button { flex: 1; border: 1px solid #4a4e57; background: #2b2d31; color: #f2f3f5; border-radius: 8px; padding: 7px 0; font-size: 11.5px; font-weight: 700; cursor: pointer; }';
    css += '#vecna-loud-panel .vecna-presets button:hover { background: #3a3d44; }';
    css += '#vecna-loud-panel .vecna-presets button.vecna-on { background: #5865F2; border-color: #5865F2; }';
    css += '#vecna-loud-panel .vecna-footer { display: flex; gap: 8px; margin-top: 10px; }';
    css += '#vecna-loud-panel .vecna-footer button { flex: 1; border: 0; border-radius: 8px; padding: 8px 0; font-size: 11.5px; font-weight: 700; cursor: pointer; }';
    css += '#vecna-loud-reload { background: #3a3d44; color: #f2f3f5; }';
    css += '#vecna-loud-logout { background: #da373c; color: #fff; }';
    css += '#vecna-loud-panel .vecna-hint { margin: 9px 0 0; font-size: 10.5px; color: #7a7f88; line-height: 1.35; }';

    var html = '';
    html += '<style>' + css + '</style>';
    html += '<button id="vecna-loud-fab" title="Vecna Loud panel">🔊</button>';
    html += '<section id="vecna-loud-panel" aria-label="Vecna Loud">';
    html += '  <div class="vecna-head"><h3>🔊 Vecna Loud</h3><button id="vecna-loud-close" title="Close">×</button></div>';
    html += '  <div id="vecna-loud-status">Join a voice channel to activate mic boost.</div>';
    html += '  <label class="vecna-row" for="vecna-mic">Mic boost <output id="vecna-mic-out">250%</output></label>';
    html += '  <input id="vecna-mic" type="range" min="0.5" max="4" step="0.05" value="2.5">';
    html += '  <label class="vecna-row" for="vecna-bass">Bass <output id="vecna-bass-out">0 dB</output></label>';
    html += '  <input id="vecna-bass" type="range" min="-6" max="12" step="1" value="0">';
    html += '  <label class="vecna-row" for="vecna-out">Voice loudness <output id="vecna-out-out">100%</output></label>';
    html += '  <input id="vecna-out" type="range" min="1" max="4" step="0.05" value="1">';
    html += '  <div class="vecna-checks">';
    html += '    <label><input id="vecna-comp" type="checkbox" checked> Compressor</label>';
    html += '    <label><input id="vecna-monitor" type="checkbox"> Monitor mic</label>';
    html += '  </div>';
    html += '  <div class="vecna-presets">';
    html += '    <button data-vecna-preset="normal">Normal</button>';
    html += '    <button data-vecna-preset="loud" class="vecna-on">Loud</button>';
    html += '    <button data-vecna-preset="max">Max</button>';
    html += '  </div>';
    html += '  <div class="vecna-footer"><button id="vecna-loud-reload">Reload</button><button id="vecna-loud-logout">Logout</button></div>';
    html += '  <p class="vecna-hint">Mic processing starts when you join a voice channel. Monitor mic only with headphones.</p>';
    html += '</section>';

    root.innerHTML = html;
    (document.body || document.documentElement).appendChild(root);
    panelEl = document.getElementById('vecna-loud-panel');

    var fab = document.getElementById('vecna-loud-fab');
    var close = document.getElementById('vecna-loud-close');
    var mic = document.getElementById('vecna-mic');
    var bass = document.getElementById('vecna-bass');
    var out = document.getElementById('vecna-out');
    var comp = document.getElementById('vecna-comp');
    var monitor = document.getElementById('vecna-monitor');

    function setOpen(open) {
      settings.open = !!open;
      saveSettings();
      updatePanel();
    }

    fab.addEventListener('click', function () { setOpen(!settings.open); });
    close.addEventListener('click', function () { setOpen(false); });

    mic.addEventListener('input', function () {
      settings.mic = clamp(mic.value, 0.5, 4);
      saveSettings();
      applyAudioSettings();
      updatePanel();
    });
    bass.addEventListener('input', function () {
      settings.bass = clamp(bass.value, -6, 12);
      saveSettings();
      applyAudioSettings();
      updatePanel();
    });
    out.addEventListener('input', function () {
      settings.out = clamp(out.value, 1, 4);
      saveSettings();
      updateRemoteGains();
      updatePanel();
    });
    comp.addEventListener('change', function () {
      settings.compressor = comp.checked;
      saveSettings();
      applyAudioSettings();
    });
    monitor.addEventListener('change', function () {
      settings.monitor = monitor.checked;
      saveSettings();
      applyAudioSettings();
    });

    var presetButtons = root.querySelectorAll('[data-vecna-preset]');
    for (var i = 0; i < presetButtons.length; i++) {
      presetButtons[i].addEventListener('click', function (ev) {
        var name = ev.currentTarget.getAttribute('data-vecna-preset');
        if (name === 'normal') {
          settings.mic = 1; settings.bass = 0; settings.out = 1; settings.compressor = false;
        } else if (name === 'max') {
          settings.mic = 4; settings.bass = 10; settings.out = 3; settings.compressor = true;
        } else {
          settings.mic = 2.5; settings.bass = 4; settings.out = 1.75; settings.compressor = true;
        }
        saveSettings();
        applyAudioSettings();
        updateRemoteGains();
        updatePanel();
      });
    }

    document.getElementById('vecna-loud-reload').addEventListener('click', function () {
      location.reload();
    });
    document.getElementById('vecna-loud-logout').addEventListener('click', function () {
      try {
        if (window.flutter_inappwebview && window.flutter_inappwebview.callHandler) {
          window.flutter_inappwebview.callHandler('VecnaLogout');
        }
      } catch (e) {}
    });

    updatePanel();
  }

  function updatePanel() {
    if (!panelEl) panelEl = document.getElementById('vecna-loud-panel');
    if (!panelEl) return;

    if (settings.open) panelEl.classList.add('vecna-open');
    else panelEl.classList.remove('vecna-open');

    var status = document.getElementById('vecna-loud-status');
    if (status) {
      if (window.__vecnaInVoice) {
        status.textContent = 'Mic boost active — live in voice.';
        status.classList.add('vecna-active');
      } else if (TOKEN && location.pathname === '/login') {
        status.textContent = 'Token login failed. Tap Logout and try a fresh token.';
        status.classList.remove('vecna-active');
      } else {
        status.textContent = 'Join a voice channel to activate mic boost.';
        status.classList.remove('vecna-active');
      }
    }

    var mic = document.getElementById('vecna-mic');
    var bass = document.getElementById('vecna-bass');
    var out = document.getElementById('vecna-out');
    var comp = document.getElementById('vecna-comp');
    var monitor = document.getElementById('vecna-monitor');

    if (mic) mic.value = settings.mic;
    if (bass) bass.value = settings.bass;
    if (out) out.value = settings.out;
    if (comp) comp.checked = !!settings.compressor;
    if (monitor) monitor.checked = !!settings.monitor;

    var micOut = document.getElementById('vecna-mic-out');
    var bassOut = document.getElementById('vecna-bass-out');
    var outOut = document.getElementById('vecna-out-out');
    if (micOut) micOut.textContent = pct(settings.mic);
    if (bassOut) bassOut.textContent = Math.round(settings.bass) + ' dB';
    if (outOut) outOut.textContent = pct(settings.out);

    var presets = document.querySelectorAll('[data-vecna-preset]');
    for (var i = 0; i < presets.length; i++) {
      var name = presets[i].getAttribute('data-vecna-preset');
      var on = false;
      if (name === 'normal') on = settings.mic <= 1.01 && settings.compressor === false;
      if (name === 'loud') on = Math.abs(settings.mic - 2.5) < 0.01 && settings.compressor === true;
      if (name === 'max') on = settings.mic >= 3.99;
      presets[i].classList.toggle('vecna-on', on);
    }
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

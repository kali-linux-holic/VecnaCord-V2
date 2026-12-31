import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'discord_helpers.dart';

/// Shared singleton Chromium WebView bridge on Android.
///
/// Pre-warms a lightweight `HeadlessInAppWebView` at `https://discord.com/robots.txt`
/// after Flutter's Activity/view is mounted so both REST (`fetch`) and Gateway
/// (`WebSocket`) calls execute inside real Android Chromium with matching TLS
/// fingerprint, HTTP/2, User-Agent, and cookies.
class AndroidDiscordBridge {
  AndroidDiscordBridge._();

  static final AndroidDiscordBridge instance = AndroidDiscordBridge._();

  HeadlessInAppWebView? _headless;
  InAppWebViewController? _ctrl;
  Completer<bool>? _readyCompleter;
  bool _ready = false;
  DateTime? _lastFailureAt;
  String lastDiagnostic = 'idle';

  final StreamController<Map<String, dynamic>> _gwEvents =
      StreamController<Map<String, dynamic>>.broadcast();

  Stream<Map<String, dynamic>> get gatewayEvents => _gwEvents.stream;
  bool get isReady => _ready && _ctrl != null;

  /// Starts warming up the Chromium bridge in the background on Android.
  Future<void> warmUp() async {
    if (!Platform.isAndroid) return;
    await ensureReady();
  }

  Future<bool> ensureReady({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    if (!Platform.isAndroid) return false;
    if (_ready && _ctrl != null) return true;

    // If a previous attempt failed, reset cleanly so callers can retry.
    if (_lastFailureAt != null &&
        DateTime.now().difference(_lastFailureAt!) >
            const Duration(seconds: 1)) {
      _resetHeadless();
    }

    Completer<bool> completer;
    if (_readyCompleter == null) {
      completer = Completer<bool>();
      _readyCompleter = completer;
      lastDiagnostic = 'starting';
      unawaited(_startHeadless(completer));
    } else {
      completer = _readyCompleter!;
    }

    try {
      final ok = await completer.future.timeout(timeout, onTimeout: () {
        lastDiagnostic = 'timeout';
        return _ready && _ctrl != null;
      });
      if (!ok && !_ready) {
        _resetHeadless();
      }
      return ok;
    } catch (e) {
      lastDiagnostic = 'err:$e';
      if (!_ready) _resetHeadless();
      return false;
    }
  }

  void _resetHeadless() {
    try {
      _headless?.dispose();
    } catch (_) {}
    _headless = null;
    _ctrl = null;
    _ready = false;
    _readyCompleter = null;
    _lastFailureAt = null;
  }

  Future<void> _startHeadless(Completer<bool> completer) async {
    try {
      final hv = HeadlessInAppWebView(
        initialUrlRequest:
            URLRequest(url: WebUri('https://discord.com/robots.txt')),
        initialSettings: InAppWebViewSettings(
          javaScriptEnabled: true,
          domStorageEnabled: true,
          databaseEnabled: true,
          thirdPartyCookiesEnabled: true,
          sharedCookiesEnabled: true,
          userAgent: kAndroidChromeUserAgent,
        ),
        onWebViewCreated: (controller) {
          _ctrl = controller;
          controller.addJavaScriptHandler(
            handlerName: 'VecnaGwEvent',
            callback: (args) async {
              if (args.isEmpty) return null;
              try {
                final decoded = jsonDecode(args.first.toString());
                if (decoded is Map && !_gwEvents.isClosed) {
                  _gwEvents.add(Map<String, dynamic>.from(decoded));
                }
              } catch (_) {}
              return null;
            },
          );
        },
        onLoadStop: (controller, url) async {
          _ctrl = controller;
          try {
            // Confirm JS bridge & origin are live before marking ready.
            final check = await controller
                .evaluateJavascript(
                  source:
                      'window.location && window.location.origin === "https://discord.com" && !!window.flutter_inappwebview',
                )
                .timeout(const Duration(seconds: 3));
            if (check == true || check.toString() == 'true') {
              _ready = true;
              _lastFailureAt = null;
              lastDiagnostic = 'ready';
              if (!completer.isCompleted) completer.complete(true);
              return;
            }
          } catch (e) {
            lastDiagnostic = 'bridge-check:$e';
          }
          // Even if check returned false/string, allow usage if origin loaded.
          if ((url?.host ?? '').contains('discord.com')) {
            _ready = true;
            _lastFailureAt = null;
            lastDiagnostic = 'ready-url';
            if (!completer.isCompleted) completer.complete(true);
          } else {
            _lastFailureAt = DateTime.now();
            _ready = false;
            lastDiagnostic = 'bad-host:${url?.host}';
            if (!completer.isCompleted) completer.complete(false);
          }
        },
        onReceivedError: (controller, request, error) {
          if (request.isForMainFrame ?? false) {
            _lastFailureAt = DateTime.now();
            _ready = false;
            lastDiagnostic = 'load-err:${error.description}';
            if (!completer.isCompleted) completer.complete(false);
          }
        },
      );
      _headless = hv;
      await hv.run();
    } catch (e) {
      debugPrint('[AndroidDiscordBridge] start failed: $e');
      _lastFailureAt = DateTime.now();
      _ready = false;
      lastDiagnostic = 'run-err:$e';
      if (!completer.isCompleted) completer.complete(false);
    }
  }

  /// Executes a Discord `/api/v9` request inside Chromium `fetch()`.
  Future<Map<String, dynamic>?> fetchJson({
    required String token,
    required String method,
    required String path,
    required int buildNumber,
    String bodyJson = '',
    Duration timeout = const Duration(seconds: 20),
  }) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      final ok = await ensureReady();
      final ctrl = _ctrl;
      if (!ok || ctrl == null) {
        _resetHeadless();
        continue;
      }

      try {
        final result = await ctrl
            .callAsyncJavaScript(
              functionBody: r'''
                const ua = navigator.userAgent || '';
                const cm = ua.match(/Chrome\/([\d.]+)/i);
                const bVer = (cm && cm[1]) ? cm[1] : '135.0.0.0';
                const spObj = {
                  os: 'Android',
                  browser: 'Chrome',
                  device: '',
                  system_locale: navigator.language || 'en-US',
                  browser_user_agent: ua,
                  browser_version: bVer,
                  os_version: '13',
                  referrer: '',
                  referring_domain: '',
                  referrer_current: '',
                  referring_domain_current: '',
                  release_channel: 'stable',
                  client_build_number: buildNum
                };
                const sp = btoa(unescape(encodeURIComponent(JSON.stringify(spObj))));
                const hdrs = {
                  'Authorization': tok,
                  'X-Super-Properties': sp,
                  'X-Discord-Locale': navigator.language || 'en-US',
                  'X-Discord-Timezone': (Intl.DateTimeFormat().resolvedOptions().timeZone || 'UTC'),
                  'Accept': '*/*'
                };
                if (bodyStr) hdrs['Content-Type'] = 'application/json';
                const res = await fetch('https://discord.com/api/v9' + reqPath, {
                  method: reqMethod,
                  credentials: 'include',
                  headers: hdrs,
                  body: bodyStr || undefined
                });
                const txt = await res.text();
                return { status: res.status, text: txt };
              ''',
              arguments: <String, dynamic>{
                'tok': token,
                'buildNum': buildNumber,
                'reqMethod': method,
                'reqPath': path,
                'bodyStr': bodyJson,
              },
            )
            .timeout(timeout);
        if (result == null || result.error != null || result.value is! Map) {
          lastDiagnostic = 'js-err:${result?.error}';
          _resetHeadless();
          continue;
        }
        final map = Map<String, dynamic>.from(result.value as Map);
        lastDiagnostic = 'chromium:${map['status']}';
        return map;
      } catch (e) {
        lastDiagnostic = 'call-err:$e';
        _resetHeadless();
      }
    }
    return null;
  }

  /// Connects Discord Gateway v9 inside Chromium `WebSocket` so TLS, headers,
  /// and cookies match Discord Web natively.
  Future<bool> connectGateway({
    required String token,
    required int buildNumber,
  }) async {
    final ok = await ensureReady();
    final ctrl = _ctrl;
    if (!ok || ctrl == null) return false;

    try {
      final res = await ctrl
          .callAsyncJavaScript(
            functionBody: r'''
              try {
                if (window.__vecnaGwHb) { clearInterval(window.__vecnaGwHb); window.__vecnaGwHb = null; }
                if (window.__vecnaGwWs) {
                  try { window.__vecnaGwWs.onclose = null; window.__vecnaGwWs.close(); } catch (e) {}
                  window.__vecnaGwWs = null;
                }
              } catch (eClean) {}

              function emit(obj) {
                try {
                  if (window.flutter_inappwebview && typeof window.flutter_inappwebview.callHandler === 'function') {
                    window.flutter_inappwebview.callHandler('VecnaGwEvent', JSON.stringify(obj));
                  }
                } catch (eEmit) {}
              }

              function pruneGuild(g) {
                if (!g || typeof g !== 'object') return g;
                const props = (g.properties && typeof g.properties === 'object') ? g.properties : g;
                const chans = Array.isArray(g.channels) ? g.channels.map(function (c) {
                  return {
                    id: c.id,
                    name: c.name,
                    type: c.type,
                    parent_id: c.parent_id,
                    position: c.position,
                    permission_overwrites: c.permission_overwrites
                  };
                }) : [];
                return {
                  id: g.id,
                  name: props.name || g.name || 'Server',
                  icon: props.icon !== undefined ? props.icon : g.icon,
                  owner_id: props.owner_id,
                  properties: { name: props.name, icon: props.icon, owner_id: props.owner_id },
                  channels: chans
                };
              }

              let lastSeq = null;
              const ws = new WebSocket('wss://gateway.discord.gg/?encoding=json&v=9');
              window.__vecnaGwWs = ws;

              ws.onmessage = function (ev) {
                try {
                  const msg = JSON.parse(ev.data);
                  if (!msg || typeof msg !== 'object') return;
                  if (typeof msg.s === 'number') lastSeq = msg.s;
                  const op = msg.op;
                  const d = msg.d;

                  if (op === 10 && d) {
                    const intervalMs = Math.max(5000, Math.min(60000, Number(d.heartbeat_interval) || 41250));
                    if (window.__vecnaGwHb) clearInterval(window.__vecnaGwHb);
                    window.__vecnaGwHb = setInterval(function () {
                      if (ws.readyState === 1) ws.send(JSON.stringify({ op: 1, d: lastSeq }));
                    }, intervalMs);

                    const ua = navigator.userAgent || '';
                    const cm = ua.match(/Chrome\/([\d.]+)/i);
                    const bVer = (cm && cm[1]) ? cm[1] : '135.0.0.0';
                    ws.send(JSON.stringify({
                      op: 2,
                      d: {
                        token: tok,
                        capabilities: 30717,
                        properties: {
                          os: 'Android',
                          browser: 'Chrome',
                          device: '',
                          system_locale: navigator.language || 'en-US',
                          browser_user_agent: ua,
                          browser_version: bVer,
                          os_version: '13',
                          referrer: '',
                          referring_domain: '',
                          referrer_current: '',
                          referring_domain_current: '',
                          release_channel: 'stable',
                          client_build_number: buildNum,
                          client_event_state: null
                        },
                        presence: { status: 'online', since: 0, activities: [], afk: false },
                        compress: false,
                        client_state: { guild_versions: {} }
                      }
                    }));
                    return;
                  }

                  if (op === 1) {
                    if (ws.readyState === 1) ws.send(JSON.stringify({ op: 1, d: lastSeq }));
                    return;
                  }

                  if (op === 7 || op === 9) {
                    try { ws.close(4000); } catch (e) {}
                    return;
                  }

                  if (op === 0 && d) {
                    const t = msg.t || '';
                    if (t === 'READY') {
                      emit({
                        type: 'event',
                        t: 'READY',
                        d: {
                          user: d.user || null,
                          private_channels: Array.isArray(d.private_channels) ? d.private_channels : [],
                          guilds: Array.isArray(d.guilds) ? d.guilds.map(pruneGuild) : []
                        }
                      });
                    } else if (t === 'GUILD_CREATE') {
                      emit({ type: 'event', t: 'GUILD_CREATE', d: pruneGuild(d) });
                    } else if (t === 'CHANNEL_CREATE' || t === 'CHANNEL_UPDATE' || t === 'CHANNEL_DELETE' || t === 'MESSAGE_CREATE') {
                      emit({ type: 'event', t: t, d: d });
                    }
                  }
                } catch (eMsg) {}
              };

              ws.onerror = function () {
                emit({ type: 'close', code: 1006 });
              };

              ws.onclose = function (ev) {
                if (window.__vecnaGwHb) { clearInterval(window.__vecnaGwHb); window.__vecnaGwHb = null; }
                if (window.__vecnaGwWs === ws) window.__vecnaGwWs = null;
                emit({ type: 'close', code: ev && typeof ev.code === 'number' ? ev.code : 1000 });
              };

              return true;
            ''',
            arguments: <String, dynamic>{
              'tok': token,
              'buildNum': buildNumber,
            },
          )
          .timeout(const Duration(seconds: 8));
      return res != null && res.error == null && res.value == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> sendGatewayPayload(Map<String, dynamic> payload) async {
    final ctrl = _ctrl;
    if (!_ready || ctrl == null) return;
    try {
      await ctrl.callAsyncJavaScript(
        functionBody: r'''
          if (window.__vecnaGwWs && window.__vecnaGwWs.readyState === 1) {
            window.__vecnaGwWs.send(payloadStr);
          }
          return true;
        ''',
        arguments: <String, dynamic>{'payloadStr': jsonEncode(payload)},
      );
    } catch (_) {}
  }

  Future<void> closeGateway() async {
    final ctrl = _ctrl;
    if (ctrl == null) return;
    try {
      await ctrl.evaluateJavascript(
        source:
            'try{if(window.__vecnaGwHb){clearInterval(window.__vecnaGwHb);window.__vecnaGwHb=null;}'
            'if(window.__vecnaGwWs){window.__vecnaGwWs.onclose=null;window.__vecnaGwWs.close();window.__vecnaGwWs=null;}}catch(e){}',
      );
    } catch (_) {}
  }
}

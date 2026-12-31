import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../services/discord_helpers.dart';
import '../theme.dart';

/// Opens Discord's official login page so the user can sign in with
/// Email + Password, QR Code, or Passkey. Once authenticated, extracts the
/// token from WebView localStorage and hands it back to VecnaCord.
class DiscordAuthScreen extends StatefulWidget {
  const DiscordAuthScreen({
    super.key,
    required this.onToken,
    this.freshSession = false,
  });

  final Future<void> Function(String token) onToken;
  final bool freshSession;

  @override
  State<DiscordAuthScreen> createState() => _DiscordAuthScreenState();
}

class _DiscordAuthScreenState extends State<DiscordAuthScreen> {
  InAppWebViewController? _web;
  Timer? _spinnerSafety;
  bool _captured = false;
  bool _loading = true;
  bool _desktopMode = false;

  static const String _captureScript = r'''
(function () {
  'use strict';
  if (window.__vecnaAuthWatcher) return;
  window.__vecnaAuthWatcher = true;

  var capturedToken = '';

  function normalizeTok(v) {
    return String(v || '').replace(/^["']+|["']+$/g, '').trim();
  }

  // Capture token the instant Discord stores it (even if Discord clears localStorage afterwards).
  try {
    var proto = window.Storage && window.Storage.prototype;
    if (proto && proto.setItem) {
      var origSetItem = proto.setItem;
      proto.setItem = function (k, v) {
        if (String(k) === 'token') {
          var clean = normalizeTok(v);
          if (clean.length > 20 && clean.indexOf('.') !== -1) capturedToken = clean;
        }
        return origSetItem.apply(this, arguments);
      };
    }
  } catch (eSet) {}

  // Capture first-party Discord Authorization header as fallback for modern memory-only builds.
  try {
    if (typeof window.fetch === 'function') {
      var origFetch = window.fetch;
      window.fetch = function (input, init) {
        try {
          var url = typeof input === 'string' ? input : (input && input.url) || '';
          if (url.indexOf('/api/') !== -1 && init && init.headers) {
            var h = init.headers;
            var auth = typeof h.get === 'function' ? h.get('Authorization') : (h.Authorization || h.authorization);
            var cleanAuth = normalizeTok(auth);
            if (cleanAuth.length > 20 && cleanAuth.indexOf('.') !== -1 && cleanAuth.indexOf(' ') === -1) {
              capturedToken = cleanAuth;
            }
          }
        } catch (eF) {}
        return origFetch.apply(this, arguments);
      };
    }
    var XHR = window.XMLHttpRequest;
    if (XHR && XHR.prototype && XHR.prototype.setRequestHeader) {
      var origSetHeader = XHR.prototype.setRequestHeader;
      XHR.prototype.setRequestHeader = function (name, value) {
        try {
          if (String(name).toLowerCase() === 'authorization') {
            var cleanX = normalizeTok(value);
            if (cleanX.length > 20 && cleanX.indexOf('.') !== -1 && cleanX.indexOf(' ') === -1) {
              capturedToken = cleanX;
            }
          }
        } catch (eX) {}
        return origSetHeader.apply(this, arguments);
      };
    }
  } catch (eNet) {}

  function readToken() {
    if (capturedToken && capturedToken.length > 20) return capturedToken;
    try {
      var direct = normalizeTok(window.localStorage.getItem('token'));
      if (direct && direct.length > 20) return direct;
    } catch (e) {}
    try {
      var parent = document.body || document.documentElement;
      if (parent) {
        var frame = document.createElement('iframe');
        frame.style.display = 'none';
        parent.appendChild(frame);
        var val = '';
        try { val = normalizeTok(frame.contentWindow.localStorage.getItem('token') || ''); } catch (e2) {}
        frame.remove();
        if (val && val.length > 20) return val;
      }
    } catch (e3) {}
    return '';
  }

  var channelsSeenAt = 0;
  var verifying = false;
  var verifiedToken = '';

  function isLoggedInRoute() {
    var p = (location.pathname || '').toLowerCase();
    return p.indexOf('/channels') === 0 || p.indexOf('/app') === 0;
  }

  function tryReport() {
    if (!isLoggedInRoute()) {
      channelsSeenAt = 0;
      return;
    }
    if (!channelsSeenAt) channelsSeenAt = Date.now();
    // Allow Discord's web app ~1200ms on /channels to finalize session cookies
    // before validating and popping the auth WebView.
    if (Date.now() - channelsSeenAt < 1200) return;
    var raw = readToken();
    if (!raw || verifying) return;
    if (verifiedToken === raw) {
      try {
        if (window.flutter_inappwebview &&
            typeof window.flutter_inappwebview.callHandler === 'function') {
          window.flutter_inappwebview.callHandler('VecnaAuthToken', raw);
        }
      } catch (e) {}
      return;
    }
    verifying = true;
    fetch('/api/v9/users/@me', {
      method: 'GET',
      credentials: 'include',
      headers: { 'Authorization': raw }
    }).then(function (res) {
      verifying = false;
      if (res && res.status === 200) {
        verifiedToken = raw;
        if (window.flutter_inappwebview &&
            typeof window.flutter_inappwebview.callHandler === 'function') {
          window.flutter_inappwebview.callHandler('VecnaAuthToken', raw);
        }
      } else if (res && res.status === 401) {
        // Wait for Discord SPA to finish committing a fresh session token.
        capturedToken = '';
      }
    }).catch(function () {
      verifying = false;
    });
  }

  setInterval(tryReport, 600);
})();
''';

  @override
  void initState() {
    super.initState();
    if (widget.freshSession) {
      unawaited(_clearWebSession());
    }
    // Never leave the loading spinner stuck over the WebView if subresources
    // or Passkey/WebAuthn prompts keep the page busy.
    _spinnerSafety = Timer(const Duration(seconds: 4), () {
      if (mounted && _loading) setState(() => _loading = false);
    });
  }

  Future<void> _clearWebSession() async {
    try {
      await CookieManager.instance().deleteAllCookies();
    } catch (_) {}
    try {
      await WebStorageManager.instance().deleteAllData();
    } catch (_) {}
  }

  @override
  void dispose() {
    _spinnerSafety?.cancel();
    super.dispose();
  }

  Future<void> _handleToken(String raw) async {
    if (_captured) return;
    final clean = sanitizeToken(raw);
    if (!isPlausibleDiscordToken(clean)) return;
    _captured = true;
    try {
      await CookieManager.instance()
          .getCookies(url: WebUri('https://discord.com'))
          .timeout(const Duration(seconds: 2));
    } catch (_) {}
    await widget.onToken(clean);
    if (!mounted) return;
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  String _desktopChromeUserAgent() =>
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/135.0.0.0 Safari/537.36';

  Future<void> _toggleDesktopMode() async {
    final next = !_desktopMode;
    setState(() {
      _desktopMode = next;
      _loading = true;
    });
    final web = _web;
    if (web != null) {
      await web.setSettings(
        settings: InAppWebViewSettings(
          userAgent: next
              ? _desktopChromeUserAgent()
              : (Platform.isAndroid ? kAndroidChromeUserAgent : null),
          preferredContentMode: next
              ? UserPreferredContentMode.DESKTOP
              : UserPreferredContentMode.RECOMMENDED,
        ),
      );
      await web.reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    final initialUa = _desktopMode
        ? _desktopChromeUserAgent()
        : (Platform.isAndroid ? kAndroidChromeUserAgent : null);

    return Scaffold(
      backgroundColor: vecnaBg,
      appBar: AppBar(
        backgroundColor: vecnaBg,
        surfaceTintColor: Colors.transparent,
        title: const Text(
          'Login with Email / Passkey',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: _desktopMode ? 'Switch to Mobile View' : 'Switch to Desktop View (QR / Passkey)',
            onPressed: _toggleDesktopMode,
            icon: Icon(
              _desktopMode
                  ? Icons.phone_android_rounded
                  : Icons.desktop_windows_rounded,
            ),
          ),
          IconButton(
            tooltip: 'Reload',
            onPressed: () => _web?.reload(),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: Stack(
                children: [
                  InAppWebView(
                    initialUrlRequest:
                        URLRequest(url: WebUri('https://discord.com/login')),
                    initialSettings: InAppWebViewSettings(
                      javaScriptEnabled: true,
                      domStorageEnabled: true,
                      databaseEnabled: true,
                      javaScriptCanOpenWindowsAutomatically: true,
                      supportMultipleWindows: true,
                      useHybridComposition: true,
                      useShouldOverrideUrlLoading: true,
                      mediaPlaybackRequiresUserGesture: false,
                      allowFileAccess: false,
                      allowContentAccess: false,
                      thirdPartyCookiesEnabled: true,
                      sharedCookiesEnabled: true,
                      userAgent: initialUa,
                    ),
                    initialUserScripts: UnmodifiableListView<UserScript>([
                      UserScript(
                        source: _captureScript,
                        injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
                        forMainFrameOnly: true,
                      ),
                    ]),
                    onWebViewCreated: (controller) {
                      _web = controller;
                      controller.addJavaScriptHandler(
                        handlerName: 'VecnaAuthToken',
                        callback: (args) async {
                          if (args.isNotEmpty) {
                            await _handleToken(args.first.toString());
                          }
                          return null;
                        },
                      );
                    },
                    onPermissionRequest: (controller, request) async {
                      final host = request.origin.host.toLowerCase();
                      final trusted = host == 'discord.com' ||
                          host.endsWith('.discord.com') ||
                          host == 'discordapp.com' ||
                          host.endsWith('.discordapp.com');
                      return PermissionResponse(
                        resources: request.resources,
                        action: trusted
                            ? PermissionResponseAction.GRANT
                            : PermissionResponseAction.DENY,
                      );
                    },
                    shouldOverrideUrlLoading: (controller, navigationAction) async {
                      final uri = navigationAction.request.url;
                      if (uri == null) return NavigationActionPolicy.ALLOW;
                      final scheme = uri.scheme.toLowerCase();
                      if (scheme == 'https' ||
                          scheme == 'http' ||
                          scheme == 'about' ||
                          scheme == 'blob' ||
                          scheme == 'data') {
                        return NavigationActionPolicy.ALLOW;
                      }
                      return NavigationActionPolicy.CANCEL;
                    },
                    onCreateWindow: (controller, createWindowAction) async {
                      final url = createWindowAction.request.url;
                      if (url != null) {
                        await controller.loadUrl(urlRequest: URLRequest(url: url));
                      }
                      return false;
                    },
                    onProgressChanged: (controller, progress) {
                      if (progress >= 35 && _loading && mounted) {
                        setState(() => _loading = false);
                      }
                    },
                    onLoadStop: (controller, url) async {
                      if (mounted && _loading) setState(() => _loading = false);
                    },
                    onReceivedError: (controller, request, error) {
                      if (mounted && _loading) setState(() => _loading = false);
                    },
                  ),
                  if (_loading)
                    const ColoredBox(
                      color: vecnaBg,
                      child: Center(
                        child: SizedBox(
                          width: 32,
                          height: 32,
                          child: CircularProgressIndicator(strokeWidth: 3),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              color: const Color(0xFF141518),
              child: const Text(
                'Note: If Passkey buffers inside embedded WebView, use Email + Password or QR Code.',
                textAlign: TextAlign.center,
                style: TextStyle(color: vecnaMuted, fontSize: 11.5),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

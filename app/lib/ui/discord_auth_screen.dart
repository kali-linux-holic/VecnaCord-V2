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
  const DiscordAuthScreen({super.key, required this.onToken});

  final Future<void> Function(String token) onToken;

  @override
  State<DiscordAuthScreen> createState() => _DiscordAuthScreenState();
}

class _DiscordAuthScreenState extends State<DiscordAuthScreen> {
  InAppWebViewController? _web;
  Timer? _spinnerSafety;
  bool _captured = false;
  bool _loading = true;

  static const String _captureScript = r'''
(function () {
  'use strict';
  if (window.__vecnaAuthWatcher) return;
  window.__vecnaAuthWatcher = true;

  function readToken() {
    try {
      var direct = window.localStorage.getItem('token');
      if (direct && direct.length > 20) return direct;
    } catch (e) {}
    try {
      var parent = document.body || document.documentElement;
      if (parent) {
        var frame = document.createElement('iframe');
        frame.style.display = 'none';
        parent.appendChild(frame);
        var val = '';
        try { val = frame.contentWindow.localStorage.getItem('token') || ''; } catch (e2) {}
        frame.remove();
        if (val && val.length > 20) return val;
      }
    } catch (e3) {}
    return '';
  }

  var channelsSeenAt = 0;

  function tryReport() {
    if (location.pathname.indexOf('/channels') !== 0) {
      channelsSeenAt = 0;
      return;
    }
    if (!channelsSeenAt) channelsSeenAt = Date.now();
    // Allow Discord's web app ~1.1s on /channels to finalize session cookies
    // before popping the auth WebView.
    if (Date.now() - channelsSeenAt < 1100) return;
    var raw = readToken();
    if (!raw) return;
    try {
      if (window.flutter_inappwebview &&
          typeof window.flutter_inappwebview.callHandler === 'function') {
        window.flutter_inappwebview.callHandler('VecnaAuthToken', raw);
      }
    } catch (e) {}
  }

  setInterval(tryReport, 700);
})();
''';

  @override
  void initState() {
    super.initState();
    // Never leave the loading spinner stuck over the WebView if subresources
    // or Passkey/WebAuthn prompts keep the page busy.
    _spinnerSafety = Timer(const Duration(seconds: 4), () {
      if (mounted && _loading) setState(() => _loading = false);
    });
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
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final androidUserAgent = Platform.isAndroid ? kAndroidChromeUserAgent : null;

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
                      allowFileAccess: false,
                      allowContentAccess: false,
                      thirdPartyCookiesEnabled: true,
                      sharedCookiesEnabled: true,
                      userAgent: androidUserAgent,
                    ),
                    initialUserScripts: UnmodifiableListView<UserScript>([
                      UserScript(
                        source: _captureScript,
                        injectionTime: UserScriptInjectionTime.AT_DOCUMENT_END,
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
                    onCreateWindow: (controller, createWindowAction) async {
                      final url = createWindowAction.request.url;
                      if (url != null) {
                        await controller.loadUrl(urlRequest: URLRequest(url: url));
                      }
                      return true;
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

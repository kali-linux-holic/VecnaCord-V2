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

  function tryReport() {
    if (location.pathname.indexOf('/channels') !== 0) return;
    var raw = readToken();
    if (!raw) return;
    try {
      if (window.flutter_inappwebview &&
          typeof window.flutter_inappwebview.callHandler === 'function') {
        window.flutter_inappwebview.callHandler('VecnaAuthToken', raw);
      }
    } catch (e) {}
  }

  setInterval(tryReport, 900);
})();
''';

  Future<void> _handleToken(String raw) async {
    if (_captured) return;
    final clean = sanitizeToken(raw);
    if (!isPlausibleDiscordToken(clean)) return;
    _captured = true;
    await widget.onToken(clean);
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final androidUserAgent = Platform.isAndroid
        ? 'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 '
            '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36'
        : null;

    return Scaffold(
      backgroundColor: vecnaBg,
      appBar: AppBar(
        backgroundColor: vecnaBg,
        surfaceTintColor: Colors.transparent,
        title: const Text(
          'Login with Email / Passkey',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        top: false,
        child: Stack(
          children: [
            InAppWebView(
              initialUrlRequest:
                  URLRequest(url: WebUri('https://discord.com/login')),
              initialSettings: InAppWebViewSettings(
                javaScriptEnabled: true,
                domStorageEnabled: true,
                databaseEnabled: true,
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
              onLoadStop: (controller, url) async {
                if (mounted) setState(() => _loading = false);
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
    );
  }
}

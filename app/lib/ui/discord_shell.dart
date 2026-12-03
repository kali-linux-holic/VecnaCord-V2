import 'dart:collection';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:permission_handler/permission_handler.dart';

import '../services/injection.dart';
import '../theme.dart';

class DiscordShell extends StatefulWidget {
  const DiscordShell({
    super.key,
    required this.token,
    required this.onLogout,
  });

  final String token;
  final Future<void> Function() onLogout;

  @override
  State<DiscordShell> createState() => _DiscordShellState();
}

class _DiscordShellState extends State<DiscordShell> {
  InAppWebViewController? _web;
  bool _firstLoad = true;
  bool _micDenied = false;
  String? _webError;

  @override
  void initState() {
    super.initState();
    _prepareMicrophone();
  }

  Future<void> _prepareMicrophone() async {
    if (!Platform.isAndroid) return;
    try {
      final status = await Permission.microphone.request();
      if (!mounted) return;
      setState(() => _micDenied = !status.isGranted);
    } catch (_) {
      if (!mounted) return;
      setState(() => _micDenied = true);
    }
  }

  Future<PermissionResponse?> _onPermissionRequest(
    InAppWebViewController controller,
    PermissionRequest request,
  ) async {
    // Only the real Discord origin gets web permissions.
    final host = request.origin.host.toLowerCase();
    final trusted = host == 'discord.com' ||
        host.endsWith('.discord.com') ||
        host == 'discordapp.com' ||
        host.endsWith('.discordapp.com');

    if (!trusted) {
      return PermissionResponse(
        resources: request.resources,
        action: PermissionResponseAction.DENY,
      );
    }

    return PermissionResponse(
      resources: request.resources,
      action: PermissionResponseAction.GRANT,
    );
  }

  Future<void> _ensurePanel() async {
    try {
      await _web?.evaluateJavascript(
        source: 'window.__vecnaEnsurePanel && window.__vecnaEnsurePanel();',
      );
    } catch (_) {}
  }

  Future<void> _logout() async {
    try {
      await _web?.evaluateJavascript(
        source: 'try{localStorage.clear();sessionStorage.clear();}catch(e){}',
      );
    } catch (_) {}
    try {
      await CookieManager.instance().deleteAllCookies();
    } catch (_) {}
    try {
      await _web?.clearCache();
    } catch (_) {}
    await widget.onLogout();
  }

  Future<void> _handleBack() async {
    final web = _web;
    if (web != null && await web.canGoBack()) {
      await web.goBack();
      return;
    }
    if (!mounted) return;
    if (Platform.isAndroid) {
      await SystemNavigator.pop();
    } else {
      Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final androidUserAgent = Platform.isAndroid
        ? 'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 '
            '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36'
        : null;

    return PopScope(
      canPop: false,
      onPopInvoked: (didPop) {
        if (didPop) return;
        _handleBack();
      },
      child: Scaffold(
        body: SafeArea(
          child: Stack(
            children: [
              InAppWebView(
                initialUrlRequest:
                    URLRequest(url: WebUri('https://discord.com/login')),
                initialSettings: InAppWebViewSettings(
                  javaScriptEnabled: true,
                  domStorageEnabled: true,
                  databaseEnabled: true,
                  mediaPlaybackRequiresUserGesture: false,
                  javaScriptCanOpenWindowsAutomatically: false,
                  supportMultipleWindows: false,
                  useHybridComposition: true,
                  allowFileAccess: false,
                  allowContentAccess: false,
                  thirdPartyCookiesEnabled: true,
                  sharedCookiesEnabled: true,
                  userAgent: androidUserAgent,
                ),
                initialUserScripts: UnmodifiableListView<UserScript>([
                  UserScript(
                    source: buildDiscordInjection(widget.token),
                    injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
                    forMainFrameOnly: true,
                  ),
                ]),
                onWebViewCreated: (controller) {
                  _web = controller;
                  controller.addJavaScriptHandler(
                    handlerName: 'VecnaLogout',
                    callback: (args) async {
                      await _logout();
                      return null;
                    },
                  );
                },
                onPermissionRequest: _onPermissionRequest,
                onLoadStart: (controller, url) async {
                  // Never let Discord's /logout navigation revoke the real
                  // account session. Route it to our local-only logout.
                  final path = (url?.path ?? '').toLowerCase();
                  if (path.contains('/logout')) {
                    await _logout();
                    try {
                      await controller.stopLoading();
                    } catch (_) {}
                    return;
                  }
                  if (_firstLoad && mounted) {
                    setState(() {
                      _firstLoad = false;
                      _webError = null;
                    });
                  }
                },
                onLoadStop: (controller, url) async {
                  if (!mounted) return;
                  setState(() => _webError = null);
                  await _ensurePanel();
                },
                onReceivedError: (controller, request, error) {
                  if (!mounted) return;
                  if (request.isForMainFrame ?? false) {
                    setState(() => _webError = error.description);
                  }
                },
                onConsoleMessage: (controller, message) {
                  // Kept for debugging; Discord logs a lot, so no UI noise.
                  debugPrint('[Discord] ${message.message}');
                },
              ),
              if (_firstLoad)
                const ColoredBox(
                  color: vecnaBg,
                  child: Center(
                    child: SizedBox(
                      width: 34,
                      height: 34,
                      child: CircularProgressIndicator(strokeWidth: 3),
                    ),
                  ),
                ),
              if (_webError != null)
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 12,
                  child: _Banner(
                    icon: Icons.wifi_off_rounded,
                    color: vecnaRed,
                    text: 'Discord load error: $_webError',
                    actionLabel: 'Retry',
                    onAction: () => _web?.reload(),
                  ),
                ),
              if (_micDenied)
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: _webError == null ? 12 : 76,
                  child: _Banner(
                    icon: Icons.mic_off_rounded,
                    color: const Color(0xFFB58B00),
                    text:
                        'Microphone permission denied. VC loud panel kaam nahi karega.',
                    actionLabel: 'Settings',
                    onAction: () {
                      openAppSettings();
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    required this.icon,
    required this.color,
    required this.text,
    required this.actionLabel,
    required this.onAction,
  });

  final IconData icon;
  final Color color;
  final String text;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF111214),
      elevation: 8,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withOpacity(0.55)),
        ),
        child: Row(
          children: [
            Icon(icon, color: color, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                style: const TextStyle(
                  color: vecnaText,
                  fontSize: 12.5,
                  height: 1.3,
                ),
              ),
            ),
            TextButton(
              onPressed: onAction,
              child: Text(actionLabel),
            ),
          ],
        ),
      ),
    );
  }
}

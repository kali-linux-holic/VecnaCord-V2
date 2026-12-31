import 'dart:collection';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:permission_handler/permission_handler.dart';

import '../services/discord_helpers.dart';
import '../services/injection.dart';
import '../theme.dart';

/// Shared WebView controller widget for Discord web + Vecna Loud injection,
/// used by both the Windows desktop shell and Android per-channel web screen.
class DiscordWebView extends StatefulWidget {
  const DiscordWebView({
    super.key,
    required this.token,
    required this.initialUrl,
    required this.onLogout,
    this.customSets = const <Map<String, dynamic>>[],
    this.initialLoudSettings,
    this.exitAppOnRootBack = false,
    this.onControllerReady,
    this.onSessionToken,
  });

  final String token;
  final String initialUrl;
  final Future<void> Function() onLogout;
  final List<Map<String, dynamic>> customSets;
  final Map<String, dynamic>? initialLoudSettings;
  final bool exitAppOnRootBack;
  final ValueChanged<InAppWebViewController>? onControllerReady;
  final ValueChanged<String>? onSessionToken;

  @override
  State<DiscordWebView> createState() => _DiscordWebViewState();
}

class _DiscordWebViewState extends State<DiscordWebView> {
  InAppWebViewController? _web;
  bool _firstLoad = true;
  bool _micDenied = false;
  bool _loggingOut = false;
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

    return PermissionResponse(
      resources: request.resources,
      action: trusted
          ? PermissionResponseAction.GRANT
          : PermissionResponseAction.DENY,
    );
  }

  Future<void> _ensurePanel() async {
    try {
      await _web?.evaluateJavascript(
        source: 'window.__vecnaEnsurePanel && window.__vecnaEnsurePanel();',
      );
    } catch (_) {}
  }

  Future<void> _localLogout() async {
    if (_loggingOut) return;
    _loggingOut = true;
    try {
      try {
        await _web?.evaluateJavascript(
          source:
              'try{localStorage.clear();sessionStorage.clear();}catch(e){}',
        );
      } catch (_) {}
      try {
        await _web?.clearCache();
      } catch (_) {}
      await widget.onLogout();
    } finally {
      _loggingOut = false;
    }
  }

  Future<void> _handleBack() async {
    final web = _web;
    if (web != null && await web.canGoBack()) {
      await web.goBack();
      return;
    }
    if (!mounted) return;
    if (widget.exitAppOnRootBack && Platform.isAndroid) {
      await SystemNavigator.pop();
    } else {
      Navigator.of(context).maybePop();
    }
  }

  bool _isDiscordOrigin(String host) {
    final h = host.toLowerCase();
    return h == 'discord.com' ||
        h.endsWith('.discord.com') ||
        h == 'discordapp.com' ||
        h.endsWith('.discordapp.com');
  }

  bool _isAllowedWebHost(String host) {
    final h = host.toLowerCase();
    return _isDiscordOrigin(h) ||
        h == 'discord.gg' ||
        h == 'hcaptcha.com' ||
        h.endsWith('.hcaptcha.com') ||
        h == 'challenges.cloudflare.com' ||
        h == 'accounts.google.com' ||
        h == 'appleid.apple.com';
  }

  @override
  Widget build(BuildContext context) {
    final androidUserAgent = Platform.isAndroid ? kAndroidChromeUserAgent : null;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _handleBack();
      },
      child: Stack(
        children: [
          InAppWebView(
            initialUrlRequest: URLRequest(url: WebUri(widget.initialUrl)),
            initialSettings: InAppWebViewSettings(
              javaScriptEnabled: true,
              domStorageEnabled: true,
              databaseEnabled: true,
              mediaPlaybackRequiresUserGesture: false,
              javaScriptCanOpenWindowsAutomatically: true,
              supportMultipleWindows: true,
              useHybridComposition: true,
              useShouldOverrideUrlLoading: true,
              allowFileAccess: false,
              allowContentAccess: false,
              thirdPartyCookiesEnabled: true,
              sharedCookiesEnabled: true,
              userAgent: androidUserAgent,
            ),
            initialUserScripts: UnmodifiableListView<UserScript>([
              UserScript(
                source: buildDiscordInjection(
                  widget.token,
                  customSets: widget.customSets,
                  initialLoudSettings: widget.initialLoudSettings,
                ),
                injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
                forMainFrameOnly: true,
              ),
            ]),
            onWebViewCreated: (controller) {
              _web = controller;
              widget.onControllerReady?.call(controller);
              controller.addJavaScriptHandler(
                handlerName: 'VecnaLogout',
                callback: (args) async {
                  final url = await controller.getUrl();
                  if (url != null && !_isDiscordOrigin(url.host)) return null;
                  await _localLogout();
                  return null;
                },
              );
              controller.addJavaScriptHandler(
                handlerName: 'VecnaSessionToken',
                callback: (args) async {
                  final url = await controller.getUrl();
                  if (url == null || !_isDiscordOrigin(url.host)) return null;
                  if (args.isNotEmpty) {
                    widget.onSessionToken?.call(args.first.toString());
                  }
                  return null;
                },
              );
            },
            onCreateWindow: (controller, createWindowAction) async {
              final url = createWindowAction.request.url;
              if (url != null && _isAllowedWebHost(url.host)) {
                await controller.loadUrl(urlRequest: URLRequest(url: url));
              }
              return false;
            },
            onPermissionRequest: _onPermissionRequest,
            shouldOverrideUrlLoading: (controller, navigationAction) async {
              final uri = navigationAction.request.url;
              if (uri == null) return NavigationActionPolicy.ALLOW;
              final scheme = uri.scheme.toLowerCase();
              if (scheme == 'about' || scheme == 'blob' || scheme == 'data') {
                return NavigationActionPolicy.ALLOW;
              }
              if (scheme != 'https' && scheme != 'http') {
                return NavigationActionPolicy.CANCEL;
              }
              if (uri.path.toLowerCase().contains('/logout')) {
                await _localLogout();
                return NavigationActionPolicy.CANCEL;
              }
              if (navigationAction.isForMainFrame &&
                  uri.host.isNotEmpty &&
                  !_isAllowedWebHost(uri.host)) {
                if (mounted) {
                  await Clipboard.setData(ClipboardData(text: uri.toString()));
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'External link copied to clipboard (blocked in WebView).',
                        ),
                      ),
                    );
                  }
                }
                return NavigationActionPolicy.CANCEL;
              }
              return NavigationActionPolicy.ALLOW;
            },
            onLoadStart: (controller, url) async {
              final path = (url?.path ?? '').toLowerCase();
              if (path.contains('/logout')) {
                await _localLogout();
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
              debugPrint('[DiscordWeb] ${message.message}');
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
              child: _WebBanner(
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
              child: _WebBanner(
                icon: Icons.mic_off_rounded,
                color: const Color(0xFFB58B00),
                text:
                    'Microphone permission denied. Voice loud panel will not work.',
                actionLabel: 'Settings',
                onAction: () {
                  openAppSettings();
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _WebBanner extends StatelessWidget {
  const _WebBanner({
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
          border: Border.all(color: color.withValues(alpha: 0.55)),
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

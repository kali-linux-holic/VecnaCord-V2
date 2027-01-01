import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:permission_handler/permission_handler.dart';

import '../services/discord_helpers.dart';
import '../services/injection.dart';
import '../services/windows_webview_env.dart';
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
    this.forceDesktopMode = false,
    this.onControllerReady,
    this.onSessionToken,
    this.onWebSessionActive,
  });

  final String token;
  final String initialUrl;
  final Future<void> Function() onLogout;
  final List<Map<String, dynamic>> customSets;
  final Map<String, dynamic>? initialLoudSettings;
  final bool exitAppOnRootBack;
  final bool forceDesktopMode;
  final ValueChanged<InAppWebViewController>? onControllerReady;
  final ValueChanged<String>? onSessionToken;
  final VoidCallback? onWebSessionActive;

  @override
  State<DiscordWebView> createState() => _DiscordWebViewState();
}

class _DiscordWebViewState extends State<DiscordWebView>
    with WidgetsBindingObserver {
  InAppWebViewController? _web;
  WebViewEnvironment? _windowsEnv;
  bool _envReady = !Platform.isWindows;
  bool _softwareRender = WindowsWebViewManager.isSoftwareRenderPreferred();
  int _webViewGeneration = 0;
  int _rendererRecoverCount = 0;

  bool _firstLoad = true;
  bool _stalled = false;
  bool _micDenied = false;
  bool _loggingOut = false;
  String? _webError;
  Timer? _loadWatchdog;
  Timer? _revealTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _prepareMicrophone();
    if (Platform.isWindows) {
      _initWindowsEnvironment(softwareRender: _softwareRender);
    } else {
      _armLoadWatchdog();
    }
  }

  @override
  void didUpdateWidget(covariant DiscordWebView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.forceDesktopMode != oldWidget.forceDesktopMode) {
      _web = null;
      setState(() {
        _firstLoad = true;
        _stalled = false;
        _webError = null;
        _webViewGeneration++;
      });
      _armLoadWatchdog();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!Platform.isAndroid || state != AppLifecycleState.resumed || _firstLoad) {
      return;
    }
    final web = _web;
    if (web == null) return;
    unawaited(() async {
      try {
        final ready = await web
            .evaluateJavascript(source: 'document.readyState')
            .timeout(const Duration(seconds: 5));
        if (ready == null || ready.toString().trim().isEmpty) {
          throw StateError('renderer gone');
        }
      } catch (e) {
        if (!mounted || e is TimeoutException) return;
        _web = null;
        setState(() {
          _webError = null;
          _firstLoad = true;
          _webViewGeneration++;
        });
        _armLoadWatchdog();
      }
    }());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _loadWatchdog?.cancel();
    _revealTimer?.cancel();
    super.dispose();
  }

  void _armLoadWatchdog() {
    _loadWatchdog?.cancel();
    _revealTimer?.cancel();
    // Never keep users trapped behind the dark loading cover on low-end phones.
    _revealTimer = Timer(const Duration(milliseconds: 3500), () {
      if (!mounted || !_firstLoad) return;
      setState(() => _firstLoad = false);
    });
    _loadWatchdog = Timer(const Duration(seconds: 12), () {
      if (!mounted) return;
      setState(() {
        _firstLoad = false;
        if (_webError == null) _stalled = true;
      });
    });
  }

  Future<void> _initWindowsEnvironment({required bool softwareRender}) async {
    _loadWatchdog?.cancel();
    setState(() {
      _envReady = false;
      _firstLoad = true;
      _stalled = false;
      _webError = null;
      _softwareRender = softwareRender;
    });

    final state = await WindowsWebViewManager.ensureEnvironment(
      softwareRender: softwareRender,
    );
    if (!mounted) return;
    if (state.errorMessage != null) {
      setState(() {
        _windowsEnv = null;
        _envReady = true;
        _firstLoad = false;
        _webError = state.errorMessage;
      });
      return;
    }

    setState(() {
      _windowsEnv = state.environment;
      _envReady = true;
      _webViewGeneration++;
    });
    _armLoadWatchdog();
  }

  Future<void> _switchRenderMode(bool softwareRender) async {
    if (Platform.isWindows) {
      await WindowsWebViewManager.setSoftwareRenderPreferred(softwareRender);
      _web = null;
      await _initWindowsEnvironment(softwareRender: softwareRender);
      return;
    }
    _web = null;
    setState(() {
      _softwareRender = softwareRender;
      _firstLoad = true;
      _stalled = false;
      _webError = null;
      _webViewGeneration++;
    });
    _armLoadWatchdog();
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
    final trusted = host.isEmpty ||
        host == 'discord.com' ||
        host.endsWith('.discord.com') ||
        host == 'discordapp.com' ||
        host.endsWith('.discordapp.com');

    if (trusted && Platform.isAndroid) {
      try {
        if (!await Permission.microphone.isGranted) {
          final status = await Permission.microphone.request();
          if (mounted) {
            setState(() => _micDenied = !status.isGranted);
          }
        }
        if (request.resources.contains(PermissionResourceType.CAMERA) &&
            !await Permission.camera.isGranted) {
          await Permission.camera.request();
        }
      } catch (_) {}
    }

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
      if (Platform.isWindows) {
        await _web?.evaluateJavascript(
          source:
              'try{window.dispatchEvent(new Event("resize"));}catch(e){}',
        );
      }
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

  void _blockDisallowedUrl(Uri uri) {
    unawaited(Clipboard.setData(ClipboardData(text: uri.toString())));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'External link copied to clipboard (blocked in WebView).',
        ),
      ),
    );
  }

  Future<void> _reloadPage() async {
    _armLoadWatchdog();
    if (mounted) {
      setState(() {
        _webError = null;
        _stalled = false;
      });
    }
    final web = _web;
    if (web != null) {
      await web.reload();
    } else if (Platform.isWindows) {
      await _initWindowsEnvironment(softwareRender: _softwareRender);
    }
  }

  @override
  Widget build(BuildContext context) {
    final useDesktopUa = Platform.isAndroid && widget.forceDesktopMode;
    final androidUserAgent = Platform.isAndroid
        ? (useDesktopUa ? kDesktopChromeUserAgent : kAndroidChromeUserAgent)
        : null;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _handleBack();
      },
      child: Stack(
        children: [
          if (_envReady && _webError == null)
            Positioned.fill(
              child: InAppWebView(
                key: ValueKey(
                  'discord_wv_${_softwareRender}_${widget.forceDesktopMode}_$_webViewGeneration',
                ),
                webViewEnvironment: Platform.isWindows ? _windowsEnv : null,
                initialUrlRequest: URLRequest(url: WebUri(widget.initialUrl)),
                initialSettings: InAppWebViewSettings(
                  javaScriptEnabled: true,
                  domStorageEnabled: true,
                  databaseEnabled: true,
                  mediaPlaybackRequiresUserGesture: false,
                  allowsInlineMediaPlayback: true,
                  javaScriptCanOpenWindowsAutomatically: true,
                  supportMultipleWindows: true,
                  useHybridComposition: true,
                  hardwareAcceleration: !_softwareRender,
                  useWideViewPort: useDesktopUa,
                  loadWithOverviewMode: useDesktopUa,
                  supportZoom: useDesktopUa,
                  builtInZoomControls: useDesktopUa,
                  displayZoomControls: false,
                  preferredContentMode: useDesktopUa
                      ? UserPreferredContentMode.DESKTOP
                      : UserPreferredContentMode.RECOMMENDED,
                  // Disable CDP Fetch.requestPaused interception on Windows so
                  // redirects, iframes, and Service Workers never deadlock.
                  useShouldOverrideUrlLoading: Platform.isAndroid,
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
                      isMobile: Platform.isAndroid,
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
                      if (url != null && !_isDiscordOrigin(url.host)) {
                        return null;
                      }
                      await _localLogout();
                      return null;
                    },
                  );
                  controller.addJavaScriptHandler(
                    handlerName: 'VecnaWebSessionActive',
                    callback: (args) async {
                      final url = await controller.getUrl();
                      if (url == null || !_isDiscordOrigin(url.host)) {
                        return null;
                      }
                      widget.onWebSessionActive?.call();
                      return null;
                    },
                  );
                },
                onCreateWindow: (controller, createWindowAction) async {
                  final url = createWindowAction.request.url;
                  if (url != null && _isAllowedWebHost(url.host)) {
                    await controller.loadUrl(urlRequest: URLRequest(url: url));
                  } else if (url != null && url.host.isNotEmpty) {
                    _blockDisallowedUrl(url);
                  }
                  return false;
                },
                onPermissionRequest: _onPermissionRequest,
                shouldOverrideUrlLoading: (controller, navigationAction) async {
                  try {
                    final uri = navigationAction.request.url;
                    if (uri == null) return NavigationActionPolicy.ALLOW;
                    final scheme = uri.scheme.toLowerCase();
                    if (scheme == 'about' ||
                        scheme == 'blob' ||
                        scheme == 'data') {
                      return NavigationActionPolicy.ALLOW;
                    }
                    if (uri.path.toLowerCase().contains('/logout')) {
                      unawaited(_localLogout());
                      return NavigationActionPolicy.CANCEL;
                    }
                    if (!navigationAction.isForMainFrame) {
                      return NavigationActionPolicy.ALLOW;
                    }
                    if (scheme != 'https' && scheme != 'http') {
                      return NavigationActionPolicy.CANCEL;
                    }
                    if (uri.host.isNotEmpty &&
                        !_isAllowedWebHost(uri.host)) {
                      _blockDisallowedUrl(uri);
                      return NavigationActionPolicy.CANCEL;
                    }
                    return NavigationActionPolicy.ALLOW;
                  } catch (_) {
                    return NavigationActionPolicy.ALLOW;
                  }
                },
                onLoadStart: (controller, url) async {
                  if (url == null) return;
                  final path = url.path.toLowerCase();
                  if (path.contains('/logout')) {
                    await _localLogout();
                    try {
                      await controller.stopLoading();
                    } catch (_) {}
                    return;
                  }
                  final scheme = url.scheme.toLowerCase();
                  if ((scheme == 'http' || scheme == 'https') &&
                      url.host.isNotEmpty &&
                      !_isAllowedWebHost(url.host)) {
                    try {
                      await controller.stopLoading();
                    } catch (_) {}
                    _blockDisallowedUrl(url);
                    if (await controller.canGoBack()) {
                      await controller.goBack();
                    } else {
                      await controller.loadUrl(
                        urlRequest: URLRequest(url: WebUri(widget.initialUrl)),
                      );
                    }
                    return;
                  }
                },
                onProgressChanged: (controller, progress) {
                  if (!mounted) return;
                  if (progress >= 35 && _firstLoad) {
                    _revealTimer?.cancel();
                    setState(() {
                      _firstLoad = false;
                      _webError = null;
                    });
                  }
                  if (progress >= 90) {
                    _loadWatchdog?.cancel();
                    if (_stalled) setState(() => _stalled = false);
                  }
                },
                onLoadStop: (controller, url) async {
                  _loadWatchdog?.cancel();
                  _revealTimer?.cancel();
                  if (!mounted) return;
                  setState(() {
                    _firstLoad = false;
                    _stalled = false;
                    _webError = null;
                    _rendererRecoverCount = 0;
                  });
                  if (url != null && _isDiscordOrigin(url.host)) {
                    final path = url.path.toLowerCase();
                    if (path.startsWith('/channels') || path.startsWith('/app')) {
                      widget.onWebSessionActive?.call();
                    }
                  }
                  await _ensurePanel();
                },
                onReceivedError: (controller, request, error) {
                  if (!mounted) return;
                  if (request.isForMainFrame ?? false) {
                    _loadWatchdog?.cancel();
                    setState(() {
                      _firstLoad = false;
                      _stalled = false;
                      _webError = error.description;
                    });
                  }
                },
                onReceivedHttpError: (controller, request, errorResponse) {
                  if (!mounted) return;
                  final code = errorResponse.statusCode ?? 0;
                  if ((request.isForMainFrame ?? false) && code >= 400) {
                    _loadWatchdog?.cancel();
                    final reason = errorResponse.reasonPhrase ?? '';
                    setState(() {
                      _firstLoad = false;
                      _stalled = false;
                      _webError = 'HTTP $code $reason'.trim();
                    });
                  }
                },
                onRenderProcessGone: (controller, detail) {
                  if (!mounted) return;
                  _loadWatchdog?.cancel();
                  _revealTimer?.cancel();
                  if (_rendererRecoverCount < 2) {
                    _rendererRecoverCount++;
                    _web = null;
                    setState(() {
                      _firstLoad = true;
                      _stalled = false;
                      _webError = null;
                      _webViewGeneration++;
                    });
                    _armLoadWatchdog();
                    return;
                  }
                  setState(() {
                    _firstLoad = false;
                    _stalled = false;
                    _webError =
                        'WebView renderer stopped on low memory. Tap SW Mode or Retry.';
                  });
                },
                onConsoleMessage: (controller, message) {
                  debugPrint('[DiscordWeb] ${message.message}');
                },
              ),
            ),
          if (_firstLoad)
            Positioned(
              left: 14,
              top: 10,
              child: IgnorePointer(
                child: Material(
                  color: const Color(0xD9111214),
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: vecnaBrandBlue.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _envReady
                              ? 'Loading Discord...'
                              : 'Starting WebView2 engine...',
                          style: const TextStyle(
                            color: vecnaText,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          if (Platform.isWindows)
            Positioned(
              right: 10,
              top: 10,
              child: _WindowsToolbarPill(
                softwareRender: _softwareRender,
                onReload: _reloadPage,
                onToggleSoftwareRender: () =>
                    _switchRenderMode(!_softwareRender),
              ),
            ),
          if (_stalled && _webError == null)
            Positioned(
              left: 12,
              right: 12,
              bottom: 12,
              child: _WebBanner(
                icon: Icons.hourglass_bottom_rounded,
                color: vecnaBrandBlue,
                text:
                    'Discord is taking longer than expected or rendering blank? Try Reload or Fix Blank.',
                actionLabel: 'Fix Blank',
                onAction: () => _switchRenderMode(!_softwareRender),
                secondaryLabel: 'Reload',
                onSecondaryAction: _reloadPage,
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
                onAction: _reloadPage,
                secondaryLabel: _softwareRender ? 'HW Mode' : 'SW Mode',
                onSecondaryAction: () => _switchRenderMode(!_softwareRender),
              ),
            ),
          if (_micDenied)
            Positioned(
              left: 12,
              right: 12,
              bottom: (_webError == null && !_stalled) ? 12 : 76,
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

class _WindowsToolbarPill extends StatelessWidget {
  const _WindowsToolbarPill({
    required this.softwareRender,
    required this.onReload,
    required this.onToggleSoftwareRender,
  });

  final bool softwareRender;
  final VoidCallback onReload;
  final VoidCallback onToggleSoftwareRender;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xCC111214),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: softwareRender
                ? vecnaBrandBlue.withValues(alpha: 0.7)
                : const Color(0xFF2B2D31),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            InkWell(
              borderRadius: const BorderRadius.horizontal(
                left: Radius.circular(8),
              ),
              onTap: onReload,
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Icon(
                  Icons.refresh_rounded,
                  size: 15,
                  color: vecnaText,
                ),
              ),
            ),
            Container(width: 1, height: 16, color: const Color(0xFF2B2D31)),
            InkWell(
              borderRadius: const BorderRadius.horizontal(
                right: Radius.circular(8),
              ),
              onTap: onToggleSoftwareRender,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                child: Text(
                  softwareRender ? 'SW GPU: ON' : 'Fix Blank',
                  style: TextStyle(
                    color: softwareRender
                        ? const Color(0xFF8AB4FF)
                        : vecnaMuted,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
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
    this.secondaryLabel,
    this.onSecondaryAction,
  });

  final IconData icon;
  final Color color;
  final String text;
  final String actionLabel;
  final VoidCallback onAction;
  final String? secondaryLabel;
  final VoidCallback? onSecondaryAction;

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
            if (secondaryLabel != null && onSecondaryAction != null)
              TextButton(
                onPressed: onSecondaryAction,
                child: Text(secondaryLabel!),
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

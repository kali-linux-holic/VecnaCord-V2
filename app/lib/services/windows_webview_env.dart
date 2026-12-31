import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// Holds the resolved Windows WebView2 environment and runtime diagnostics.
class WindowsWebViewState {
  const WindowsWebViewState({
    this.environment,
    this.errorMessage,
    this.softwareRender = false,
  });

  final WebViewEnvironment? environment;
  final String? errorMessage;
  final bool softwareRender;
}

/// Manages a writable, isolated WebView2 [WebViewEnvironment] on Windows so
/// WebView2 never fails on read-only app directories or leftover install locks,
/// and supports a software-rendering fallback for older GPUs/drivers.
class WindowsWebViewManager {
  WindowsWebViewManager._();

  static WebViewEnvironment? _env;
  static bool _currentSoftwareRender = false;
  static Future<WindowsWebViewState>? _pending;

  static String _baseDataDir() {
    final localAppData = Platform.environment['LOCALAPPDATA'];
    if (localAppData != null && localAppData.trim().isNotEmpty) {
      return '$localAppData\\VecnaCord';
    }
    return '${Directory.systemTemp.path}\\VecnaCord';
  }

  static File _swFlagFile() => File('${_baseDataDir()}\\webview_sw_render.flag');

  static bool isSoftwareRenderPreferred() {
    if (!Platform.isWindows) return false;
    try {
      return _swFlagFile().existsSync();
    } catch (_) {
      return false;
    }
  }

  static Future<void> setSoftwareRenderPreferred(bool enabled) async {
    if (!Platform.isWindows) return;
    try {
      final f = _swFlagFile();
      await f.parent.create(recursive: true);
      if (enabled) {
        await f.writeAsString('1');
      } else if (await f.exists()) {
        await f.delete();
      }
    } catch (_) {}
  }

  static Future<WindowsWebViewState> ensureEnvironment({
    bool? softwareRender,
  }) async {
    if (!Platform.isWindows) {
      return const WindowsWebViewState();
    }

    final wantSw = softwareRender ?? isSoftwareRenderPreferred();

    if (_env != null && _currentSoftwareRender == wantSw) {
      return WindowsWebViewState(
        environment: _env,
        softwareRender: _currentSoftwareRender,
      );
    }

    if (_pending != null && _currentSoftwareRender == wantSw) {
      return _pending!;
    }

    final future = _createEnvironment(wantSw);
    _pending = future;
    try {
      return await future;
    } finally {
      if (identical(_pending, future)) {
        _pending = null;
      }
    }
  }

  static Future<WindowsWebViewState> _createEnvironment(bool wantSw) async {
    try {
      final version = await WebViewEnvironment.getAvailableVersion();
      if (version == null || version.trim().isEmpty) {
        return WindowsWebViewState(
          softwareRender: wantSw,
          errorMessage:
              'Microsoft Edge WebView2 Runtime was not found on this PC. '
              'Install the Evergreen WebView2 Runtime from Microsoft and retry.',
        );
      }

      final dataDir = Directory(
        '${_baseDataDir()}\\${wantSw ? 'WebView2Data_sw' : 'WebView2Data'}',
      );
      await dataDir.create(recursive: true);

      // Do not dispose the previous environment abruptly while an old widget
      // may still be unwinding; replace the active reference cleanly.
      final env = await WebViewEnvironment.create(
        settings: WebViewEnvironmentSettings(
          userDataFolder: dataDir.path,
          additionalBrowserArguments:
              wantSw ? '--disable-gpu --disable-gpu-compositing' : null,
        ),
      );
      _env = env;
      _currentSoftwareRender = wantSw;
      debugPrint(
        '[VecnaWebView] WebView2 $version ready (${wantSw ? "SW" : "HW"}) at ${dataDir.path}',
      );
      return WindowsWebViewState(
        environment: env,
        softwareRender: wantSw,
      );
    } catch (e) {
      return WindowsWebViewState(
        softwareRender: wantSw,
        errorMessage: 'WebView2 initialization failed: $e',
      );
    }
  }
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_inappwebview/flutter_inappwebview.dart'
    show
        CookieManager,
        HeadlessInAppWebView,
        InAppWebViewController,
        InAppWebViewSettings,
        URLRequest,
        WebUri;

import 'discord_helpers.dart';

/// Minimal Discord REST client for the native Android UI.
///
/// On Android, executes requests inside a lightweight Chromium
/// `HeadlessInAppWebView` (`https://discord.com/robots.txt`) whenever ready so
/// TLS/HTTP2 fingerprints and WebView cookies match Discord Web natively,
/// falling back cleanly to `dart:io` `HttpClient` if needed.
class DiscordApiException implements Exception {
  const DiscordApiException(this.statusCode, this.body);

  final int statusCode;
  final String body;

  @override
  String toString() => 'DiscordApiException($statusCode): $body';
}

class DiscordApi {
  DiscordApi(this.token) {
    _client.connectionTimeout = const Duration(seconds: 15);
  }

  final String token;
  final HttpClient _client = HttpClient();

  HeadlessInAppWebView? _headless;
  InAppWebViewController? _headlessCtrl;
  Completer<void>? _headlessReady;
  bool _headlessReadyDone = false;
  bool _headlessFailed = false;
  bool _disposed = false;

  static const Duration _requestTimeout = Duration(seconds: 20);
  static const String _base = 'https://discord.com/api/v9';
  static const String _ua = kAndroidChromeUserAgent;

  String _superProperties(int buildNumber) {
    final data = <String, dynamic>{
      'os': 'Android',
      'browser': 'Chrome',
      'device': '',
      'system_locale': 'en-US',
      'browser_user_agent': _ua,
      'browser_version': '135.0.0.0',
      'os_version': '13',
      'referrer': '',
      'referring_domain': '',
      'referrer_current': '',
      'referring_domain_current': '',
      'release_channel': 'stable',
      'client_build_number': buildNumber,
    };
    return base64Encode(utf8.encode(jsonEncode(data)));
  }

  Future<String> _cookieHeader() async {
    if (!Platform.isAndroid && !Platform.isWindows) return '';
    try {
      final cookies = await CookieManager.instance()
          .getCookies(url: WebUri('https://discord.com'))
          .timeout(const Duration(seconds: 2));
      if (cookies.isEmpty) return '';
      return cookies
          .where((c) => c.name.isNotEmpty)
          .map((c) => '${c.name}=${c.value}')
          .join('; ');
    } catch (_) {
      return '';
    }
  }

  Future<void> _ensureHeadless() async {
    if (_disposed || !Platform.isAndroid || _headlessFailed || _headless != null) {
      return;
    }
    final completer = Completer<void>();
    _headlessReady = completer;
    try {
      final hv = HeadlessInAppWebView(
        initialUrlRequest:
            URLRequest(url: WebUri('https://discord.com/robots.txt')),
        initialSettings: InAppWebViewSettings(
          javaScriptEnabled: true,
          domStorageEnabled: true,
          thirdPartyCookiesEnabled: true,
          sharedCookiesEnabled: true,
          userAgent: _ua,
        ),
        onLoadStop: (controller, url) {
          if (_disposed) return;
          _headlessCtrl = controller;
          _headlessReadyDone = true;
          if (!completer.isCompleted) completer.complete();
        },
        onReceivedError: (controller, request, error) {
          if (request.isForMainFrame ?? false) {
            _headlessFailed = true;
            if (!completer.isCompleted) completer.complete();
          }
        },
      );
      _headless = hv;
      await hv.run();
    } catch (_) {
      _headlessFailed = true;
      if (!completer.isCompleted) completer.complete();
    }
  }

  Future<Map<String, dynamic>?> _viaHeadless(
    String method,
    String path,
    String superProps, {
    Map<String, dynamic>? body,
  }) async {
    if (_disposed || !Platform.isAndroid || _headlessFailed) return null;
    if (!_headlessReadyDone) {
      unawaited(_ensureHeadless());
      try {
        await _headlessReady?.future.timeout(const Duration(seconds: 3));
      } catch (_) {}
    }
    final ctrl = _headlessCtrl;
    if (!_headlessReadyDone || ctrl == null) return null;

    try {
      final result = await ctrl
          .callAsyncJavaScript(
            functionBody: r'''
              const hdrs = {
                'Authorization': tok,
                'X-Super-Properties': sp,
                'X-Discord-Locale': 'en-US',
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
              'sp': superProps,
              'reqMethod': method,
              'reqPath': path,
              'bodyStr': body == null ? '' : jsonEncode(body),
            },
          )
          .timeout(_requestTimeout);
      if (result == null || result.error != null || result.value is! Map) {
        return null;
      }
      return Map<String, dynamic>.from(result.value as Map);
    } catch (_) {
      return null;
    }
  }

  Future<dynamic> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    bool retry = true,
  }) async {
    final buildNumber = await getLiveDiscordBuildNumber();
    final superProps = _superProperties(buildNumber);

    final webRes = await _viaHeadless(method, path, superProps, body: body);
    if (webRes != null) {
      final status = (webRes['status'] is num)
          ? (webRes['status'] as num).toInt()
          : 500;
      final text = webRes['text']?.toString() ?? '';
      if (status == 429 && retry) {
        double wait = 1.5;
        try {
          final decoded = jsonDecode(text);
          if (decoded is Map && decoded['retry_after'] is num) {
            wait = (decoded['retry_after'] as num).toDouble();
          }
        } catch (_) {}
        if (wait <= 10.0) {
          await Future<void>.delayed(
            Duration(milliseconds: (wait * 1000).ceil() + 150),
          );
          return _request(method, path, body: body, retry: false);
        }
      }
      if (status < 200 || status >= 300) {
        throw DiscordApiException(status, text);
      }
      if (text.trim().isEmpty) return null;
      return jsonDecode(text);
    }

    final uri = Uri.parse('$_base$path');
    final cookieHeader = await _cookieHeader();
    final request =
        await _client.openUrl(method, uri).timeout(_requestTimeout);
    request.headers.set('Authorization', token);
    request.headers.set('User-Agent', _ua);
    request.headers.set('X-Super-Properties', superProps);
    request.headers.set('X-Discord-Locale', 'en-US');
    request.headers.set('X-Discord-Timezone', 'UTC');
    request.headers.set(
      'Sec-Ch-Ua',
      '"Chromium";v="135", "Not-A.Brand";v="8", "Google Chrome";v="135"',
    );
    request.headers.set('Sec-Ch-Ua-Mobile', '?1');
    request.headers.set('Sec-Ch-Ua-Platform', '"Android"');
    request.headers.set('Sec-Fetch-Site', 'same-origin');
    request.headers.set('Sec-Fetch-Mode', 'cors');
    request.headers.set('Sec-Fetch-Dest', 'empty');
    request.headers.set('Origin', 'https://discord.com');
    request.headers.set('Referer', 'https://discord.com/channels/@me');
    request.headers.set('Accept', '*/*');
    if (cookieHeader.isNotEmpty) {
      request.headers.set('Cookie', cookieHeader);
    }

    if (body != null) {
      final bodyBytes = utf8.encode(jsonEncode(body));
      request.headers.contentType = ContentType.json;
      request.contentLength = bodyBytes.length;
      request.add(bodyBytes);
    }

    final response = await request.close().timeout(_requestTimeout);
    final text = await utf8.decoder.bind(response).join().timeout(_requestTimeout);

    if (response.statusCode == 429 && retry) {
      double wait = 1.5;
      try {
        final decoded = jsonDecode(text);
        if (decoded is Map && decoded['retry_after'] is num) {
          wait = (decoded['retry_after'] as num).toDouble();
        }
      } catch (_) {}
      // Avoid freezing the UI for long rate-limit windows; surface 429 instead.
      if (wait <= 10.0) {
        await Future<void>.delayed(
          Duration(milliseconds: (wait * 1000).ceil() + 150),
        );
        return _request(method, path, body: body, retry: false);
      }
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw DiscordApiException(response.statusCode, text);
    }
    if (text.trim().isEmpty) return null;
    return jsonDecode(text);
  }

  Future<Map<String, dynamic>> getMe() async {
    final data = await _request('GET', '/users/@me');
    return Map<String, dynamic>.from(data as Map);
  }

  Future<List<Map<String, dynamic>>> getGuilds() async {
    final data = await _request('GET', '/users/@me/guilds');
    return _asMapList(data);
  }

  Future<List<Map<String, dynamic>>> getDmChannels() async {
    final data = await _request('GET', '/users/@me/channels');
    return _asMapList(data);
  }

  Future<List<Map<String, dynamic>>> getGuildChannels(String guildId) async {
    final data = await _request('GET', '/guilds/$guildId/channels');
    return _asMapList(data);
  }

  Future<List<Map<String, dynamic>>> getMessages(
    String channelId, {
    int limit = 50,
    String? before,
  }) async {
    final query = StringBuffer('limit=$limit');
    if (before != null && before.isNotEmpty) {
      query.write('&before=${Uri.encodeQueryComponent(before)}');
    }
    final data = await _request(
      'GET',
      '/channels/$channelId/messages?$query',
    );
    return _asMapList(data);
  }

  Future<Map<String, dynamic>> sendMessage(
    String channelId,
    String content,
  ) async {
    final data = await _request(
      'POST',
      '/channels/$channelId/messages',
      body: <String, dynamic>{'content': content},
    );
    return Map<String, dynamic>.from(data as Map);
  }

  Future<void> setCustomStatus(String text) async {
    await _request(
      'PATCH',
      '/users/@me/settings',
      body: <String, dynamic>{
        'custom_status': <String, dynamic>{'text': text},
      },
    );
  }

  Future<Map<String, dynamic>> createDm(String recipientId) async {
    final data = await _request(
      'POST',
      '/users/@me/channels',
      body: <String, dynamic>{'recipient_id': recipientId.trim()},
    );
    return Map<String, dynamic>.from(data as Map);
  }

  List<Map<String, dynamic>> _asMapList(dynamic data) {
    return (data as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  void dispose() {
    _disposed = true;
    try {
      _headless?.dispose();
    } catch (_) {}
    _headless = null;
    _headlessCtrl = null;
    _client.close(force: true);
  }
}

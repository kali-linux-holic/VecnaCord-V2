import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_inappwebview/flutter_inappwebview.dart'
    show CookieManager, WebUri;

import 'android_discord_bridge.dart';
import 'discord_helpers.dart';

/// Minimal Discord REST client for the native Android UI.
///
/// On Android, executes requests inside the shared Chromium
/// `AndroidDiscordBridge` (`https://discord.com/robots.txt`) so TLS/HTTP2
/// fingerprints, User-Agent, and WebView cookies match Discord Web natively,
/// falling back to `dart:io` `HttpClient` on non-Android platforms or if WebView
/// is unavailable.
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

  Future<Map<String, dynamic>?> _viaHeadless(
    String method,
    String path,
    int buildNumber, {
    Map<String, dynamic>? body,
  }) async {
    if (_disposed || !Platform.isAndroid) return null;
    return AndroidDiscordBridge.instance.fetchJson(
      token: token,
      method: method,
      path: path,
      buildNumber: buildNumber,
      bodyJson: body == null ? '' : jsonEncode(body),
      timeout: _requestTimeout,
    );
  }

  Future<dynamic> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    bool retry = true,
  }) async {
    final buildNumber = await getLiveDiscordBuildNumber();
    final superProps = _superProperties(buildNumber);

    final webRes = await _viaHeadless(method, path, buildNumber, body: body);
    if (Platform.isAndroid && webRes == null) {
      // Never send raw dart:io user-token REST requests from Android when the
      // Chromium bridge could not execute, as mismatched TLS fingerprints trigger
      // Discord 401 session revocation.
      throw HttpException(
        'Chromium bridge unavailable (${AndroidDiscordBridge.instance.lastDiagnostic})',
      );
    }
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
    _client.close(force: true);
  }
}

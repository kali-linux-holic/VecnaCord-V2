import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

/// Shared Android Chrome User-Agent across WebView auth, shell, and REST client
/// so Discord sees one consistent browser fingerprint and cookie session.
const String kAndroidChromeUserAgent =
    'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/135.0.0.0 Mobile Safari/537.36';

/// Desktop Chrome User-Agent used on Android DiscordWebView so Discord Web
/// enables full in-browser WebRTC voice channels, DM calls, and group calls
/// instead of attempting mobile app deep-link redirects.
const String kDesktopChromeUserAgent =
    'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/135.0.0.0 Safari/537.36';

/// Current Discord web client_build_number fallback (updated dynamically when reachable).
const int kDefaultDiscordBuildNumber = 700817;

int _cachedBuildNumber = kDefaultDiscordBuildNumber;
bool _buildLookupAttempted = false;

/// Best-effort lookup of Discord's current live `client_build_number` from `/login`
/// assets so REST & Gateway super-properties stay aligned with Discord updates.
Future<int> getLiveDiscordBuildNumber() async {
  if (_buildLookupAttempted) return _cachedBuildNumber;
  _buildLookupAttempted = true;
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
  try {
    final req = await client
        .getUrl(Uri.parse('https://discord.com/login'))
        .timeout(const Duration(seconds: 4));
    req.headers.set('User-Agent', kAndroidChromeUserAgent);
    final res = await req.close().timeout(const Duration(seconds: 4));
    if (res.statusCode == 200) {
      final html = await utf8.decoder.bind(res).join().timeout(const Duration(seconds: 4));
      final scriptMatches = RegExp(r'/assets/[a-zA-Z0-9._-]+\.js').allMatches(html).toList();
      for (var i = scriptMatches.length - 1; i >= 0 && i >= scriptMatches.length - 6; i--) {
        final assetPath = scriptMatches[i].group(0);
        if (assetPath == null) continue;
        try {
          final aReq = await client
              .getUrl(Uri.parse('https://discord.com$assetPath'))
              .timeout(const Duration(seconds: 3));
          aReq.headers.set('User-Agent', kAndroidChromeUserAgent);
          final aRes = await aReq.close().timeout(const Duration(seconds: 3));
          if (aRes.statusCode == 200) {
            final js = await utf8.decoder.bind(aRes).join().timeout(const Duration(seconds: 4));
            final bMatch = RegExp(r'"?buildNumber"?\s*:\s*"?([0-9]{5,7})"?').firstMatch(js);
            if (bMatch != null) {
              final parsed = int.tryParse(bMatch.group(1) ?? '');
              if (parsed != null && parsed > 100000) {
                _cachedBuildNumber = parsed;
                break;
              }
            }
          }
        } catch (_) {}
      }
    }
  } catch (_) {
  } finally {
    client.close(force: true);
  }
  return _cachedBuildNumber;
}

/// Trims whitespace and strips accidental prefixes (`Authorization:`, `Bearer`,
/// `Bot`) or matching surrounding quotes from pasted tokens.
String sanitizeToken(String raw) {
  var token = raw.trim();
  if (token.toLowerCase().startsWith('authorization:')) {
    token = token.substring('authorization:'.length).trim();
  }
  while (token.length >= 2 &&
      ((token.startsWith('"') && token.endsWith('"')) ||
          (token.startsWith("'") && token.endsWith("'")))) {
    token = token.substring(1, token.length - 1).trim();
  }
  if (token.toLowerCase().startsWith('bearer ')) {
    token = token.substring('bearer '.length).trim();
  } else if (token.toLowerCase().startsWith('bot ')) {
    token = token.substring('bot '.length).trim();
  }
  return token;
}

/// Basic structural check for a Discord user token.
bool isPlausibleDiscordToken(String raw) {
  final token = sanitizeToken(raw);
  if (token.length < 20 || RegExp(r'\s').hasMatch(token)) return false;
  final parts = token.split('.');
  return parts.length >= 2 && parts.every((p) => p.isNotEmpty);
}

String userName(Map<String, dynamic> user) {
  final global = user['global_name'];
  if (global is String && global.trim().isNotEmpty) return global;
  final username = user['username'];
  if (username is String && username.isNotEmpty) return username;
  return 'Unknown';
}

String userHandle(Map<String, dynamic> user) {
  final username = user['username']?.toString() ?? 'unknown';
  final discriminator = user['discriminator']?.toString() ?? '0';
  if (discriminator == '0' || discriminator.isEmpty) return '@$username';
  return '$username#$discriminator';
}

String? avatarUrl(Map<String, dynamic>? user, {int size = 64}) {
  if (user == null) return null;
  final id = user['id']?.toString();
  final hash = user['avatar']?.toString();
  if (id == null || id.isEmpty) return null;
  if (hash != null && hash.isNotEmpty) {
    return 'https://cdn.discordapp.com/avatars/$id/$hash.png?size=$size';
  }
  final discriminator = user['discriminator']?.toString() ?? '0';
  final int index;
  if (discriminator == '0') {
    final snowflake = BigInt.tryParse(id) ?? BigInt.zero;
    index = ((snowflake >> 22) % BigInt.from(6)).toInt();
  } else {
    index = (int.tryParse(discriminator) ?? 0) % 5;
  }
  return 'https://cdn.discordapp.com/embed/avatars/$index.png';
}

String? guildIconUrl(Map<String, dynamic> guild, {int size = 64}) {
  final id = guild['id']?.toString();
  final hash = guild['icon']?.toString();
  if (id == null || hash == null || hash.isEmpty) return null;
  return 'https://cdn.discordapp.com/icons/$id/$hash.png?size=$size';
}

/// Extracts up to two Unicode-safe initial code points (handles emojis cleanly).
String initials(String name) {
  final parts =
      name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  String firstRune(String s) => String.fromCharCode(s.runes.first);
  if (parts.length == 1) {
    return firstRune(parts.first).toUpperCase();
  }
  return (firstRune(parts[0]) + firstRune(parts[1])).toUpperCase();
}

Color seedColor(String seed) {
  const colors = <Color>[
    Color(0xFF5865F2),
    Color(0xFF23A55A),
    Color(0xFFF0B232),
    Color(0xFFEB459E),
    Color(0xFF00A8FC),
    Color(0xFFF23F43),
  ];
  return colors[seed.hashCode.abs() % colors.length];
}

Map<String, dynamic>? dmRecipient(Map<String, dynamic> channel) {
  final recipients = (channel['recipients'] as List?) ?? const <dynamic>[];
  for (final item in recipients) {
    if (item is Map) return Map<String, dynamic>.from(item);
  }
  return null;
}

String dmTitle(Map<String, dynamic> channel) {
  final name = channel['name']?.toString();
  if (name != null && name.trim().isNotEmpty) return name;
  final recipients = (channel['recipients'] as List?) ?? const <dynamic>[];
  final names = recipients
      .whereType<Map>()
      .map((r) => userName(Map<String, dynamic>.from(r)))
      .where((n) => n.isNotEmpty)
      .toList();
  if (names.isEmpty) return 'Direct Message';
  return names.join(', ');
}

/// Sorts DM channels by most recent activity (`last_message_id`, then `id`).
List<Map<String, dynamic>> sortDmChannels(List<Map<String, dynamic>> channels) {
  BigInt activityKey(Map<String, dynamic> channel) {
    final last = channel['last_message_id']?.toString();
    if (last != null && last.isNotEmpty) {
      final parsed = BigInt.tryParse(last);
      if (parsed != null) return parsed;
    }
    final id = channel['id']?.toString();
    return id != null ? (BigInt.tryParse(id) ?? BigInt.zero) : BigInt.zero;
  }

  final sorted = List<Map<String, dynamic>>.from(channels);
  sorted.sort((a, b) => activityKey(b).compareTo(activityKey(a)));
  return sorted;
}

bool isDmChannel(Map<String, dynamic> channel) {
  final type = channel['type'];
  return type == 1 || type == 3;
}

bool isVoiceChannel(int type) => type == 2 || type == 13;

bool isTextChannel(int type) =>
    type == 0 || type == 5 || type == 15 || type == 16;

IconData channelIcon(int type) {
  switch (type) {
    case 2:
      return Icons.volume_up_rounded;
    case 13:
      return Icons.record_voice_over_rounded;
    case 5:
      return Icons.campaign_rounded;
    case 15:
      return Icons.forum_rounded;
    case 16:
      return Icons.image_rounded;
    default:
      return Icons.tag_rounded;
  }
}

String formatMessageTime(String? iso) {
  if (iso == null || iso.isEmpty) return '';
  final dt = DateTime.tryParse(iso)?.toLocal();
  if (dt == null) return '';
  final now = DateTime.now();
  final hm =
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  if (dt.year == now.year && dt.month == now.month && dt.day == now.day) {
    return 'Today $hm';
  }
  final date =
      '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}';
  return '$date $hm';
}

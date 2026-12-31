import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_inappwebview/flutter_inappwebview.dart'
    show CookieManager, WebUri;

import 'android_discord_bridge.dart';
import 'discord_helpers.dart';

/// Lightweight Discord Gateway v9 client for the native Android Phone UI.
///
/// Discord's official clients receive guild channel lists via Gateway `READY` /
/// `GUILD_CREATE` rather than polling the bot-oriented `GET /guilds/:id/channels`
/// REST route (which Discord frequently rejects with HTTP 401 for user tokens).
/// On Android, runs the Gateway WebSocket directly inside `AndroidDiscordBridge`
/// (Chromium) so TLS/headers/cookies match Discord Web natively.
class DiscordGatewayService {
  DiscordGatewayService(this.token);

  final String token;

  static const String _gatewayUrl = 'wss://gateway.discord.gg/?encoding=json&v=9';

  WebSocket? _socket;
  StreamSubscription<Map<String, dynamic>>? _bridgeSub;
  bool _usingChromium = false;
  Timer? _heartbeat;
  Timer? _reconnectTimer;
  int? _lastSeq;
  bool _connecting = false;
  bool _disposed = false;
  bool _ready = false;
  bool _authFailed = false;
  Completer<void> _readyCompleter = Completer<void>();

  final StreamController<Map<String, dynamic>> _messageController =
      StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get messageStream => _messageController.stream;

  Map<String, dynamic>? _readyUser;
  List<Map<String, dynamic>> _readyGuilds = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> _readyDms = <Map<String, dynamic>>[];
  final Map<String, List<Map<String, dynamic>>> _channelsByGuild =
      <String, List<Map<String, dynamic>>>{};
  final Set<String> _subscribedGuilds = <String>{};

  Map<String, dynamic>? get readyUser => _readyUser;
  List<Map<String, dynamic>> get readyGuilds => _readyGuilds;
  List<Map<String, dynamic>> get readyDms => _readyDms;
  bool get isReady => _ready;
  bool get authFailed => _authFailed;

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

  int _buildNumber = kDefaultDiscordBuildNumber;

  Future<void> connect() async {
    if (_disposed ||
        _connecting ||
        _socket != null ||
        _usingChromium ||
        token.trim().isEmpty) {
      return;
    }
    _connecting = true;
    try {
      _buildNumber = await getLiveDiscordBuildNumber();
      if (Platform.isAndroid) {
        await _bridgeSub?.cancel();
        _bridgeSub = AndroidDiscordBridge.instance.gatewayEvents.listen(
          _onBridgeEvent,
        );
        final ok = await AndroidDiscordBridge.instance.connectGateway(
          token: token,
          buildNumber: _buildNumber,
        );
        if (_disposed) {
          await _bridgeSub?.cancel();
          _bridgeSub = null;
          return;
        }
        if (ok) {
          _usingChromium = true;
          return;
        }
        await _bridgeSub?.cancel();
        _bridgeSub = null;
        _completeReady();
        return;
      }

      final cookies = await _cookieHeader();
      final headers = <String, dynamic>{
        'Origin': 'https://discord.com',
        'User-Agent': kAndroidChromeUserAgent,
        if (cookies.isNotEmpty) 'Cookie': cookies,
      };
      final ws = await WebSocket.connect(_gatewayUrl, headers: headers)
          .timeout(const Duration(seconds: 10));
      if (_disposed) {
        await ws.close();
        return;
      }
      _socket = ws;
      ws.listen(
        _onMessage,
        onError: (_) => _onDisconnected(),
        onDone: () => _onDisconnected(closeCode: ws.closeCode),
        cancelOnError: true,
      );
    } catch (_) {
      _completeReady();
    } finally {
      _connecting = false;
    }
  }

  void _onBridgeEvent(Map<String, dynamic> msg) {
    if (_disposed) return;
    final kind = msg['type']?.toString();
    if (kind == 'close') {
      final code = (msg['code'] is num) ? (msg['code'] as num).toInt() : null;
      _usingChromium = false;
      _onDisconnected(closeCode: code);
      return;
    }
    if (kind == 'event') {
      final event = msg['t']?.toString() ?? '';
      final rawD = msg['d'];
      if (rawD is! Map) return;
      _dispatchEvent(event, Map<String, dynamic>.from(rawD));
    }
  }

  void _dispatchEvent(String event, Map<String, dynamic> d) {
    if (event == 'READY') {
      _handleReady(d);
    } else if (event == 'GUILD_CREATE') {
      _ingestGuild(d);
    } else if (event == 'CHANNEL_CREATE' || event == 'CHANNEL_UPDATE') {
      _upsertChannel(d);
    } else if (event == 'CHANNEL_DELETE') {
      _removeChannel(d);
    } else if (event == 'MESSAGE_CREATE') {
      if (!_messageController.isClosed) {
        _messageController.add(d);
      }
    }
  }

  void _completeReady() {
    if (!_readyCompleter.isCompleted) {
      _readyCompleter.complete();
    }
  }

  void _onDisconnected({int? closeCode}) {
    _heartbeat?.cancel();
    _heartbeat = null;
    _socket = null;
    _usingChromium = false;
    if (closeCode == 4004 || closeCode == 4010 || closeCode == 4011) {
      _authFailed = true;
    }
    _completeReady();
    if (!_disposed && !_authFailed) {
      _reconnectTimer?.cancel();
      _reconnectTimer = Timer(const Duration(seconds: 3), () {
        if (!_disposed && !_authFailed) {
          unawaited(connect());
        }
      });
    }
  }

  void _sendPayload(Map<String, dynamic> payload) {
    if (_usingChromium) {
      unawaited(AndroidDiscordBridge.instance.sendGatewayPayload(payload));
      return;
    }
    final ws = _socket;
    if (ws == null) return;
    try {
      ws.add(jsonEncode(payload));
    } catch (_) {}
  }

  void _sendIdentify() {
    _sendPayload(<String, dynamic>{
      'op': 2,
      'd': <String, dynamic>{
        'token': token,
        'capabilities': 30717,
        'properties': <String, dynamic>{
          'os': 'Android',
          'browser': 'Chrome',
          'device': '',
          'system_locale': 'en-US',
          'browser_user_agent': kAndroidChromeUserAgent,
          'browser_version': '135.0.0.0',
          'os_version': '13',
          'referrer': '',
          'referring_domain': '',
          'referrer_current': '',
          'referring_domain_current': '',
          'release_channel': 'stable',
          'client_build_number': _buildNumber,
          'client_event_state': null,
        },
        'presence': <String, dynamic>{
          'status': 'online',
          'since': 0,
          'activities': <dynamic>[],
          'afk': false,
        },
        'compress': false,
        'client_state': <String, dynamic>{
          'guild_versions': <String, dynamic>{},
        },
      },
    });
  }

  void _onMessage(dynamic raw) {
    if (raw is! String) return;
    try {
      final msg = jsonDecode(raw);
      if (msg is! Map) return;
      final op = msg['op'];
      if (msg['s'] is int) {
        _lastSeq = msg['s'] as int;
      }
      final d = msg['d'];

      if (op == 10 && d is Map) {
        final intervalMs = (d['heartbeat_interval'] is num)
            ? (d['heartbeat_interval'] as num).toInt().clamp(5000, 60000)
            : 41250;
        _heartbeat?.cancel();
        _heartbeat = Timer.periodic(Duration(milliseconds: intervalMs), (_) {
          _sendPayload(<String, dynamic>{'op': 1, 'd': _lastSeq});
        });
        _sendIdentify();
        return;
      }

      if (op == 1) {
        _sendPayload(<String, dynamic>{'op': 1, 'd': _lastSeq});
        return;
      }

      if (op == 7 || op == 9) {
        _socket?.close();
        _onDisconnected();
        return;
      }

      if (op == 0 && d is Map) {
        final event = msg['t']?.toString() ?? '';
        _dispatchEvent(event, Map<String, dynamic>.from(d));
      }
    } catch (_) {}
  }

  void _handleReady(Map<String, dynamic> d) {
    if (d['user'] is Map) {
      _readyUser = Map<String, dynamic>.from(d['user'] as Map);
    }
    if (d['private_channels'] is List) {
      _readyDms = (d['private_channels'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    if (d['guilds'] is List) {
      final guilds = <Map<String, dynamic>>[];
      for (final rawGuild in d['guilds'] as List) {
        if (rawGuild is! Map) continue;
        final guildMap = Map<String, dynamic>.from(rawGuild);
        _ingestGuild(guildMap);
        final props = guildMap['properties'] is Map
            ? Map<String, dynamic>.from(guildMap['properties'] as Map)
            : guildMap;
        guilds.add(<String, dynamic>{
          'id': guildMap['id']?.toString() ?? '',
          'name': props['name'] ?? guildMap['name'] ?? 'Server',
          'icon': props['icon'] ?? guildMap['icon'],
          'owner': props['owner_id'] != null &&
              _readyUser != null &&
              props['owner_id'] == _readyUser!['id'],
        });
      }
      _readyGuilds = guilds;
    }
    _ready = true;
    _completeReady();
  }

  void _ingestGuild(Map<String, dynamic> guild) {
    final id = guild['id']?.toString() ?? '';
    if (id.isEmpty) return;
    final rawChannels = guild['channels'];
    if (rawChannels is List && rawChannels.isNotEmpty) {
      _channelsByGuild[id] = rawChannels
          .whereType<Map>()
          .map((c) => Map<String, dynamic>.from(c))
          .toList();
    }
  }

  void _upsertChannel(Map<String, dynamic> channel) {
    final guildId = channel['guild_id']?.toString() ?? '';
    final channelId = channel['id']?.toString() ?? '';
    if (guildId.isEmpty || channelId.isEmpty) return;
    final list = List<Map<String, dynamic>>.from(
      _channelsByGuild[guildId] ?? const <Map<String, dynamic>>[],
    );
    final idx = list.indexWhere((c) => c['id']?.toString() == channelId);
    if (idx >= 0) {
      list[idx] = channel;
    } else {
      list.add(channel);
    }
    _channelsByGuild[guildId] = list;
  }

  void _removeChannel(Map<String, dynamic> channel) {
    final guildId = channel['guild_id']?.toString() ?? '';
    final channelId = channel['id']?.toString() ?? '';
    if (guildId.isEmpty || channelId.isEmpty) return;
    final existing = _channelsByGuild[guildId];
    if (existing == null) return;
    _channelsByGuild[guildId] = existing
        .where((c) => c['id']?.toString() != channelId)
        .toList();
  }

  Future<void> waitUntilReady({
    Duration timeout = const Duration(seconds: 6),
  }) async {
    if (_ready || _authFailed) return;
    if (_socket == null && !_connecting) {
      unawaited(connect());
    }
    try {
      await _readyCompleter.future.timeout(timeout);
    } catch (_) {}
  }

  Future<List<Map<String, dynamic>>?> getGuildChannels(String guildId) async {
    if (guildId.isEmpty) return null;
    final cached = _channelsByGuild[guildId];
    if (cached != null && cached.isNotEmpty) {
      return List<Map<String, dynamic>>.from(cached);
    }

    if (!_ready && !_authFailed) {
      await waitUntilReady();
    }
    final afterReady = _channelsByGuild[guildId];
    if (afterReady != null && afterReady.isNotEmpty) {
      return List<Map<String, dynamic>>.from(afterReady);
    }

    if ((_socket != null || _usingChromium) &&
        !_subscribedGuilds.contains(guildId)) {
      _subscribedGuilds.add(guildId);
      _sendPayload(<String, dynamic>{
        'op': 14,
        'd': <String, dynamic>{
          'guild_id': guildId,
          'typing': true,
          'activities': true,
          'threads': true,
        },
      });
      await Future<void>.delayed(const Duration(milliseconds: 900));
      final loaded = _channelsByGuild[guildId];
      if (loaded != null && loaded.isNotEmpty) {
        return List<Map<String, dynamic>>.from(loaded);
      }
    }
    return null;
  }

  void resetForNewToken() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _heartbeat?.cancel();
    _heartbeat = null;
    unawaited(_bridgeSub?.cancel());
    _bridgeSub = null;
    if (_usingChromium) {
      unawaited(AndroidDiscordBridge.instance.closeGateway());
    }
    _usingChromium = false;
    try {
      _socket?.close();
    } catch (_) {}
    _socket = null;
    _ready = false;
    _authFailed = false;
    _lastSeq = null;
    _readyUser = null;
    _readyGuilds = <Map<String, dynamic>>[];
    _readyDms = <Map<String, dynamic>>[];
    _channelsByGuild.clear();
    _subscribedGuilds.clear();
    if (_readyCompleter.isCompleted) {
      _readyCompleter = Completer<void>();
    }
  }

  void dispose() {
    _disposed = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _heartbeat?.cancel();
    _heartbeat = null;
    unawaited(_bridgeSub?.cancel());
    _bridgeSub = null;
    if (_usingChromium) {
      unawaited(AndroidDiscordBridge.instance.closeGateway());
    }
    _usingChromium = false;
    try {
      _socket?.close();
    } catch (_) {}
    _socket = null;
    _completeReady();
    if (!_messageController.isClosed) {
      _messageController.close();
    }
  }
}

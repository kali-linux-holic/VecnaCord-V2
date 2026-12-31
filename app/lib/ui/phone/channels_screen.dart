import 'package:flutter/material.dart';

import '../../services/discord_api.dart';
import '../../services/discord_gateway.dart';
import '../../services/discord_helpers.dart';
import '../../theme.dart';
import 'chat_screen.dart';
import 'discord_web_screen.dart';
import 'phone_widgets.dart';

class ChannelsScreen extends StatefulWidget {
  const ChannelsScreen({
    super.key,
    required this.api,
    required this.guild,
    required this.token,
    required this.onLogout,
    this.gateway,
    this.onSessionToken,
  });

  final DiscordApi api;
  final Map<String, dynamic> guild;
  final String token;
  final Future<void> Function() onLogout;
  final DiscordGatewayService? gateway;
  final ValueChanged<String>? onSessionToken;

  @override
  State<ChannelsScreen> createState() => _ChannelsScreenState();
}

class _ChannelsScreenState extends State<ChannelsScreen> {
  List<Map<String, dynamic>> _channels = <Map<String, dynamic>>[];
  bool _loading = true;
  bool _authExpired = false;
  String? _error;

  String get _guildId => widget.guild['id']?.toString() ?? '';
  String get _guildName => widget.guild['name']?.toString() ?? 'Server';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool showSpinner = true}) async {
    if (showSpinner) {
      setState(() {
        _loading = true;
        _authExpired = false;
        _error = null;
      });
    }
    try {
      final gwChannels = await widget.gateway?.getGuildChannels(_guildId);
      final channels = (gwChannels != null && gwChannels.isNotEmpty)
          ? gwChannels
          : await widget.api.getGuildChannels(_guildId);
      if (!mounted) return;
      setState(() {
        _channels = channels;
        _loading = false;
        _authExpired = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      final is401 = error is DiscordApiException && error.statusCode == 401;
      setState(() {
        _loading = false;
        _authExpired = is401;
        _error = is401
            ? 'Session expired or Discord rejected REST access (401).\nOpen this server in Full Discord or re-login.'
            : error is DiscordApiException
                ? 'Discord API error (${error.statusCode}).'
                : 'Could not load channels. Please check your internet connection.';
      });
    }
  }

  int _position(Map<String, dynamic> channel) {
    final value = channel['position'];
    return value is num ? value.toInt() : 0;
  }

  int _compareChannels(Map<String, dynamic> a, Map<String, dynamic> b) {
    final aVoice = isVoiceChannel(a['type'] is num ? (a['type'] as num).toInt() : 0);
    final bVoice = isVoiceChannel(b['type'] is num ? (b['type'] as num).toInt() : 0);
    if (aVoice != bVoice) return aVoice ? 1 : -1;
    return _position(a).compareTo(_position(b));
  }

  List<Widget> _buildItems(BuildContext context) {
    final categories = _channels
        .where((c) => c['type'] == 4)
        .toList()
      ..sort((a, b) => _position(a).compareTo(_position(b)));

    final children = _channels
        .where((c) => c['type'] != 4 && _isSupported(c))
        .toList()
      ..sort(_compareChannels);

    final byParent = <String, List<Map<String, dynamic>>>{};
    for (final channel in children) {
      final parent = channel['parent_id']?.toString() ?? '';
      byParent.putIfAbsent(parent, () => <Map<String, dynamic>>[]).add(channel);
    }

    final items = <Widget>[];
    final usedParents = <String>{};

    for (final category in categories) {
      final id = category['id']?.toString() ?? '';
      final categoryChildren = byParent[id];
      if (categoryChildren == null || categoryChildren.isEmpty) continue;
      usedParents.add(id);
      items.add(_CategoryHeader(
        name: category['name']?.toString() ?? 'Channels',
      ));
      for (final channel in categoryChildren) {
        items.add(_channelTile(context, channel));
      }
    }

    final uncategorized = <Map<String, dynamic>>[];
    for (final entry in byParent.entries) {
      if (entry.key.isEmpty || !usedParents.contains(entry.key)) {
        uncategorized.addAll(entry.value);
      }
    }
    uncategorized.sort(_compareChannels);
    if (uncategorized.isNotEmpty) {
      items.add(const _CategoryHeader(name: 'Channels'));
      for (final channel in uncategorized) {
        items.add(_channelTile(context, channel));
      }
    }

    return items;
  }

  bool _isSupported(Map<String, dynamic> channel) {
    final type = channel['type'];
    return type == 0 ||
        type == 2 ||
        type == 5 ||
        type == 13 ||
        type == 15 ||
        type == 16;
  }

  Widget _channelTile(BuildContext context, Map<String, dynamic> channel) {
    final type = channel['type'] is num ? (channel['type'] as num).toInt() : 0;
    final name = channel['name']?.toString() ?? 'channel';
    final voice = isVoiceChannel(type);
    final webOnly = type == 15 || type == 16;

    return Material(
      color: Colors.transparent,
      child: ListTile(
        dense: true,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 10),
        leading: Icon(
          channelIcon(type),
          size: 21,
          color: vecnaMuted,
        ),
        title: Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: vecnaText,
            fontSize: 14.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        trailing: voice || webOnly
            ? const Icon(
                Icons.chevron_right_rounded,
                color: vecnaMuted,
                size: 20,
              )
            : null,
        onTap: () {
          if (webOnly || voice) {
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => DiscordWebScreen(
                  token: widget.token,
                  title: name,
                  initialUrl:
                      'https://discord.com/channels/$_guildId/${channel['id']}',
                  onLogout: widget.onLogout,
                  onSessionToken: widget.onSessionToken,
                ),
              ),
            );
            return;
          }
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => ChatScreen(
                api: widget.api,
                channel: <String, dynamic>{
                  ...channel,
                  'guild_id': _guildId,
                },
                token: widget.token,
                onLogout: widget.onLogout,
                guildName: _guildName,
                gateway: widget.gateway,
                onSessionToken: widget.onSessionToken,
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: vecnaBg,
      appBar: AppBar(
        backgroundColor: vecnaBg,
        surfaceTintColor: Colors.transparent,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _guildName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
            const Text(
              'Channels',
              style: TextStyle(
                color: vecnaMuted,
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Open full Discord',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => DiscordWebScreen(
                    token: widget.token,
                    title: _guildName,
                    initialUrl: 'https://discord.com/channels/$_guildId',
                    onLogout: widget.onLogout,
                    onSessionToken: widget.onSessionToken,
                  ),
                ),
              );
            },
            icon: const Icon(Icons.language_rounded),
          ),
        ],
      ),
      body: _loading
          ? const Center(
              child: SizedBox(
                width: 30,
                height: 30,
                child: CircularProgressIndicator(strokeWidth: 3),
              ),
            )
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(26),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: vecnaMuted,
                            height: 1.45,
                          ),
                        ),
                        const SizedBox(height: 18),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          alignment: WrapAlignment.center,
                          children: [
                            FilledButton.icon(
                              onPressed: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => DiscordWebScreen(
                                      token: widget.token,
                                      title: _guildName,
                                      initialUrl:
                                          'https://discord.com/channels/$_guildId',
                                      onLogout: widget.onLogout,
                                      onSessionToken: widget.onSessionToken,
                                    ),
                                  ),
                                );
                              },
                              icon: const Icon(Icons.language_rounded, size: 18),
                              label: const Text('Open Full Discord'),
                            ),
                            OutlinedButton(
                              onPressed: _load,
                              child: const Text('Retry'),
                            ),
                          ],
                        ),
                        if (_authExpired) ...[
                          const SizedBox(height: 10),
                          TextButton(
                            onPressed: widget.onLogout,
                            child: const Text('Re-login / Logout'),
                          ),
                        ],
                      ],
                    ),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: () => _load(showSpinner: false),
                  child: _buildItems(context).isEmpty
                      ? ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          children: const [
                            SizedBox(height: 120),
                            EmptyState(
                              icon: Icons.tag_rounded,
                              title: 'No channels',
                              subtitle:
                                  'No text or voice channels were found in this server.',
                            ),
                          ],
                        )
                      : ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(8, 4, 8, 26),
                          children: _buildItems(context),
                        ),
                ),
    );
  }
}

class _CategoryHeader extends StatelessWidget {
  const _CategoryHeader({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 18, 12, 6),
      child: Text(
        name.toUpperCase(),
        style: const TextStyle(
          color: vecnaMuted,
          fontSize: 11,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.7,
        ),
      ),
    );
  }
}

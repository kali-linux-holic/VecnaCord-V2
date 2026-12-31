import 'package:flutter/material.dart';

import '../../services/discord_api.dart';
import '../../services/discord_gateway.dart';
import '../../services/discord_helpers.dart';
import '../../theme.dart';
import 'channels_screen.dart';
import 'phone_widgets.dart';

class ServersScreen extends StatelessWidget {
  const ServersScreen({
    super.key,
    required this.api,
    required this.guilds,
    required this.me,
    required this.token,
    required this.onLogout,
    required this.onRefresh,
    this.gateway,
    this.onSessionToken,
  });

  final DiscordApi api;
  final List<Map<String, dynamic>> guilds;
  final Map<String, dynamic>? me;
  final String token;
  final Future<void> Function() onLogout;
  final Future<void> Function() onRefresh;
  final DiscordGatewayService? gateway;
  final ValueChanged<String>? onSessionToken;

  @override
  Widget build(BuildContext context) {
    final user = me;
    return Scaffold(
      backgroundColor: vecnaBg,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        backgroundColor: vecnaBg,
        surfaceTintColor: Colors.transparent,
        titleSpacing: 18,
        title: const Text(
          'Servers',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
        ),
        actions: [
          if (user != null)
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: RemoteAvatar(
                name: userName(user),
                url: avatarUrl(user),
                size: 36,
              ),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: onRefresh,
        child: guilds.isEmpty
            ? ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: const [
                  SizedBox(height: 120),
                  EmptyState(
                    icon: Icons.grid_view_rounded,
                    title: 'No servers found',
                    subtitle:
                        'No servers were found on this account, or token permissions are limited.',
                  ),
                ],
              )
            : ListView.separated(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 22),
              itemCount: guilds.length,
              separatorBuilder: (_, __) => const SizedBox(height: 4),
              itemBuilder: (context, index) {
                final guild = guilds[index];
                final name = guild['name']?.toString() ?? 'Server';
                return Material(
                  color: Colors.transparent,
                  child: ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    leading: RemoteGuildIcon(
                      name: name,
                      url: guildIconUrl(guild),
                    ),
                    title: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: vecnaText,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(
                      guild['owner'] == true ? 'Owner' : 'Server',
                      style: const TextStyle(
                        color: vecnaMuted,
                        fontSize: 12,
                      ),
                    ),
                    trailing: const Icon(
                      Icons.chevron_right_rounded,
                      color: vecnaMuted,
                    ),
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => ChannelsScreen(
                            api: api,
                            guild: guild,
                            token: token,
                            onLogout: onLogout,
                            gateway: gateway,
                            onSessionToken: onSessionToken,
                          ),
                        ),
                      );
                    },
                  ),
                );
              },
            ),
      ),
    );
  }
}

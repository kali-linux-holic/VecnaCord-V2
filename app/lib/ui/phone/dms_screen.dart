import 'package:flutter/material.dart';

import '../../services/discord_api.dart';
import '../../services/discord_gateway.dart';
import '../../services/discord_helpers.dart';
import '../../theme.dart';
import 'chat_screen.dart';
import 'discord_web_screen.dart';
import 'phone_widgets.dart';

class DmsScreen extends StatelessWidget {
  const DmsScreen({
    super.key,
    required this.api,
    required this.dms,
    required this.token,
    required this.onLogout,
    required this.onRefresh,
    this.gateway,
    this.onSessionToken,
  });

  final DiscordApi api;
  final List<Map<String, dynamic>> dms;
  final String token;
  final Future<void> Function() onLogout;
  final Future<void> Function() onRefresh;
  final DiscordGatewayService? gateway;
  final ValueChanged<String>? onSessionToken;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: vecnaBg,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        backgroundColor: vecnaBg,
        surfaceTintColor: Colors.transparent,
        titleSpacing: 18,
        title: const Text(
          'Messages',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: onRefresh,
        child: dms.isEmpty
            ? ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: const [
                  SizedBox(height: 120),
                  EmptyState(
                    icon: Icons.chat_bubble_outline_rounded,
                    title: 'No DMs yet',
                    subtitle:
                        'Direct messages will appear here when someone messages you.',
                  ),
                ],
              )
            : ListView.separated(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 22),
              itemCount: dms.length,
              separatorBuilder: (_, __) => const SizedBox(height: 4),
              itemBuilder: (context, index) {
                final channel = dms[index];
                final recipient = dmRecipient(channel);
                final title = dmTitle(channel);
                final isGroup = channel['type'] == 3;
                final recipients =
                    (channel['recipients'] as List?) ?? const <dynamic>[];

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
                    leading: RemoteAvatar(
                      name: title,
                      url: avatarUrl(recipient),
                      size: 44,
                    ),
                    title: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: vecnaText,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(
                      isGroup
                          ? 'Group DM · ${recipients.length} members'
                          : 'Direct Message',
                      style: const TextStyle(
                        color: vecnaMuted,
                        fontSize: 12,
                      ),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: isGroup ? 'Group VC (Loud)' : 'Voice Call (Loud)',
                          onPressed: () {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => DiscordWebScreen(
                                  token: token,
                                  title: '$title · VC (Loud)',
                                  initialUrl:
                                      'https://discord.com/channels/@me/${channel['id']}',
                                  onLogout: onLogout,
                                  onSessionToken: onSessionToken,
                                ),
                              ),
                            );
                          },
                          icon: const Icon(
                            Icons.call_rounded,
                            color: Color(0xFF23A55A),
                            size: 21,
                          ),
                        ),
                        const Icon(
                          Icons.chevron_right_rounded,
                          color: vecnaMuted,
                        ),
                      ],
                    ),
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => ChatScreen(
                            api: api,
                            channel: channel,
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

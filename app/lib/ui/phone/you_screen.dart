import 'package:flutter/material.dart';

import '../../services/discord_helpers.dart';
import '../../theme.dart';
import '../vecna_logo.dart';
import 'discord_web_screen.dart';
import 'phone_widgets.dart';

class YouScreen extends StatelessWidget {
  const YouScreen({
    super.key,
    required this.me,
    required this.token,
    required this.onLogout,
    this.onOpenHub,
    this.onSessionToken,
  });

  final Map<String, dynamic> me;
  final String token;
  final Future<void> Function() onLogout;
  final VoidCallback? onOpenHub;
  final ValueChanged<String>? onSessionToken;

  Future<void> _confirmLogout(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: vecnaSurfaceHigh,
          title: const Text('Logout?'),
          content: const Text(
            'Your saved VecnaCord token will be cleared and you will return to the login screen. '
            'Your official Discord session will remain logged in.',
            style: TextStyle(height: 1.4),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Logout'),
            ),
          ],
        );
      },
    );
    if (confirmed == true) {
      await onLogout();
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = userName(me);
    return Scaffold(
      backgroundColor: vecnaBg,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        backgroundColor: vecnaBg,
        surfaceTintColor: Colors.transparent,
        titleSpacing: 18,
        title: const Text(
          'You',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: vecnaSurface,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                RemoteAvatar(
                  name: name,
                  url: avatarUrl(me, size: 128),
                  size: 62,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: vecnaText,
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        userHandle(me),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: vecnaMuted,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'ID: ${me['id'] ?? 'unknown'}',
                        style: const TextStyle(
                          color: vecnaMuted,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (onOpenHub != null) ...[
            _ActionTile(
              icon: Icons.tune_rounded,
              title: 'Upgrade / Import Loud Sets',
              subtitle: 'Create custom sets or download someone else\'s set.',
              iconColor: const Color(0xFFE11D38),
              onTap: onOpenHub!,
            ),
            const SizedBox(height: 10),
          ],
          _ActionTile(
            icon: Icons.language_rounded,
            title: 'Open full Discord',
            subtitle: 'Full Discord web UI — reactions, replies, voice, and more.',
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                    builder: (_) => DiscordWebScreen(
                      token: token,
                      title: 'Discord',
                      initialUrl: 'https://discord.com/channels/@me',
                      onLogout: onLogout,
                      onSessionToken: onSessionToken,
                    ),
                ),
              );
            },
          ),
          const SizedBox(height: 10),
          _ActionTile(
            icon: Icons.logout_rounded,
            title: 'Logout',
            subtitle: 'Only from VecnaCord. Official Discord stays logged in.',
            iconColor: vecnaRed,
            onTap: () => _confirmLogout(context),
          ),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: vecnaSurface.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.shield_outlined, color: vecnaGreen, size: 18),
                    SizedBox(width: 8),
                    Text(
                      'Token security',
                      style: TextStyle(
                        color: vecnaText,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 8),
                Text(
                  'Your token stays encrypted in device secure storage. '
                  'Never share it with anyone. Logging out deletes the saved token.',
                  style: TextStyle(
                    color: vecnaMuted,
                    fontSize: 12.5,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              VecnaLogoMark(size: 22, borderRadius: 6, showShadow: false),
              SizedBox(width: 8),
              Text(
                'vecnacord 2.0.2',
                style: TextStyle(color: vecnaMuted, fontSize: 12),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.iconColor = vecnaBlurple,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: vecnaSurface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: iconColor, size: 21),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: vecnaText,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: vecnaMuted,
                        fontSize: 11.8,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: vecnaMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import 'discord_web_view.dart';

class DiscordShell extends StatelessWidget {
  const DiscordShell({
    super.key,
    required this.token,
    required this.onLogout,
    this.customSets = const <Map<String, dynamic>>[],
  });

  final String token;
  final Future<void> Function() onLogout;
  final List<Map<String, dynamic>> customSets;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: DiscordWebView(
          token: token,
          initialUrl: 'https://discord.com/channels/@me',
          onLogout: onLogout,
          customSets: customSets,
          exitAppOnRootBack: true,
        ),
      ),
    );
  }
}

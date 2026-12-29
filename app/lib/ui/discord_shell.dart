import 'package:flutter/material.dart';

import 'discord_web_view.dart';

class DiscordShell extends StatelessWidget {
  const DiscordShell({
    super.key,
    required this.token,
    required this.onLogout,
    this.customSets = const <Map<String, dynamic>>[],
    this.onSessionToken,
    this.onBackToHub,
  });

  final String token;
  final Future<void> Function() onLogout;
  final List<Map<String, dynamic>> customSets;
  final ValueChanged<String>? onSessionToken;
  final VoidCallback? onBackToHub;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            DiscordWebView(
              token: token,
              initialUrl: 'https://discord.com/channels/@me',
              onLogout: onLogout,
              customSets: customSets,
              exitAppOnRootBack: onBackToHub == null,
              onSessionToken: onSessionToken,
            ),
            if (onBackToHub != null)
              Positioned(
                left: 10,
                top: 10,
                child: Material(
                  color: const Color(0xCC14080B),
                  borderRadius: BorderRadius.circular(8),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: onBackToHub,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFF4A1520)),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.arrow_back_rounded,
                              size: 15, color: Color(0xFFF3C4CB)),
                          SizedBox(width: 5),
                          Text(
                            'Sets Hub',
                            style: TextStyle(
                              color: Color(0xFFF3C4CB),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

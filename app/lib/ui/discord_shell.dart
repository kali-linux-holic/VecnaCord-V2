import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart'
    show InAppWebViewController;

import '../theme.dart';
import 'discord_web_view.dart';

class DiscordShell extends StatefulWidget {
  const DiscordShell({
    super.key,
    required this.token,
    required this.onLogout,
    this.hasWebSession = false,
    this.customSets = const <Map<String, dynamic>>[],
    this.onSessionToken,
    this.onWebSessionActive,
    this.onBackToHub,
  });

  final String token;
  final Future<void> Function() onLogout;
  final bool hasWebSession;
  final List<Map<String, dynamic>> customSets;
  final ValueChanged<String>? onSessionToken;
  final VoidCallback? onWebSessionActive;
  final VoidCallback? onBackToHub;

  @override
  State<DiscordShell> createState() => _DiscordShellState();
}

class _DiscordShellState extends State<DiscordShell> {
  InAppWebViewController? _web;
  bool _desktopMode = false;

  @override
  Widget build(BuildContext context) {
    final zeroToken = widget.token.isEmpty;
    final startUrl = (Platform.isWindows || widget.hasWebSession || !zeroToken)
        ? 'https://discord.com/channels/@me'
        : 'https://discord.com/login';
    final webView = DiscordWebView(
      token: widget.token,
      initialUrl: startUrl,
      onLogout: widget.onLogout,
      customSets: widget.customSets,
      exitAppOnRootBack: widget.onBackToHub == null,
      forceDesktopMode: _desktopMode,
      onControllerReady: (c) => _web = c,
      onSessionToken: widget.onSessionToken,
      onWebSessionActive: widget.onWebSessionActive,
    );

    if (Platform.isAndroid) {
      return Scaffold(
        backgroundColor: vecnaBg,
        body: SafeArea(
          child: Column(
            children: [
              Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                decoration: const BoxDecoration(
                  color: vecnaSurface,
                  border: Border(
                    bottom: BorderSide(color: Color(0xFF281218)),
                  ),
                ),
                child: Row(
                  children: [
                    if (widget.onBackToHub != null)
                      TextButton.icon(
                        onPressed: widget.onBackToHub,
                        style: TextButton.styleFrom(
                          foregroundColor: const Color(0xFFF3C4CB),
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          minimumSize: const Size(0, 34),
                        ),
                        icon: const Icon(Icons.arrow_back_rounded, size: 16),
                        label: const Text(
                          'Sets Hub',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    const Spacer(),
                    if (zeroToken)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: vecnaGreen.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(
                            color: vecnaGreen.withValues(alpha: 0.4),
                          ),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.verified_user_rounded,
                                size: 11, color: vecnaGreen),
                            SizedBox(width: 4),
                            Text(
                              'Zero-Token',
                              style: TextStyle(
                                color: vecnaGreen,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    IconButton(
                      tooltip: _desktopMode
                          ? 'Mobile Layout (DMs/GCs)'
                          : 'Desktop View (QR / Wide)',
                      onPressed: () =>
                          setState(() => _desktopMode = !_desktopMode),
                      icon: Icon(
                        _desktopMode
                            ? Icons.phone_android_rounded
                            : Icons.desktop_windows_rounded,
                        size: 17,
                        color: _desktopMode ? vecnaBrandBlue : vecnaMuted,
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                    IconButton(
                      tooltip: 'Reload Discord',
                      onPressed: () => _web?.reload(),
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      visualDensity: VisualDensity.compact,
                    ),
                    IconButton(
                      tooltip: 'Logout',
                      onPressed: widget.onLogout,
                      icon: const Icon(
                        Icons.logout_rounded,
                        size: 18,
                        color: vecnaRed,
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
              ),
              Expanded(child: webView),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            webView,
            if (widget.onBackToHub != null)
              Positioned(
                left: 10,
                top: 10,
                child: Material(
                  color: const Color(0xCC14080B),
                  borderRadius: BorderRadius.circular(8),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: widget.onBackToHub,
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

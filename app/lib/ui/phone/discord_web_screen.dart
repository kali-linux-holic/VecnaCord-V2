import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../theme.dart';
import '../discord_web_view.dart';

class DiscordWebScreen extends StatefulWidget {
  const DiscordWebScreen({
    super.key,
    required this.token,
    required this.title,
    required this.initialUrl,
    required this.onLogout,
    this.customSets = const <Map<String, dynamic>>[],
  });

  final String token;
  final String title;
  final String initialUrl;
  final Future<void> Function() onLogout;
  final List<Map<String, dynamic>> customSets;

  @override
  State<DiscordWebScreen> createState() => _DiscordWebScreenState();
}

class _DiscordWebScreenState extends State<DiscordWebScreen> {
  InAppWebViewController? _web;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: vecnaBg,
      appBar: AppBar(
        backgroundColor: vecnaBg,
        surfaceTintColor: Colors.transparent,
        title: Text(
          widget.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Reload',
            onPressed: () => _web?.reload(),
            icon: const Icon(Icons.refresh_rounded),
          ),
          IconButton(
            tooltip: 'Close',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: DiscordWebView(
          token: widget.token,
          initialUrl: widget.initialUrl,
          onLogout: widget.onLogout,
          customSets: widget.customSets,
          onControllerReady: (controller) => _web = controller,
        ),
      ),
    );
  }
}

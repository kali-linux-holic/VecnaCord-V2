import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../services/custom_sets_store.dart';
import '../../theme.dart';
import '../discord_web_view.dart';

class DiscordWebScreen extends StatefulWidget {
  const DiscordWebScreen({
    super.key,
    required this.token,
    required this.title,
    required this.initialUrl,
    required this.onLogout,
    this.customSets,
    this.onSessionToken,
  });

  final String token;
  final String title;
  final String initialUrl;
  final Future<void> Function() onLogout;
  final List<Map<String, dynamic>>? customSets;
  final ValueChanged<String>? onSessionToken;

  @override
  State<DiscordWebScreen> createState() => _DiscordWebScreenState();
}

class _DiscordWebScreenState extends State<DiscordWebScreen> {
  InAppWebViewController? _web;
  List<Map<String, dynamic>>? _loadedSets;

  @override
  void initState() {
    super.initState();
    if (widget.customSets != null) {
      _loadedSets = widget.customSets;
    } else {
      _loadSets();
    }
  }

  Future<void> _loadSets() async {
    final sets = await CustomSetsStore().readAll();
    if (!mounted) return;
    setState(() {
      _loadedSets = sets.map((s) => s.toJson()).toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    final sets = _loadedSets;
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
        child: sets == null
            ? const Center(child: CircularProgressIndicator(strokeWidth: 3))
            : DiscordWebView(
                token: widget.token,
                initialUrl: widget.initialUrl,
                onLogout: widget.onLogout,
                customSets: sets,
                onControllerReady: (controller) => _web = controller,
                onSessionToken: widget.onSessionToken,
              ),
      ),
    );
  }
}

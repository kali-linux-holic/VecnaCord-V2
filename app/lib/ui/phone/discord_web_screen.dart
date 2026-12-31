import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart'
    show InAppWebViewController;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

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
  static const _loudStorageKey = 'vecnacord_loud_settings_v4';
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  InAppWebViewController? _web;
  List<Map<String, dynamic>>? _loadedSets;
  Map<String, dynamic>? _loudSettings;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _loadState();
  }

  Future<void> _loadState() async {
    List<Map<String, dynamic>> sets;
    if (widget.customSets != null) {
      sets = widget.customSets!;
    } else {
      final readSets = await CustomSetsStore().readAll();
      sets = readSets.map((s) => s.toJson()).toList();
    }
    Map<String, dynamic>? loudMap;
    try {
      final raw = await _storage.read(key: _loudStorageKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          loudMap = Map<String, dynamic>.from(decoded);
        }
      }
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _loadedSets = sets;
      _loudSettings = loudMap;
      _ready = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final sets = _loadedSets ?? const <Map<String, dynamic>>[];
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
        child: !_ready
            ? const Center(child: CircularProgressIndicator(strokeWidth: 3))
            : DiscordWebView(
                token: widget.token,
                initialUrl: widget.initialUrl,
                onLogout: widget.onLogout,
                customSets: sets,
                initialLoudSettings: _loudSettings,
                onControllerReady: (controller) => _web = controller,
                onSessionToken: widget.onSessionToken,
              ),
      ),
    );
  }
}

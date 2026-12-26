import 'package:flutter/material.dart';

import '../../services/discord_api.dart';
import '../../services/discord_helpers.dart';
import '../../theme.dart';
import 'dms_screen.dart';
import 'servers_screen.dart';
import 'vecna_loud_overlay.dart';
import 'you_screen.dart';

class PhoneShell extends StatefulWidget {
  const PhoneShell({
    super.key,
    required this.token,
    required this.onLogout,
    this.onOpenHub,
  });

  final String token;
  final Future<void> Function() onLogout;
  final VoidCallback? onOpenHub;

  @override
  State<PhoneShell> createState() => _PhoneShellState();
}

class _PhoneShellState extends State<PhoneShell> {
  late final DiscordApi _api = DiscordApi(widget.token);

  Map<String, dynamic>? _me;
  List<Map<String, dynamic>> _guilds = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> _dms = <Map<String, dynamic>>[];
  bool _loading = true;
  String? _error;
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _api.dispose();
    super.dispose();
  }

  Future<void> _load({bool showSpinner = true}) async {
    if (showSpinner) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final results = await Future.wait<dynamic>([
        _api.getMe(),
        _api.getGuilds(),
        _api.getDmChannels(),
      ]);
      if (!mounted) return;
      final dms = sortDmChannels(
        (results[2] as List<Map<String, dynamic>>)
            .where((c) => c['type'] == 1 || c['type'] == 3)
            .toList(),
      );
      setState(() {
        _me = results[0] as Map<String, dynamic>;
        _guilds = results[1] as List<Map<String, dynamic>>;
        _dms = dms;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _friendlyError(error);
        _loading = false;
      });
    }
  }

  String _friendlyError(Object error) {
    if (error is DiscordApiException) {
      if (error.statusCode == 401) {
        return 'Token is invalid or expired. Log out and enter a fresh token.';
      }
      if (error.statusCode == 403) {
        return 'Discord blocked this request for the current account.';
      }
      if (error.statusCode == 429) {
        return 'Discord rate limit reached. Please retry in a moment.';
      }
      return 'Discord API error (${error.statusCode}).';
    }
    return 'Network error. Please check your internet connection.';
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        body: Center(
          child: SizedBox(
            width: 34,
            height: 34,
            child: CircularProgressIndicator(strokeWidth: 3),
          ),
        ),
      );
    }

    if (_error != null) {
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.warning_amber_rounded,
                      color: vecnaRed, size: 46),
                  const SizedBox(height: 16),
                  Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: vecnaText,
                      fontSize: 15,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 22),
                  FilledButton(
                    onPressed: _load,
                    child: const Text('Retry'),
                  ),
                  const SizedBox(height: 10),
                  TextButton(
                    onPressed: widget.onLogout,
                    child: const Text('Logout'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final pages = <Widget>[
      ServersScreen(
        api: _api,
        guilds: _guilds,
        me: _me,
        token: widget.token,
        onLogout: widget.onLogout,
        onRefresh: () => _load(showSpinner: false),
      ),
      DmsScreen(
        api: _api,
        dms: _dms,
        token: widget.token,
        onLogout: widget.onLogout,
        onRefresh: () => _load(showSpinner: false),
      ),
      YouScreen(
        me: _me!,
        token: widget.token,
        onLogout: widget.onLogout,
        onOpenHub: widget.onOpenHub,
      ),
    ];

    return Scaffold(
      backgroundColor: vecnaBg,
      body: Stack(
        children: [
          IndexedStack(index: _tab, children: pages),
          VecnaLoudOverlay(
            token: widget.token,
            onLogout: widget.onLogout,
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (index) => setState(() => _tab = index),
        backgroundColor: vecnaSurface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: vecnaBlurple.withValues(alpha: 0.22),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.grid_view_rounded),
            selectedIcon: Icon(Icons.grid_view_rounded, color: vecnaBlurple),
            label: 'Servers',
          ),
          NavigationDestination(
            icon: Icon(Icons.chat_bubble_outline_rounded),
            selectedIcon:
                Icon(Icons.chat_bubble_rounded, color: vecnaBlurple),
            label: 'Messages',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline_rounded),
            selectedIcon: Icon(Icons.person_rounded, color: vecnaBlurple),
            label: 'You',
          ),
        ],
      ),
    );
  }
}

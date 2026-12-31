import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/android_discord_bridge.dart';
import '../../services/discord_api.dart';
import '../../services/discord_gateway.dart';
import '../../services/discord_helpers.dart';
import '../../theme.dart';
import '../discord_auth_screen.dart';
import 'discord_web_screen.dart';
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
    this.onSessionToken,
  });

  final String token;
  final Future<void> Function() onLogout;
  final VoidCallback? onOpenHub;
  final ValueChanged<String>? onSessionToken;

  @override
  State<PhoneShell> createState() => _PhoneShellState();
}

class _PhoneShellState extends State<PhoneShell> {
  late DiscordApi _api = DiscordApi(widget.token);
  late DiscordGatewayService _gateway = DiscordGatewayService(widget.token);

  Map<String, dynamic>? _me;
  List<Map<String, dynamic>> _guilds = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> _dms = <Map<String, dynamic>>[];
  bool _loading = true;
  String? _error;
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_gateway.connect());
    _load();
  }

  @override
  void didUpdateWidget(covariant PhoneShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.token != oldWidget.token) {
      _api.dispose();
      _api = DiscordApi(widget.token);
      _gateway.dispose();
      _gateway = DiscordGatewayService(widget.token);
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    _gateway.dispose();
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
    unawaited(_gateway.connect());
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
      // If REST returns 401/network issue, fall back to Discord Gateway READY payload.
      await _gateway.waitUntilReady();
      if (!mounted) return;
      if (_gateway.readyUser != null) {
        final dms = sortDmChannels(
          _gateway.readyDms
              .where((c) => c['type'] == 1 || c['type'] == 3)
              .toList(),
        );
        setState(() {
          _me = _gateway.readyUser;
          _guilds = _gateway.readyGuilds;
          _dms = dms;
          _loading = false;
          _error = null;
        });
        return;
      }
      setState(() {
        _error = _friendlyError(error);
        _loading = false;
      });
    }
  }

  String _friendlyError(Object error) {
    final diag = AndroidDiscordBridge.instance.lastDiagnostic;
    if (error is DiscordApiException) {
      if (error.statusCode == 401) {
        return 'Session expired or rejected by Discord (401 · $diag). Log out to re-login, or open Full Discord.';
      }
      if (error.statusCode == 403) {
        return 'Discord blocked this request for the current account.';
      }
      if (error.statusCode == 429) {
        return 'Discord rate limit reached. Please retry in a moment.';
      }
      return 'Discord API error (${error.statusCode}).';
    }
    final text = error.toString();
    if (text.contains('Chromium bridge')) {
      return 'Android Chromium bridge initializing ($diag). Tap Retry or Open full Discord.';
    }
    return 'Network error ($diag). Please check your internet connection.';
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
      final is401Error = _error!.contains('401');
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
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    alignment: WrapAlignment.center,
                    children: [
                      if (is401Error)
                        FilledButton.icon(
                          onPressed: () async {
                            String? captured;
                            await Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => DiscordAuthScreen(
                                  freshSession: true,
                                  onToken: (newTok) async {
                                    captured = newTok;
                                    widget.onSessionToken?.call(newTok);
                                  },
                                ),
                              ),
                            );
                            if (mounted &&
                                (captured == null ||
                                    captured == widget.token)) {
                              unawaited(_load());
                            }
                          },
                          icon: const Icon(Icons.login_rounded, size: 18),
                          label: const Text('Re-login with Discord'),
                        ),
                      if (widget.token.isNotEmpty)
                        FilledButton.tonalIcon(
                          onPressed: () async {
                            await Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => DiscordWebScreen(
                                  token: is401Error ? '' : widget.token,
                                  title: 'Discord',
                                  initialUrl:
                                      'https://discord.com/channels/@me',
                                  onLogout: widget.onLogout,
                                  onSessionToken: widget.onSessionToken,
                                ),
                              ),
                            );
                            if (mounted) {
                              unawaited(_load());
                            }
                          },
                          icon: const Icon(Icons.language_rounded, size: 18),
                          label: const Text('Open full Discord'),
                        ),
                      OutlinedButton(
                        onPressed: _load,
                        child: const Text('Retry'),
                      ),
                    ],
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
        gateway: _gateway,
        onSessionToken: widget.onSessionToken,
      ),
      DmsScreen(
        api: _api,
        dms: _dms,
        token: widget.token,
        onLogout: widget.onLogout,
        onRefresh: () => _load(showSpinner: false),
        gateway: _gateway,
        onSessionToken: widget.onSessionToken,
      ),
      YouScreen(
        me: _me!,
        token: widget.token,
        onLogout: widget.onLogout,
        onOpenHub: widget.onOpenHub,
        onSessionToken: widget.onSessionToken,
      ),
    ];

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_tab != 0) {
          setState(() => _tab = 0);
        } else {
          widget.onOpenHub?.call();
        }
      },
      child: Scaffold(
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
      ),
    );
  }
}

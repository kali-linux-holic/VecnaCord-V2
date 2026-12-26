import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'services/custom_sets_store.dart';
import 'services/discord_api.dart';
import 'services/discord_helpers.dart';
import 'services/token_store.dart';
import 'theme.dart';
import 'ui/discord_shell.dart';
import 'ui/hub_screen.dart';
import 'ui/intro_screen.dart';
import 'ui/phone/phone_shell.dart';
import 'ui/token_gate.dart';

class VecnaCordApp extends StatefulWidget {
  const VecnaCordApp({super.key});

  @override
  State<VecnaCordApp> createState() => _VecnaCordAppState();
}

class _VecnaCordAppState extends State<VecnaCordApp> {
  final TokenStore _store = TokenStore();
  final CustomSetsStore _setsStore = CustomSetsStore();
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();

  String? _token;
  List<CustomSet> _customSets = <CustomSet>[];
  bool _booting = true;
  bool _introDone = false;
  bool _enteredDiscord = false;
  bool _loggingOut = false;

  @override
  void initState() {
    super.initState();
    _restoreToken();
  }

  Future<void> _restoreToken() async {
    String? token;
    try {
      final raw = await _store.read();
      if (raw != null && raw.trim().isNotEmpty) {
        token = sanitizeToken(raw);
      }
    } catch (_) {
      token = null;
    }

    // If a token is saved, verify it hasn't expired/been revoked (401) before
    // opening the WebView so the user isn't dumped onto Discord's email/pass page.
    if (token != null && token.isNotEmpty) {
      final api = DiscordApi(token);
      try {
        await api.getMe().timeout(const Duration(seconds: 6));
      } on DiscordApiException catch (e) {
        if (e.statusCode == 401 || e.statusCode == 403) {
          token = null;
          try {
            await _store.clear();
          } catch (_) {}
          try {
            await CookieManager.instance().deleteAllCookies();
          } catch (_) {}
          try {
            await WebStorageManager.instance().deleteAllData();
          } catch (_) {}
        }
      } catch (_) {
        // Ignore transient network timeouts on startup; proceed with saved token.
      } finally {
        api.dispose();
      }
    }

    final sets = await _setsStore.readAll();

    if (!mounted) return;
    setState(() {
      _token = token;
      _customSets = sets;
      _booting = false;
    });
  }

  Future<void> _reloadCustomSets() async {
    final sets = await _setsStore.readAll();
    if (!mounted) return;
    setState(() => _customSets = sets);
  }

  Future<void> _login(String token) async {
    final clean = sanitizeToken(token);
    await _store.write(clean);
    // Set custom status note once right on token login (best-effort, non-blocking).
    _applyInitialStatus(clean);
    final sets = await _setsStore.readAll();
    if (!mounted) return;
    setState(() {
      _token = clean;
      _customSets = sets;
      _enteredDiscord = false;
    });
  }

  Future<void> _applyInitialStatus(String token) async {
    final api = DiscordApi(token);
    try {
      await api
          .setCustomStatus('discord.gg/signtogod on top')
          .timeout(const Duration(seconds: 6));
    } catch (_) {
      // Never block login if status update fails or is rate-limited.
    } finally {
      api.dispose();
    }
  }

  Future<void> _logout() async {
    if (_loggingOut) return;
    _loggingOut = true;
    try {
      try {
        await _store.clear();
      } catch (_) {}
      // Clear the in-app WebView session (cookies + localStorage) without
      // hitting Discord's /auth/logout endpoint, so official sessions stay intact.
      try {
        await CookieManager.instance().deleteAllCookies();
      } catch (_) {}
      try {
        await WebStorageManager.instance().deleteAllData();
      } catch (_) {}
      // Close any pushed native/web screens before swapping the home route.
      _navigatorKey.currentState?.popUntil((route) => route.isFirst);
      if (!mounted) return;
      setState(() {
        _token = null;
        _enteredDiscord = false;
      });
    } finally {
      _loggingOut = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final setsJson = _customSets.map((s) => s.toJson()).toList();
    return MaterialApp(
      title: 'VecnaCord',
      debugShowCheckedModeBanner: false,
      navigatorKey: _navigatorKey,
      theme: vecnaTheme(),
      home: !_introDone
          ? VecnaIntroScreen(
              onFinished: () {
                if (!mounted) return;
                setState(() => _introDone = true);
              },
            )
          : _booting
              ? const _BootScreen()
              : (_token == null || _token!.isEmpty
                  ? TokenGate(onToken: _login)
                  : !_enteredDiscord
                      ? VecnaHubScreen(
                          token: _token!,
                          store: _setsStore,
                          customSetsCount: _customSets.length,
                          onGoToDiscord: () =>
                              setState(() => _enteredDiscord = true),
                          onSetsChanged: _reloadCustomSets,
                          onLogout: _logout,
                        )
                      : Platform.isAndroid
                          ? PhoneShell(
                              token: _token!,
                              onLogout: _logout,
                              onOpenHub: () =>
                                  setState(() => _enteredDiscord = false),
                            )
                          : DiscordShell(
                              token: _token!,
                              onLogout: _logout,
                              customSets: setsJson,
                            )),
    );
  }
}

class _BootScreen extends StatelessWidget {
  const _BootScreen();

  @override
  Widget build(BuildContext context) {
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
}

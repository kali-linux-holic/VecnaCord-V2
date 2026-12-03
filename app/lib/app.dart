import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'services/token_store.dart';
import 'theme.dart';
import 'ui/discord_shell.dart';
import 'ui/phone/phone_shell.dart';
import 'ui/token_gate.dart';

class VecnaCordApp extends StatefulWidget {
  const VecnaCordApp({super.key});

  @override
  State<VecnaCordApp> createState() => _VecnaCordAppState();
}

class _VecnaCordAppState extends State<VecnaCordApp> {
  final TokenStore _store = TokenStore();
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();

  String? _token;
  bool _booting = true;

  @override
  void initState() {
    super.initState();
    _restoreToken();
  }

  Future<void> _restoreToken() async {
    String? token;
    try {
      token = await _store.read();
    } catch (_) {
      token = null;
    }
    if (!mounted) return;
    setState(() {
      _token = token;
      _booting = false;
    });
  }

  Future<void> _login(String token) async {
    await _store.write(token);
    if (!mounted) return;
    setState(() => _token = token);
  }

  Future<void> _logout() async {
    try {
      await _store.clear();
    } catch (_) {}
    // Clear the in-app WebView session too. This does not touch the official
    // Discord app/site; it only drops VecnaCord's local web cookies.
    try {
      await CookieManager.instance().deleteAllCookies();
    } catch (_) {}
    // Close any pushed native/web screens before swapping the home route.
    _navigatorKey.currentState?.popUntil((route) => route.isFirst);
    if (!mounted) return;
    setState(() => _token = null);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'VecnaCord',
      debugShowCheckedModeBanner: false,
      navigatorKey: _navigatorKey,
      theme: vecnaTheme(),
      home: _booting
          ? const _BootScreen()
          : (_token == null || _token!.isEmpty
              ? TokenGate(onToken: _login)
              : Platform.isAndroid
                  ? PhoneShell(
                      token: _token!,
                      onLogout: _logout,
                    )
                  : DiscordShell(
                      token: _token!,
                      onLogout: _logout,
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

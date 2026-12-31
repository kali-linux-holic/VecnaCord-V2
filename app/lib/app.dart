import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'services/custom_sets_store.dart';
import 'services/discord_api.dart';
import 'services/discord_helpers.dart';
import 'services/security_lock.dart';
import 'services/token_store.dart';
import 'services/update_service.dart';
import 'theme.dart';
import 'ui/discord_auth_screen.dart';
import 'ui/discord_shell.dart';
import 'ui/hub_screen.dart';
import 'ui/intro_screen.dart';
import 'ui/phone/phone_shell.dart';
import 'ui/pin_lock_screen.dart';
import 'ui/token_gate.dart';
import 'ui/update_screen.dart';

class VecnaCordApp extends StatefulWidget {
  const VecnaCordApp({super.key});

  @override
  State<VecnaCordApp> createState() => _VecnaCordAppState();
}

class _VecnaCordAppState extends State<VecnaCordApp> with WidgetsBindingObserver {
  final TokenStore _store = TokenStore();
  final CustomSetsStore _setsStore = CustomSetsStore();
  final SecurityLockStore _lockStore = SecurityLockStore();
  final UpdateService _updateService = UpdateService();
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();

  String? _token;
  List<CustomSet> _customSets = <CustomSet>[];
  UpdateInfo? _updateInfo;
  bool _booting = true;
  bool _hasPin = false;
  bool _unlocked = true;
  bool _introDone = false;
  bool _enteredDiscord = false;
  bool _loggingOut = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _restoreToken();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _recheckUpdate();
    }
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

    if (Platform.isAndroid && token != null && token.isNotEmpty) {
      final api = DiscordApi(token);
      try {
        await api.getMe().timeout(const Duration(seconds: 6));
      } on DiscordApiException catch (e) {
        if (e.statusCode == 401) {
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
      } finally {
        api.dispose();
      }
    }

    final sets = await _setsStore.readAll();
    final hasPin = await _lockStore.hasPin();
    final updateInfo = await _updateService.checkForUpdate();

    if (!mounted) return;
    setState(() {
      _token = token;
      _customSets = sets;
      _updateInfo = updateInfo;
      _hasPin = hasPin;
      _unlocked = !hasPin;
      _booting = false;
    });
  }

  Future<void> _recheckUpdate() async {
    final updateInfo = await _updateService.checkForUpdate();
    if (!mounted) return;
    setState(() => _updateInfo = updateInfo);
  }

  Future<void> _reloadPinState() async {
    final hasPin = await _lockStore.hasPin();
    if (!mounted) return;
    setState(() {
      _hasPin = hasPin;
      if (!hasPin) _unlocked = true;
    });
  }

  Future<void> _reloadCustomSets() async {
    final sets = await _setsStore.readAll();
    if (!mounted) return;
    setState(() => _customSets = sets);
  }

  Future<void> _saveSessionToken(String raw) async {
    final clean = sanitizeToken(raw);
    if (clean.isEmpty || clean == _token) return;
    await _store.write(clean);
    if (!mounted) return;
    setState(() => _token = clean);
  }

  Future<void> _loginFromTokenGate(String token) async {
    final clean = sanitizeToken(token);
    await _store.write(clean);
    final sets = await _setsStore.readAll();
    if (!mounted) return;
    setState(() {
      _token = clean;
      _customSets = sets;
      _enteredDiscord = true;
    });
    _navigatorKey.currentState?.popUntil((route) => route.isFirst);
  }

  void _openOptionalTokenGate() {
    _navigatorKey.currentState?.push(
      MaterialPageRoute<void>(
        builder: (_) => TokenGate(
          showBack: true,
          onToken: _loginFromTokenGate,
        ),
      ),
    );
  }

  void _onGoToDiscord() {
    if (Platform.isAndroid && (_token == null || _token!.isEmpty)) {
      _navigatorKey.currentState?.push(
        MaterialPageRoute<void>(
          builder: (_) => DiscordAuthScreen(
            onToken: (tok) async {
              final clean = sanitizeToken(tok);
              await _store.write(clean);
              if (!mounted) return;
              setState(() {
                _token = clean;
                _enteredDiscord = true;
              });
            },
          ),
        ),
      );
      return;
    }
    setState(() => _enteredDiscord = true);
  }

  Future<void> _logout() async {
    if (_loggingOut) return;
    _loggingOut = true;
    try {
      try {
        await _store.clear();
      } catch (_) {}
      try {
        await CookieManager.instance().deleteAllCookies();
      } catch (_) {}
      try {
        await WebStorageManager.instance().deleteAllData();
      } catch (_) {}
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
              : (_updateInfo != null && _updateInfo!.isMandatory)
                  ? MandatoryUpdateScreen(
                      info: _updateInfo!,
                      onRecheck: _recheckUpdate,
                    )
                  : (_hasPin && !_unlocked)
                  ? PinLockScreen(
                      lockStore: _lockStore,
                      onUnlocked: () => setState(() => _unlocked = true),
                      onWipeSession: _logout,
                    )
                  : !_enteredDiscord
                      ? VecnaHubScreen(
                          token: _token,
                          store: _setsStore,
                          lockStore: _lockStore,
                          hasPin: _hasPin,
                          customSetsCount: _customSets.length,
                          onGoToDiscord: _onGoToDiscord,
                          onOptionalTokenLogin: _openOptionalTokenGate,
                          onSetsChanged: _reloadCustomSets,
                          onPinChanged: _reloadPinState,
                          onLogout: _logout,
                        )
                  : Platform.isAndroid
                      ? PhoneShell(
                          token: _token ?? '',
                          onLogout: _logout,
                          onOpenHub: () =>
                              setState(() => _enteredDiscord = false),
                          onSessionToken: _saveSessionToken,
                        )
                      : DiscordShell(
                          token: _token ?? '',
                          onLogout: _logout,
                          customSets: setsJson,
                          onSessionToken: _saveSessionToken,
                          onBackToHub: () =>
                              setState(() => _enteredDiscord = false),
                        ),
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

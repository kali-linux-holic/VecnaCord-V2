import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'services/android_discord_bridge.dart';
import 'services/custom_sets_store.dart';
import 'services/discord_helpers.dart';
import 'services/security_lock.dart';
import 'services/token_store.dart';
import 'services/update_service.dart';
import 'theme.dart';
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
  bool _hasWebSession = false;
  List<CustomSet> _customSets = <CustomSet>[];
  UpdateInfo? _updateInfo;
  Timer? _updatePollTimer;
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
    _updatePollTimer = Timer.periodic(
      const Duration(seconds: 90),
      (_) => _recheckUpdate(),
    );
  }

  @override
  void dispose() {
    _updatePollTimer?.cancel();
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
    var hasWebSession = false;
    try {
      await _store.migrateZeroTokenIfNeeded();
      final raw = await _store.read();
      if (raw != null && raw.trim().isNotEmpty) {
        token = sanitizeToken(raw);
      }
      hasWebSession = await _store.readWebSessionActive();
    } catch (_) {
      token = null;
    }

    if (Platform.isAndroid && token != null && token.isNotEmpty) {
      unawaited(getLiveDiscordBuildNumber());
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(AndroidDiscordBridge.instance.warmUp());
      });
    }

    final sets = await _setsStore.readAll();
    final hasPin = await _lockStore.hasPin();
    final updateInfo = await _updateService
        .checkForUpdate()
        .timeout(const Duration(seconds: 4), onTimeout: () => _updateService.cachedFallback());

    if (!mounted) return;
    setState(() {
      _token = token;
      _hasWebSession = hasWebSession;
      _customSets = sets;
      _updateInfo = updateInfo;
      _hasPin = hasPin;
      _unlocked = !hasPin;
      _booting = false;
    });
    if (updateInfo.fromCache) {
      unawaited(Future<void>.delayed(const Duration(seconds: 2), _recheckUpdate));
    }
  }

  Future<void> _recheckUpdate() async {
    final updateInfo = await _updateService.checkForUpdate();
    if (!mounted) return;
    if (_updateInfo?.latestBuild != updateInfo.latestBuild ||
        _updateInfo?.minRequiredBuild != updateInfo.minRequiredBuild ||
        _updateInfo?.isMandatory != updateInfo.isMandatory) {
      if (updateInfo.isMandatory) {
        _navigatorKey.currentState?.popUntil((route) => route.isFirst);
      }
      setState(() => _updateInfo = updateInfo);
    }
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

  void _onWebSessionActive() {
    unawaited(_store.setWebSessionActive(true));
    if (!mounted || _hasWebSession) return;
    setState(() => _hasWebSession = true);
  }

  Future<void> _loginFromTokenGate(String token) async {
    final clean = sanitizeToken(token);
    await _store.write(clean, explicit: true);
    if (Platform.isAndroid) {
      unawaited(getLiveDiscordBuildNumber());
      unawaited(AndroidDiscordBridge.instance.warmUp());
    }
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
          onOfficialLogin: _onGoToDiscord,
        ),
      ),
    );
  }

  void _onGoToDiscord() {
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
        _hasWebSession = false;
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
                          hasWebSession: _hasWebSession,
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
                  : (Platform.isAndroid &&
                          _token != null &&
                          _token!.isNotEmpty)
                      ? PhoneShell(
                          token: _token!,
                          onLogout: _logout,
                          onOpenHub: () =>
                              setState(() => _enteredDiscord = false),
                          onSessionToken: _saveSessionToken,
                        )
                      : DiscordShell(
                          token: _token ?? '',
                          hasWebSession: _hasWebSession,
                          onLogout: _logout,
                          customSets: setsJson,
                          onWebSessionActive: _onWebSessionActive,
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

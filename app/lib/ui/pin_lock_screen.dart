import 'dart:async';

import 'package:flutter/material.dart';

import '../services/security_lock.dart';
import '../theme.dart';
import 'vecna_logo.dart';

class PinLockScreen extends StatefulWidget {
  const PinLockScreen({
    super.key,
    required this.lockStore,
    required this.onUnlocked,
    required this.onWipeSession,
  });

  final SecurityLockStore lockStore;
  final VoidCallback onUnlocked;
  final Future<void> Function() onWipeSession;

  @override
  State<PinLockScreen> createState() => _PinLockScreenState();
}

class _PinLockScreenState extends State<PinLockScreen> {
  final TextEditingController _pin = TextEditingController();
  String? _error;
  int _failures = 0;
  int _cooldownSec = 0;
  Timer? _timer;
  bool _checking = false;

  @override
  void dispose() {
    _timer?.cancel();
    _pin.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_checking || _cooldownSec > 0) return;
    final val = _pin.text.trim();
    if (val.length < 4) {
      setState(() => _error = 'Enter your 4-6 digit Security PIN.');
      return;
    }

    setState(() {
      _checking = true;
      _error = null;
    });

    final ok = await widget.lockStore.verifyPin(val);
    if (!mounted) return;
    if (ok) {
      widget.onUnlocked();
      return;
    }

    _failures++;
    _pin.clear();
    if (_failures >= 5) {
      _cooldownSec = 30;
      _timer?.cancel();
      _timer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) {
          t.cancel();
          return;
        }
        setState(() {
          _cooldownSec--;
          if (_cooldownSec <= 0) {
            t.cancel();
            _failures = 0;
          }
        });
      });
    }
    setState(() {
      _checking = false;
      _error = _cooldownSec > 0
          ? 'Too many wrong attempts. Wait ${_cooldownSec}s.'
          : 'Incorrect PIN ($_failures/5).';
    });
  }

  Future<void> _confirmWipe() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: vecnaSurface,
        title: const Text('Wipe Session & Reset PIN?'),
        content: const Text(
          'This will log out of VecnaCord, clear saved tokens/cookies, and remove the PIN lock.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: vecnaRed,
              minimumSize: const Size(90, 40),
            ),
            child: const Text('Wipe'),
          ),
        ],
      ),
    );
    if (yes == true) {
      await widget.lockStore.clearPin();
      await widget.onWipeSession();
      if (mounted) widget.onUnlocked();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: vecnaBg,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(child: VecnaLogoMark(size: 72, borderRadius: 20)),
                  const SizedBox(height: 16),
                  const Text(
                    'Security Lock',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: vecnaText,
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Enter your VecnaCord PIN to access saved accounts and sets.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: vecnaMuted, fontSize: 13),
                  ),
                  const SizedBox(height: 22),
                  TextField(
                    controller: _pin,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    maxLength: 8,
                    decoration: InputDecoration(
                      labelText: 'Security PIN',
                      counterText: '',
                      errorText: _error,
                      prefixIcon: const Icon(Icons.lock_rounded),
                    ),
                    onSubmitted: (_) => _submit(),
                  ),
                  const SizedBox(height: 14),
                  FilledButton(
                    onPressed: (_checking || _cooldownSec > 0) ? null : _submit,
                    style: FilledButton.styleFrom(
                      backgroundColor: vecnaBrandBlue,
                    ),
                    child: Text(_cooldownSec > 0
                        ? 'Locked (${_cooldownSec}s)'
                        : 'Unlock'),
                  ),
                  const SizedBox(height: 14),
                  TextButton(
                    onPressed: _confirmWipe,
                    child: const Text(
                      'Forgot PIN? Wipe Session & Reset',
                      style: TextStyle(color: vecnaRed, fontSize: 12.5),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

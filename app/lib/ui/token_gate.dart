import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/discord_helpers.dart';
import '../theme.dart';
import 'discord_auth_screen.dart';
import 'vecna_logo.dart';

class TokenGate extends StatefulWidget {
  const TokenGate({
    super.key,
    required this.onToken,
    this.onOfficialLogin,
    this.showBack = false,
  });

  final Future<void> Function(String token) onToken;
  final VoidCallback? onOfficialLogin;
  final bool showBack;

  @override
  State<TokenGate> createState() => _TokenGateState();
}

class _TokenGateState extends State<TokenGate> {
  final TextEditingController _controller = TextEditingController();
  bool _busy = false;
  bool _obscure = true;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final token = sanitizeToken(_controller.text);
    if (token.isEmpty) {
      setState(() => _error = 'Please enter a token first.');
      return;
    }
    if (!isPlausibleDiscordToken(token)) {
      setState(() => _error = 'This does not look like a valid Discord token.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onToken(token);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Could not save token: $e';
      });
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final raw = data?.text;
    if (raw == null || raw.trim().isEmpty) return;
    final text = sanitizeToken(raw);
    if (text.isEmpty) return;
    _controller.text = text;
    setState(() => _error = null);
  }

  void _openEmailPasskeyLogin() {
    if (widget.onOfficialLogin != null) {
      Navigator.of(context).pop();
      widget.onOfficialLogin!();
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DiscordAuthScreen(onToken: widget.onToken),
      ),
    );
  }

  void _showTokenHelp() {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: vecnaSurface,
        title: const Text('How to get your Discord token?'),
        content: const SingleChildScrollView(
          child: Text(
            '1. Open discord.com/app in a PC browser and log into your account.\n\n'
            '2. Press Ctrl + Shift + I to open Developer Tools.\n\n'
            '3. Open the Console tab and run:\n'
            '   localStorage.getItem("token")\n\n'
            '4. Copy the token shown and paste it into VecnaCord.\n\n'
            'If localStorage returns undefined, use a trusted Discord Token Login '
            'browser extension or get the token from another PC.\n\n'
            '⚠️ Treat your token like a password. Never share it with anyone.',
            style: TextStyle(
              color: vecnaText,
              height: 1.5,
              fontSize: 13.5,
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Got it'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: widget.showBack
          ? AppBar(
              backgroundColor: vecnaBg,
              surfaceTintColor: Colors.transparent,
              title: const Text(
                'Optional Token Login',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            )
          : null,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(child: VecnaLogoMark(size: 84, borderRadius: 24)),
                  const SizedBox(height: 18),
                  const Text(
                    'vecnacord',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w500,
                      letterSpacing: -1.35,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Native app UI on phone, full Discord on PC.\nPaste your user token to sign in directly.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: vecnaMuted,
                      height: 1.45,
                      fontSize: 14.5,
                    ),
                  ),
                  const SizedBox(height: 28),
                  TextField(
                    controller: _controller,
                    obscureText: _obscure,
                    autocorrect: false,
                    enableSuggestions: false,
                    keyboardType: TextInputType.visiblePassword,
                    style: const TextStyle(fontSize: 14.5, letterSpacing: 0.2),
                    decoration: InputDecoration(
                      labelText: 'Discord User Token',
                      hintText: 'MTQ... .G... .xxxxx',
                      errorText: _error,
                      suffixIcon: IconButton(
                        tooltip: _obscure ? 'Show' : 'Hide',
                        onPressed: () => setState(() => _obscure = !_obscure),
                        icon: Icon(
                          _obscure
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                      ),
                    ),
                    onSubmitted: (_) {
                      if (!_busy) _submit();
                    },
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _busy ? null : _paste,
                          icon: const Icon(Icons.content_paste_rounded, size: 18),
                          label: const Text('Paste'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: vecnaText,
                            minimumSize: const Size.fromHeight(48),
                            side: const BorderSide(color: Color(0xFF3A3D44)),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 2,
                        child: FilledButton(
                          onPressed: _busy ? null : _submit,
                          child: _busy
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.4,
                                    color: Colors.white,
                                  ),
                                )
                              : const Text('Login with token'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      const Expanded(child: Divider(color: Color(0xFF34373E))),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Text(
                          'or',
                          style: TextStyle(
                            color: vecnaMuted.withValues(alpha: 0.8),
                            fontSize: 12,
                          ),
                        ),
                      ),
                      const Expanded(child: Divider(color: Color(0xFF34373E))),
                    ],
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _openEmailPasskeyLogin,
                    icon: const Icon(Icons.key_rounded, size: 18),
                    label: const Text('Login with Email, Password or Passkey'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: vecnaText,
                      minimumSize: const Size.fromHeight(48),
                      side: const BorderSide(color: Color(0xFF3A3D44)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Center(
                    child: TextButton.icon(
                      onPressed: _busy ? null : _showTokenHelp,
                      icon: const Icon(Icons.help_outline_rounded, size: 18),
                      label: const Text('How to get a token?'),
                      style: TextButton.styleFrom(
                        foregroundColor: vecnaMuted,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFF24262B),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFF34373E)),
                    ),
                    child: const Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.lock_outline_rounded,
                          size: 18,
                          color: vecnaGreen,
                        ),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Recommended: Use "Go to Discord (Zero-Token Login)" on the main screen '
                            'with Email + Password or QR Code. Android system WebView blocks discord.com Passkeys, '
                            'and Discord often invalidates script-injected tokens.',
                            style: TextStyle(
                              color: vecnaMuted,
                              fontSize: 12.5,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'How to get your token: Discord Web -> DevTools (Ctrl+Shift+I) -> '
                    'Console -> localStorage.getItem("token"). '
                    'Use only your own account token.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Color(0xFF7A7F88),
                      fontSize: 11.5,
                      height: 1.4,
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

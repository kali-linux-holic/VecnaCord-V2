import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/discord_helpers.dart';
import '../theme.dart';
import 'discord_auth_screen.dart';
import 'vecna_logo.dart';

class TokenGate extends StatefulWidget {
  const TokenGate({super.key, required this.onToken});

  final Future<void> Function(String token) onToken;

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
      setState(() => _error = 'Token daalo pehle.');
      return;
    }
    if (!isPlausibleDiscordToken(token)) {
      setState(() => _error = 'Ye valid Discord token nahi lag raha.');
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
        _error = 'Token save nahi hua: $e';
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
        title: const Text('Discord token kaise milega?'),
        content: const SingleChildScrollView(
          child: Text(
            '1. PC browser me discord.com/app kholo aur apne account me login karo.\n\n'
            '2. Ctrl + Shift + I dabao (Developer Tools).\n\n'
            '3. Console tab kholo aur ye chalao:\n'
            '   localStorage.getItem("token")\n\n'
            '4. Jo token dikhe, use copy karke VecnaCord me paste karo.\n\n'
            'Agar localStorage undefined aaye, to browser me Discord Token Login '
            'extension use kar sakte ho, ya kisi trusted PC se token le sakte ho.\n\n'
            '⚠️ Token apne password jaisa hota hai. Kisi ko mat dena.',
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
            child: const Text('Samajh gaya'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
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
                    'Phone par native app UI, PC par real Discord.\nApna user token daalo aur seedha login ho jao.',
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
                          'ya phir',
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
                    label: const Text('Email + Password ya Passkey se login'),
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
                      label: const Text('Token kaise milega?'),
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
                            'Token sirf is device par encrypted storage me save hota hai. '
                            'Kahin aur share mat karna. Logout par token delete ho jayega.',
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
                    'Token kaise milega: Discord app -> Settings -> Advanced -> '
                    'Developer Mode on -> Console me localStorage token. '
                    'Sirf apna hi token use karna.',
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

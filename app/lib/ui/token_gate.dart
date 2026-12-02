import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme.dart';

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
    final token = _controller.text.trim();
    if (token.isEmpty) {
      setState(() => _error = 'Token daalo pehle.');
      return;
    }
    if (!token.contains('.') || token.length < 20) {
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
    final text = data?.text?.trim();
    if (text == null || text.isEmpty) return;
    _controller.text = text;
    setState(() => _error = null);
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
                  const _Logo(),
                  const SizedBox(height: 22),
                  const Text(
                    'VecnaCord',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.6,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Discord client for phone + PC.\nApna user token daalo aur seedha login ho jao.',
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
                  const SizedBox(height: 20),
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

class _Logo extends StatelessWidget {
  const _Logo();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 82,
        height: 82,
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF7C8AFF), vecnaBlurple, vecnaBlurpleDark],
          ),
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(
              color: vecnaBlurple.withOpacity(0.35),
              blurRadius: 28,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: const Icon(
          Icons.forum_rounded,
          color: Colors.white,
          size: 40,
        ),
      ),
    );
  }
}

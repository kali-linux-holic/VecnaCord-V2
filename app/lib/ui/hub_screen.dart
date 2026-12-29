import 'package:flutter/material.dart';

import '../services/custom_sets_store.dart';
import '../theme.dart';
import 'upgrade_sets_screen.dart';
import 'use_another_set_screen.dart';
import 'vecna_logo.dart';

/// Front page shown right after the 2.0s intro animation on both Phone and PC:
/// - Go to Discord (Official Login / Passkey / QR, or active session)
/// - Upgrade Sets (create & save your own loud/clarity sets)
/// - Use Another Set (download/import someone else's set)
/// - Optional: Login with Token
class VecnaHubScreen extends StatefulWidget {
  const VecnaHubScreen({
    super.key,
    this.token,
    required this.store,
    required this.customSetsCount,
    required this.onGoToDiscord,
    required this.onOptionalTokenLogin,
    required this.onSetsChanged,
    required this.onLogout,
  });

  final String? token;
  final CustomSetsStore store;
  final int customSetsCount;
  final VoidCallback onGoToDiscord;
  final VoidCallback onOptionalTokenLogin;
  final Future<void> Function() onSetsChanged;
  final Future<void> Function() onLogout;

  @override
  State<VecnaHubScreen> createState() => _VecnaHubScreenState();
}

class _VecnaHubScreenState extends State<VecnaHubScreen> {
  Future<void> _openUpgradeSets() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => UpgradeSetsScreen(
          store: widget.store,
          token: widget.token,
        ),
      ),
    );
    await widget.onSetsChanged();
  }

  Future<void> _openUseAnotherSet() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => UseAnotherSetScreen(store: widget.store),
      ),
    );
    await widget.onSetsChanged();
  }

  @override
  Widget build(BuildContext context) {
    final loggedIn = widget.token != null && widget.token!.isNotEmpty;
    return Scaffold(
      backgroundColor: vecnaBg,
      appBar: AppBar(
        backgroundColor: vecnaBg,
        surfaceTintColor: Colors.transparent,
        actions: [
          if (loggedIn)
            TextButton.icon(
              onPressed: widget.onLogout,
              icon: const Icon(Icons.logout_rounded, size: 18, color: vecnaRed),
              label: const Text('Logout', style: TextStyle(color: vecnaRed)),
            ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(child: VecnaLogoMark(size: 74, borderRadius: 20)),
                  const SizedBox(height: 14),
                  const Text(
                    'vecnacord',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w500,
                      letterSpacing: -1.2,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    widget.customSetsCount > 0
                        ? '${widget.customSetsCount} custom loud sets ready in your draggable panel'
                        : 'Official Login · Passkey · Ultra-Loud DSP Engine',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: vecnaMuted, fontSize: 13.5),
                  ),
                  const SizedBox(height: 28),
                  FilledButton.icon(
                    onPressed: widget.onGoToDiscord,
                    style: FilledButton.styleFrom(
                      backgroundColor: vecnaBrandBlue,
                      minimumSize: const Size.fromHeight(58),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    icon: const Icon(Icons.arrow_forward_rounded),
                    label: Text(
                      loggedIn
                          ? 'Go to Discord'
                          : 'Go to Discord (Official / Passkey)',
                      style: const TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  _HubCard(
                    icon: Icons.tune_rounded,
                    accent: const Color(0xFFE11D38),
                    title: 'Upgrade Sets',
                    subtitle:
                        'Create your own custom loud & clarity sets and save them to the draggable panel.',
                    onTap: _openUpgradeSets,
                  ),
                  const SizedBox(height: 12),
                  _HubCard(
                    icon: Icons.download_rounded,
                    accent: vecnaBlurple,
                    title: 'Use Another Set',
                    subtitle:
                        'Download someone else\'s set via Share Code or URL and add it to your panel.',
                    onTap: _openUseAnotherSet,
                  ),
                  const SizedBox(height: 18),
                  Center(
                    child: TextButton.icon(
                      onPressed: widget.onOptionalTokenLogin,
                      icon: const Icon(Icons.key_rounded, size: 17),
                      label: Text(
                        loggedIn
                            ? 'Optional: Switch Account via Token'
                            : 'Optional: Login with Token',
                      ),
                      style: TextButton.styleFrom(foregroundColor: vecnaMuted),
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

class _HubCard extends StatelessWidget {
  const _HubCard({
    required this.icon,
    required this.accent,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color accent;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: vecnaSurface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: accent.withValues(alpha: 0.4)),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(icon, color: accent, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: vecnaText,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: vecnaMuted,
                        fontSize: 12,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: vecnaMuted),
            ],
          ),
        ),
      ),
    );
  }
}

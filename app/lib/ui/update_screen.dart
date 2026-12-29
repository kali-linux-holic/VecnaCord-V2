import 'dart:io';

import 'package:flutter/material.dart';

import '../services/update_service.dart';
import '../theme.dart';
import 'vecna_logo.dart';

/// Full-screen blocking gate shown when an update is mandatory.
/// The app cannot be used until the user installs the required version.
class MandatoryUpdateScreen extends StatefulWidget {
  const MandatoryUpdateScreen({
    super.key,
    required this.info,
    required this.onRecheck,
  });

  final UpdateInfo info;
  final Future<void> Function() onRecheck;

  @override
  State<MandatoryUpdateScreen> createState() => _MandatoryUpdateScreenState();
}

class _MandatoryUpdateScreenState extends State<MandatoryUpdateScreen> {
  final UpdateService _service = UpdateService();
  bool _downloading = false;
  double _progress = 0.0;
  String? _error;

  Future<void> _startUpdate() async {
    setState(() {
      _downloading = true;
      _progress = 0.0;
      _error = null;
    });
    try {
      await _service.installUpdate(
        widget.info,
        onProgress: (p) {
          if (!mounted) return;
          setState(() => _progress = p);
        },
      );
      if (mounted && Platform.isAndroid) {
        setState(() => _downloading = false);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _error = 'Update download failed: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: vecnaBg,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(26),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 430),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Center(child: VecnaLogoMark(size: 74, borderRadius: 20)),
                    const SizedBox(height: 18),
                    const Text(
                      'UPDATE REQUIRED',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.5,
                        color: vecnaRed,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Current: v$kCurrentVersion+$kCurrentBuildNumber  ->  Latest: v${widget.info.latestVersion}+${widget.info.latestBuild}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: vecnaText,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: vecnaSurface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: vecnaRed.withValues(alpha: 0.45)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'A mandatory VecnaCord update is required to continue using the app.',
                            style: TextStyle(
                              color: vecnaText,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (widget.info.notes.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text(
                              widget.info.notes,
                              style: const TextStyle(color: vecnaMuted, fontSize: 12.5),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (_downloading && Platform.isWindows) ...[
                      const SizedBox(height: 18),
                      LinearProgressIndicator(
                        value: _progress > 0 ? _progress : null,
                        color: vecnaBrandBlue,
                        backgroundColor: vecnaSurface,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _progress > 0
                            ? 'Downloading update... ${(_progress * 100).round()}%'
                            : 'Connecting to update server...',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: vecnaMuted, fontSize: 12),
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: vecnaRed, fontSize: 12.5),
                      ),
                    ],
                    const SizedBox(height: 22),
                    FilledButton.icon(
                      onPressed: _downloading ? null : _startUpdate,
                      style: FilledButton.styleFrom(
                        backgroundColor: vecnaBrandBlue,
                        minimumSize: const Size.fromHeight(54),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      icon: const Icon(Icons.system_update_alt_rounded),
                      label: Text(
                        _downloading
                            ? 'Updating...'
                            : (Platform.isWindows
                                ? 'Download & Install Update'
                                : 'Download APK Update'),
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: _downloading ? null : widget.onRecheck,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: vecnaText,
                        side: const BorderSide(color: vecnaSurfaceHigh),
                        minimumSize: const Size.fromHeight(46),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('Check Again'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showManualUpdateDialog(BuildContext context) async {
  final service = UpdateService();
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const AlertDialog(
      backgroundColor: vecnaSurface,
      content: Row(
        children: [
          SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
          SizedBox(width: 14),
          Text('Checking for updates...'),
        ],
      ),
    ),
  );

  final info = await service.checkForUpdate();
  if (!context.mounted) return;
  Navigator.of(context).pop();

  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: vecnaSurface,
      title: Text(info.hasUpdate ? 'Update Available' : 'App Up to Date'),
      content: Text(
        info.hasUpdate
            ? 'New version v${info.latestVersion}+${info.latestBuild} is available.\n\n${info.notes}'
            : 'You are running the latest version (v$kCurrentVersion+$kCurrentBuildNumber).',
        style: const TextStyle(color: vecnaMuted, fontSize: 13),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Close'),
        ),
        if (info.hasUpdate)
          FilledButton(
            onPressed: () async {
              Navigator.of(ctx).pop();
              try {
                await service.installUpdate(info);
              } catch (_) {}
            },
            style: FilledButton.styleFrom(backgroundColor: vecnaBrandBlue),
            child: const Text('Update Now'),
          ),
      ],
    ),
  );
}

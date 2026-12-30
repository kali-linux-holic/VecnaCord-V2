import 'dart:convert';
import 'dart:io';

import 'package:flutter_inappwebview/flutter_inappwebview.dart'
    show InAppBrowser, WebUri;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

const String kCurrentVersion = '2.0.7';
const int kCurrentBuildNumber = 10;

const String kVersionManifestUrl =
    'https://raw.githubusercontent.com/kali-linux-holic/VecnaCord-V2/main/version.json';

class UpdateInfo {
  const UpdateInfo({
    required this.latestVersion,
    required this.latestBuild,
    required this.minRequiredBuild,
    required this.forceUpdate,
    required this.notes,
    required this.windowsInstallerUrl,
    required this.androidApkUrl,
    required this.fromCache,
  });

  final String latestVersion;
  final int latestBuild;
  final int minRequiredBuild;
  final bool forceUpdate;
  final String notes;
  final String windowsInstallerUrl;
  final String androidApkUrl;
  final bool fromCache;

  bool get hasUpdate => latestBuild > kCurrentBuildNumber;

  bool get isMandatory =>
      kCurrentBuildNumber < minRequiredBuild ||
      (forceUpdate && hasUpdate);
}

class UpdateService {
  static const _cacheKey = 'vecna_cached_min_build_v1';
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  Future<int> _readCachedMinBuild() async {
    try {
      final raw = await _storage.read(key: _cacheKey);
      return int.tryParse(raw ?? '') ?? 0;
    } catch (_) {
      return 0;
    }
  }

  Future<void> _saveCachedMinBuild(int minBuild) async {
    try {
      await _storage.write(key: _cacheKey, value: minBuild.toString());
    } catch (_) {}
  }

  Future<UpdateInfo> checkForUpdate() async {
    final cachedMin = await _readCachedMinBuild();
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final ts = DateTime.now().millisecondsSinceEpoch;
      final uri = Uri.parse('$kVersionManifestUrl?t=$ts');
      final req = await client.getUrl(uri).timeout(const Duration(seconds: 6));
      req.headers.set('Cache-Control', 'no-cache');
      final res = await req.close().timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final body = await utf8.decoder.bind(res).join().timeout(const Duration(seconds: 6));
        final decoded = jsonDecode(body);
        if (decoded is Map<String, dynamic>) {
          final latestVersion = (decoded['latestVersion'] ?? kCurrentVersion).toString();
          final latestBuild = (decoded['latestBuild'] is num)
              ? (decoded['latestBuild'] as num).toInt()
              : kCurrentBuildNumber;
          final minReq = (decoded['minRequiredBuild'] is num)
              ? (decoded['minRequiredBuild'] as num).toInt()
              : kCurrentBuildNumber;
          final force = decoded['forceUpdate'] == true;
          final effectiveMin = force && latestBuild > minReq ? latestBuild : minReq;
          if (effectiveMin > cachedMin) {
            await _saveCachedMinBuild(effectiveMin);
          }
          return UpdateInfo(
            latestVersion: latestVersion,
            latestBuild: latestBuild,
            minRequiredBuild: effectiveMin > cachedMin ? effectiveMin : cachedMin,
            forceUpdate: force,
            notes: (decoded['notes'] ?? '').toString(),
            windowsInstallerUrl: (decoded['windowsInstallerUrl'] ??
                    'https://github.com/kali-linux-holic/VecnaCord-V2/releases/latest/download/VecnaCord-Setup.exe')
                .toString(),
            androidApkUrl: (decoded['androidApkUrl'] ??
                    'https://github.com/kali-linux-holic/VecnaCord-V2/releases/latest/download/VecnaCord-Android.apk')
                .toString(),
            fromCache: false,
          );
        }
      }
    } catch (_) {
    } finally {
      client.close(force: true);
    }

    return UpdateInfo(
      latestVersion: kCurrentVersion,
      latestBuild: cachedMin > kCurrentBuildNumber ? cachedMin : kCurrentBuildNumber,
      minRequiredBuild: cachedMin,
      forceUpdate: cachedMin > kCurrentBuildNumber,
      notes: 'Update required before using VecnaCord.',
      windowsInstallerUrl:
          'https://github.com/kali-linux-holic/VecnaCord-V2/releases/latest/download/VecnaCord-Setup.exe',
      androidApkUrl:
          'https://github.com/kali-linux-holic/VecnaCord-V2/releases/latest/download/VecnaCord-Android.apk',
      fromCache: true,
    );
  }

  Future<void> installUpdate(
    UpdateInfo info, {
    void Function(double progress)? onProgress,
  }) async {
    final targetUrl = Platform.isWindows ? info.windowsInstallerUrl : info.androidApkUrl;
    final parsed = Uri.tryParse(targetUrl);
    if (parsed == null || parsed.scheme.toLowerCase() != 'https') {
      throw const FormatException('Invalid HTTPS update URL');
    }

    if (Platform.isAndroid) {
      await InAppBrowser.openWithSystemBrowser(url: WebUri(targetUrl));
      return;
    }

    if (Platform.isWindows) {
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
      try {
        final req = await client.getUrl(parsed).timeout(const Duration(seconds: 15));
        final res = await req.close().timeout(const Duration(seconds: 30));
        if (res.statusCode < 200 || res.statusCode >= 300) {
          throw HttpException('Download failed (${res.statusCode})');
        }
        final total = res.contentLength;
        final outPath = '${Directory.systemTemp.path}${Platform.pathSeparator}VecnaCord-Setup-Update.exe';
        final outFile = File(outPath);
        final sink = outFile.openWrite();
        var received = 0;
        await for (final chunk in res) {
          sink.add(chunk);
          received += chunk.length;
          if (total > 0) {
            onProgress?.call((received / total).clamp(0.0, 1.0));
          }
        }
        await sink.flush();
        await sink.close();

        await Process.start(
          outPath,
          const ['/SILENT', '/CLOSEAPPLICATIONS'],
          mode: ProcessStartMode.detached,
        );
        exit(0);
      } finally {
        client.close(force: true);
      }
    }
  }
}

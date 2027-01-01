import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

const String kCurrentVersion = '2.2.4';
const int kCurrentBuildNumber = 26;

const String kVersionManifestUrl = 'https://vecna-cord.bond/version.json';
const List<String> kVersionManifestUrls = <String>[
  'https://vecna-cord.bond/version.json',
  'https://raw.githubusercontent.com/kali-linux-holic/VecnaCord-V2/main/version.json',
];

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

class UpdatePermissionException implements Exception {
  const UpdatePermissionException(this.message);
  final String message;

  @override
  String toString() => message;
}

class UpdateService {
  static const _channel = MethodChannel('com.vecna.vecnacord/updater');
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

  Future<UpdateInfo> cachedFallback() async {
    final cachedMin = await _readCachedMinBuild();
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

  Future<UpdateInfo> checkForUpdate() async {
    final cachedMin = await _readCachedMinBuild();
    final ts = DateTime.now().millisecondsSinceEpoch;
    for (final baseUrl in kVersionManifestUrls) {
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
      try {
        final uri = Uri.parse('$baseUrl?t=$ts');
        final req = await client.getUrl(uri).timeout(const Duration(seconds: 5));
        req.headers.set('Cache-Control', 'no-cache');
        final res = await req.close().timeout(const Duration(seconds: 5));
        if (res.statusCode == 200) {
          final body = await utf8.decoder.bind(res).join().timeout(const Duration(seconds: 12));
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

  Future<void> _downloadFile(
    Uri uri,
    File outFile, {
    void Function(double progress)? onProgress,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(uri).timeout(const Duration(seconds: 20));
      req.headers.set('User-Agent', 'VecnaCord-Updater');
      final res = await req.close().timeout(const Duration(seconds: 30));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw HttpException('Download failed (${res.statusCode})');
      }
      final total = res.contentLength;
      if (outFile.existsSync()) {
        outFile.deleteSync();
      }
      final sink = outFile.openWrite();
      var received = 0;
      try {
        await for (final chunk in res) {
          sink.add(chunk);
          received += chunk.length;
          if (total > 0) {
            onProgress?.call((received / total).clamp(0.0, 1.0));
          }
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
    } finally {
      client.close(force: true);
    }
  }

  Future<void> installUpdate(
    UpdateInfo info, {
    void Function(double progress)? onProgress,
    void Function(String status)? onStatus,
  }) async {
    final targetUrl = Platform.isWindows ? info.windowsInstallerUrl : info.androidApkUrl;
    final parsed = Uri.tryParse(targetUrl);
    if (parsed == null || parsed.scheme.toLowerCase() != 'https') {
      throw const FormatException('Invalid HTTPS update URL');
    }

    if (Platform.isAndroid) {
      final canInstall =
          await _channel.invokeMethod<bool>('canRequestPackageInstalls') ?? false;
      if (!canInstall) {
        await _channel.invokeMethod<void>('openInstallPermissionSettings');
        throw const UpdatePermissionException(
          'Allow "Install unknown apps" for VecnaCord in Settings, then tap Update Now again.',
        );
      }
      final cacheDir = await _channel.invokeMethod<String>('getCacheDir');
      final dirPath = (cacheDir != null && cacheDir.isNotEmpty)
          ? cacheDir
          : Directory.systemTemp.path;
      final apkPath = '$dirPath${Platform.pathSeparator}VecnaCord-Update.apk';

      onStatus?.call('Downloading update...');
      await _downloadFile(parsed, File(apkPath), onProgress: onProgress);

      onStatus?.call('Starting update installer...');
      await _channel.invokeMethod<void>('installApk', {'path': apkPath});
      return;
    }

    if (Platform.isWindows) {
      final outPath =
          '${Directory.systemTemp.path}${Platform.pathSeparator}VecnaCord-Setup-Update.exe';
      onStatus?.call('Downloading update...');
      await _downloadFile(parsed, File(outPath), onProgress: onProgress);

      onStatus?.call('Installing update...');
      await Process.start(
        outPath,
        const ['/SILENT', '/CLOSEAPPLICATIONS'],
        mode: ProcessStartMode.detached,
      );
      exit(0);
    }
  }
}

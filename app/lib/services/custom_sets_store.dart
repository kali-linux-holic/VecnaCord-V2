import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class CustomSet {
  const CustomSet({
    required this.id,
    required this.name,
    this.author = 'You',
    this.mic = 8.0,
    this.makeup = 2.4,
    this.bass = 6.0,
    this.clarity = 8.0,
    this.gateDb = -50.0,
    this.out = 2.5,
    this.vecnaOg = true,
    this.godmode = true,
    this.clarityEq = true,
    this.noiseGate = true,
    this.deEsser = true,
    this.studioAir = true,
    this.wider = false,
    this.quickHaas = false,
    this.bassPunch = true,
    this.subBass = false,
    this.megaphone = false,
    this.pitchProof = false,
    this.reverb = false,
    this.limiter = true,
    this.isSpecial = false,
    this.extra = const <String, dynamic>{},
  });

  final String id;
  final String name;
  final String author;
  final double mic;
  final double makeup;
  final double bass;
  final double clarity;
  final double gateDb;
  final double out;
  final bool vecnaOg;
  final bool godmode;
  final bool clarityEq;
  final bool noiseGate;
  final bool deEsser;
  final bool studioAir;
  final bool wider;
  final bool quickHaas;
  final bool bassPunch;
  final bool subBass;
  final bool megaphone;
  final bool pitchProof;
  final bool reverb;
  final bool limiter;
  final bool isSpecial;
  final Map<String, dynamic> extra;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'author': author,
        'mic': mic,
        'makeup': makeup,
        'bass': bass,
        'clarity': clarity,
        'gateDb': gateDb,
        'out': out,
        'vecnaOg': vecnaOg,
        'godmode': godmode,
        'clarityEq': clarityEq,
        'noiseGate': noiseGate,
        'deEsser': deEsser,
        'studioAir': studioAir,
        'wider': wider,
        'quickHaas': quickHaas,
        'bassPunch': bassPunch,
        'subBass': subBass,
        'megaphone': megaphone,
        'pitchProof': pitchProof,
        'reverb': reverb,
        'limiter': limiter,
        if (isSpecial) 'special': true,
        if (extra.isNotEmpty) 'extra': extra,
      };

  static CustomSet fromJson(Map<String, dynamic> json, {String? overrideId}) {
    double numOr(String k, double fallback, double min, double max) {
      final v = json[k];
      return (v is num ? v.toDouble() : fallback).clamp(min, max);
    }

    bool boolOr(String k, bool fallback) {
      final v = json[k];
      return v is bool ? v : fallback;
    }

    final rawName = (json['name']?.toString() ?? '')
        .replaceAll(RegExp(r'''[<>"'`]'''), '')
        .trim();
    final rawAuthor = (json['author']?.toString() ?? 'You')
        .replaceAll(RegExp(r'''[<>"'`]'''), '')
        .trim();
    final idStr = (json['id']?.toString() ?? '').trim();
    final isSpec = json['special'] == true ||
        json['isSpecial'] == true ||
        idStr.startsWith('vecna_special_');

    return CustomSet(
      id: overrideId ??
          (idStr.isNotEmpty
              ? idStr
              : DateTime.now().microsecondsSinceEpoch.toString()),
      name: rawName.isEmpty ? 'CUSTOM SET' : rawName,
      author: rawAuthor.isEmpty ? 'You' : rawAuthor,
      mic: numOr('mic', 11.0, 0.5, 36.0),
      makeup: numOr('makeup', 3.0, 1.0, 6.0),
      bass: numOr('bass', 6.0, -6.0, 16.0),
      clarity: numOr('clarity', 8.0, 0.0, 12.0),
      gateDb: numOr('gateDb', -50.0, -65.0, -22.0),
      out: numOr('out', 2.5, 1.0, 5.0),
      vecnaOg: boolOr('vecnaOg', true),
      godmode: boolOr('godmode', true),
      clarityEq: boolOr('clarityEq', true),
      noiseGate: boolOr('noiseGate', true),
      deEsser: boolOr('deEsser', true),
      studioAir: boolOr('studioAir', true),
      wider: boolOr('wider', false),
      quickHaas: boolOr('quickHaas', false),
      bassPunch: boolOr('bassPunch', true),
      subBass: boolOr('subBass', false),
      megaphone: boolOr('megaphone', false),
      pitchProof: boolOr('pitchProof', false),
      reverb: boolOr('reverb', false),
      limiter: boolOr('limiter', true),
      isSpecial: isSpec,
      extra: json['extra'] is Map
          ? Map<String, dynamic>.from(json['extra'] as Map)
          : const <String, dynamic>{},
    );
  }

  String encodeShareCode() {
    final jsonStr = jsonEncode(toJson());
    return 'VECNASET1:${base64UrlEncode(utf8.encode(jsonStr))}';
  }

  static CustomSet? tryDecode(String rawInput) {
    final text = rawInput.trim();
    if (text.isEmpty) return null;
    try {
      String jsonText = text;
      final markerIdx = text.indexOf('VECNASET1:');
      if (markerIdx >= 0) {
        final tail = text.substring(markerIdx + 'VECNASET1:'.length).trim();
        final token = tail.split(RegExp(r'\s+')).first;
        jsonText = utf8.decode(base64Url.decode(base64.normalize(token)));
      }
      final decoded = jsonDecode(jsonText);
      if (decoded is Map) {
        return fromJson(
          Map<String, dynamic>.from(decoded),
          overrideId: 'imp_${DateTime.now().microsecondsSinceEpoch}',
        );
      }
    } catch (_) {}
    return null;
  }
}

class CustomSetsStore {
  static const _key = 'vecnacord_custom_sets_v1';

  final FlutterSecureStorage _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  Future<List<CustomSet>> readAll() async {
    try {
      final raw = await _storage.read(key: _key);
      if (raw == null || raw.trim().isEmpty) return <CustomSet>[];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <CustomSet>[];
      return decoded
          .whereType<Map>()
          .map((e) => CustomSet.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return <CustomSet>[];
    }
  }

  Future<void> saveAll(List<CustomSet> sets) async {
    final encoded = jsonEncode(sets.map((s) => s.toJson()).toList());
    await _storage.write(key: _key, value: encoded);
  }

  Future<List<CustomSet>> addOrReplace(CustomSet set) async {
    final current = await readAll();
    final idx = current.indexWhere((s) => s.id == set.id);
    if (idx >= 0) {
      current[idx] = set;
    } else {
      current.insert(0, set);
    }
    await saveAll(current);
    return current;
  }

  Future<List<CustomSet>> deleteById(String id) async {
    final current = await readAll();
    current.removeWhere((s) => s.id == id);
    await saveAll(current);
    return current;
  }

  /// Downloads/exports a set as a `.vecnaset.json` file to the user's
  /// Downloads folder (or safe fallback) and returns the full file path.
  Future<String> downloadSetToFile(CustomSet set) async {
    final safeName = set.name
        .replaceAll(RegExp(r'[^a-zA-Z0-9_\- ]'), '')
        .trim()
        .replaceAll(RegExp(r'\s+'), '_');
    final fileName =
        '${safeName.isEmpty ? 'vecna_set' : safeName}.vecnaset.json';

    Directory targetDir;
    if (Platform.isWindows) {
      final home = Platform.environment['USERPROFILE'] ?? '.';
      targetDir = Directory('$home${Platform.pathSeparator}Downloads'
          '${Platform.pathSeparator}VecnaCord Sets');
    } else if (Platform.isAndroid) {
      final androidDownloads = Directory('/storage/emulated/0/Download/VecnaCord Sets');
      targetDir = androidDownloads;
    } else {
      targetDir = Directory('${Directory.systemTemp.path}'
          '${Platform.pathSeparator}VecnaCord Sets');
    }

    try {
      await targetDir.create(recursive: true);
      final file = File('${targetDir.path}${Platform.pathSeparator}$fileName');
      const encoder = JsonEncoder.withIndent('  ');
      await file.writeAsString(encoder.convert(set.toJson()), flush: true);
      return file.path;
    } catch (_) {
      final fallbackDir = Directory(
        '${Directory.systemTemp.path}${Platform.pathSeparator}VecnaCord Sets',
      );
      await fallbackDir.create(recursive: true);
      final file = File('${fallbackDir.path}${Platform.pathSeparator}$fileName');
      const encoder = JsonEncoder.withIndent('  ');
      await file.writeAsString(encoder.convert(set.toJson()), flush: true);
      return file.path;
    }
  }

  Future<CustomSet?> downloadFromUrl(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl.trim());
    // Enforce HTTPS only to prevent MITM tampering with downloaded sets.
    if (uri == null || uri.scheme.toLowerCase() != 'https') {
      return null;
    }
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client.getUrl(uri).timeout(const Duration(seconds: 12));
      final res = await req.close().timeout(const Duration(seconds: 12));
      if (res.statusCode < 200 || res.statusCode >= 300) return null;
      final body =
          await utf8.decoder.bind(res).join().timeout(const Duration(seconds: 12));
      return CustomSet.tryDecode(body);
    } finally {
      client.close(force: true);
    }
  }
}

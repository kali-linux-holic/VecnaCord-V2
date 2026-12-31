import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import 'app.dart';
import 'services/android_discord_bridge.dart';
import 'services/windows_webview_env.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isWindows) {
    unawaited(WindowsWebViewManager.ensureEnvironment());
  } else if (Platform.isAndroid) {
    unawaited(AndroidDiscordBridge.instance.warmUp());
  }
  runApp(const VecnaCordApp());
}

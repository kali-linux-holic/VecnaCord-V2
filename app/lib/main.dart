import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import 'app.dart';
import 'services/windows_webview_env.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isWindows) {
    unawaited(WindowsWebViewManager.ensureEnvironment());
  }
  runApp(const VecnaCordApp());
}

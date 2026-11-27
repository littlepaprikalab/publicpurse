// Loads the app's bundled fonts into a widget test, so text is measured as it is in the
// app. Without it, the test font draws every character as a square: wider than real type
// (so a row can look too wide when it isn't) and shorter (so a column can look fine when,
// with Source Serif or Caveat, it would overflow). Layout checks should use real metrics.
import 'dart:io';

import 'package:flutter/services.dart';

/// Every family and file listed under `fonts:` in pubspec.yaml.
Future<void> loadAppFonts() async {
  final families = <String, List<String>>{};
  String? family;
  for (final line in File('pubspec.yaml').readAsLinesSync()) {
    final f = RegExp(r'^\s*- family:\s*(.+?)\s*$').firstMatch(line);
    if (f != null) {
      family = f.group(1)!;
      families[family] = [];
      continue;
    }
    final a = RegExp(r'^\s*- asset:\s*(assets/fonts/\S+)\s*$').firstMatch(line);
    if (a != null && family != null) families[family]!.add(a.group(1)!);
  }
  for (final MapEntry(key: name, value: files) in families.entries) {
    final loader = FontLoader(name);
    for (final file in files) {
      loader.addFont(Future.value(ByteData.sublistView(File(file).readAsBytesSync())));
    }
    await loader.load();
  }
}

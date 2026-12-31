import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

class SettingsStore {
  static const _fileName = 'podplay_settings.json';

  Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/$_fileName');
  }

  Future<Map<String, dynamic>> load() async {
    try {
      final file = await _file();
      if (!await file.exists()) return <String, dynamic>{};
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
      return <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  Future<void> save(Map<String, dynamic> data) async {
    try {
      final file = await _file();
      await file.parent.create(recursive: true);
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(const JsonEncoder.withIndent('  ').convert(data));
      await tmp.rename(file.path);
    } catch (_) {

    }
  }
}

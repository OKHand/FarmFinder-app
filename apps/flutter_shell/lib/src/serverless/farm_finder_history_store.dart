import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

abstract class FarmFinderHistoryStore {
  Future<List<Map<String, dynamic>>> load();
  Future<void> save(List<Map<String, dynamic>> items);
}

class MemoryFarmFinderHistoryStore implements FarmFinderHistoryStore {
  List<Map<String, dynamic>> _items = [];

  @override
  Future<List<Map<String, dynamic>>> load() async {
    return _deepCopyList(_items);
  }

  @override
  Future<void> save(List<Map<String, dynamic>> items) async {
    _items = _deepCopyList(items);
  }

  static List<Map<String, dynamic>> _deepCopyList(
    List<Map<String, dynamic>> items,
  ) {
    final encoded = jsonEncode(items);
    final decoded = jsonDecode(encoded);
    if (decoded is! List) return [];
    return decoded
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }
}

/// Persists FarmFinder search history and collected results in an app-private
/// local JSON file (Android `filesDir`, Windows `%LOCALAPPDATA%\FarmFinder`),
/// avoiding Windows Credential Manager's 2,560-byte secret size limit.
class FileFarmFinderHistoryStore implements FarmFinderHistoryStore {
  FileFarmFinderHistoryStore({
    required this.storageKey,
    Future<String?> Function()? directoryResolver,
  }) : _directoryResolver = directoryResolver;

  static const _channel = MethodChannel('hangyeol/background_search');

  final String storageKey;
  final Future<String?> Function()? _directoryResolver;
  String? _cachedDirPath;

  String get _fileName {
    final digest = sha256.convert(utf8.encode(storageKey)).toString();
    return 'farmfinder_history_${digest.substring(0, 16)}.json';
  }

  Future<String?> _resolveDirectoryPath() async {
    if (_cachedDirPath != null && _cachedDirPath!.isNotEmpty) {
      return _cachedDirPath;
    }
    if (_directoryResolver != null) {
      final resolved = await _directoryResolver();
      if (resolved != null && resolved.trim().isNotEmpty) {
        _cachedDirPath = resolved.trim();
        return _cachedDirPath;
      }
      return null;
    }
    if (kIsWeb) return null;
    if (Platform.environment.containsKey('FLUTTER_TEST')) return null;
    try {
      if (Platform.isAndroid) {
        final dir = await _channel.invokeMethod<String>('getFilesDir');
        if (dir != null && dir.trim().isNotEmpty) {
          _cachedDirPath = dir.trim();
          return _cachedDirPath;
        }
        return null;
      }
      if (Platform.isWindows) {
        final base = Platform.environment['LOCALAPPDATA'] ??
            Platform.environment['APPDATA'];
        if (base != null && base.trim().isNotEmpty) {
          _cachedDirPath = '${base.trim()}\\FarmFinder';
          return _cachedDirPath;
        }
        return null;
      }
      final xdg = Platform.environment['XDG_DATA_HOME'];
      if (xdg != null && xdg.trim().isNotEmpty) {
        _cachedDirPath = '${xdg.trim()}/farmfinder';
        return _cachedDirPath;
      }
      final home = Platform.environment['HOME'];
      if (home != null && home.trim().isNotEmpty) {
        _cachedDirPath = '${home.trim()}/.local/share/farmfinder';
        return _cachedDirPath;
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  Future<File?> _resolveFile() async {
    final dirPath = await _resolveDirectoryPath();
    if (dirPath == null || dirPath.isEmpty) return null;
    final dir = Directory(dirPath);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return File('${dir.path}${Platform.pathSeparator}$_fileName');
  }

  @override
  Future<List<Map<String, dynamic>>> load() async {
    try {
      final file = await _resolveFile();
      if (file == null || !await file.exists()) return [];
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return [];
      final decoded = jsonDecode(raw);
      final list = decoded is Map
          ? decoded['items']
          : (decoded is List ? decoded : null);
      if (list is! List) return [];
      return list
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } catch (_) {
      return [];
    }
  }

  @override
  Future<void> save(List<Map<String, dynamic>> items) async {
    try {
      final file = await _resolveFile();
      if (file == null) return;
      final payload = jsonEncode({
        'version': 1,
        'savedAt': DateTime.now().toIso8601String(),
        'items': items,
      });
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(payload, flush: true);
      try {
        await tmp.rename(file.path);
      } catch (_) {
        await file.writeAsString(payload, flush: true);
        if (await tmp.exists()) {
          await tmp.delete();
        }
      }
    } catch (_) {
      // Persistence is best-effort; never interrupt active searches.
    }
  }
}

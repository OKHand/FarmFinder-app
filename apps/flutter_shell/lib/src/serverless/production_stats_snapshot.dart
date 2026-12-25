import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const Map<String, String> kSnapshotSidoToSgisCode = <String, String>{
  '서울특별시': '11',
  '부산광역시': '21',
  '대구광역시': '22',
  '인천광역시': '23',
  '광주광역시': '24',
  '대전광역시': '25',
  '울산광역시': '26',
  '세종특별자치시': '29',
  '경기도': '31',
  '강원특별자치도': '32',
  '충청북도': '33',
  '충청남도': '34',
  '전북특별자치도': '35',
  '전라남도': '36',
  '경상북도': '37',
  '경상남도': '38',
  '제주특별자치도': '39',
};

const List<String> _kSnapshotDefaultCrops = <String>[
  '대파',
  '고추',
  '배추',
  '무',
  '양파',
  '마늘',
  '오이',
  '토마토',
  '딸기',
  '수박',
  '참외',
  '호박',
  '시금치',
  '상추',
  '사과',
  '배',
  '포도',
  '복숭아',
  '감귤',
  '감자',
  '고구마',
];

const List<String> _kCropModifiers = <String>[
  '노지봄',
  '노지가을',
  '시설봄',
  '시설가을',
  '노지',
  '시설',
  '하우스',
  '비닐하우스',
  '봄',
  '여름',
  '가을',
  '겨울',
  '고랭지',
  '조생',
  '중만생',
  '만생',
  '백다다기',
  '다다기',
  '취청',
  '가시',
  '방울',
  '대추형',
  '일반',
  '완숙',
  '건',
  '풋',
  '붉은',
  '홍',
  '청',
  '백',
  '흑',
  '찰',
  '단',
  '왕',
  '알',
  '햇',
];

const Set<String> _kAggregateCropWords = <String>{
  '계',
  '합계',
  '소계',
  '전체',
  '총계',
  '기타',
  '채소',
  '채소류',
  '과수',
  '과실',
  '과실류',
  '식량작물',
  '특용작물',
  '엽채류',
  '엽경채류',
  '과채류',
  '근채류',
  '조미채소',
  '조미채소류',
  '양채류',
  '화훼',
  '화초작물',
  '기타작물',
  '기타채소',
  '기타과수',
  '기타채소류',
};

class SnapshotCropMatch {
  const SnapshotCropMatch({
    required this.matched,
    required this.score,
    required this.cleanName,
  });

  final bool matched;
  final int score;
  final String cleanName;
}

final RegExp _kSnapWhitespaceRe = RegExp(r'\s+');
final RegExp _kSnapParenRe = RegExp(r'\([^)]*\)');
final RegExp _kSnapAlliumRe = RegExp(r'^(대파|쪽파|실파)$');
final RegExp _kSnapSplitRe = RegExp(r'[·,/]');

Map<String, dynamic>? _inflateGzipJsonMap(Uint8List bytes) {
  final inflated = gzip.decode(bytes);
  final decoded = jsonDecode(utf8.decode(inflated));
  if (decoded is Map<String, dynamic>) return decoded;
  if (decoded is Map) return Map<String, dynamic>.from(decoded);
  return null;
}

/// Exact Dart port of farmfinder.gs `ffKosisCropNameMatches_` for consistent crop matching.
SnapshotCropMatch matchSnapshotCropName(String label, String query) {
  final q = query
      .replaceAll(_kSnapWhitespaceRe, '')
      .replaceAll(_kSnapParenRe, '')
      .trim()
      .toLowerCase();
  if (q.isEmpty) {
    return const SnapshotCropMatch(matched: false, score: 0, cleanName: '');
  }
  final rawLabel = label.trim();
  final base = rawLabel
      .replaceAll(_kSnapParenRe, '')
      .replaceAll(_kSnapWhitespaceRe, '')
      .trim();
  final low = base.toLowerCase();
  if (low.isEmpty) {
    return const SnapshotCropMatch(matched: false, score: 0, cleanName: '');
  }
  if (_kAggregateCropWords.contains(low) && low != q) {
    return SnapshotCropMatch(matched: false, score: 0, cleanName: base);
  }
  if (low == q) {
    return SnapshotCropMatch(matched: true, score: 100, cleanName: base);
  }

  var stripped = low;
  var changed = true;
  while (changed) {
    changed = false;
    for (final mod in _kCropModifiers) {
      if (q.startsWith(mod)) continue;
      if (stripped.startsWith(mod) && stripped.length > mod.length) {
        stripped = stripped.substring(mod.length);
        changed = true;
        break;
      }
    }
  }
  if (stripped == q) {
    return SnapshotCropMatch(matched: true, score: 90, cleanName: base);
  }
  if (q == '파' && _kSnapAlliumRe.hasMatch(stripped)) {
    return SnapshotCropMatch(matched: true, score: 85, cleanName: base);
  }
  for (final part in low.split(_kSnapSplitRe)) {
    if (part.trim() == q) {
      return SnapshotCropMatch(matched: true, score: 82, cleanName: base);
    }
  }
  return SnapshotCropMatch(matched: false, score: 0, cleanName: base);
}

/// Loads compact gzipped nationwide crop production snapshots bundled in `assets/stats/`
/// (generated from agrion.kr via public GitHub Actions) for <10ms 3-level map lookups.
class ProductionStatsSnapshotRepository {
  ProductionStatsSnapshotRepository({
    AssetBundle? bundle,
    this.assetDir = 'assets/stats',
    bool? enabled,
  })  : _bundle = bundle ?? rootBundle,
        enabled = enabled ?? defaultEnabled;

  static bool defaultEnabled = true;
  static ProductionStatsSnapshotRepository? _sharedInstance;

  /// Shared singleton preserving decompressed snapshot maps across tab switches.
  static ProductionStatsSnapshotRepository get shared {
    final cur = _sharedInstance;
    if (cur != null && cur.enabled == defaultEnabled) return cur;
    final next = ProductionStatsSnapshotRepository();
    _sharedInstance = next;
    return next;
  }

  final AssetBundle _bundle;
  final String assetDir;
  final bool enabled;

  bool _metaLoaded = false;
  bool _available = false;
  String _year = '2025';
  String _compareYear = '2024';
  String _sourceName = '농업경영체 등록정보 통계(농업ON 스냅샷)';
  String _generatedAt = '';
  List<String> _crops = const [];

  Map<String, dynamic>? _sidoMap;
  Map<String, dynamic>? _sigunguMap;
  final Map<String, Map<String, dynamic>> _emdBySgis = <String, Map<String, dynamic>>{};

  bool get isAvailable => _available;
  String get year => _year;
  String get generatedAt => _generatedAt;

  Future<bool> ensureMetaLoaded() async {
    if (!enabled) return false;
    if (_metaLoaded) return _available;
    _metaLoaded = true;
    try {
      final raw = await _bundle.loadString('$assetDir/meta.json');
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        _available = false;
        return false;
      }
      final rawCrops = decoded['crops'];
      if (rawCrops is! List || rawCrops.isEmpty) {
        _available = false;
        return false;
      }
      _crops = rawCrops.map((e) => e.toString()).toList(growable: false);
      _year = (decoded['year'] ?? '2025').toString();
      _compareYear = (decoded['compareYear'] ?? '2024').toString();
      _sourceName = (decoded['sourceName'] ?? _sourceName).toString();
      _generatedAt = (decoded['generatedAt'] ?? '').toString();
      _available = true;
      return true;
    } catch (_) {
      _available = false;
      return false;
    }
  }

  Future<Map<String, dynamic>?> _loadGzipJson(String path) async {
    try {
      final bd = await _bundle.load(path);
      final bytes = bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes);
      if (bytes.length >= 16 * 1024) {
        return await compute(_inflateGzipJsonMap, bytes);
      }
      return _inflateGzipJsonMap(bytes);
    } catch (_) {
      return null;
    }
  }

  Future<bool> _ensureSidoSigunguLoaded() async {
    if (_sidoMap != null && _sigunguMap != null) return true;
    final data = await _loadGzipJson('$assetDir/sido_sigungu.json.gz');
    if (data == null) return false;
    final sido = data['sido'];
    final sigungu = data['sigungu'];
    if (sido is! Map || sigungu is! Map) return false;
    _sidoMap = Map<String, dynamic>.from(sido);
    _sigunguMap = Map<String, dynamic>.from(sigungu);
    return true;
  }

  Future<Map<String, dynamic>?> _ensureEmdLoaded(String sido) async {
    final sgis = kSnapshotSidoToSgisCode[sido];
    if (sgis == null || sgis.isEmpty) return null;
    final cached = _emdBySgis[sgis];
    if (cached != null) return cached;
    final data = await _loadGzipJson('$assetDir/emd/$sgis.json.gz');
    if (data == null) return null;
    _emdBySgis[sgis] = data;
    return data;
  }

  /// Resolves matching crop IDs in `_crops` for a query, prioritizing exact (score=100) matches.
  ({Set<int> ids, List<String> labels}) _resolveCropIds(String cropItem) {
    final exactIds = <int>{};
    final exactLabels = <String>{};
    final subIds = <int>{};
    final subLabels = <String>{};

    for (var i = 0; i < _crops.length; i++) {
      final m = matchSnapshotCropName(_crops[i], cropItem);
      if (!m.matched) continue;
      if (m.score == 100) {
        exactIds.add(i);
        exactLabels.add(m.cleanName);
      } else {
        subIds.add(i);
        subLabels.add(m.cleanName);
      }
    }
    if (exactIds.isNotEmpty) {
      return (ids: exactIds, labels: exactLabels.toList(growable: false));
    }
    return (ids: subIds, labels: subLabels.toList(growable: false));
  }

  ({double cur, double prev}) _sumCropRows(dynamic rawRows, Set<int> targetIds) {
    if (rawRows is! List) return (cur: 0.0, prev: 0.0);
    var cur = 0.0;
    var prev = 0.0;
    for (final entry in rawRows) {
      if (entry is! List || entry.length < 3) continue;
      final cid = (entry[0] as num?)?.toInt() ?? -1;
      if (!targetIds.contains(cid)) continue;
      cur += (entry[1] as num?)?.toDouble() ?? 0.0;
      prev += (entry[2] as num?)?.toDouble() ?? 0.0;
    }
    return (cur: cur, prev: prev);
  }

  static double _round1(double v) => (v * 10).roundToDouble() / 10.0;

  /// Returns a `farmfinder.productionMap`-compatible response instantly from local snapshot,
  /// or `null` if snapshot is unavailable, not eligible (e.g. KOSIS open/greenhouse/farms), or crop not found.
  Future<Map<String, dynamic>?> query({
    required String cropItem,
    required String level,
    required String facility,
    required String metric,
    String sidoFilter = '',
    String sigunguFilter = '',
  }) async {
    if (!enabled) return null;
    // KOSIS-exclusive slices (노지/시설 분리, 재배농가수) on 시도/시군구 fall through to live KOSIS + disk cache
    if (level != 'emd' && (facility != 'all' || metric == 'farms')) {
      return null;
    }
    if (!await ensureMetaLoaded()) return null;

    final resolved = _resolveCropIds(cropItem);
    if (resolved.ids.isEmpty) return null;

    final rawItems = <Map<String, dynamic>>[];
    var totalAreaHa = 0.0;
    var prevTotalAreaHa = 0.0;

    if (level == 'sido') {
      if (!await _ensureSidoSigunguLoaded()) return null;
      final map = _sidoMap!;
      for (final entry in map.entries) {
        final sums = _sumCropRows(entry.value, resolved.ids);
        if (sums.cur <= 0) continue;
        totalAreaHa += sums.cur;
        prevTotalAreaHa += sums.prev;
        rawItems.add({
          'regionKey': entry.key,
          'sido': entry.key,
          'sigungu': '',
          'emd': '',
          'areaHa': sums.cur,
          'prevAreaHa': sums.prev,
        });
      }
    } else if (level == 'sigungu') {
      if (!await _ensureSidoSigunguLoaded()) return null;
      final map = _sigunguMap!;
      final filterSido = (sidoFilter.isNotEmpty && sidoFilter != '전체') ? sidoFilter : '';
      for (final entry in map.entries) {
        final fullKey = entry.key;
        final spaceIdx = fullKey.indexOf(' ');
        final sido = spaceIdx > 0 ? fullKey.substring(0, spaceIdx) : fullKey;
        final sigungu = spaceIdx > 0 ? fullKey.substring(spaceIdx + 1) : fullKey;
        if (filterSido.isNotEmpty && sido != filterSido) continue;
        final sums = _sumCropRows(entry.value, resolved.ids);
        if (sums.cur <= 0) continue;
        totalAreaHa += sums.cur;
        prevTotalAreaHa += sums.prev;
        rawItems.add({
          'regionKey': fullKey,
          'sido': sido,
          'sigungu': sigungu,
          'emd': '',
          'areaHa': sums.cur,
          'prevAreaHa': sums.prev,
        });
      }
    } else if (level == 'emd') {
      if (sidoFilter.isEmpty || sidoFilter == '전체' || sigunguFilter.isEmpty) {
        return null;
      }
      final sidoEmdData = await _ensureEmdLoaded(sidoFilter);
      if (sidoEmdData == null) return null;
      final sgKey = (sigunguFilter == sidoFilter) ? sidoFilter : '$sidoFilter $sigunguFilter';
      final rawSg = sidoEmdData[sgKey];
      if (rawSg is! Map) return null;
      for (final entry in rawSg.entries) {
        final emdName = entry.key.toString();
        final sums = _sumCropRows(entry.value, resolved.ids);
        if (sums.cur <= 0) continue;
        totalAreaHa += sums.cur;
        prevTotalAreaHa += sums.prev;
        rawItems.add({
          'regionKey': '$sgKey $emdName',
          'sido': sidoFilter,
          'sigungu': sigunguFilter,
          'emd': emdName,
          'areaHa': sums.cur,
          'prevAreaHa': sums.prev,
        });
      }
    } else {
      return null;
    }

    if (rawItems.isEmpty && level != 'emd') {
      return null;
    }

    final outItems = <Map<String, dynamic>>[];
    for (final it in rawItems) {
      final area = (it['areaHa'] as num).toDouble();
      final prev = (it['prevAreaHa'] as num).toDouble();
      final areaR = _round1(area);
      if (areaR <= 0) continue;
      final prevR = _round1(prev);
      final sharePct = totalAreaHa > 0 ? ((area / totalAreaHa) * 1000).round() / 10.0 : 0.0;
      final yoyPct = prev > 0 ? (((area - prev) / prev) * 1000).round() / 10.0 : null;
      outItems.add({
        'regionKey': it['regionKey'],
        'sido': it['sido'],
        'sigungu': it['sigungu'],
        'emd': it['emd'],
        'areaHa': areaR,
        'prevAreaHa': prevR,
        'openAreaHa': areaR,
        'greenhouseAreaHa': 0,
        'farms': 0,
        'prevFarms': 0,
        'sharePct': sharePct,
        'yoyPct': yoyPct,
      });
    }
    outItems.sort((a, b) => ((b['areaHa'] as num).compareTo(a['areaHa'] as num)));

    String notice = '';
    if (level == 'emd' && outItems.isEmpty) {
      notice = '농업경영체 등록정보 스냅샷(농업ON)에서 $sigunguFilter의 "$cropItem" 재배 면적을 찾지 못했습니다.';
    } else if (level == 'emd' && facility != 'all') {
      notice = '읍·면·동 통계는 농업경영체 등록정보(농업ON) 기준 전체 재배면적(노지+시설 합산)으로 표시됩니다.';
    }

    return <String, dynamic>{
      'ok': true,
      'cropItem': cropItem,
      'matchedLabels': resolved.labels,
      'level': level,
      'facility': level == 'emd' ? facility : 'all',
      'metric': 'area',
      'sidoFilter': level == 'sido' ? '' : sidoFilter,
      'sigunguFilter': level == 'emd' ? sigunguFilter : '',
      'year': _year,
      'compareYear': _compareYear,
      'unit': 'ha',
      'hasFarms': false,
      'totalAreaHa': _round1(totalAreaHa),
      'prevTotalAreaHa': _round1(prevTotalAreaHa),
      'totalFarms': 0,
      'prevTotalFarms': 0,
      'sources': <Map<String, dynamic>>[
        {
          'tblId': 'AGRION_SNAPSHOT',
          'tableName': '$_sourceName · 즉시조회',
          'facilityType': 'all',
          'year': _year,
          'compareYear': _compareYear,
        },
      ],
      'items': outItems,
      'availableCrops': _kSnapshotDefaultCrops,
      'debugSummary': '',
      'notice': notice,
      'cacheHit': true,
      'snapshotHit': true,
      'snapshotGeneratedAt': _generatedAt,
    };
  }
}

/// Persistent 14-day local disk cache for live KOSIS/agrion responses (e.g. 노지/시설/농가수).
class ProductionMapDiskCache {
  ProductionMapDiskCache({
    Future<String?> Function()? directoryResolver,
    this.ttl = const Duration(days: 14),
    this.maxEntries = 80,
  }) : _directoryResolver = directoryResolver;

  static final ProductionMapDiskCache shared = ProductionMapDiskCache();

  static const _channel = MethodChannel('hangyeol/background_search');
  static const _fileName = 'farmfinder_prodmap_cache_v1.json';

  final Future<String?> Function()? _directoryResolver;
  final Duration ttl;
  final int maxEntries;

  String? _cachedDirPath;
  bool _loaded = false;
  final Map<String, Map<String, dynamic>> _entries = <String, Map<String, dynamic>>{};

  Future<String?> _resolveDir() async {
    if (_cachedDirPath != null && _cachedDirPath!.isNotEmpty) return _cachedDirPath;
    if (_directoryResolver != null) {
      final d = await _directoryResolver();
      if (d != null && d.trim().isNotEmpty) {
        _cachedDirPath = d.trim();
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
        final base = Platform.environment['LOCALAPPDATA'] ?? Platform.environment['APPDATA'];
        if (base != null && base.trim().isNotEmpty) {
          _cachedDirPath = '${base.trim()}\\FarmFinder';
          return _cachedDirPath;
        }
        return null;
      }
      final base = Platform.environment['XDG_DATA_HOME'] ?? Platform.environment['HOME'];
      if (base != null && base.trim().isNotEmpty) {
        _cachedDirPath = Platform.environment['XDG_DATA_HOME'] != null
            ? '${base.trim()}/farmfinder'
            : '${base.trim()}/.local/share/farmfinder';
        return _cachedDirPath;
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  Future<File?> _resolveFile() async {
    final dirPath = await _resolveDir();
    if (dirPath == null || dirPath.isEmpty) return null;
    final dir = Directory(dirPath);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return File('${dir.path}${Platform.pathSeparator}$_fileName');
  }

  Future<void> _ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final file = await _resolveFile();
      if (file == null || !await file.exists()) return;
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final entries = decoded['entries'];
      if (entries is! Map) return;
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final ttlMs = ttl.inMilliseconds;
      entries.forEach((k, v) {
        if (v is Map && v['data'] is Map) {
          final savedAt = (v['savedAtMs'] as num?)?.toInt() ?? 0;
          if (nowMs - savedAt <= ttlMs) {
            _entries[k.toString()] = {
              'savedAtMs': savedAt,
              'data': Map<String, dynamic>.from(v['data'] as Map),
            };
          }
        }
      });
    } catch (_) {
      // Best-effort cache
    }
  }

  Future<Map<String, dynamic>?> get(String key) async {
    await _ensureLoaded();
    final entry = _entries[key];
    if (entry == null) return null;
    final savedAt = (entry['savedAtMs'] as num?)?.toInt() ?? 0;
    if (DateTime.now().millisecondsSinceEpoch - savedAt > ttl.inMilliseconds) {
      _entries.remove(key);
      return null;
    }
    final data = entry['data'];
    if (data is! Map) return null;
    return Map<String, dynamic>.from(data);
  }

  Future<void> put(String key, Map<String, dynamic> data) async {
    await _ensureLoaded();
    _entries.remove(key);
    _entries[key] = {
      'savedAtMs': DateTime.now().millisecondsSinceEpoch,
      'data': Map<String, dynamic>.from(data),
    };
    while (_entries.length > maxEntries) {
      _entries.remove(_entries.keys.first);
    }
    await _persist();
  }

  Future<void> remove(String key) async {
    await _ensureLoaded();
    if (_entries.remove(key) != null) {
      await _persist();
    }
  }

  Future<void> _persist() async {
    try {
      final file = await _resolveFile();
      if (file == null) return;
      final payload = jsonEncode({'version': 1, 'entries': _entries});
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(payload, flush: true);
      try {
        await tmp.rename(file.path);
      } catch (_) {
        await file.writeAsString(payload, flush: true);
        if (await tmp.exists()) await tmp.delete();
      }
    } catch (_) {
      // Best-effort cache
    }
  }
}

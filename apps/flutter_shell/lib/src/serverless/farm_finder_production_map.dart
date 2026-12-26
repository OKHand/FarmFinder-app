import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../ui/hangyeol_theme.dart';
import 'client.dart';
import 'production_stats_snapshot.dart';

const List<String> kDefaultMapCropPresets = <String>[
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
  '감귤',
  '감자',
  '고구마',
];

const List<String> kSidoFilterOptions = <String>[
  '전체',
  '서울특별시',
  '부산광역시',
  '대구광역시',
  '인천광역시',
  '광주광역시',
  '대전광역시',
  '울산광역시',
  '세종특별자치시',
  '경기도',
  '강원특별자치도',
  '충청북도',
  '충청남도',
  '전북특별자치도',
  '전라남도',
  '경상북도',
  '경상남도',
  '제주특별자치도',
];

const Map<String, String> kSidoToCodeMap = <String, String>{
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

String _shortSidoLabel(String sido) {
  switch (sido) {
    case '서울특별시':
      return '서울';
    case '부산광역시':
      return '부산';
    case '대구광역시':
      return '대구';
    case '인천광역시':
      return '인천';
    case '광주광역시':
      return '광주';
    case '대전광역시':
      return '대전';
    case '울산광역시':
      return '울산';
    case '세종특별자치시':
      return '세종';
    case '경기도':
      return '경기';
    case '강원특별자치도':
      return '강원';
    case '충청북도':
      return '충북';
    case '충청남도':
      return '충남';
    case '전북특별자치도':
      return '전북';
    case '전라남도':
      return '전남';
    case '경상북도':
      return '경북';
    case '경상남도':
      return '경남';
    case '제주특별자치도':
      return '제주';
    default:
      return sido;
  }
}

String _formatNumber(num val, {int decimals = 0}) {
  final fixed = val.toStringAsFixed(decimals);
  final parts = fixed.split('.');
  final intPart = parts[0];
  final sign = intPart.startsWith('-') ? '-' : '';
  final digits = sign.isNotEmpty ? intPart.substring(1) : intPart;
  final buf = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    final fromEnd = digits.length - i;
    if (i > 0 && fromEnd % 3 == 0) buf.write(',');
    buf.write(digits[i]);
  }
  final formattedInt = '$sign$buf';
  if (parts.length == 1 || decimals == 0) return formattedInt;
  if (parts[1] == '0') return formattedInt;
  return '$formattedInt.${parts[1]}';
}

class KoreaMapFeature {
  KoreaMapFeature({
    required this.code,
    required this.sido,
    this.sigungu = '',
    required this.name,
    required this.parentCity,
    required this.fullName,
    required this.labelPos,
    required this.rings,
  })  : _bbox = _computeRingsBbox(rings),
        _approxArea = _computeRingsApproxArea(rings);

  factory KoreaMapFeature.fromJson(Map<String, dynamic> json) {
    final rawLabel = json['labelPos'] as List? ?? const [];
    final labelLon = rawLabel.isNotEmpty ? (rawLabel[0] as num).toDouble() : 127.5;
    final labelLat = rawLabel.length > 1 ? (rawLabel[1] as num).toDouble() : 36.0;
    final rawRings = json['rings'] as List? ?? const [];
    final parsedRings = <List<Offset>>[];
    for (final ring in rawRings) {
      if (ring is! List) continue;
      final pts = <Offset>[];
      for (final pt in ring) {
        if (pt is List && pt.length >= 2) {
          pts.add(Offset((pt[0] as num).toDouble(), (pt[1] as num).toDouble()));
        }
      }
      if (pts.length >= 3) parsedRings.add(pts);
    }
    final sido = (json['sido'] ?? '').toString().trim();
    final sigungu = (json['sigungu'] ?? '').toString().trim();
    var name = (json['name'] ?? '').toString().trim();
    var fullName = (json['fullName'] ?? '').toString().trim();
    if (sido == '세종특별자치시' && sigungu.isEmpty) {
      name = '세종시';
      fullName = '세종특별자치시';
    }
    return KoreaMapFeature(
      code: (json['code'] ?? '').toString(),
      sido: sido,
      sigungu: sigungu,
      name: name,
      parentCity: (json['parentCity'] ?? '').toString().trim(),
      fullName: fullName,
      labelPos: Offset(labelLon, labelLat),
      rings: parsedRings,
    );
  }

  final String code;
  final String sido;
  final String sigungu;
  final String name;
  final String parentCity;
  final String fullName;
  final Offset labelPos;
  final List<List<Offset>> rings;
  final Rect _bbox;
  final double _approxArea;

  Rect get geoBounds => _bbox;
  double get approxArea => _approxArea;

  static Rect _computeRingsBbox(List<List<Offset>> rings) {
    var minX = double.infinity;
    var minY = double.infinity;
    var maxX = double.negativeInfinity;
    var maxY = double.negativeInfinity;
    for (final ring in rings) {
      for (final p in ring) {
        if (p.dx < minX) minX = p.dx;
        if (p.dx > maxX) maxX = p.dx;
        if (p.dy < minY) minY = p.dy;
        if (p.dy > maxY) maxY = p.dy;
      }
    }
    if (!minX.isFinite) return const Rect.fromLTWH(126, 33, 4, 5);
    return Rect.fromLTRB(minX, minY, maxX, maxY);
  }

  static double _computeRingsApproxArea(List<List<Offset>> rings) {
    var total = 0.0;
    for (final ring in rings) {
      if (ring.length < 3) continue;
      var sum = 0.0;
      for (var i = 0; i < ring.length; i++) {
        final a = ring[i];
        final b = ring[(i + 1) % ring.length];
        sum += a.dx * b.dy - b.dx * a.dy;
      }
      total += sum.abs() * 0.5;
    }
    return total;
  }

  bool containsLonLat(double lon, double lat) {
    if (lon < _bbox.left || lon > _bbox.right || lat < _bbox.top || lat > _bbox.bottom) {
      return false;
    }
    for (final ring in rings) {
      if (_pointInRing(lon, lat, ring)) return true;
    }
    return false;
  }

  static bool _pointInRing(double x, double y, List<Offset> ring) {
    var inside = false;
    for (int i = 0, j = ring.length - 1; i < ring.length; j = i++) {
      final xi = ring[i].dx;
      final yi = ring[i].dy;
      final xj = ring[j].dx;
      final yj = ring[j].dy;
      final intersect = ((yi > y) != (yj > y)) && (x < (xj - xi) * (y - yi) / ((yj - yi) == 0 ? 1e-12 : (yj - yi)) + xi);
      if (intersect) inside = !inside;
    }
    return inside;
  }
}

class KoreaMapDataset {
  const KoreaMapDataset({
    required this.level,
    required this.bbox,
    required this.features,
  });

  factory KoreaMapDataset.fromJson(Map<String, dynamic> json) {
    final rawBox = json['bbox'] as List? ?? const [124.5, 33.1, 131.0, 38.65];
    final box = <double>[
      (rawBox[0] as num).toDouble(),
      (rawBox[1] as num).toDouble(),
      (rawBox[2] as num).toDouble(),
      (rawBox[3] as num).toDouble(),
    ];
    final rawFeats = json['features'] as List? ?? const [];
    final parsedFeats = rawFeats
        .whereType<Map>()
        .map((m) => KoreaMapFeature.fromJson(Map<String, dynamic>.from(m)))
        .toList();
    return KoreaMapDataset(
      level: (json['level'] ?? 'sido').toString(),
      bbox: box,
      features: parsedFeats,
    );
  }

  static final Map<String, KoreaMapDataset> _assetCache = <String, KoreaMapDataset>{};

  static Future<KoreaMapDataset> loadAsset(String assetPath, {AssetBundle? bundle}) async {
    if (bundle == null) {
      final cached = _assetCache[assetPath];
      if (cached != null) return cached;
    }
    final text = await (bundle ?? rootBundle).loadString(assetPath, cache: false);
    final dataset = text.length >= 64 * 1024
        ? await compute(_parseKoreaMapDatasetText, text)
        : _parseKoreaMapDatasetText(text);
    if (bundle == null) {
      _assetCache[assetPath] = dataset;
    }
    return dataset;
  }

  final String level;
  final List<double> bbox; // [minLon, minLat, maxLon, maxLat]
  final List<KoreaMapFeature> features;
}

KoreaMapDataset _parseKoreaMapDatasetText(String text) {
  final decoded = jsonDecode(text) as Map<String, dynamic>;
  return KoreaMapDataset.fromJson(decoded);
}

class _GeoProjection {
  factory _GeoProjection.fit({
    required KoreaMapDataset dataset,
    required Size size,
    String? focusSido,
    String? focusSigungu,
    double padding = 14,
  }) {
    var minLon = dataset.bbox[0];
    var minLat = dataset.bbox[1];
    var maxLon = dataset.bbox[2];
    var maxLat = dataset.bbox[3];

    final hasSidoFocus = focusSido != null && focusSido.isNotEmpty && focusSido != '전체';
    final hasSigunguFocus = dataset.level == 'emd' && focusSigungu != null && focusSigungu.isNotEmpty;

    if (hasSidoFocus || hasSigunguFocus) {
      final matching = dataset.features.where((f) {
        if (hasSidoFocus && f.sido != focusSido) return false;
        if (hasSigunguFocus && !_matchesFocusSigungu(f, focusSigungu)) return false;
        return true;
      }).toList();
      if (matching.isNotEmpty) {
        var fMinLon = double.infinity;
        var fMinLat = double.infinity;
        var fMaxLon = double.negativeInfinity;
        var fMaxLat = double.negativeInfinity;
        for (final f in matching) {
          final b = f.geoBounds;
          if (b.left < fMinLon) fMinLon = b.left;
          if (b.right > fMaxLon) fMaxLon = b.right;
          if (b.top < fMinLat) fMinLat = b.top;
          if (b.bottom > fMaxLat) fMaxLat = b.bottom;
        }
        if (fMinLon.isFinite && fMaxLon > fMinLon && fMaxLat > fMinLat) {
          final lonPad = math.max(hasSigunguFocus ? 0.012 : 0.06, (fMaxLon - fMinLon) * 0.08);
          final latPad = math.max(hasSigunguFocus ? 0.010 : 0.05, (fMaxLat - fMinLat) * 0.08);
          minLon = fMinLon - lonPad;
          maxLon = fMaxLon + lonPad;
          minLat = fMinLat - latPad;
          maxLat = fMaxLat + latPad;
        }
      }
    }

    final midLat = (minLat + maxLat) * 0.5;
    final lonCos = math.cos(midLat * math.pi / 180.0).clamp(0.5, 1.0);
    final spanX = math.max(1e-5, (maxLon - minLon) * lonCos);
    final spanY = math.max(1e-5, maxLat - minLat);

    final usableW = math.max(20.0, size.width - padding * 2);
    final usableH = math.max(20.0, size.height - padding * 2);
    final scale = math.min(usableW / spanX, usableH / spanY);
    final drawnW = spanX * scale;
    final drawnH = spanY * scale;
    final originX = (size.width - drawnW) * 0.5;
    final originY = (size.height - drawnH) * 0.5;

    return _GeoProjection._(
      minLon: minLon,
      maxLat: maxLat,
      lonCos: lonCos,
      scale: scale,
      originX: originX,
      originY: originY,
    );
  }

  const _GeoProjection._({
    required this.minLon,
    required this.maxLat,
    required this.lonCos,
    required this.scale,
    required this.originX,
    required this.originY,
  });

  final double minLon;
  final double maxLat;
  final double lonCos;
  final double scale;
  final double originX;
  final double originY;

  Offset project(double lon, double lat) {
    final x = originX + (lon - minLon) * lonCos * scale;
    final y = originY + (maxLat - lat) * scale;
    return Offset(x, y);
  }

  Offset unproject(Offset pos) {
    final lon = minLon + (pos.dx - originX) / (lonCos * scale);
    final lat = maxLat - (pos.dy - originY) / scale;
    return Offset(lon, lat);
  }
}

Color _choroplethColorForValue(double value, double maxValue) {
  if (value <= 0 || maxValue <= 0) return const Color(0xfff1f4f1);
  final t = math.sqrt((value / maxValue).clamp(0.0, 1.0));
  if (t <= 0.22) return const Color(0xffd7ecd2);
  if (t <= 0.42) return const Color(0xff9cd394);
  if (t <= 0.62) return const Color(0xff62b75b);
  if (t <= 0.82) return const Color(0xff34923c);
  return const Color(0xff196728);
}

class KoreaChoroplethMap extends StatefulWidget {
  const KoreaChoroplethMap({
    super.key,
    required this.dataset,
    required this.valuesByRegion,
    this.selectedRegion,
    this.focusSido,
    this.focusSigungu,
    this.unitLabel = 'ha',
    this.metricTitle = '재배면적(ha)',
    this.metricDecimals = 0,
    this.canZoomOutLevel = false,
    this.upLevelLabel,
    this.onZoomOutLevel,
    this.onResetToNational,
    this.onSelectRegion,
    this.height = 410,
  });

  final KoreaMapDataset? dataset;
  final Map<String, double> valuesByRegion;
  final String? selectedRegion;
  final String? focusSido;
  final String? focusSigungu;
  final String unitLabel;
  final String metricTitle;
  final int metricDecimals;
  final bool canZoomOutLevel;
  final String? upLevelLabel;
  final VoidCallback? onZoomOutLevel;
  final VoidCallback? onResetToNational;
  final ValueChanged<KoreaMapFeature?>? onSelectRegion;
  final double height;

  @override
  State<KoreaChoroplethMap> createState() => _KoreaChoroplethMapState();
}

class _KoreaChoroplethMapState extends State<KoreaChoroplethMap> {
  final TransformationController _transformCtrl = TransformationController();
  String? _hoveredRegion;
  Size _lastCanvasSize = Size.zero;

  @override
  void didUpdateWidget(covariant KoreaChoroplethMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.dataset?.level != widget.dataset?.level ||
        oldWidget.focusSido != widget.focusSido ||
        oldWidget.focusSigungu != widget.focusSigungu) {
      _transformCtrl.value = Matrix4.identity();
      _hoveredRegion = null;
    }
  }

  @override
  void dispose() {
    _transformCtrl.dispose();
    super.dispose();
  }

  void _zoomBy(double factor) {
    final curScale = _transformCtrl.value.getMaxScaleOnAxis();
    if (factor < 1.0 && curScale <= 1.05) {
      _transformCtrl.value = Matrix4.identity();
      if (widget.canZoomOutLevel) {
        widget.onZoomOutLevel?.call();
      }
      return;
    }
    final nextScale = (curScale * factor).clamp(1.0, 6.0);
    if ((nextScale - 1.0).abs() < 0.04) {
      setState(() => _transformCtrl.value = Matrix4.identity());
      return;
    }
    final cx = _lastCanvasSize.width * 0.5;
    final cy = _lastCanvasSize.height * 0.5;
    final curTx = _transformCtrl.value.storage[12];
    final curTy = _transformCtrl.value.storage[13];
    final ratio = nextScale / curScale;
    final nextTx = cx - (cx - curTx) * ratio;
    final nextTy = cy - (cy - curTy) * ratio;
    final m = Matrix4.identity();
    m.setEntry(0, 0, nextScale);
    m.setEntry(1, 1, nextScale);
    m.setEntry(0, 3, nextTx);
    m.setEntry(1, 3, nextTy);
    setState(() => _transformCtrl.value = m);
  }

  void _handleInteractionEnd(ScaleEndDetails details) {
    final curScale = _transformCtrl.value.getMaxScaleOnAxis();
    if (curScale < 0.88) {
      setState(() => _transformCtrl.value = Matrix4.identity());
      if (widget.canZoomOutLevel) {
        widget.onZoomOutLevel?.call();
      }
    } else if (curScale < 1.0) {
      setState(() => _transformCtrl.value = Matrix4.identity());
    }
  }

  KoreaMapFeature? _hitTest(Offset localPos, Size size) {
    final ds = widget.dataset;
    if (ds == null) return null;
    final proj = _GeoProjection.fit(
      dataset: ds,
      size: size,
      focusSido: widget.focusSido,
      focusSigungu: widget.focusSigungu,
    );
    final geo = proj.unproject(localPos);
    final hasFocusSido = widget.focusSido != null &&
        widget.focusSido!.isNotEmpty &&
        widget.focusSido != '전체';
    final hasFocusSigungu = ds.level == 'emd' &&
        widget.focusSigungu != null &&
        widget.focusSigungu!.isNotEmpty;
    final hits = <KoreaMapFeature>[];
    for (final feat in ds.features) {
      if (hasFocusSido && feat.sido != widget.focusSido) {
        continue;
      }
      if (hasFocusSigungu && !_matchesFocusSigungu(feat, widget.focusSigungu)) {
        continue;
      }
      if (feat.containsLonLat(geo.dx, geo.dy)) {
        hits.add(feat);
      }
    }
    if (hits.isEmpty) return null;
    if (hits.length > 1) {
      hits.sort((a, b) => a.approxArea.compareTo(b.approxArea));
    }
    return hits.first;
  }

  KoreaMapFeature? _findActiveTooltipFeature(KoreaMapDataset ds) {
    final targetKey = _hoveredRegion ??
        (ds.level == 'emd' ? widget.selectedRegion : null);
    if (targetKey == null || targetKey.isEmpty) return null;
    final hasFocusSido = widget.focusSido != null &&
        widget.focusSido!.isNotEmpty &&
        widget.focusSido != '전체';
    final hasFocusSigungu = ds.level == 'emd' &&
        widget.focusSigungu != null &&
        widget.focusSigungu!.isNotEmpty;
    for (final f in ds.features) {
      if (hasFocusSido && f.sido != widget.focusSido) continue;
      if (hasFocusSigungu && !_matchesFocusSigungu(f, widget.focusSigungu)) continue;
      if (f.fullName == targetKey || _matchesSelectedRegion(f, targetKey)) {
        return f;
      }
    }
    return null;
  }

  double get _maxValue {
    var m = 0.0;
    for (final v in widget.valuesByRegion.values) {
      if (v > m) m = v;
    }
    return m;
  }

  @override
  Widget build(BuildContext context) {
    final ds = widget.dataset;
    final maxVal = _maxValue;
    final hintText = ds?.level == 'sido'
        ? '도·광역시 탭 → 시군구 이동 · 확대/축소 가능'
        : (ds?.level == 'sigungu'
            ? '시·군·구 탭 → 읍·면·동 이동 · 축소(−)로 전국 복귀'
            : '읍·면·동 탭 → 수치 확인 · 축소(−)로 시군구 복귀');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: widget.height,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: kHangyeolBorder),
          ),
          clipBehavior: Clip.antiAlias,
          child: ds == null
              ? const Center(child: CircularProgressIndicator(strokeWidth: 2.2))
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final size = Size(constraints.maxWidth, constraints.maxHeight);
                    _lastCanvasSize = size;
                    final tooltipFeat = _findActiveTooltipFeature(ds);
                    Offset? tooltipPos;
                    if (tooltipFeat != null) {
                      final proj = _GeoProjection.fit(
                        dataset: ds,
                        size: size,
                        focusSido: widget.focusSido,
                        focusSigungu: widget.focusSigungu,
                      );
                      final rawPt = proj.project(tooltipFeat.labelPos.dx, tooltipFeat.labelPos.dy);
                      tooltipPos = MatrixUtils.transformPoint(_transformCtrl.value, rawPt);
                    }
                    return Stack(
                      children: [
                        Positioned.fill(
                          child: InteractiveViewer(
                            transformationController: _transformCtrl,
                            minScale: 0.65,
                            maxScale: 6.0,
                            onInteractionEnd: _handleInteractionEnd,
                            child: MouseRegion(
                              cursor: SystemMouseCursors.click,
                              onHover: (ev) {
                                final hit = _hitTest(ev.localPosition, size);
                                final next = hit?.fullName;
                                if (next != _hoveredRegion) {
                                  setState(() => _hoveredRegion = next);
                                }
                              },
                              onExit: (_) {
                                if (_hoveredRegion != null) {
                                  setState(() => _hoveredRegion = null);
                                }
                              },
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTapUp: (details) {
                                  final hit = _hitTest(details.localPosition, size);
                                  widget.onSelectRegion?.call(hit);
                                },
                                child: RepaintBoundary(
                                  child: CustomPaint(
                                    size: size,
                                    painter: _KoreaMapPainter(
                                      dataset: ds,
                                      valuesByRegion: widget.valuesByRegion,
                                      maxValue: maxVal,
                                      selectedRegion: widget.selectedRegion,
                                      hoveredRegion: _hoveredRegion,
                                      focusSido: widget.focusSido,
                                      focusSigungu: widget.focusSigungu,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (tooltipFeat != null && tooltipPos != null)
                          Positioned(
                            left: (tooltipPos.dx - 76).clamp(8.0, math.max(8.0, size.width - 164.0)),
                            top: (tooltipPos.dy - 68).clamp(44.0, math.max(44.0, size.height - 92.0)),
                            child: IgnorePointer(
                              child: Container(
                                key: const Key('map-floating-tooltip'),
                                constraints: const BoxConstraints(minWidth: 118, maxWidth: 162),
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.96),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: const Color(0xff196728), width: 1.1),
                                  boxShadow: const [
                                    BoxShadow(color: Color(0x24000000), blurRadius: 8, offset: Offset(0, 3)),
                                  ],
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      tooltipFeat.name,
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w800,
                                        color: kHangyeolInk,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${widget.metricTitle} ${_formatNumber(_lookupFeatureValue(tooltipFeat, widget.valuesByRegion), decimals: widget.metricDecimals)}',
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xff196728),
                                      ),
                                    ),
                                    if (ds.level != 'emd')
                                      Text(
                                        ds.level == 'sido' ? '클릭 시 시군구 이동' : '클릭 시 읍면동 이동',
                                        style: const TextStyle(fontSize: 10, color: kHangyeolMuted),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        if (widget.canZoomOutLevel)
                          Positioned(
                            top: 8,
                            left: 8,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (widget.onResetToNational != null)
                                  Material(
                                    color: Colors.white.withValues(alpha: 0.95),
                                    elevation: 1,
                                    borderRadius: BorderRadius.circular(8),
                                    child: InkWell(
                                      key: const Key('map-canvas-national-btn'),
                                      borderRadius: BorderRadius.circular(8),
                                      onTap: widget.onResetToNational,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(8),
                                          border: Border.all(color: kHangyeolBorder),
                                        ),
                                        child: const Text(
                                          '전국',
                                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: kHangyeolInk),
                                        ),
                                      ),
                                    ),
                                  ),
                                if (widget.upLevelLabel != null && widget.upLevelLabel!.isNotEmpty && widget.onZoomOutLevel != null) ...[
                                  const SizedBox(width: 6),
                                  Material(
                                    color: Colors.white.withValues(alpha: 0.95),
                                    elevation: 1,
                                    borderRadius: BorderRadius.circular(8),
                                    child: InkWell(
                                      key: const Key('map-canvas-up-btn'),
                                      borderRadius: BorderRadius.circular(8),
                                      onTap: widget.onZoomOutLevel,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(8),
                                          border: Border.all(color: kHangyeolChipBorder),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(Icons.arrow_back_ios_new, size: 11, color: kHangyeolPrimary),
                                            const SizedBox(width: 3),
                                            Text(
                                              widget.upLevelLabel!,
                                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: kHangyeolPrimary),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        Positioned(
                          top: 8,
                          right: 8,
                          child: Material(
                            color: Colors.white.withValues(alpha: 0.94),
                            elevation: 1,
                            borderRadius: BorderRadius.circular(10),
                            child: Container(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: kHangyeolBorder),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    key: const Key('map-zoom-in-btn'),
                                    tooltip: '확대',
                                    visualDensity: VisualDensity.compact,
                                    iconSize: 18,
                                    onPressed: () => _zoomBy(1.35),
                                    icon: const Icon(Icons.add, color: kHangyeolInk),
                                  ),
                                  IconButton(
                                    key: const Key('map-zoom-out-btn'),
                                    tooltip: widget.canZoomOutLevel ? '축소 / 상위 단계로' : '축소',
                                    visualDensity: VisualDensity.compact,
                                    iconSize: 18,
                                    onPressed: () => _zoomBy(1 / 1.35),
                                    icon: const Icon(Icons.remove, color: kHangyeolInk),
                                  ),
                                  IconButton(
                                    tooltip: '화면 맞춤',
                                    visualDensity: VisualDensity.compact,
                                    iconSize: 18,
                                    onPressed: () => setState(() => _transformCtrl.value = Matrix4.identity()),
                                    icon: const Icon(Icons.fit_screen_outlined, color: kHangyeolInk),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          left: 10,
                          bottom: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.90),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: kHangyeolDivider),
                            ),
                            child: Text(
                              hintText,
                              style: const TextStyle(fontSize: 10.5, color: kHangyeolMuted),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
        ),
        const SizedBox(height: 8),
        _MapColorLegend(
          maxValue: maxVal,
          unitLabel: widget.unitLabel,
          decimals: widget.metricDecimals,
        ),
      ],
    );
  }
}

bool _matchesFocusSigungu(KoreaMapFeature feat, String? focusSigungu) {
  if (focusSigungu == null || focusSigungu.isEmpty) return true;
  if (feat.sigungu == focusSigungu) return true;
  if (feat.parentCity.isNotEmpty && feat.parentCity == focusSigungu) return true;
  if ((focusSigungu == '세종특별자치시' || focusSigungu == '세종시') && feat.sido == '세종특별자치시') {
    return true;
  }
  return _normalizeRegionMatchKey(feat.sigungu) == _normalizeRegionMatchKey(focusSigungu);
}

final RegExp _kRegionMatchStripRe = RegExp(r'[\s·・.]');

String _normalizeRegionMatchKey(String raw) {
  return raw.replaceAll(_kRegionMatchStripRe, '').trim();
}

Map<String, double> _buildNormalizedValueIndex(Map<String, double> valuesByRegion) {
  if (valuesByRegion.isEmpty) return const <String, double>{};
  final idx = <String, double>{};
  valuesByRegion.forEach((k, v) {
    idx.putIfAbsent(_normalizeRegionMatchKey(k), () => v);
  });
  return idx;
}

double _lookupFeatureValueFast(
  KoreaMapFeature feat,
  Map<String, double> valuesByRegion,
  Map<String, double> normIndex,
) {
  final direct = valuesByRegion[feat.fullName];
  if (direct != null) return direct;
  if (feat.parentCity.isNotEmpty) {
    final parentKey = feat.sigungu.isNotEmpty
        ? '${feat.sido} ${feat.parentCity} ${feat.name}'
        : '${feat.sido} ${feat.parentCity}';
    final pv = valuesByRegion[parentKey];
    if (pv != null) return pv;
  }
  if (feat.fullName.contains('삼국유사면')) {
    final alt = valuesByRegion[feat.fullName.replaceAll('삼국유사면', '고로면')];
    if (alt != null) return alt;
  } else if (feat.fullName.contains('고로면')) {
    final alt = valuesByRegion[feat.fullName.replaceAll('고로면', '삼국유사면')];
    if (alt != null) return alt;
  }
  if (feat.sigungu.isNotEmpty && normIndex.isNotEmpty) {
    final nv = normIndex[_normalizeRegionMatchKey(feat.fullName)];
    if (nv != null) return nv;
    if (feat.sido == '세종특별자치시') {
      final sv = normIndex[_normalizeRegionMatchKey('${feat.sido} ${feat.name}')];
      if (sv != null) return sv;
    }
    if (feat.parentCity.isNotEmpty) {
      final pnv = normIndex[_normalizeRegionMatchKey('${feat.sido} ${feat.parentCity} ${feat.name}')];
      if (pnv != null) return pnv;
    }
  }
  return 0.0;
}

String _resolveFeatureRegionKey(KoreaMapFeature feat, Map<String, double> valuesByRegion) {
  if (valuesByRegion.containsKey(feat.fullName)) return feat.fullName;
  if (feat.parentCity.isNotEmpty) {
    final parentKey = feat.sigungu.isNotEmpty
        ? '${feat.sido} ${feat.parentCity} ${feat.name}'
        : '${feat.sido} ${feat.parentCity}';
    if (valuesByRegion.containsKey(parentKey)) return parentKey;
  }
  if (feat.fullName.contains('삼국유사면')) {
    final alt = feat.fullName.replaceAll('삼국유사면', '고로면');
    if (valuesByRegion.containsKey(alt)) return alt;
  } else if (feat.fullName.contains('고로면')) {
    final alt = feat.fullName.replaceAll('고로면', '삼국유사면');
    if (valuesByRegion.containsKey(alt)) return alt;
  }
  if (feat.sigungu.isNotEmpty && valuesByRegion.isNotEmpty) {
    final targetNorm = _normalizeRegionMatchKey(feat.fullName);
    final sejongNorm = feat.sido == '세종특별자치시' ? _normalizeRegionMatchKey('${feat.sido} ${feat.name}') : '';
    final parentNorm = feat.parentCity.isNotEmpty
        ? _normalizeRegionMatchKey('${feat.sido} ${feat.parentCity} ${feat.name}')
        : '';
    for (final k in valuesByRegion.keys) {
      final kn = _normalizeRegionMatchKey(k);
      if (kn == targetNorm ||
          (sejongNorm.isNotEmpty && kn == sejongNorm) ||
          (parentNorm.isNotEmpty && kn == parentNorm)) {
        return k;
      }
    }
  }
  return feat.fullName;
}

double _lookupFeatureValue(KoreaMapFeature feat, Map<String, double> valuesByRegion) {
  return valuesByRegion[_resolveFeatureRegionKey(feat, valuesByRegion)] ?? 0.0;
}

bool _matchesSelectedRegion(KoreaMapFeature feat, String? selectedRegion) {
  if (selectedRegion == null || selectedRegion.isEmpty) return false;
  if (feat.fullName == selectedRegion) return true;
  if (feat.parentCity.isNotEmpty) {
    final parentKey = feat.sigungu.isNotEmpty
        ? '${feat.sido} ${feat.parentCity} ${feat.name}'
        : '${feat.sido} ${feat.parentCity}';
    if (parentKey == selectedRegion) return true;
  }
  if (feat.fullName.contains('삼국유사면') &&
      feat.fullName.replaceAll('삼국유사면', '고로면') == selectedRegion) {
    return true;
  }
  if (feat.fullName.contains('고로면') &&
      feat.fullName.replaceAll('고로면', '삼국유사면') == selectedRegion) {
    return true;
  }
  if (feat.sigungu.isNotEmpty) {
    final selNorm = _normalizeRegionMatchKey(selectedRegion);
    if (_normalizeRegionMatchKey(feat.fullName) == selNorm) return true;
    if (feat.sido == '세종특별자치시' &&
        _normalizeRegionMatchKey('${feat.sido} ${feat.name}') == selNorm) {
      return true;
    }
    if (feat.parentCity.isNotEmpty &&
        _normalizeRegionMatchKey('${feat.sido} ${feat.parentCity} ${feat.name}') == selNorm) {
      return true;
    }
  }
  return false;
}

class _CachedMapGeometry {
  _CachedMapGeometry({
    required this.proj,
    required this.visibleFeatures,
    required this.pathsByFeature,
  });

  final _GeoProjection proj;
  final List<KoreaMapFeature> visibleFeatures;
  final Map<KoreaMapFeature, List<Path>> pathsByFeature;
}

class _MapGeometryCache {
  static final Map<String, _CachedMapGeometry> _cache = <String, _CachedMapGeometry>{};

  static _CachedMapGeometry getOrBuild({
    required KoreaMapDataset dataset,
    required Size size,
    required String? focusSido,
    required String? focusSigungu,
  }) {
    final key =
        '${identityHashCode(dataset)}|${size.width.toStringAsFixed(1)}x${size.height.toStringAsFixed(1)}|${focusSido ?? ''}|${focusSigungu ?? ''}';
    final hit = _cache[key];
    if (hit != null) return hit;

    final proj = _GeoProjection.fit(
      dataset: dataset,
      size: size,
      focusSido: focusSido,
      focusSigungu: focusSigungu,
    );
    final hasFocus = focusSido != null && focusSido.isNotEmpty && focusSido != '전체';
    final isEmdFocused = dataset.level == 'emd' && focusSigungu != null && focusSigungu.isNotEmpty;
    final visible = <KoreaMapFeature>[];
    final pathsByFeature = <KoreaMapFeature, List<Path>>{};

    for (final feat in dataset.features) {
      if (hasFocus && feat.sido != focusSido) continue;
      if (isEmdFocused && !_matchesFocusSigungu(feat, focusSigungu)) continue;
      visible.add(feat);
      final paths = <Path>[];
      for (final ring in feat.rings) {
        final path = Path();
        if (ring.isNotEmpty) {
          final p0 = proj.project(ring[0].dx, ring[0].dy);
          path.moveTo(p0.dx, p0.dy);
          for (var i = 1; i < ring.length; i++) {
            final p = proj.project(ring[i].dx, ring[i].dy);
            path.lineTo(p.dx, p.dy);
          }
          path.close();
        }
        paths.add(path);
      }
      pathsByFeature[feat] = paths;
    }

    if (_cache.length >= 6) {
      _cache.remove(_cache.keys.first);
    }
    final built = _CachedMapGeometry(
      proj: proj,
      visibleFeatures: visible,
      pathsByFeature: pathsByFeature,
    );
    _cache[key] = built;
    return built;
  }
}

class _KoreaMapPainter extends CustomPainter {
  _KoreaMapPainter({
    required this.dataset,
    required this.valuesByRegion,
    required this.maxValue,
    required this.selectedRegion,
    required this.hoveredRegion,
    required this.focusSido,
    required this.focusSigungu,
  });

  final KoreaMapDataset dataset;
  final Map<String, double> valuesByRegion;
  final double maxValue;
  final String? selectedRegion;
  final String? hoveredRegion;
  final String? focusSido;
  final String? focusSigungu;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final geom = _MapGeometryCache.getOrBuild(
      dataset: dataset,
      size: size,
      focusSido: focusSido,
      focusSigungu: focusSigungu,
    );
    final proj = geom.proj;
    final hasFocus = focusSido != null && focusSido!.isNotEmpty && focusSido != '전체';
    final isEmdFocused = dataset.level == 'emd' && focusSigungu != null && focusSigungu!.isNotEmpty;
    final normIndex = _buildNormalizedValueIndex(valuesByRegion);
    final valByFeat = <KoreaMapFeature, double>{};
    final selectedSet = <KoreaMapFeature>{};

    final fillPaint = Paint()..style = PaintingStyle.fill;
    final strokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round;

    final selectedFeats = <KoreaMapFeature>[];
    KoreaMapFeature? hoveredFeat;

    // 1) Base polygons pass — reuse cached projected Paths
    for (final feat in geom.visibleFeatures) {
      if (_matchesSelectedRegion(feat, selectedRegion)) {
        selectedFeats.add(feat);
        selectedSet.add(feat);
      }
      if (feat.fullName == hoveredRegion) hoveredFeat = feat;

      final val = _lookupFeatureValueFast(feat, valuesByRegion, normIndex);
      valByFeat[feat] = val;
      fillPaint.color = _choroplethColorForValue(val, maxValue);

      strokePaint
        ..color = val > 0 ? Colors.white.withValues(alpha: 0.94) : const Color(0xffd2ddd5)
        ..strokeWidth = dataset.level == 'sido'
            ? 1.15
            : (isEmdFocused ? 1.05 : (hasFocus ? 1.0 : 0.45));

      final paths = geom.pathsByFeature[feat] ?? const <Path>[];
      for (final path in paths) {
        canvas.drawPath(path, fillPaint);
        canvas.drawPath(path, strokePaint);
      }
    }

    // 2) Hovered highlight
    if (hoveredFeat != null && !selectedSet.contains(hoveredFeat)) {
      final hPaint = Paint()
        ..style = PaintingStyle.stroke
        ..color = const Color(0xff14451f)
        ..strokeWidth = 1.8
        ..strokeJoin = StrokeJoin.round;
      for (final path in geom.pathsByFeature[hoveredFeat] ?? const <Path>[]) {
        canvas.drawPath(path, hPaint);
      }
    }

    // 3) Selected highlight
    if (selectedFeats.isNotEmpty) {
      final sPaint = Paint()
        ..style = PaintingStyle.stroke
        ..color = const Color(0xff14451f)
        ..strokeWidth = 2.2
        ..strokeJoin = StrokeJoin.round;
      for (final sf in selectedFeats) {
        for (final path in geom.pathsByFeature[sf] ?? const <Path>[]) {
          canvas.drawPath(path, sPaint);
        }
      }
    }

    // 4) Non-overlapping concise region labels
    final placedRects = <Rect>[];
    final labelCandidates = geom.visibleFeatures.where((f) {
      if (dataset.level == 'sido' || isEmdFocused) return true;
      return hasFocus || selectedSet.contains(f) || (valByFeat[f] ?? 0.0) > 0;
    }).toList();

    labelCandidates.sort((a, b) {
      final aSel = selectedSet.contains(a);
      final bSel = selectedSet.contains(b);
      if (aSel != bSel) return aSel ? -1 : 1;
      final va = valByFeat[a] ?? 0.0;
      final vb = valByFeat[b] ?? 0.0;
      return vb.compareTo(va);
    });

    final maxLabels = dataset.level == 'sido'
        ? 17
        : (isEmdFocused ? 40 : (hasFocus ? 32 : 16));
    var drawnCount = 0;

    for (final feat in labelCandidates) {
      final isSelected = selectedSet.contains(feat);
      if (drawnCount >= maxLabels && !isSelected) continue;
      final pt = proj.project(feat.labelPos.dx, feat.labelPos.dy);
      if (pt.dx < 6 || pt.dx > size.width - 6 || pt.dy < 6 || pt.dy > size.height - 6) {
        continue;
      }
      final val = valByFeat[feat] ?? 0.0;
      final darkBg = maxValue > 0 && math.sqrt((val / maxValue).clamp(0.0, 1.0)) > 0.55;
      final text = dataset.level == 'sido' ? _shortSidoLabel(feat.sido) : feat.name;

      final tp = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontSize: dataset.level == 'sido'
                ? 10.5
                : (isEmdFocused ? 9.4 : 9.8),
            fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
            color: isSelected
                ? const Color(0xff14451f)
                : (darkBg ? Colors.white : kHangyeolInk),
            shadows: darkBg
                ? null
                : const [
                    Shadow(color: Colors.white, blurRadius: 3),
                    Shadow(color: Colors.white, blurRadius: 3),
                  ],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

      final rect = Rect.fromCenter(
        center: pt,
        width: tp.width + 6,
        height: tp.height + 3,
      );
      if (!isSelected && placedRects.any((r) => r.overlaps(rect))) {
        tp.dispose();
        continue;
      }
      placedRects.add(rect);
      if (isSelected) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, const Radius.circular(4)),
          Paint()..color = Colors.white.withValues(alpha: 0.94),
        );
      }
      tp.paint(canvas, Offset(pt.dx - tp.width * 0.5, pt.dy - tp.height * 0.5));
      tp.dispose();
      drawnCount++;
    }
  }

  @override
  bool shouldRepaint(covariant _KoreaMapPainter oldDelegate) {
    return oldDelegate.dataset != dataset ||
        oldDelegate.valuesByRegion != valuesByRegion ||
        oldDelegate.maxValue != maxValue ||
        oldDelegate.selectedRegion != selectedRegion ||
        oldDelegate.hoveredRegion != hoveredRegion ||
        oldDelegate.focusSido != focusSido ||
        oldDelegate.focusSigungu != focusSigungu;
  }
}

class _MapColorLegend extends StatelessWidget {
  const _MapColorLegend({
    required this.maxValue,
    required this.unitLabel,
    required this.decimals,
  });

  final double maxValue;
  final String unitLabel;
  final int decimals;

  @override
  Widget build(BuildContext context) {
    const swatches = <Color>[
      Color(0xfff1f4f1),
      Color(0xffd7ecd2),
      Color(0xff9cd394),
      Color(0xff62b75b),
      Color(0xff34923c),
      Color(0xff196728),
    ];
    return Row(
      children: [
        const Text('낮음 / 없음', style: TextStyle(fontSize: 11, color: kHangyeolSubtle)),
        const SizedBox(width: 6),
        for (final c in swatches)
          Container(
            width: 18,
            height: 10,
            margin: const EdgeInsets.only(right: 2),
            decoration: BoxDecoration(
              color: c,
              borderRadius: BorderRadius.circular(2),
              border: Border.all(color: kHangyeolBorder, width: 0.5),
            ),
          ),
        const SizedBox(width: 6),
        Text(
          maxValue > 0 ? '최고 ${_formatNumber(maxValue, decimals: decimals)} $unitLabel' : '높음',
          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: kHangyeolMuted),
        ),
      ],
    );
  }
}

class FarmFinderProductionMapPanel extends StatefulWidget {
  const FarmFinderProductionMapPanel({
    super.key,
    required this.client,
    required this.kosisConfigured,
    required this.canWrite,
    required this.onAuthError,
    required this.onTransferToStage1,
    this.sidoAssetPath = 'assets/maps/korea_sido.json',
    this.sigunguAssetPath = 'assets/maps/korea_sigungu.json',
    this.snapshotRepo,
    this.diskCache,
  });

  final AppsScriptPlatformClient client;
  final bool kosisConfigured;
  final bool canWrite;
  final Future<void> Function(Object) onAuthError;
  final void Function(String region, String cropItem) onTransferToStage1;
  final String sidoAssetPath;
  final String sigunguAssetPath;
  final ProductionStatsSnapshotRepository? snapshotRepo;
  final ProductionMapDiskCache? diskCache;

  @override
  State<FarmFinderProductionMapPanel> createState() => _FarmFinderProductionMapPanelState();
}

class _FarmFinderProductionMapPanelState extends State<FarmFinderProductionMapPanel> {
  final _cropCtrl = TextEditingController(text: '대파');
  String _level = 'sido'; // 'sido' | 'sigungu' | 'emd'
  String _facility = 'all'; // 'all' | 'open' | 'greenhouse'
  String _metric = 'area'; // 'area' | 'farms'
  String _sidoFilter = '전체';
  String _sigunguFilter = '';
  String? _selectedRegion;
  bool _showAllRows = false;

  KoreaMapDataset? _sidoMap;
  KoreaMapDataset? _sigunguMap;
  final Map<String, KoreaMapDataset> _emdMapsBySido = <String, KoreaMapDataset>{};
  bool _loadingEmdAsset = false;
  String _assetError = '';

  bool _loading = false;
  String _error = '';
  Map<String, dynamic>? _data;
  bool _initialFetched = false;
  final Map<String, Map<String, dynamic>> _responseCache = <String, Map<String, dynamic>>{};
  Map<String, dynamic>? _memoDataRef;
  String _memoMetric = '';
  List<Map<String, dynamic>> _memoItems = const [];
  Map<String, double> _memoValuesByRegion = const {};
  late final ProductionStatsSnapshotRepository _snapshotRepo;
  late final ProductionMapDiskCache _diskCache;

  @override
  void initState() {
    super.initState();
    _snapshotRepo = widget.snapshotRepo ?? ProductionStatsSnapshotRepository.shared;
    _diskCache = widget.diskCache ?? ProductionMapDiskCache.shared;
    _loadMapAssets();
    _initInitialFetch();
  }

  Future<void> _initInitialFetch() async {
    if (widget.kosisConfigured) {
      _initialFetched = true;
      await _fetchData();
      return;
    }
    // Even without a KOSIS key, bundled agrion.kr snapshot can render Stage 0 immediately.
    final hasSnapshot = await _snapshotRepo.ensureMetaLoaded();
    if (hasSnapshot && mounted && !_initialFetched && _data == null && !_loading) {
      _initialFetched = true;
      await _fetchData();
    }
  }

  @override
  void didUpdateWidget(covariant FarmFinderProductionMapPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.kosisConfigured && widget.kosisConfigured && !_initialFetched && _data == null && !_loading) {
      _initialFetched = true;
      _fetchData();
    }
  }

  @override
  void dispose() {
    _cropCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadMapAssets() async {
    try {
      final sido = await KoreaMapDataset.loadAsset(widget.sidoAssetPath);
      if (mounted) {
        setState(() {
          _sidoMap = sido;
          _assetError = '';
        });
      }
      final sigungu = await KoreaMapDataset.loadAsset(widget.sigunguAssetPath);
      if (mounted) {
        setState(() {
          _sigunguMap = sigungu;
          _assetError = '';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _assetError = '행정구역 지도 데이터 로드 실패: $e');
      }
    }
  }

  List<String> get _sidoOptionsNoAll =>
      kSidoFilterOptions.where((opt) => opt != '전체').toList(growable: false);

  List<String> _sigunguOptionsForSido(String sido) {
    if (sido.isEmpty || sido == '전체') return const [];
    if (sido == '세종특별자치시') {
      return const ['세종특별자치시'];
    }
    final seen = <String>{};
    final sigMap = _sigunguMap;
    if (sigMap != null) {
      for (final f in sigMap.features) {
        if (f.sido == sido && f.name.isNotEmpty) {
          seen.add(f.name);
        }
      }
    }
    if (seen.isEmpty) {
      final emdMap = _emdMapsBySido[sido];
      if (emdMap != null) {
        for (final f in emdMap.features) {
          if (f.sido == sido && f.sigungu.isNotEmpty) {
            seen.add(f.sigungu);
          }
        }
      }
    }
    if (_sigunguFilter.isNotEmpty && _sidoFilter == sido) {
      seen.add(_sigunguFilter);
    }
    final list = seen.toList()..sort();
    return list;
  }

  Future<KoreaMapDataset?> _ensureEmdMapLoaded(String sido) async {
    final existing = _emdMapsBySido[sido];
    if (existing != null) return existing;
    final code = kSidoToCodeMap[sido];
    if (code == null || code.isEmpty) return null;
    if (mounted) {
      setState(() => _loadingEmdAsset = true);
    }
    try {
      final ds = await KoreaMapDataset.loadAsset('assets/maps/emd/$code.json');
      if (mounted) {
        setState(() {
          _emdMapsBySido[sido] = ds;
          _loadingEmdAsset = false;
        });
      } else {
        _emdMapsBySido[sido] = ds;
      }
      return ds;
    } catch (e) {
      if (mounted) {
        setState(() {
          _loadingEmdAsset = false;
          _assetError = '읍·면·동 지도 데이터 로드 실패 ($sido): $e';
        });
      }
      return null;
    }
  }

  Map<String, dynamic>? _findCurrentSelectedOrFirstItem() {
    final rawItems = (_data?['items'] as List? ?? const []).whereType<Map>();
    final items = rawItems.map((m) => Map<String, dynamic>.from(m)).toList();
    if (items.isEmpty) return null;
    if (_selectedRegion != null && _selectedRegion!.isNotEmpty) {
      for (final it in items) {
        if ((it['regionKey'] ?? '').toString() == _selectedRegion) {
          return it;
        }
      }
    }
    return items.first;
  }

  String _pickDefaultSidoForEmd() {
    if (_sidoFilter.isNotEmpty && _sidoFilter != '전체' && kSidoToCodeMap.containsKey(_sidoFilter)) {
      return _sidoFilter;
    }
    final ref = _findCurrentSelectedOrFirstItem();
    final itemSido = (ref?['sido'] ?? '').toString().trim();
    if (itemSido.isNotEmpty && kSidoToCodeMap.containsKey(itemSido)) {
      return itemSido;
    }
    return '충청북도';
  }

  String _pickDefaultSigunguForEmd(String sido) {
    if (sido == '세종특별자치시') return '세종특별자치시';
    final ref = _findCurrentSelectedOrFirstItem();
    if (ref != null && (ref['sido'] ?? '').toString().trim() == sido) {
      final refSigungu = (ref['sigungu'] ?? '').toString().trim();
      if (refSigungu.isNotEmpty) return refSigungu;
    }
    final opts = _sigunguOptionsForSido(sido);
    if (opts.isNotEmpty) return opts.first;
    return '';
  }

  void _applyResponseData(Map<String, dynamic> rawRes) {
    final copy = Map<String, dynamic>.from(rawRes);
    final hasFarms = copy['hasFarms'] == true;
    final useFarms = _metric == 'farms' && hasFarms;
    final items = (copy['items'] as List? ?? const [])
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .toList();
    items.sort((a, b) {
      final va = useFarms
          ? ((a['farms'] as num?)?.toDouble() ?? 0.0)
          : ((a['areaHa'] as num?)?.toDouble() ?? 0.0);
      final vb = useFarms
          ? ((b['farms'] as num?)?.toDouble() ?? 0.0)
          : ((b['areaHa'] as num?)?.toDouble() ?? 0.0);
      return vb.compareTo(va);
    });
    copy['items'] = items;
    copy['metric'] = _metric;
    final stillValidSelected = _selectedRegion != null &&
        items.any((it) => (it['regionKey'] ?? '').toString() == _selectedRegion);
    setState(() {
      _data = copy;
      _selectedRegion = stillValidSelected
          ? _selectedRegion
          : (items.isNotEmpty ? (items.first['regionKey'] ?? '').toString() : null);
      _showAllRows = false;
      _error = '';
    });
  }

  bool _isCachedEntryUsable(Map<String, dynamic> cached) {
    // Snapshot entries have areaHa only; when user asks for 농가수 on 시도/시군구, fetch KOSIS instead.
    if (_metric == 'farms' && _level != 'emd' && cached['snapshotHit'] == true) {
      return false;
    }
    return true;
  }

  void _putMemoryCache(String cacheKey, Map<String, dynamic> data) {
    if (_responseCache.length >= 60) {
      _responseCache.remove(_responseCache.keys.first);
    }
    _responseCache[cacheKey] = Map<String, dynamic>.from(data);
  }

  Future<void> _fetchData({bool forceRefresh = false}) async {
    final crop = _cropCtrl.text.trim();
    if (crop.isEmpty) {
      setState(() => _error = '품목명을 입력해 주세요. (예: 대파, 고추, 배추, 딸기)');
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();

    Future<KoreaMapDataset?>? emdAssetFuture;
    if (_level == 'emd') {
      if (_sidoFilter.isEmpty || _sidoFilter == '전체' || !kSidoToCodeMap.containsKey(_sidoFilter)) {
        _sidoFilter = _pickDefaultSidoForEmd();
      }
      // Start loading emd GeoJSON immediately in parallel with stats lookup when sigungu is already known
      emdAssetFuture = _ensureEmdMapLoaded(_sidoFilter);
      if (_sigunguFilter.isEmpty) {
        await emdAssetFuture;
        _sigunguFilter = _pickDefaultSigunguForEmd(_sidoFilter);
      }
      if (_sidoFilter == '세종특별자치시' && _sigunguFilter.isEmpty) {
        _sigunguFilter = '세종특별자치시';
      }
      if (_sigunguFilter.isEmpty) {
        if (mounted) {
          setState(() => _error = '읍·면·동 조회 시 시군구를 먼저 선택해 주세요.');
        }
        return;
      }
    }

    final cacheKey = [
      crop,
      _level,
      _facility,
      _level == 'sido' ? '' : _sidoFilter,
      _level == 'emd' ? _sigunguFilter : '',
    ].join('|');

    if (forceRefresh) {
      _responseCache.remove(cacheKey);
      await _diskCache.remove(cacheKey);
    } else {
      // 1) In-memory cache (0 ms)
      final memHit = _responseCache[cacheKey];
      if (memHit != null && _isCachedEntryUsable(memHit)) {
        if (emdAssetFuture != null) await emdAssetFuture;
        if (mounted) _applyResponseData(memHit);
        return;
      }
      // 2) Bundled gzipped nationwide snapshot (<10 ms, 0 network calls)
      final snapHit = await _snapshotRepo.query(
        cropItem: crop,
        level: _level,
        facility: _facility,
        metric: _metric,
        sidoFilter: _level == 'sido' ? '' : _sidoFilter,
        sigunguFilter: _level == 'emd' ? _sigunguFilter : '',
      );
      if (snapHit != null) {
        if (emdAssetFuture != null) await emdAssetFuture;
        if (!mounted) return;
        final snapItems = (snapHit['items'] as List? ?? const []).whereType<Map>().toList();
        if (snapItems.isNotEmpty) {
          _putMemoryCache(cacheKey, snapHit);
        }
        _applyResponseData(snapHit);
        return;
      }
      // 3) Persistent 14-day local disk cache (<10 ms, 0 network calls for repeat KOSIS queries)
      final diskHit = await _diskCache.get(cacheKey);
      if (diskHit != null && _isCachedEntryUsable(diskHit)) {
        if (emdAssetFuture != null) await emdAssetFuture;
        if (!mounted) return;
        _putMemoryCache(cacheKey, diskHit);
        _applyResponseData(diskHit);
        return;
      }
    }

    if (mounted) {
      setState(() {
        _loading = true;
        _error = '';
      });
    }
    try {
      final params = <String, dynamic>{
        'cropItem': crop,
        'level': _level,
        'facility': _facility,
        'metric': _metric,
        if (_level != 'sido' && _sidoFilter != '전체') 'sidoFilter': _sidoFilter,
        if (_level == 'emd' && _sigunguFilter.isNotEmpty) 'sigunguFilter': _sigunguFilter,
        if (forceRefresh) 'forceRefresh': true,
      };
      final apiFuture = widget.client.call('farmfinder.productionMap', params: params);
      final Map<String, dynamic> res;
      if (emdAssetFuture != null) {
        final pair = await Future.wait<dynamic>([apiFuture, emdAssetFuture]);
        res = pair[0] as Map<String, dynamic>;
      } else {
        res = await apiFuture;
      }
      if (!mounted) return;
      final items = (res['items'] as List? ?? const []).whereType<Map>().toList();
      if (items.isNotEmpty) {
        _putMemoryCache(cacheKey, res);
        // Best-effort persistent cache for live KOSIS/agrion responses
        await _diskCache.put(cacheKey, res);
      }
      _applyResponseData(res);
    } on PlatformAuthFailure catch (e) {
      if (const {'AUTH_REQUIRED', 'SESSION_EXPIRED', 'ACCESS_DENIED', 'IDENTITY_CHANGED'}.contains(e.code)) {
        await widget.onAuthError(e);
      }
      if (mounted) {
        setState(() => _error = e.message);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = '주산지 통계를 불러오지 못했습니다: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  void _drilldownToSigungu(String sidoName) {
    setState(() {
      _level = 'sigungu';
      _sidoFilter = sidoName;
      _sigunguFilter = '';
      _selectedRegion = null;
    });
    _fetchData();
  }

  void _drilldownToEmd(String sidoName, String sigunguName) {
    final targetSido = sidoName.trim();
    final targetSigungu = sigunguName.trim().isNotEmpty
        ? sigunguName.trim()
        : (targetSido == '세종특별자치시' ? '세종특별자치시' : '');
    if (targetSido.isEmpty || targetSigungu.isEmpty) return;
    setState(() {
      _level = 'emd';
      _sidoFilter = targetSido;
      _sigunguFilter = targetSigungu;
      _selectedRegion = null;
    });
    _fetchData();
  }

  void _returnToNational() {
    setState(() {
      _level = 'sido';
      _sidoFilter = '전체';
      _sigunguFilter = '';
      _selectedRegion = null;
    });
    _fetchData();
  }

  void _stepUpLevel() {
    if (_level == 'emd') {
      if (_sidoFilter == '세종특별자치시' || _sidoFilter.isEmpty || _sidoFilter == '전체') {
        _returnToNational();
      } else {
        _drilldownToSigungu(_sidoFilter);
      }
      return;
    }
    if (_level == 'sigungu') {
      _returnToNational();
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasFarms = _data?['hasFarms'] == true;
    final useFarms = _metric == 'farms' && hasFarms;
    final unitLabel = useFarms ? '가구' : 'ha';
    final decimals = useFarms ? 0 : 0;

    if (!identical(_memoDataRef, _data) || _memoMetric != (useFarms ? 'farms' : 'area')) {
      _memoDataRef = _data;
      _memoMetric = useFarms ? 'farms' : 'area';
      _memoItems = (_data?['items'] as List? ?? const [])
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList(growable: false);
      final nextVals = <String, double>{};
      for (final it in _memoItems) {
        final key = (it['regionKey'] ?? '').toString();
        if (key.isEmpty) continue;
        final v = useFarms
            ? ((it['farms'] as num?)?.toDouble() ?? 0.0)
            : ((it['areaHa'] as num?)?.toDouble() ?? 0.0);
        nextVals[key] = v;
      }
      _memoValuesByRegion = nextVals;
    }
    final items = _memoItems;
    final valuesByRegion = _memoValuesByRegion;

    final activeDataset = _level == 'emd'
        ? (_loadingEmdAsset ? null : _emdMapsBySido[_sidoFilter])
        : (_level == 'sigungu' ? _sigunguMap : _sidoMap);
    final Map<String, dynamic>? selectedItem = _selectedRegion == null
        ? null
        : items.cast<Map<String, dynamic>?>().firstWhere(
              (it) => (it?['regionKey'] ?? '').toString() == _selectedRegion,
              orElse: () => null,
            );

    final cropPresets = ((_data?['availableCrops'] as List?)
                ?.map((e) => e.toString())
                .where((s) => s.isNotEmpty)
                .toList() ??
            kDefaultMapCropPresets)
        .take(14)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Controls Card
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: kHangyeolSurface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: kHangyeolBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: const [
                  Icon(Icons.map_outlined, size: 18, color: kHangyeolPrimary),
                  SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '품목별 전국 주산지 지도',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: kHangyeolInk),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              const Text(
                '전국 시도·시군구·읍면동 통계로 주산지를 비교하고 바로 주산지 발굴로 넘깁니다.',
                style: TextStyle(fontSize: 12, color: kHangyeolMuted),
              ),
              if (!widget.kosisConfigured) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xfffff8e6),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xffe6cc8f)),
                  ),
                  child: const Text(
                    '설정 탭에서 KOSIS 국가통계포털 OpenAPI 인증키를 등록하면 실데이터 주산지 지도를 조회할 수 있습니다.',
                    style: TextStyle(fontSize: 12, color: Color(0xff705010)),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: ValueListenableBuilder<TextEditingValue>(
                      valueListenable: _cropCtrl,
                      builder: (context, value, _) {
                        return TextField(
                          key: const Key('map-crop-input'),
                          controller: _cropCtrl,
                          textInputAction: TextInputAction.search,
                          onSubmitted: (_) => _fetchData(),
                          decoration: InputDecoration(
                            labelText: '조회 품목명',
                            hintText: '예: 대파, 고추, 배추, 마늘, 딸기, 사과',
                            fillColor: Colors.white,
                            suffixIcon: value.text.isEmpty
                                ? null
                                : IconButton(
                                    key: const Key('map-crop-input-clear'),
                                    tooltip: '입력 지우기',
                                    visualDensity: VisualDensity.compact,
                                    icon: const Icon(Icons.cancel, size: 18, color: kHangyeolMuted),
                                    onPressed: _cropCtrl.clear,
                                  ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    key: const Key('map-query-button'),
                    onPressed: _loading ? null : () => _fetchData(),
                    icon: _loading
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.search, size: 17),
                    label: const Text('조회'),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    key: const Key('map-refresh-button'),
                    tooltip: '캐시 무시 새로고침',
                    onPressed: _loading ? null : () => _fetchData(forceRefresh: true),
                    icon: const Icon(Icons.refresh, size: 20, color: kHangyeolPrimary),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final preset in cropPresets)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ActionChip(
                          visualDensity: VisualDensity.compact,
                          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          backgroundColor: _cropCtrl.text.trim() == preset ? kHangyeolTint : Colors.white,
                          side: BorderSide(
                            color: _cropCtrl.text.trim() == preset ? kHangyeolPrimary : kHangyeolChipBorder,
                          ),
                          label: Text(
                            preset,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: _cropCtrl.text.trim() == preset ? FontWeight.w700 : FontWeight.w500,
                              color: _cropCtrl.text.trim() == preset ? kHangyeolPrimary : kHangyeolInk,
                            ),
                          ),
                          onPressed: _loading
                              ? null
                              : () {
                                  _cropCtrl.text = preset;
                                  _fetchData();
                                },
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  hangyeolChoicePill(
                    key: const Key('map-level-sido'),
                    label: '시도별 (최신)',
                    selected: _level == 'sido',
                    onSelected: _loading
                        ? null
                        : (_) {
                            if (_level == 'sido') return;
                            setState(() {
                              _level = 'sido';
                              _sidoFilter = '전체';
                              _sigunguFilter = '';
                              _selectedRegion = null;
                            });
                            _fetchData();
                          },
                  ),
                  hangyeolChoicePill(
                    key: const Key('map-level-sigungu'),
                    label: '시군구별 (총조사)',
                    selected: _level == 'sigungu',
                    onSelected: _loading
                        ? null
                        : (_) {
                            if (_level == 'sigungu') return;
                            setState(() {
                              _level = 'sigungu';
                              _sigunguFilter = '';
                              _selectedRegion = null;
                            });
                            _fetchData();
                          },
                  ),
                  hangyeolChoicePill(
                    key: const Key('map-level-emd'),
                    label: '읍면동별 (농업ON)',
                    selected: _level == 'emd',
                    onSelected: _loading
                        ? null
                        : (_) {
                            if (_level == 'emd') return;
                            final nextSido = _pickDefaultSidoForEmd();
                            final nextSigungu = (_sidoFilter == nextSido && _sigunguFilter.isNotEmpty)
                                ? _sigunguFilter
                                : _pickDefaultSigunguForEmd(nextSido);
                            setState(() {
                              _level = 'emd';
                              _sidoFilter = nextSido;
                              _sigunguFilter = nextSigungu;
                              _selectedRegion = null;
                            });
                            _fetchData();
                          },
                  ),
                  const SizedBox(width: 6),
                  hangyeolChoicePill(
                    key: const Key('map-facility-all'),
                    label: '전체',
                    selected: _facility == 'all',
                    unselectedBackground: Colors.white,
                    onSelected: _loading
                        ? null
                        : (_) {
                            setState(() => _facility = 'all');
                            _fetchData();
                          },
                  ),
                  hangyeolChoicePill(
                    key: const Key('map-facility-open'),
                    label: '노지',
                    selected: _facility == 'open',
                    unselectedBackground: Colors.white,
                    onSelected: _loading
                        ? null
                        : (_) {
                            setState(() => _facility = 'open');
                            _fetchData();
                          },
                  ),
                  hangyeolChoicePill(
                    key: const Key('map-facility-greenhouse'),
                    label: '시설',
                    selected: _facility == 'greenhouse',
                    unselectedBackground: Colors.white,
                    onSelected: _loading
                        ? null
                        : (_) {
                            setState(() => _facility = 'greenhouse');
                            _fetchData();
                          },
                  ),
                  const SizedBox(width: 6),
                  hangyeolChoicePill(
                    key: const Key('map-metric-area'),
                    label: '재배면적(ha)',
                    selected: _metric == 'area',
                    unselectedBackground: Colors.white,
                    onSelected: _loading
                        ? null
                        : (_) {
                            setState(() => _metric = 'area');
                            if (_data != null) _fetchData();
                          },
                  ),
                  hangyeolChoicePill(
                    key: const Key('map-metric-farms'),
                    label: '농가수(가구)',
                    selected: _metric == 'farms',
                    unselectedBackground: Colors.white,
                    onSelected: _loading
                        ? null
                        : (_) {
                            setState(() => _metric = 'farms');
                            if (_level == 'sido') {
                              // 시도 연간 통계에는 농가수가 없는 경우가 많아 시군구 총조사로 자동 전환 안내 가능
                              setState(() {
                                _level = 'sigungu';
                                _sigunguFilter = '';
                              });
                            }
                            _fetchData();
                          },
                  ),
                ],
              ),
              if (_level == 'sigungu') ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Text('시도 확대 필터:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: kHangyeolMuted)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          fillColor: Colors.white,
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<String>(
                            key: const Key('map-sido-filter'),
                            value: kSidoFilterOptions.contains(_sidoFilter) ? _sidoFilter : '전체',
                            isExpanded: true,
                            isDense: true,
                            items: [
                              for (final opt in kSidoFilterOptions)
                                DropdownMenuItem(value: opt, child: Text(opt, style: const TextStyle(fontSize: 12.5))),
                            ],
                            onChanged: _loading
                                ? null
                                : (v) {
                                    if (v == null) return;
                                    setState(() {
                                      _sidoFilter = v;
                                      _selectedRegion = null;
                                    });
                                    _fetchData();
                                  },
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ] else if (_level == 'emd') ...[
                const SizedBox(height: 8),
                Builder(
                  builder: (context) {
                    final sidoOpts = _sidoOptionsNoAll;
                    final selectedSido = sidoOpts.contains(_sidoFilter) ? _sidoFilter : sidoOpts.first;
                    final sigunguOpts = _sigunguOptionsForSido(selectedSido);
                    final selectedSigungu = sigunguOpts.contains(_sigunguFilter)
                        ? _sigunguFilter
                        : (sigunguOpts.isNotEmpty ? sigunguOpts.first : null);
                    return Row(
                      children: [
                        Expanded(
                          child: InputDecorator(
                            decoration: const InputDecoration(
                              labelText: '시도',
                              fillColor: Colors.white,
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<String>(
                                key: const Key('map-sido-filter'),
                                value: selectedSido,
                                isExpanded: true,
                                isDense: true,
                                items: [
                                  for (final opt in sidoOpts)
                                    DropdownMenuItem(value: opt, child: Text(opt, style: const TextStyle(fontSize: 12.5))),
                                ],
                                onChanged: _loading
                                    ? null
                                    : (v) {
                                        if (v == null) return;
                                        setState(() {
                                          _sidoFilter = v;
                                          _sigunguFilter = _pickDefaultSigunguForEmd(v);
                                          _selectedRegion = null;
                                        });
                                        _fetchData();
                                      },
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: InputDecorator(
                            decoration: const InputDecoration(
                              labelText: '시군구',
                              fillColor: Colors.white,
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<String>(
                                key: const Key('map-sigungu-filter'),
                                value: selectedSigungu,
                                isExpanded: true,
                                isDense: true,
                                hint: const Text('시군구 선택', style: TextStyle(fontSize: 12)),
                                items: [
                                  for (final opt in sigunguOpts)
                                    DropdownMenuItem(value: opt, child: Text(opt, style: const TextStyle(fontSize: 12.5))),
                                ],
                                onChanged: _loading
                                    ? null
                                    : (v) {
                                        if (v == null) return;
                                        setState(() {
                                          _sigunguFilter = v;
                                          _selectedRegion = null;
                                        });
                                        _fetchData();
                                      },
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ],
            ],
          ),
        ),

        if (_assetError.isNotEmpty) ...[
          const SizedBox(height: 8),
          _errorBox(_assetError),
        ],
        if (_error.isNotEmpty) ...[
          const SizedBox(height: 8),
          _errorBox(_error),
        ],
        if (_data != null && (_data!['notice'] ?? '').toString().isNotEmpty) ...[
          const SizedBox(height: 8),
          _infoBox((_data!['notice'] ?? '').toString()),
        ],

        const SizedBox(height: 10),

        // 2. Responsive Map + Ranking Area
        LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 780;
            final mapCard = _buildMapCard(
              activeDataset: activeDataset,
              valuesByRegion: valuesByRegion,
              unitLabel: unitLabel,
              decimals: decimals,
              selectedItem: selectedItem,
              useFarms: useFarms,
            );
            final rankingCard = _buildRankingCard(
              items: items,
              unitLabel: unitLabel,
              decimals: decimals,
              useFarms: useFarms,
            );
            if (isWide) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 6, child: mapCard),
                  const SizedBox(width: 12),
                  Expanded(flex: 5, child: rankingCard),
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                mapCard,
                const SizedBox(height: 10),
                rankingCard,
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _buildMapCard({
    required KoreaMapDataset? activeDataset,
    required Map<String, double> valuesByRegion,
    required String unitLabel,
    required int decimals,
    required Map<String, dynamic>? selectedItem,
    required bool useFarms,
  }) {
    final cropTitle = (_data?['cropItem'] ?? _cropCtrl.text.trim()).toString();
    final yearStr = (_data?['year'] ?? '').toString();
    final compareYear = (_data?['compareYear'] ?? '').toString();
    final matchedLabels = (_data?['matchedLabels'] as List? ?? const []).map((e) => e.toString()).toList();
    final totalNum = useFarms
        ? ((_data?['totalFarms'] as num?)?.toDouble() ?? 0.0)
        : ((_data?['totalAreaHa'] as num?)?.toDouble() ?? 0.0);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: kHangyeolBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _data == null
                          ? '대한민국 행정구역 지도'
                          : '$cropTitle (${_level == 'emd' ? (_sigunguFilter.isNotEmpty ? '$_sigunguFilter 읍·면·동' : '읍·면·동') : (_level == 'sigungu' ? '시군구' : '시도')}${yearStr.isNotEmpty ? ' · $yearStr년' : ''})',
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: kHangyeolInk),
                    ),
                    if (_data != null)
                      Text(
                        '합계 ${_formatNumber(totalNum, decimals: decimals)} $unitLabel'
                        '${compareYear.isNotEmpty ? ' · 전년($compareYear) 대비 증감 포함' : ''}'
                        '${matchedLabels.isNotEmpty ? ' · 항목: ${matchedLabels.join(', ')}' : ''}',
                        style: const TextStyle(fontSize: 11.5, color: kHangyeolMuted),
                      ),
                  ],
                ),
              ),
              if (_level == 'emd' && _sidoFilter.isNotEmpty && _sidoFilter != '전체')
                TextButton.icon(
                  onPressed: _loading ? null : _stepUpLevel,
                  icon: const Icon(Icons.arrow_back, size: 16),
                  label: Text(_sidoFilter == '세종특별자치시' ? '전국' : '시군구로'),
                )
              else if (_level == 'sigungu')
                TextButton.icon(
                  onPressed: _loading ? null : _returnToNational,
                  icon: const Icon(Icons.zoom_out_map, size: 16),
                  label: const Text('전국'),
                ),
            ],
          ),
          if (_level == 'sigungu' || _level == 'emd') ...[
            const SizedBox(height: 6),
            Wrap(
              key: const Key('map-breadcrumb'),
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 4,
              runSpacing: 2,
              children: [
                InkWell(
                  onTap: _loading ? null : _returnToNational,
                  child: const Text(
                    '전국',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: kHangyeolPrimary),
                  ),
                ),
                const Text('›', style: TextStyle(fontSize: 12, color: kHangyeolSubtle)),
                if (_sidoFilter == '전체' || _sidoFilter.isEmpty)
                  const Text(
                    '전체 시군구',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: kHangyeolInk),
                  )
                else if (_level == 'emd')
                  InkWell(
                    onTap: _loading ? null : () => _drilldownToSigungu(_sidoFilter),
                    child: Text(
                      _sidoFilter,
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: kHangyeolPrimary),
                    ),
                  )
                else
                  Text(
                    _sidoFilter,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: kHangyeolInk),
                  ),
                if (_level == 'emd' && _sigunguFilter.isNotEmpty) ...[
                  const Text('›', style: TextStyle(fontSize: 12, color: kHangyeolSubtle)),
                  Text(
                    _sigunguFilter,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: kHangyeolInk),
                  ),
                ],
              ],
            ),
          ],
          const SizedBox(height: 8),
          KoreaChoroplethMap(
            dataset: activeDataset,
            valuesByRegion: valuesByRegion,
            selectedRegion: _selectedRegion,
            focusSido: _level != 'sido' && _sidoFilter != '전체' ? _sidoFilter : null,
            focusSigungu: _level == 'emd' && _sigunguFilter.isNotEmpty ? _sigunguFilter : null,
            unitLabel: unitLabel,
            metricTitle: useFarms ? '농가수(가구)' : '재배면적(ha)',
            metricDecimals: decimals,
            canZoomOutLevel: _level != 'sido',
            upLevelLabel: _level == 'emd' && _sidoFilter.isNotEmpty && _sidoFilter != '전체' && _sidoFilter != '세종특별자치시'
                ? _shortSidoLabel(_sidoFilter)
                : null,
            onZoomOutLevel: _loading ? null : _stepUpLevel,
            onResetToNational: _loading ? null : _returnToNational,
            height: 390,
            onSelectRegion: (feat) {
              if (feat == null) {
                setState(() => _selectedRegion = null);
                return;
              }
              if (_loading) return;
              if (_level == 'sido') {
                if (feat.sido == '세종특별자치시') {
                  _drilldownToEmd('세종특별자치시', '세종특별자치시');
                } else if (feat.sido.isNotEmpty) {
                  _drilldownToSigungu(feat.sido);
                }
                return;
              }
              if (_level == 'sigungu') {
                final targetSigungu = feat.sido == '세종특별자치시'
                    ? '세종특별자치시'
                    : (feat.name.isNotEmpty ? feat.name : feat.sigungu);
                if (feat.sido.isNotEmpty && targetSigungu.isNotEmpty) {
                  _drilldownToEmd(feat.sido, targetSigungu);
                }
                return;
              }
              final key = _resolveFeatureRegionKey(feat, valuesByRegion);
              setState(() => _selectedRegion = key);
            },
          ),
          if (selectedItem != null) ...[
            const SizedBox(height: 8),
            _buildSelectedRegionDetail(selectedItem, unitLabel: unitLabel, useFarms: useFarms),
          ],
        ],
      ),
    );
  }

  Widget _buildSelectedRegionDetail(
    Map<String, dynamic> item, {
    required String unitLabel,
    required bool useFarms,
  }) {
    final regionKey = (item['regionKey'] ?? '').toString();
    final sido = (item['sido'] ?? '').toString();
    final sigungu = (item['sigungu'] ?? '').toString();
    final emdTargetSigungu = sigungu.isNotEmpty
        ? sigungu
        : (sido == '세종특별자치시' ? '세종특별자치시' : '');
    final mainVal = useFarms
        ? ((item['farms'] as num?)?.toDouble() ?? 0.0)
        : ((item['areaHa'] as num?)?.toDouble() ?? 0.0);
    final sharePct = (item['sharePct'] as num?)?.toDouble() ?? 0.0;
    final yoyPct = (item['yoyPct'] as num?)?.toDouble();
    final openHa = (item['openAreaHa'] as num?)?.toDouble() ?? 0.0;
    final ghHa = (item['greenhouseAreaHa'] as num?)?.toDouble() ?? 0.0;
    final subtitleParts = <String>[
      if (!useFarms && (openHa > 0 || ghHa > 0))
        '노지 ${_formatNumber(openHa)} ha / 시설 ${_formatNumber(ghHa)} ha',
      if ((item['farms'] as num?) != null && (item['farms'] as num) > 0 && !useFarms)
        '농가 ${_formatNumber((item['farms'] as num).toDouble())}가구',
      if (yoyPct != null)
        '전기 대비 ${yoyPct >= 0 ? '▲' : '▼'}${yoyPct.abs().toStringAsFixed(1)}%',
    ];

    return Container(
      key: const Key('map-selected-detail'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: kHangyeolTint,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: kHangyeolChipBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '$regionKey · ${_formatNumber(mainVal)} $unitLabel (${sharePct.toStringAsFixed(1)}%)',
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: kHangyeolInk),
          ),
          if (subtitleParts.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              subtitleParts.join(' · '),
              style: const TextStyle(fontSize: 11.5, color: kHangyeolMuted),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            alignment: WrapAlignment.end,
            children: [
              if (_level == 'sido' && sido.isNotEmpty)
                OutlinedButton(
                  key: const Key('map-drilldown-button'),
                  onPressed: _loading ? null : () => _drilldownToSigungu(sido),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  ),
                  child: const Text('시군구 보기', style: TextStyle(fontSize: 12)),
                ),
              if (_level == 'sigungu' && sido.isNotEmpty && emdTargetSigungu.isNotEmpty)
                OutlinedButton(
                  key: const Key('map-drilldown-emd-button'),
                  onPressed: _loading ? null : () => _drilldownToEmd(sido, emdTargetSigungu),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  ),
                  child: const Text('읍면동 보기', style: TextStyle(fontSize: 12)),
                ),
              FilledButton(
                key: const Key('map-transfer-selected-button'),
                onPressed: () {
                  final crop = (_data?['cropItem'] ?? _cropCtrl.text.trim()).toString();
                  widget.onTransferToStage1(regionKey, crop);
                },
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                ),
                child: const Text('주산지 발굴', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRankingCard({
    required List<Map<String, dynamic>> items,
    required String unitLabel,
    required int decimals,
    required bool useFarms,
  }) {
    final topVal = items.isEmpty
        ? 1.0
        : math.max(
            1.0,
            useFarms
                ? ((items.first['farms'] as num?)?.toDouble() ?? 1.0)
                : ((items.first['areaHa'] as num?)?.toDouble() ?? 1.0),
          );
    final totalNum = useFarms
        ? ((_data?['totalFarms'] as num?)?.toDouble() ?? 0.0)
        : ((_data?['totalAreaHa'] as num?)?.toDouble() ?? 0.0);
    final prevTotalNum = useFarms
        ? ((_data?['prevTotalFarms'] as num?)?.toDouble() ?? 0.0)
        : ((_data?['prevTotalAreaHa'] as num?)?.toDouble() ?? 0.0);
    final totalYoyPct = prevTotalNum > 0 ? ((totalNum - prevTotalNum) / prevTotalNum) * 100.0 : null;
    final yearStr = (_data?['year'] ?? '').toString();
    final cropTitle = (_data?['cropItem'] ?? _cropCtrl.text.trim()).toString();
    final metricHeader = useFarms ? '농가수(가구)' : '재배면적(ha)';
    final visibleItems = _showAllRows ? items : items.take(15).toList();
    final sources = (_data?['sources'] as List? ?? const [])
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .toList();

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: kHangyeolBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${yearStr.isNotEmpty ? '$yearStr년 ' : ''}$cropTitle 지역별 현황 (${items.length}곳)',
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: kHangyeolInk),
                ),
              ),
              if (items.length > 15)
                TextButton(
                  onPressed: () => setState(() => _showAllRows = !_showAllRows),
                  child: Text(_showAllRows ? '상위 15개만' : '전체 ${items.length}개'),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: const BoxDecoration(
              color: Color(0xff14592c),
              borderRadius: BorderRadius.vertical(top: Radius.circular(8)),
            ),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    '지역별',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white),
                  ),
                ),
                Text(
                  metricHeader,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white),
                ),
              ],
            ),
          ),
          if (items.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xfff4f8f5),
                border: Border(
                  left: BorderSide(color: kHangyeolDivider),
                  right: BorderSide(color: kHangyeolDivider),
                  bottom: BorderSide(color: kHangyeolBorder),
                ),
              ),
              child: Row(
                children: [
                  const Text(
                    '총계',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: kHangyeolInk),
                  ),
                  if (totalYoyPct != null) ...[
                    const SizedBox(width: 8),
                    Text(
                      '${totalYoyPct >= 0 ? '▲' : '▼'}${totalYoyPct.abs().toStringAsFixed(1)}%',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: totalYoyPct >= 0 ? const Color(0xff196728) : const Color(0xffb53838),
                      ),
                    ),
                  ],
                  const Spacer(),
                  Text(
                    '${_formatNumber(totalNum, decimals: decimals)} $unitLabel',
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: kHangyeolInk),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 6),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: Text(
                  _loading
                      ? 'KOSIS 통계를 조회하는 중입니다...'
                      : (_data == null ? '품목을 입력하고 조회를 누르세요.' : '조건에 맞는 지역 통계가 없습니다.'),
                  style: const TextStyle(fontSize: 12.5, color: kHangyeolSubtle),
                ),
              ),
            )
          else
            for (var idx = 0; idx < visibleItems.length; idx++)
              _buildRankingRow(
                rank: idx + 1,
                item: visibleItems[idx],
                topVal: topVal,
                unitLabel: unitLabel,
                decimals: decimals,
                useFarms: useFarms,
              ),
          if (sources.isNotEmpty) ...[
            const Divider(height: 16),
            for (final s in sources)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  '출처: 통계청 KOSIS ${(s['tableName'] ?? '').toString()} (${(s['tblId'] ?? '').toString()}, ${(s['year'] ?? '').toString()}년)',
                  style: const TextStyle(fontSize: 10.5, color: kHangyeolSubtle),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildRankingRow({
    required int rank,
    required Map<String, dynamic> item,
    required double topVal,
    required String unitLabel,
    required int decimals,
    required bool useFarms,
  }) {
    final regionKey = (item['regionKey'] ?? '').toString();
    final sido = (item['sido'] ?? '').toString();
    final sigungu = (item['sigungu'] ?? '').toString();
    final emd = (item['emd'] ?? '').toString();
    final emdTargetSigungu = sigungu.isNotEmpty
        ? sigungu
        : (sido == '세종특별자치시' ? '세종특별자치시' : '');
    final val = useFarms
        ? ((item['farms'] as num?)?.toDouble() ?? 0.0)
        : ((item['areaHa'] as num?)?.toDouble() ?? 0.0);
    final sharePct = (item['sharePct'] as num?)?.toDouble() ?? 0.0;
    final yoyPct = (item['yoyPct'] as num?)?.toDouble();
    final ratio = (val / topVal).clamp(0.0, 1.0);
    final selected = regionKey == _selectedRegion;

    return InkWell(
      key: Key('map-rank-row-$rank'),
      borderRadius: BorderRadius.circular(8),
      onTap: () => setState(() => _selectedRegion = regionKey),
      child: Container(
        margin: const EdgeInsets.only(bottom: 5),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? const Color(0xffeef6ef) : Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: selected ? const Color(0xff196728) : kHangyeolDivider),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                SizedBox(
                  width: 22,
                  child: Text(
                    '$rank',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: rank <= 3 ? const Color(0xff196728) : kHangyeolSubtle,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    (_level == 'emd' && emd.isNotEmpty)
                        ? emd
                        : (_level == 'sigungu' && sigungu.isNotEmpty
                            ? (_sidoFilter == '전체' ? '${_shortSidoLabel(sido)} $sigungu' : sigungu)
                            : regionKey),
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: kHangyeolInk),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  '${_formatNumber(val, decimals: decimals)} $unitLabel',
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: kHangyeolInk),
                ),
              ],
            ),
            const SizedBox(height: 5),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: ratio,
                minHeight: 7,
                backgroundColor: const Color(0xfff1f4f1),
                valueColor: AlwaysStoppedAnimation<Color>(
                  rank <= 3 ? const Color(0xff2c8c38) : const Color(0xff74c06d),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      text: '비중 ${sharePct.toStringAsFixed(1)}%',
                      style: const TextStyle(fontSize: 11, color: kHangyeolMuted),
                      children: [
                        if (yoyPct != null)
                          TextSpan(
                            text: ' · ${yoyPct >= 0 ? '▲' : '▼'}${yoyPct.abs().toStringAsFixed(1)}%',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: yoyPct >= 0 ? const Color(0xff196728) : const Color(0xffb53838),
                            ),
                          ),
                      ],
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (_level == 'sido' && sido.isNotEmpty)
                  TextButton(
                    key: Key('map-row-sigungu-$rank'),
                    onPressed: _loading ? null : () => _drilldownToSigungu(sido),
                    style: TextButton.styleFrom(
                      minimumSize: Size.zero,
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('시군구', style: TextStyle(fontSize: 11.5)),
                  ),
                if (_level == 'sigungu' && sido.isNotEmpty && emdTargetSigungu.isNotEmpty)
                  TextButton(
                    key: Key('map-row-emd-$rank'),
                    onPressed: _loading ? null : () => _drilldownToEmd(sido, emdTargetSigungu),
                    style: TextButton.styleFrom(
                      minimumSize: Size.zero,
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('읍면동', style: TextStyle(fontSize: 11.5)),
                  ),
                TextButton(
                  key: Key('map-row-transfer-$rank'),
                  onPressed: () {
                    final crop = (_data?['cropItem'] ?? _cropCtrl.text.trim()).toString();
                    widget.onTransferToStage1(regionKey, crop);
                  },
                  style: TextButton.styleFrom(
                    minimumSize: Size.zero,
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('발굴', style: TextStyle(fontSize: 11.5)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _errorBox(String message) => Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: const Color(0xfffdecec),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xffe5b8b8)),
        ),
        child: Text(message, style: const TextStyle(fontSize: 12, color: Color(0xff8a1f1f))),
      );

  Widget _infoBox(String message) => Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: const Color(0xfffff8e6),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xffe6cc8f)),
        ),
        child: Text(message, style: const TextStyle(fontSize: 12, color: Color(0xff705010))),
      );
}

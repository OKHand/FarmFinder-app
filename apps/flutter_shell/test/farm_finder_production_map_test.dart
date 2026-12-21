import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:farmfinder_app/src/serverless/client.dart';
import 'package:farmfinder_app/src/serverless/farm_finder.dart';
import 'package:farmfinder_app/src/serverless/farm_finder_production_map.dart';
import 'package:farmfinder_app/src/serverless/farm_finder_settings.dart';
import 'package:farmfinder_app/src/serverless/production_stats_snapshot.dart';

class _MapFakeClient extends AppsScriptPlatformClient {
  _MapFakeClient({this.kosisConfigured = true})
      : super(Uri.parse('https://script.google.com/macros/s/ff-map-test/exec'));

  bool kosisConfigured;
  final List<({String action, Map<String, dynamic>? params})> calls = [];

  @override
  Future<Map<String, dynamic>> call(
    String action, {
    Map<String, dynamic>? params,
    bool authenticated = true,
  }) async {
    calls.add((action: action, params: params));
    switch (action) {
      case 'farmfinder.config':
        return {
          'googleSheetId': '1T26pUoB3u77KnELhB536r8vhsthrhAf1X14igLfGZdA',
          'googleSheetTab': '탐색결과',
          'sheetUrl': 'https://docs.google.com/spreadsheets/d/1T26pUoB3u77KnELhB536r8vhsthrhAf1X14igLfGZdA',
          'geminiModel': 'gemini-2.5-flash',
          'webhookConfigured': true,
          'canWrite': true,
          'envStatus': {
            'gemini': true,
            'enviagro': true,
            'kosis': kosisConfigured,
            'sheets': true,
          },
          'settingsSchema': {
            'statusBadges': [
              {'key': 'enviagro', 'label': '친환경인증', 'ok': true},
              {'key': 'kosis', 'label': 'KOSIS 통계', 'ok': kosisConfigured},
            ],
            'sections': [
              {
                'id': 'secrets',
                'title': '외부 API 인증키',
                'fields': [
                  {
                    'key': 'kosisApiKey',
                    'type': 'secret',
                    'label': 'KOSIS 국가통계포털 OpenAPI 인증키 (FF_KOSIS_API_KEY)',
                    'helper': '주산지 지도(재배면적·농가수) 조회에 사용',
                    'configured': kosisConfigured,
                    'clearKey': 'clearKosis',
                  },
                ],
              },
            ],
            'diagnoseKeys': ['enviagro', 'kosis'],
          },
        };
      case 'farmfinder.history.list':
        return {'items': const [], 'deletedIds': const []};
      case 'farmfinder.history.upsert':
        return {'appended': 0, 'updated': 0, 'items': const []};
      case 'farmfinder.configure':
        if (params?['clearKosis'] == true) {
          kosisConfigured = false;
        } else if ((params?['kosisApiKey'] ?? '').toString().isNotEmpty) {
          kosisConfigured = true;
        }
        return await call('farmfinder.config');
      case 'farmfinder.diagnose':
        return {
          'items': [
            {
              'key': 'enviagro',
              'label': '친환경인증(농관원)',
              'ok': true,
              'status': '정상',
              'detail': '샘플 3건 응답 확인',
            },
            {
              'key': 'kosis',
              'label': 'KOSIS 국가통계포털',
              'ok': kosisConfigured,
              'status': kosisConfigured ? '정상' : '미설정',
              'detail': kosisConfigured ? '노지 채소 재배면적 통계 연결 확인 (최신 2025년)' : 'KOSIS OpenAPI 인증키가 비어 있습니다.',
            },
          ],
        };
      case 'farmfinder.productionMap':
        final crop = (params?['cropItem'] ?? '대파').toString();
        final level = (params?['level'] ?? 'sido').toString();
        final sidoFilter = (params?['sidoFilter'] ?? '').toString();
        final sigunguFilter = (params?['sigunguFilter'] ?? '').toString();
        if (level == 'emd') {
          return {
            'cropItem': crop,
            'matchedLabels': [crop],
            'level': 'emd',
            'facility': params?['facility'] ?? 'all',
            'metric': params?['metric'] ?? 'area',
            'sidoFilter': sidoFilter,
            'sigunguFilter': sigunguFilter,
            'year': '2025',
            'compareYear': '2020',
            'unit': 'ha',
            'hasFarms': true,
            'totalAreaHa': 980,
            'prevTotalAreaHa': 860,
            'totalFarms': 510,
            'prevTotalFarms': 460,
            'sources': [
              {
                'tblId': 'DT_1AG25411',
                'tableName': '2025 농림어업총조사 채소·특용작물 재배 농가 및 면적',
                'facilityType': 'open',
                'year': '2025',
                'compareYear': '2020',
              },
            ],
            'items': [
              {
                'regionKey': '전라남도 신안군 지도읍',
                'sido': '전라남도',
                'sigungu': '신안군',
                'emd': '지도읍',
                'areaHa': 620,
                'prevAreaHa': 540,
                'openAreaHa': 620,
                'greenhouseAreaHa': 0,
                'farms': 320,
                'prevFarms': 290,
                'sharePct': 63.3,
                'yoyPct': 14.8,
              },
              {
                'regionKey': '전라남도 신안군 임자면',
                'sido': '전라남도',
                'sigungu': '신안군',
                'emd': '임자면',
                'areaHa': 360,
                'prevAreaHa': 320,
                'openAreaHa': 360,
                'greenhouseAreaHa': 0,
                'farms': 190,
                'prevFarms': 170,
                'sharePct': 36.7,
                'yoyPct': 12.5,
              },
            ],
            'availableCrops': ['대파', '고추', '배추'],
            'notice': '',
          };
        }
        if (level == 'sigungu') {
          return {
            'cropItem': crop,
            'matchedLabels': [crop],
            'level': 'sigungu',
            'facility': params?['facility'] ?? 'all',
            'metric': params?['metric'] ?? 'area',
            'sidoFilter': sidoFilter,
            'sigunguFilter': '',
            'year': '2025',
            'compareYear': '2020',
            'unit': 'ha',
            'hasFarms': true,
            'totalAreaHa': 2100,
            'prevTotalAreaHa': 1850,
            'totalFarms': 1420,
            'prevTotalFarms': 1300,
            'sources': [
              {
                'tblId': 'DT_1AG2507',
                'tableName': '2025 농림어업총조사 채소·특용작물 재배 농가 및 면적',
                'facilityType': 'open',
                'year': '2025',
                'compareYear': '2020',
              },
            ],
            'items': [
              {
                'regionKey': '전라남도 신안군',
                'sido': '전라남도',
                'sigungu': '신안군',
                'areaHa': 1450,
                'prevAreaHa': 1250,
                'openAreaHa': 1450,
                'greenhouseAreaHa': 0,
                'farms': 820,
                'prevFarms': 750,
                'sharePct': 69.0,
                'yoyPct': 16.0,
              },
              {
                'regionKey': '전라남도 영광군',
                'sido': '전라남도',
                'sigungu': '영광군',
                'areaHa': 650,
                'prevAreaHa': 600,
                'openAreaHa': 650,
                'greenhouseAreaHa': 0,
                'farms': 600,
                'prevFarms': 550,
                'sharePct': 31.0,
                'yoyPct': 8.3,
              },
            ],
            'availableCrops': ['대파', '고추', '배추'],
            'notice': '',
          };
        }
        return {
          'cropItem': crop,
          'matchedLabels': [crop, '시설$crop'],
          'level': 'sido',
          'facility': params?['facility'] ?? 'all',
          'metric': params?['metric'] ?? 'area',
          'sidoFilter': '',
          'year': '2025',
          'compareYear': '2024',
          'unit': 'ha',
          'hasFarms': false,
          'totalAreaHa': 3600,
          'prevTotalAreaHa': 3000,
          'totalFarms': 0,
          'prevTotalFarms': 0,
          'sources': [
            {
              'tblId': 'DT_1ET0013',
              'tableName': '노지 채소 재배면적',
              'facilityType': 'open',
              'year': '2025',
              'compareYear': '2024',
            },
          ],
          'items': [
            {
              'regionKey': '전라남도',
              'sido': '전라남도',
              'sigungu': '',
              'areaHa': 3100,
              'prevAreaHa': 2500,
              'openAreaHa': 2500,
              'greenhouseAreaHa': 600,
              'farms': 0,
              'prevFarms': 0,
              'sharePct': 86.1,
              'yoyPct': 24.0,
            },
            {
              'regionKey': '경기도',
              'sido': '경기도',
              'sigungu': '',
              'areaHa': 500,
              'prevAreaHa': 500,
              'openAreaHa': 400,
              'greenhouseAreaHa': 100,
              'farms': 0,
              'prevFarms': 0,
              'sharePct': 13.9,
              'yoyPct': 0.0,
            },
          ],
          'availableCrops': ['대파', '고추', '배추', '사과'],
          'notice': '',
        };
      default:
        return {};
    }
  }
}

void main() {
  test('Bundled Korea map GeoJSON assets load all 17 sido and 250 sigungu with normalized keys and valid hit polygons', () async {
    TestWidgetsFlutterBinding.ensureInitialized();

    final sidoDs = await KoreaMapDataset.loadAsset('assets/maps/korea_sido.json');
    expect(sidoDs.level, 'sido');
    expect(sidoDs.features.length, 17);
    final sidoKeys = sidoDs.features.map((f) => f.fullName).toSet();
    expect(sidoKeys, containsAll(<String>['강원특별자치도', '전북특별자치도', '세종특별자치시', '전라남도']));

    final chungbuk = sidoDs.features.firstWhere((f) => f.fullName == '충청북도');
    expect(chungbuk.containsLonLat(chungbuk.labelPos.dx, chungbuk.labelPos.dy), isTrue);

    final sigunguDs = await KoreaMapDataset.loadAsset('assets/maps/korea_sigungu.json');
    expect(sigunguDs.level, 'sigungu');
    expect(sigunguDs.features.length, 250);
    final sigunguKeys = sigunguDs.features.map((f) => f.fullName).toSet();
    expect(
      sigunguKeys,
      containsAll(<String>[
        '대구광역시 군위군',
        '인천광역시 미추홀구',
        '경기도 수원시 권선구',
        '세종특별자치시',
      ]),
    );

    final cbEmdDs = await KoreaMapDataset.loadAsset('assets/maps/emd/33.json');
    expect(cbEmdDs.level, 'emd');
    final jecheonFeats = cbEmdDs.features.where((f) => f.sigungu == '제천시').toList();
    expect(jecheonFeats.length, 17);
    expect(cbEmdDs.features.map((f) => f.fullName).toSet(), contains('충청북도 제천시 봉양읍'));

    final daeguEmdDs = await KoreaMapDataset.loadAsset('assets/maps/emd/22.json');
    expect(daeguEmdDs.features.map((f) => f.fullName).toSet(), contains('대구광역시 군위군 삼국유사면'));

    final sejongEmdDs = await KoreaMapDataset.loadAsset('assets/maps/emd/29.json');
    expect(sejongEmdDs.features.map((f) => f.fullName).toSet(), contains('세종특별자치시 조치원읍'));
  });

  testWidgets('Stage 0 Production Map renders choropleth + ranking, drills down sido->sigungu->emd, and transfers region to Stage 1', (tester) async {
    ProductionStatsSnapshotRepository.defaultEnabled = false;
    addTearDown(() => ProductionStatsSnapshotRepository.defaultEnabled = true);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(900, 1200);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final client = _MapFakeClient(kosisConfigured: true)..token = 'a' * 64;
    addTearDown(client.close);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: FarmFinderPage(
          client: client,
          onAuthError: (_) async {},
          canWrite: true,
          canManage: true,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // Default still starts on Stage 1, with 0단계 · 주산지 지도 pill present first
    expect(find.byKey(const Key('farmfinder-stage-map')), findsOneWidget);
    expect(find.byKey(const Key('ff-discover-btn')), findsOneWidget);

    await tester.tap(find.byKey(const Key('farmfinder-stage-map')));
    await tester.pump();
    await tester.runAsync(() async {
      await KoreaMapDataset.loadAsset('assets/maps/korea_sido.json');
      await KoreaMapDataset.loadAsset('assets/maps/korea_sigungu.json');
      await KoreaMapDataset.loadAsset('assets/maps/emd/36.json');
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();

    final initialMapCall = client.calls.lastWhere((c) => c.action == 'farmfinder.productionMap');
    expect(initialMapCall.params?['cropItem'], '대파');
    expect(initialMapCall.params?['level'], 'sido');

    expect(find.byType(KoreaChoroplethMap), findsOneWidget);
    expect(find.byKey(const Key('map-rank-row-1')), findsOneWidget);
    expect(find.text('전라남도'), findsOneWidget);
    expect(find.text('경기도'), findsOneWidget);

    // Drill down from rank #1 (전라남도) into sigungu view with sidoFilter='전라남도'
    await tester.ensureVisible(find.byKey(const Key('map-row-sigungu-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('map-row-sigungu-1')));
    await tester.pumpAndSettle();

    final sigunguCall = client.calls.lastWhere((c) => c.action == 'farmfinder.productionMap');
    expect(sigunguCall.params?['level'], 'sigungu');
    expect(sigunguCall.params?['sidoFilter'], '전라남도');
    expect(find.byKey(const Key('map-breadcrumb')), findsOneWidget);
    expect(find.text('신안군'), findsOneWidget);
    expect(find.text('영광군'), findsOneWidget);

    // Drill down from rank #1 (신안군) into emd view with sidoFilter='전라남도' & sigunguFilter='신안군'
    await tester.ensureVisible(find.byKey(const Key('map-row-emd-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('map-row-emd-1')));
    await tester.pumpAndSettle();

    final emdCall = client.calls.lastWhere((c) => c.action == 'farmfinder.productionMap');
    expect(emdCall.params?['level'], 'emd');
    expect(emdCall.params?['sidoFilter'], '전라남도');
    expect(emdCall.params?['sigunguFilter'], '신안군');
    expect(find.byKey(const Key('map-breadcrumb')), findsOneWidget);
    expect(find.byKey(const Key('map-sigungu-filter')), findsOneWidget);
    expect(find.byKey(const Key('map-floating-tooltip')), findsOneWidget);
    expect(find.byKey(const Key('map-canvas-national-btn')), findsOneWidget);
    expect(find.byKey(const Key('map-canvas-up-btn')), findsOneWidget);
    expect(find.text('지도읍'), findsWidgets);
    expect(find.text('임자면'), findsOneWidget);

    // Zoom-out button (-) at 1.0x steps up one level: emd -> sigungu -> sido (served from in-memory cache with 0 extra network calls)
    final callsBeforeZoomOut = client.calls.where((c) => c.action == 'farmfinder.productionMap').length;
    await tester.ensureVisible(find.byKey(const Key('map-zoom-out-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('map-zoom-out-btn')));
    await tester.pumpAndSettle();
    expect(tester.widget<KoreaChoroplethMap>(find.byType(KoreaChoroplethMap)).dataset!.level, 'sigungu');
    expect(tester.widget<KoreaChoroplethMap>(find.byType(KoreaChoroplethMap)).focusSido, '전라남도');
    expect(client.calls.where((c) => c.action == 'farmfinder.productionMap').length, callsBeforeZoomOut);

    await tester.tap(find.byKey(const Key('map-zoom-out-btn')));
    await tester.pumpAndSettle();
    expect(tester.widget<KoreaChoroplethMap>(find.byType(KoreaChoroplethMap)).dataset!.level, 'sido');
    expect(client.calls.where((c) => c.action == 'farmfinder.productionMap').length, callsBeforeZoomOut);

    // Direct map polygon selection (onSelectRegion) immediately drills down sido -> sigungu -> emd (from cache, 0 extra calls)
    final sidoMapWidget = tester.widget<KoreaChoroplethMap>(find.byType(KoreaChoroplethMap));
    final jeonnamFeat = sidoMapWidget.dataset!.features.firstWhere((f) => f.sido == '전라남도');
    sidoMapWidget.onSelectRegion!(jeonnamFeat);
    await tester.pumpAndSettle();
    expect(tester.widget<KoreaChoroplethMap>(find.byType(KoreaChoroplethMap)).dataset!.level, 'sigungu');
    expect(tester.widget<KoreaChoroplethMap>(find.byType(KoreaChoroplethMap)).focusSido, '전라남도');

    final sigunguMapWidget = tester.widget<KoreaChoroplethMap>(find.byType(KoreaChoroplethMap));
    final sinanFeat = sigunguMapWidget.dataset!.features.firstWhere((f) => f.sido == '전라남도' && f.name == '신안군');
    sigunguMapWidget.onSelectRegion!(sinanFeat);
    await tester.pumpAndSettle();
    expect(tester.widget<KoreaChoroplethMap>(find.byType(KoreaChoroplethMap)).dataset!.level, 'emd');
    expect(tester.widget<KoreaChoroplethMap>(find.byType(KoreaChoroplethMap)).focusSigungu, '신안군');
    expect(client.calls.where((c) => c.action == 'farmfinder.productionMap').length, callsBeforeZoomOut);

    // Transfer rank #1 (전라남도 신안군 지도읍) to Stage 1
    await tester.ensureVisible(find.byKey(const Key('map-row-transfer-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('map-row-transfer-1')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('ff-discover-btn')), findsOneWidget);
    final regionField = tester.widget<TextField>(find.byKey(const Key('ff-region')));
    final cropField = tester.widget<TextField>(find.byKey(const Key('ff-crop')));
    expect(regionField.controller?.text, '전라남도 신안군 지도읍');
    expect(cropField.controller?.text, '대파');
  });

  testWidgets('FarmFinderSettingsPage saves KOSIS key and runs enviagro + kosis diagnostics', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final client = _MapFakeClient(kosisConfigured: false)..token = 'a' * 64;
    addTearDown(client.close);

    await tester.pumpWidget(MaterialApp(
      home: FarmFinderSettingsPage(client: client, onAuthError: (_) async {}),
    ));
    await tester.pumpAndSettle();

    expect(find.text('KOSIS 통계 미설정'), findsOneWidget);
    expect(find.text('친환경인증 연결됨'), findsOneWidget);

    final kosisField = find.widgetWithText(TextField, 'KOSIS 국가통계포털 OpenAPI 인증키 (FF_KOSIS_API_KEY)');
    await tester.scrollUntilVisible(kosisField, 250, scrollable: find.byType(Scrollable).first);
    await tester.enterText(kosisField, 'kosis-ui-key-123');

    await tester.scrollUntilVisible(find.byKey(const Key('ff-settings-save')), 300, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.byKey(const Key('ff-settings-save')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ff-settings-save')));
    await tester.pumpAndSettle();

    final cfgCall = client.calls.lastWhere((c) => c.action == 'farmfinder.configure');
    expect(cfgCall.params?['kosisApiKey'], 'kosis-ui-key-123');
    await tester.scrollUntilVisible(find.text('KOSIS 통계 연결됨'), -300, scrollable: find.byType(Scrollable).first);
    expect(find.text('KOSIS 통계 연결됨'), findsOneWidget);

    await tester.scrollUntilVisible(find.byKey(const Key('ff-settings-diagnose')), 300, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.byKey(const Key('ff-settings-diagnose')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ff-settings-diagnose')));
    await tester.pumpAndSettle();

    final diagCall = client.calls.lastWhere((c) => c.action == 'farmfinder.diagnose');
    expect((diagCall.params?['keys'] as List), containsAll(<String>['enviagro', 'kosis']));
    await tester.scrollUntilVisible(find.text('KOSIS 국가통계포털 · 정상'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('KOSIS 국가통계포털 · 정상'), findsOneWidget);
    expect(find.text('친환경인증(농관원) · 정상'), findsOneWidget);
  });

  test('ProductionStatsSnapshotRepository matches crops accurately and serves 3-level gzipped data in 0 network calls', () async {
    expect(matchSnapshotCropName('대파', '대파').score, 100);
    expect(matchSnapshotCropName('양파', '대파').matched, isFalse);
    expect(matchSnapshotCropName('배추', '배').matched, isFalse);
    expect(matchSnapshotCropName('건고추', '고추').score, 90);
    expect(matchSnapshotCropName('풋고추', '고추').score, 90);

    final bundle = _MemorySnapshotBundle({
      'assets/stats/meta.json': utf8.encode(jsonEncode({
        'schema': 1,
        'source': 'AGRION_BDP',
        'sourceName': '농업경영체 등록정보 통계(농업ON 스냅샷)',
        'year': '2025',
        'compareYear': '2024',
        'generatedAt': '2026-12-16T22:00:00Z',
        'crops': ['대파', '양파', '건고추', '풋고추'],
      })),
      'assets/stats/sido_sigungu.json.gz': gzip.encode(utf8.encode(jsonEncode({
        'sido': {
          '전라남도': [[0, 3200.5, 3000.0], [1, 8000.0, 7900.0], [2, 1200.0, 1100.0], [3, 300.0, 290.0]],
          '경기도': [[0, 2100.0, 2000.0]],
        },
        'sigungu': {
          '전라남도 신안군': [[0, 1270.5, 1200.0], [1, 1400.0, 1300.0]],
          '전라남도 영광군': [[0, 480.0, 460.0]],
          '경기도 포천시': [[0, 500.0, 490.0]],
        },
      }))),
      'assets/stats/emd/36.json.gz': gzip.encode(utf8.encode(jsonEncode({
        '전라남도 신안군': {
          '임자면': [[0, 628.4, 600.0]],
          '안좌면': [[0, 28.2, 26.9], [1, 135.9, 120.4]],
        },
      }))),
    });

    final repo = ProductionStatsSnapshotRepository(bundle: bundle, enabled: true);

    final sido = await repo.query(cropItem: '대파', level: 'sido', facility: 'all', metric: 'area');
    expect(sido, isNotNull);
    expect(sido!['snapshotHit'], isTrue);
    expect((sido['items'] as List).map((e) => e['regionKey']), ['전라남도', '경기도']);
    expect(sido['totalAreaHa'], 5300.5);

    // 고추 combines 건고추 + 풋고추 (1200 + 300 = 1500)
    final pepper = await repo.query(cropItem: '고추', level: 'sido', facility: 'all', metric: 'area');
    expect(pepper, isNotNull);
    expect((pepper!['items'] as List).first['areaHa'], 1500.0);

    final sg = await repo.query(cropItem: '대파', level: 'sigungu', facility: 'all', metric: 'area', sidoFilter: '전라남도');
    expect(sg, isNotNull);
    expect((sg!['items'] as List).map((e) => e['regionKey']), ['전라남도 신안군', '전라남도 영광군']);

    final emd = await repo.query(
      cropItem: '대파',
      level: 'emd',
      facility: 'all',
      metric: 'area',
      sidoFilter: '전라남도',
      sigunguFilter: '신안군',
    );
    expect(emd, isNotNull);
    expect((emd!['items'] as List).map((e) => e['regionKey']), ['전라남도 신안군 임자면', '전라남도 신안군 안좌면']);
    expect((emd['items'] as List).first['areaHa'], 628.4);

    // KOSIS-exclusive slices (노지/시설/농가수) on 시도/시군구 must return null so live KOSIS + disk cache handles them
    expect(await repo.query(cropItem: '대파', level: 'sido', facility: 'open', metric: 'area'), isNull);
    expect(await repo.query(cropItem: '대파', level: 'sigungu', facility: 'all', metric: 'farms', sidoFilter: '전라남도'), isNull);
  });

  testWidgets('ProductionMapPanel uses bundled snapshot (0 API calls) across sido->sigungu->emd and falls back to live API on 노지', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(900, 1200);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final bundle = _MemorySnapshotBundle({
      'assets/stats/meta.json': utf8.encode(jsonEncode({
        'schema': 1,
        'year': '2025',
        'compareYear': '2024',
        'crops': ['대파'],
      })),
      'assets/stats/sido_sigungu.json.gz': gzip.encode(utf8.encode(jsonEncode({
        'sido': {'전라남도': [[0, 3200.5, 3000.0]]},
        'sigungu': {'전라남도 신안군': [[0, 1270.5, 1200.0]]},
      }))),
      'assets/stats/emd/36.json.gz': gzip.encode(utf8.encode(jsonEncode({
        '전라남도 신안군': {
          '임자면': [[0, 628.4, 600.0]],
          '안좌면': [[0, 28.2, 26.9]],
        },
      }))),
    });

    final client = _MapFakeClient(kosisConfigured: false)..token = 'a' * 64;
    addTearDown(client.close);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: FarmFinderProductionMapPanel(
            client: client,
            kosisConfigured: false,
            canWrite: true,
            onAuthError: (_) async {},
            onTransferToStage1: (_, __) {},
            snapshotRepo: ProductionStatsSnapshotRepository(bundle: bundle, enabled: true),
          ),
        ),
      ),
    ));
    await tester.runAsync(() async {
      await KoreaMapDataset.loadAsset('assets/maps/korea_sido.json');
      await KoreaMapDataset.loadAsset('assets/maps/korea_sigungu.json');
      await KoreaMapDataset.loadAsset('assets/maps/emd/36.json');
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();

    // Renders 시도 from snapshot with 0 network calls even when KOSIS key is not configured!
    expect(client.calls.where((c) => c.action == 'farmfinder.productionMap'), isEmpty);
    expect(find.text('전라남도'), findsOneWidget);

    // Drilldown 시도 -> 시군구 -> 읍면동 ALL in 0 network calls!
    await tester.ensureVisible(find.byKey(const Key('map-row-sigungu-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('map-row-sigungu-1')));
    await tester.pumpAndSettle();
    expect(find.text('신안군'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('map-row-emd-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('map-row-emd-1')));
    await tester.pumpAndSettle();
    expect(find.text('임자면'), findsWidgets);
    expect(client.calls.where((c) => c.action == 'farmfinder.productionMap'), isEmpty);

    // Switching back to 시도 and tapping 노지 hits live API ONCE
    await tester.tap(find.byKey(const Key('map-level-sido')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('map-facility-open')));
    await tester.pumpAndSettle();
    expect(client.calls.where((c) => c.action == 'farmfinder.productionMap').length, 1);
  });

  test('ProductionMapDiskCache persists live KOSIS entries across restarts and supports invalidation', () async {
    final tmpDir = await Directory.systemTemp.createTemp('ff_prodmap_cache_test_');
    addTearDown(() async {
      if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
    });

    final cache1 = ProductionMapDiskCache(directoryResolver: () async => tmpDir.path);
    await cache1.put('대파|sido|open||', {
      'cropItem': '대파',
      'level': 'sido',
      'totalAreaHa': 3200.5,
      'items': [
        {'regionKey': '전라남도', 'areaHa': 3200.5},
      ],
    });

    final cache2 = ProductionMapDiskCache(directoryResolver: () async => tmpDir.path);
    final restored = await cache2.get('대파|sido|open||');
    expect(restored, isNotNull);
    expect(restored!['totalAreaHa'], 3200.5);
    expect(((restored['items'] as List).first as Map)['regionKey'], '전라남도');

    await cache2.remove('대파|sido|open||');
    final cache3 = ProductionMapDiskCache(directoryResolver: () async => tmpDir.path);
    expect(await cache3.get('대파|sido|open||'), isNull);
  });

  test('Real bundled assets/stats/ nationwide snapshot loads 17 sidos, sigungus, and emds instantly', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final repo = ProductionStatsSnapshotRepository(enabled: true);
    final loaded = await repo.ensureMetaLoaded();
    expect(loaded, isTrue);

    final sido = await repo.query(cropItem: '대파', level: 'sido', facility: 'all', metric: 'area');
    expect(sido, isNotNull);
    expect((sido!['items'] as List).length, greaterThanOrEqualTo(15));
    expect((sido['items'] as List).first['sido'], '전라남도');

    final sg = await repo.query(cropItem: '대파', level: 'sigungu', facility: 'all', metric: 'area', sidoFilter: '전라남도');
    expect(sg, isNotNull);
    final sgKeys = (sg!['items'] as List).map((e) => e['regionKey']).toList();
    expect(sgKeys, containsAll(<String>['전라남도 진도군', '전라남도 신안군']));

    final shinanEmd = await repo.query(
      cropItem: '대파',
      level: 'emd',
      facility: 'all',
      metric: 'area',
      sidoFilter: '전라남도',
      sigunguFilter: '신안군',
    );
    expect(shinanEmd, isNotNull);
    expect((shinanEmd!['items'] as List).first['regionKey'], '전라남도 신안군 임자면');
    expect((shinanEmd['items'] as List).map((e) => e['regionKey']), contains('전라남도 신안군 안좌면'));

    final pyeongchangEmd = await repo.query(
      cropItem: '대파',
      level: 'emd',
      facility: 'all',
      metric: 'area',
      sidoFilter: '강원특별자치도',
      sigunguFilter: '평창군',
    );
    expect(pyeongchangEmd, isNotNull);
    expect((pyeongchangEmd!['items'] as List).first['regionKey'], '강원특별자치도 평창군 진부면');
  });
}

class _MemorySnapshotBundle extends CachingAssetBundle {
  _MemorySnapshotBundle(this._files);

  final Map<String, List<int>> _files;

  @override
  Future<ByteData> load(String key) async {
    final bytes = _files[key];
    if (bytes == null) {
      throw FlutterError('Asset not found: $key');
    }
    return ByteData.sublistView(Uint8List.fromList(bytes));
  }
}


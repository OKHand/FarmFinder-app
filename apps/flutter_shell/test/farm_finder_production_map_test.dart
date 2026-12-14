import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:farmfinder_app/src/serverless/client.dart';
import 'package:farmfinder_app/src/serverless/farm_finder.dart';
import 'package:farmfinder_app/src/serverless/farm_finder_production_map.dart';
import 'package:farmfinder_app/src/serverless/farm_finder_settings.dart';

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
            'groq': false,
            'openrouter': false,
            'tavily': false,
            'firecrawl': false,
            'duckduckgo': true,
            'searxng': false,
            'naver': false,
            'serper': false,
            'gap': true,
            'atfis': true,
            'enviagro': true,
            'kosis': kosisConfigured,
            'juso': true,
            'sheets': true,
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
}

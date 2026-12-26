import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:farmfinder_app/src/serverless/client.dart';
import 'package:farmfinder_app/src/serverless/farm_finder.dart';
import 'package:farmfinder_app/src/serverless/farm_finder_history_store.dart';
import 'package:farmfinder_app/src/serverless/farm_finder_settings.dart';

class _FakeClient extends AppsScriptPlatformClient {
  _FakeClient() : super(Uri.parse('https://script.google.com/macros/s/ff-test/exec'));

  final List<({String action, Map<String, dynamic>? params})> calls = [];
  bool geminiConfigured = true;
  String geminiModel = 'gemini-2.5-flash';
  Future<Map<String, dynamic>> Function(String action, Map<String, dynamic>? params)? callOverride;

  @override
  Future<Map<String, dynamic>> call(
    String action, {
    Map<String, dynamic>? params,
    bool authenticated = true,
  }) async {
    calls.add((action: action, params: params));
    if (callOverride != null) {
      final overridden = await callOverride!(action, params);
      if (overridden.isNotEmpty) return overridden;
    }
    switch (action) {
      case 'farmfinder.config':
        return {
          'googleSheetId': '1T26pUoB3u77KnELhB536r8vhsthrhAf1X14igLfGZdA',
          'googleSheetTab': '탐색결과',
          'sheetUrl': 'https://docs.google.com/spreadsheets/d/1T26pUoB3u77KnELhB536r8vhsthrhAf1X14igLfGZdA',
          'geminiModel': geminiModel,
          'webhookConfigured': true,
          'canWrite': true,
          'envStatus': {
            'gemini': geminiConfigured,
            'sheets': true,
          },
          'settingsSchema': {
            'statusBadges': [
              {'key': 'gemini', 'label': 'Gemini', 'ok': geminiConfigured},
              {'key': 'groq', 'label': 'Groq 보조', 'ok': false},
              {'key': 'openrouter', 'label': 'OpenRouter 보조', 'ok': false},
              {'key': 'tavily', 'label': 'Tavily', 'ok': false},
              {'key': 'duckduckgo', 'label': 'DuckDuckGo', 'ok': true},
              {'key': 'searxng', 'label': 'SearXNG', 'ok': false},
            ],
            'sections': [
              {
                'id': 'basic',
                'title': '기본 · 시트 설정',
                'fields': [
                  {'key': 'geminiModel', 'type': 'text', 'label': 'Gemini 모델', 'value': geminiModel},
                  {'key': 'groqModel', 'widgetKey': 'ff-setting-groq-model', 'type': 'text', 'label': 'Groq 보조 모델', 'value': 'openai/gpt-oss-20b'},
                  {'key': 'openrouterModel', 'widgetKey': 'ff-setting-openrouter-model', 'type': 'text', 'label': 'OpenRouter 보조 모델', 'value': 'openrouter/free'},
                ],
              },
              {
                'id': 'keywords',
                'title': '검색 키워드 설정',
                'fields': [
                  {'key': 'discoverKeywords', 'widgetKey': 'ff-setting-discover-keywords', 'type': 'text', 'label': '주산지 발굴 기본 키워드', 'value': ''},
                ],
              },
              {
                'id': 'secrets',
                'title': '외부 API 인증키',
                'fields': [
                  {'key': 'groqApiKey', 'type': 'secret', 'label': 'Groq API 키 (Gemini 한도 초과 시 보조 · 선택)', 'configured': false, 'clearKey': 'clearGroq'},
                  {'key': 'openrouterApiKey', 'type': 'secret', 'label': 'OpenRouter API 키 (Gemini·Groq 실패 시 · 선택)', 'configured': false, 'clearKey': 'clearOpenrouter'},
                  {'key': 'tavilyApiKey', 'type': 'secret', 'label': 'Tavily 웹 검색 API 키 (우선 사용 · 선택)', 'configured': false, 'clearKey': 'clearTavily'},
                  {'key': 'searxngUrl', 'type': 'text', 'label': 'SearXNG 인스턴스 URL (선택 · 비워두면 공개 서버 사용)', 'value': '', 'configured': false, 'clearKey': 'clearSearxng'},
                ],
              },
            ],
            'diagnoseKeys': ['gemini', 'groq', 'openrouter', 'tavily', 'duckduckgo', 'searxng'],
          },
        };
      case 'farmfinder.discover':
        return {
          'modeUsed': params?['mode'] ?? 'eco',
          'region': params?['region'] ?? '',
          'cropItem': params?['cropItem'] ?? '',
          'overviewSummary': '의성 봉양 사과 대표 조직 1건을 찾았습니다.',
          'leaders': [
            {
              'leaderType': '대표 작목반',
              'cropGroupName': '봉양사과작목반',
              'farmName': '청솔농원',
              'representative': '김철수',
              'cropItem': '사과',
              'subRegion': '경북 의성군 봉양면',
              'scaleOrBadge': 'GAP 인증',
              'summary': '대표 선도 출하 조직',
              'phone': '054-833-0000',
              'sourceTitle': '지역 기사',
              'sourceUrl': 'https://example.com/1',
              'sourceType': '뉴스',
            },
          ],
          'traceSteps': [
            {
              'stepNo': 1,
              'toolName': 'google_rss',
              'toolLabel': 'Google 뉴스 RSS',
              'querySummary': '경북 의성 사과',
              'findingsSummary': '3건 수집',
              'urls': ['https://example.com/1'],
            },
          ],
          'traceId': 'trc-d-001',
          'algoVersion': 'ff-algo-1.1',
          'fromCache': false,
          'usageSummary': {
            'geminiCalls': 1,
            'externalCalls': 1,
            'localCsvHits': 0,
            'cacheHits': 0,
            'totalTokens': 980,
            'model': geminiModel,
          },
        };
      case 'farmfinder.trace':
        return {
          'modeUsed': params?['mode'] ?? 'eco',
          'traceId': 'trc-t-001',
          'algoVersion': 'ff-algo-1.1',
          'planId': 'farm_v1',
          'inputSummary': '봉양사과작목반 · 청솔농원',
          'summary': '행안부 검증 주소 1건을 확인했습니다.',
          'candidates': [
            {
              'cropGroupName': '봉양사과작목반',
              'farmName': '청솔농원',
              'representative': '김철수',
              'cropItem': '사과',
              'roadAddress': '경상북도 의성군 봉양면 도리원1길 31',
              'jibunAddress': '경상북도 의성군 봉양면 화전리 100',
              'postalCode': '37337',
              'phone': '054-833-0000',
              'verificationStatus': '확정',
              'confidenceScore': 90,
              'reasoningSummary': '행안부 주소 확인 일치',
              'sourceUrls': ['https://example.com/1'],
            },
          ],
          'verifiedAddresses': [
            {
              'roadAddress': '경상북도 의성군 봉양면 도리원1길 31',
              'jibunAddress': '경상북도 의성군 봉양면 화전리 100',
              'postalCode': '37337',
            },
          ],
          'traceSteps': [],
          'fromCache': false,
          'usageSummary': {
            'geminiCalls': 1,
            'externalCalls': 2,
            'localCsvHits': 0,
            'cacheHits': 0,
            'totalTokens': 1510,
            'model': geminiModel,
          },
        };
      case 'farmfinder.feedback':
        return {
          'ok': true,
          'traceId': params?['traceId'] ?? '',
          'score': params?['score'] ?? 0,
          'historyRow': 2,
          'traceRowUpdated': true,
        };
      case 'farmfinder.verifyAddress':
        return {
          'ok': true,
          'addresses': [
            {
              'roadAddress': '경상북도 의성군 봉양면 도리원1길 31-2',
              'jibunAddress': '경상북도 의성군 봉양면 화전리 100-2',
              'postalCode': '37338',
            },
          ],
        };
      case 'farmfinder.saveSheet':
        return {'ok': true, 'method': 'webhook', 'rowNumber': 15, 'sheetUrl': 'https://docs.google.com/spreadsheets/d/test'};
      case 'farmfinder.configure':
        if (params?['geminiModel'] != null) geminiModel = params!['geminiModel'] as String;
        return await call('farmfinder.config');
      case 'farmfinder.diagnose':
        return {
          'items': [
            {'key': 'gemini', 'label': 'Gemini API', 'ok': true, 'status': '정상', 'detail': '응답 확인'},
          ],
        };
      default:
        return {};
    }
  }
}

void main() {
  testWidgets('Stage 1 discovery transfers clue to Stage 2, edits downgrade 확정, manual verify restores, and sheet save works', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final client = _FakeClient()..token = 'a' * 64;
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

    expect(find.text('농가 찾기'), findsOneWidget);
    expect(find.text('농가 찾기 (FarmFinder)'), findsNothing);
    expect(find.text('4회'), findsOneWidget);
    expect(find.text('6회'), findsOneWidget);
    expect(find.text('8회'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('ff-region')), '경북 의성');
    await tester.enterText(find.byKey(const Key('ff-crop')), '사과');
    await tester.tap(find.text('6회'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ff-discover-btn')));
    await tester.pumpAndSettle();

    final discCall = client.calls.lastWhere((c) => c.action == 'farmfinder.discover');
    expect(discCall.params?['searchCount'], 6);
    expect(find.textContaining('봉양사과작목반'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('ff-transfer-0')));
    await tester.tap(find.byKey(const Key('ff-transfer-0')));
    await tester.pumpAndSettle();

    // Prefilled Stage 2 form uses 4 searches (eco) by default
    expect(find.byKey(const Key('ff-trace-btn')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('ff-trace-btn')));
    await tester.tap(find.byKey(const Key('ff-trace-btn')));
    await tester.pumpAndSettle();

    final traceCall = client.calls.lastWhere((c) => c.action == 'farmfinder.trace');
    expect(traceCall.params?['cropGroupName'], '봉양사과작목반');
    expect(traceCall.params?['searchCount'], 4);
    expect(traceCall.params?['mode'], 'eco');
    expect(find.text('확정 · 90점'), findsOneWidget);

    // Editing road address manually downgrades 확정 -> 추정
    await tester.enterText(find.byKey(const Key('ff-cand-road-0')), '경상북도 의성군 봉양면 도리원1길 99');
    await tester.pumpAndSettle();
    expect(find.textContaining('추정 · 90점'), findsOneWidget);

    // Manual re-verification promotes back to 확정
    await tester.ensureVisible(find.byKey(const Key('ff-verify-addr-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ff-verify-addr-0')));
    await tester.pumpAndSettle();
    expect(find.text('확정 · 95점'), findsOneWidget);

    // Save to Google Sheet
    await tester.ensureVisible(find.byKey(const Key('ff-save-trace-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ff-save-trace-0')));
    await tester.pumpAndSettle();

    final saveCall = client.calls.lastWhere((c) => c.action == 'farmfinder.saveSheet');
    expect(saveCall.params?['roadAddress'], '경상북도 의성군 봉양면 도리원1길 31-2');
    expect(saveCall.params?['verificationStatus'], '확정');
    expect(find.text('저장됨'), findsOneWidget);
  });

  testWidgets('Viewer sees read-only notice and cannot trigger quota-consuming actions', (tester) async {
    final client = _FakeClient()..token = 'a' * 64;
    addTearDown(client.close);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: FarmFinderPage(
          client: client,
          onAuthError: (_) async {},
          canWrite: false,
          canManage: false,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('열람 전용 계정'), findsOneWidget);
    expect(find.byKey(const Key('farmfinder-open-settings')), findsNothing);
    await tester.tap(find.byKey(const Key('ff-discover-btn')));
    await tester.pumpAndSettle();
    expect(client.calls.where((c) => c.action == 'farmfinder.discover'), isEmpty);
  });

  testWidgets('Admin settings page saves configuration and runs manual diagnostics', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final client = _FakeClient()..token = 'a' * 64;
    addTearDown(client.close);

    await tester.pumpWidget(MaterialApp(
      home: FarmFinderSettingsPage(client: client, onAuthError: (_) async {}),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Gemini 연결됨'), findsOneWidget);
    expect(find.text('Groq 보조 미설정'), findsOneWidget);
    expect(find.text('OpenRouter 보조 미설정'), findsOneWidget);
    expect(find.text('Tavily 미설정'), findsOneWidget);
    expect(find.text('DuckDuckGo 연결됨'), findsOneWidget);
    expect(find.text('SearXNG 미설정'), findsOneWidget);

    final groqModelField = find.byKey(const Key('ff-setting-groq-model'));
    await tester.scrollUntilVisible(groqModelField, 200, scrollable: find.byType(Scrollable).first);
    await tester.enterText(groqModelField, 'meta-llama/llama-4-scout-17b-16e-instruct');

    final orModelField = find.byKey(const Key('ff-setting-openrouter-model'));
    await tester.scrollUntilVisible(orModelField, 200, scrollable: find.byType(Scrollable).first);
    await tester.enterText(orModelField, 'openrouter/free');

    final discKwField = find.byKey(const Key('ff-setting-discover-keywords'));
    await tester.scrollUntilVisible(discKwField, 200, scrollable: find.byType(Scrollable).first);
    await tester.enterText(discKwField, '선도농가 연구회');

    final groqField = find.widgetWithText(TextField, 'Groq API 키 (Gemini 한도 초과 시 보조 · 선택)');
    await tester.scrollUntilVisible(groqField, 200, scrollable: find.byType(Scrollable).first);
    await tester.enterText(groqField, 'gsk_test_key_1234');

    final orField = find.widgetWithText(TextField, 'OpenRouter API 키 (Gemini·Groq 실패 시 · 선택)');
    await tester.scrollUntilVisible(orField, 200, scrollable: find.byType(Scrollable).first);
    await tester.enterText(orField, 'sk-or-v1-test-key-1234');

    final tavilyField = find.widgetWithText(TextField, 'Tavily 웹 검색 API 키 (우선 사용 · 선택)');
    await tester.scrollUntilVisible(tavilyField, 200, scrollable: find.byType(Scrollable).first);
    await tester.enterText(tavilyField, 'tvly-test-key-1234');
    final searxField = find.widgetWithText(TextField, 'SearXNG 인스턴스 URL (선택 · 비워두면 공개 서버 사용)');
    await tester.scrollUntilVisible(searxField, 200, scrollable: find.byType(Scrollable).first);
    await tester.enterText(searxField, 'https://searx.example.org');
    await tester.scrollUntilVisible(find.byKey(const Key('ff-settings-save')), 300, scrollable: find.byType(Scrollable).first);
    await tester.drag(find.byType(ListView), const Offset(0, -180));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ff-settings-save')));
    await tester.pumpAndSettle();
    final cfgCall = client.calls.lastWhere((c) => c.action == 'farmfinder.configure');
    expect(cfgCall.params?['groqModel'], 'meta-llama/llama-4-scout-17b-16e-instruct');
    expect(cfgCall.params?['groqApiKey'], 'gsk_test_key_1234');
    expect(cfgCall.params?['openrouterModel'], 'openrouter/free');
    expect(cfgCall.params?['openrouterApiKey'], 'sk-or-v1-test-key-1234');
    expect(cfgCall.params?['discoverKeywords'], '선도농가 연구회');
    expect(cfgCall.params?['tavilyApiKey'], 'tvly-test-key-1234');
    expect(cfgCall.params?['searxngUrl'], 'https://searx.example.org');

    await tester.scrollUntilVisible(find.byKey(const Key('ff-settings-diagnose')), 300, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.byKey(const Key('ff-settings-diagnose')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ff-settings-diagnose')));
    await tester.pumpAndSettle();
    final diagCall = client.calls.lastWhere((c) => c.action == 'farmfinder.diagnose');
    expect((diagCall.params?['keys'] as List), containsAll(['groq', 'openrouter', 'tavily', 'duckduckgo', 'searxng']));
    await tester.scrollUntilVisible(find.text('Gemini API · 정상'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('Gemini API · 정상'), findsOneWidget);
  });

  testWidgets('Stage 2 can be queued while Stage 1 is running and completed results can be switched from queue card', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final discCompleter = Completer<Map<String, dynamic>>();
    final traceCompleter = Completer<Map<String, dynamic>>();

    final client = _FakeClient()
      ..token = 'a' * 64
      ..callOverride = (action, params) {
        if (action == 'farmfinder.discover') return discCompleter.future;
        if (action == 'farmfinder.trace') return traceCompleter.future;
        return Future.value({});
      };
    addTearDown(client.close);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: FarmFinderPage(
          client: client,
          onAuthError: (_) async {},
          canWrite: true,
          canManage: true,
          queueCooldown: Duration.zero,
          queueSkipCooldown: Duration.zero,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // 1단계 검색 시작 (진행 중 상태 유지)
    await tester.enterText(find.byKey(const Key('ff-region')), '충남 천안');
    await tester.enterText(find.byKey(const Key('ff-crop')), '오이');
    await tester.tap(find.byKey(const Key('ff-discover-btn')));
    await tester.pump();

    expect(find.byKey(const Key('ff-live-progress')), findsOneWidget);
    expect(find.text('발굴 대기열에 추가'), findsOneWidget);

    // 1단계 실행 중에 2단계 탭으로 이동해 2단계 검색을 대기열에 추가
    await tester.tap(find.byKey(const Key('farmfinder-stage-trace')));
    await tester.pump();
    expect(find.text('추적 대기열에 추가'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('ff-trace-farm')), '손동진');
    await tester.enterText(find.byKey(const Key('ff-trace-region')), '충남 천안');
    await tester.enterText(find.byKey(const Key('ff-trace-crop')), '오이');
    await tester.ensureVisible(find.byKey(const Key('ff-trace-btn')));
    await tester.tap(find.byKey(const Key('ff-trace-btn')));
    await tester.pump();

    // 공용 대기열 카드가 표시되고 2단계 요청은 아직 호출되지 않음(순차 대기)
    expect(find.byKey(const Key('ff-queue-card')), findsOneWidget);
    expect(find.byKey(const Key('ff-queue-item-0')), findsOneWidget);
    expect(find.byKey(const Key('ff-queue-item-1')), findsOneWidget);
    expect(client.calls.where((c) => c.action == 'farmfinder.trace'), isEmpty);

    // 1단계 완료 -> 이어서 2단계가 자동 시작되어야 함
    discCompleter.complete({
      'modeUsed': 'eco',
      'region': '충남 천안',
      'cropItem': '오이',
      'overviewSummary': '천안 오이 1단계 완료',
      'leaders': [
        {
          'leaderType': '영농조합법인',
          'cropGroupName': '아우내영농조합법인',
          'farmName': '',
          'representative': '이규학',
          'cropItem': '오이',
          'subRegion': '천안시 동남구 병천면',
          'scaleOrBadge': 'GAP 인증',
          'summary': '천안 동남구 오이 주산 조직',
          'phone': '',
          'sourceTitle': '지역 농가 정보',
          'sourceUrl': 'https://example.com/cheonan',
          'sourceType': '공공',
        },
      ],
      'traceSteps': [],
      'fromCache': false,
      'usageSummary': {'geminiCalls': 1, 'externalCalls': 2, 'model': 'gemini-2.5-flash'},
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(client.calls.where((c) => c.action == 'farmfinder.trace').length, 1);

    // 2단계 완료
    traceCompleter.complete({
      'modeUsed': 'eco',
      'inputSummary': '손동진 · 오이',
      'summary': '손동진 2단계 완료',
      'candidates': [
        {
          'cropGroupName': '아우내영농조합법인',
          'farmName': '손동진',
          'representative': '이규학',
          'cropItem': '오이',
          'roadAddress': '충청남도 천안시 동남구 병천면 탑원1길 10',
          'jibunAddress': '충청남도 천안시 동남구 병천면 탑원리 10',
          'postalCode': '31249',
          'phone': '041-555-0101',
          'verificationStatus': '확정',
          'confidenceScore': 92,
          'reasoningSummary': 'GAP·도로명주소 검증 일치',
          'sourceUrls': ['https://example.com/cheonan'],
        },
      ],
      'verifiedAddresses': [],
      'traceSteps': [],
      'fromCache': false,
      'usageSummary': {'geminiCalls': 1, 'externalCalls': 3, 'model': 'gemini-2.5-flash'},
    });
    await tester.pumpAndSettle();

    // 현재 2단계 화면이므로 2단계 결과가 표시됨
    expect(find.text('손동진 2단계 완료'), findsOneWidget);
    expect(find.text('충청남도 천안시 동남구 병천면 탑원1길 10'), findsOneWidget);

    // 대기열에서 1단계 완료 항목을 탭하면 1단계 결과 화면으로 전환
    await tester.ensureVisible(find.byKey(const Key('ff-queue-item-0')));
    await tester.tap(find.byKey(const Key('ff-queue-item-0')));
    await tester.pumpAndSettle();
    expect(find.text('천안 오이 1단계 완료'), findsOneWidget);
    expect(find.text('아우내영농조합법인'), findsOneWidget);

    // 다시 대기열에서 2단계 완료 항목을 탭하면 2단계 결과 화면으로 복귀
    await tester.ensureVisible(find.byKey(const Key('ff-queue-item-1')));
    await tester.tap(find.byKey(const Key('ff-queue-item-1')));
    await tester.pumpAndSettle();
    expect(find.text('손동진 2단계 완료'), findsOneWidget);
    expect(find.text('충청남도 천안시 동남구 병천면 탑원1길 10'), findsOneWidget);
  });

  testWidgets('Stage 2 renders planId/totalTokens badges and submits search quality feedback', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1400);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final client = _FakeClient()..token = 'a' * 64;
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

    await tester.tap(find.byKey(const Key('farmfinder-stage-trace')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('ff-trace-farm')), '청솔농원');
    await tester.enterText(find.byKey(const Key('ff-trace-region')), '경북 의성');
    await tester.ensureVisible(find.byKey(const Key('ff-trace-btn')));
    await tester.tap(find.byKey(const Key('ff-trace-btn')));
    await tester.pumpAndSettle();

    expect(find.text('전략 farm_v1'), findsOneWidget);
    expect(find.text('토큰 1510'), findsOneWidget);
    expect(find.byKey(const Key('ff-fb-t-card')), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('ff-fb-t-star-5')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ff-fb-t-star-5')));
    await tester.pumpAndSettle();

    final confirmAnswer = find.byKey(const Key('ff-fb-t-err-직원 정답 확인'));
    await tester.ensureVisible(confirmAnswer);
    await tester.tap(confirmAnswer);
    await tester.pump();
    await tester.enterText(find.byKey(const Key('ff-fb-t-keywords')), '스마트스토어');
    await tester.enterText(find.byKey(const Key('ff-fb-t-memo')), '정확한 농가 도로명주소 확인');
    await tester.ensureVisible(find.byKey(const Key('ff-fb-t-submit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ff-fb-t-submit')));
    await tester.pumpAndSettle();

    final fbCall = client.calls.lastWhere((c) => c.action == 'farmfinder.feedback');
    expect(fbCall.params?['traceId'], 'trc-t-001');
    expect(fbCall.params?['stage'], '2단계');
    expect(fbCall.params?['algoVersion'], 'ff-algo-1.1');
    expect(fbCall.params?['score'], 5);
    expect(fbCall.params?['errorType'], '직원 정답 확인');
    expect(fbCall.params?['effectiveKeywords'], '스마트스토어');
    expect(fbCall.params?['answerMemo'], '정확한 농가 도로명주소 확인');
    expect(find.text('5점 저장됨'), findsOneWidget);
  });

  testWidgets('persists search history across full app close/reopen and retries AI analysis with 0 web searches', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1500);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final sharedStore = MemoryFarmFinderHistoryStore();

    // 1차 실행: 2단계 추적에서 Gemini+Groq 모두 429 -> 분석 대기 상태
    final client1 = _FakeClient()..token = 'a' * 64;
    addTearDown(client1.close);
    client1.callOverride = (action, params) async {
      if (action == 'farmfinder.trace') {
        return {
          'traceId': 'trc-429-01',
          'algoVersion': 'ff-algo-1.4',
          'planId': 'farm_v2',
          'analysisStatus': 'pending_retry',
          'retryJobId': 'job-snap-429',
          'quotaType': 'rate_limit',
          'retryAfterSec': 45,
          'summary': '푸른들농원 수집 단서 기반 결과입니다.',
          'candidates': [
            {
              'cropGroupName': '',
              'farmName': '푸른들농원',
              'representative': '박민수',
              'cropItem': '사과',
              'roadAddress': '경상북도 의성군 안계면 용기길 15',
              'jibunAddress': '경상북도 의성군 안계면 용기리 210',
              'postalCode': '37310',
              'phone': '054-861-2233',
              'verificationStatus': '추정',
              'confidenceScore': 75,
              'reasoningSummary': 'AI 요약 생략 · 주소 API 상위 검증 후보',
              'sourceUrls': ['https://farm.example.kr/pureun'],
            },
          ],
          'verifiedAddresses': [],
          'traceSteps': [],
          'fromCache': false,
          'usageSummary': {'geminiCalls': 1, 'externalCalls': 3, 'model': 'gemini-2.5-flash'},
        };
      }
      return {};
    };

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: FarmFinderPage(
          key: const ValueKey('session-1'),
          client: client1,
          onAuthError: (_) async {},
          canWrite: true,
          canManage: true,
          queueCooldown: Duration.zero,
          queueSkipCooldown: Duration.zero,
          historyStore: sharedStore,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('farmfinder-stage-trace')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('ff-trace-farm')), '푸른들농원');
    await tester.enterText(find.byKey(const Key('ff-trace-region')), '경북 의성');
    await tester.ensureVisible(find.byKey(const Key('ff-trace-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ff-trace-btn')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('ff-trace-pending-analysis-banner')), findsOneWidget);
    expect(find.text('검색 완료 · AI 분석 대기'), findsOneWidget);
    expect(find.text('분석만 다시 시도 (웹 검색 0회)'), findsOneWidget);

    // 앱 완전 종료 (위젯 트리에서 제거)
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();

    // 앱 재실행: 새 클라이언트 + 새 FarmFinderPage (같은 로컬 저장소만 공유)
    final client2 = _FakeClient()..token = 'a' * 64;
    addTearDown(client2.close);
    client2.callOverride = (action, params) async {
      if (action == 'farmfinder.retryAnalyze') {
        expect(params?['jobId'], 'job-snap-429');
        return {
          'traceId': 'trc-429-02',
          'algoVersion': 'ff-algo-1.4',
          'planId': 'farm_v2',
          'analysisStatus': 'done',
          'retriedAnalyze': true,
          'summary': '재시도 AI 분석으로 푸른들농원을 최종 정리했습니다.',
          'candidates': [
            {
              'cropGroupName': '',
              'farmName': '푸른들농원',
              'representative': '박민수',
              'cropItem': '사과',
              'roadAddress': '경상북도 의성군 안계면 용기길 15',
              'jibunAddress': '경상북도 의성군 안계면 용기리 210',
              'postalCode': '37310',
              'phone': '054-861-2233',
              'verificationStatus': '추정',
              'confidenceScore': 78,
              'reasoningSummary': '네이버·웹페이지·행안부 주소 교차 일치',
              'sourceUrls': ['https://farm.example.kr/pureun'],
            },
          ],
          'verifiedAddresses': [],
          'traceSteps': [],
          'fromCache': false,
          'usageSummary': {'geminiCalls': 1, 'externalCalls': 0, 'model': 'gemini-2.5-flash'},
        };
      }
      return {};
    };

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: FarmFinderPage(
          key: const ValueKey('session-2'),
          client: client2,
          onAuthError: (_) async {},
          canWrite: true,
          canManage: true,
          queueCooldown: Duration.zero,
          queueSkipCooldown: Duration.zero,
          historyStore: sharedStore,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // 재실행 직후 이전 검색 기록 카드가 그대로 복원되어 보여야 함
    expect(find.byKey(const Key('ff-queue-card')), findsOneWidget);
    expect(find.byKey(const Key('ff-queue-item-0')), findsOneWidget);
    expect(find.textContaining('푸른들농원'), findsWidgets);

    // 기록 항목을 눌러 2단계 수집 결과 + [분석만 다시 시도] 배너 확인
    await tester.ensureVisible(find.byKey(const Key('ff-queue-item-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ff-queue-item-0')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('ff-trace-pending-analysis-banner')), findsOneWidget);
    expect(find.text('경상북도 의성군 안계면 용기길 15'), findsOneWidget);

    // [분석만 다시 시도] 탭 -> 웹 검색 0회로 최종 분석 완료
    await tester.ensureVisible(find.byKey(const Key('ff-trace-retry-analyze-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ff-trace-retry-analyze-btn')));
    await tester.pumpAndSettle();

    expect(
      client2.calls.where((c) => c.action == 'farmfinder.retryAnalyze').length,
      1,
    );
    expect(
      client2.calls.where(
        (c) => c.action == 'farmfinder.trace' || c.action == 'farmfinder.discover',
      ),
      isEmpty,
    );
    expect(find.byKey(const Key('ff-trace-pending-analysis-banner')), findsNothing);
    expect(find.text('AI 재분석 완료(웹 검색 0회)'), findsOneWidget);
    expect(find.text('재시도 AI 분석으로 푸른들농원을 최종 정리했습니다.'), findsOneWidget);
  });

  testWidgets('Stage 2 renders confidenceReasons chips and splitProgress resume banner', (tester) async {
    final client = _FakeClient()..token = 'a' * 64;
    addTearDown(client.close);
    client.callOverride = (action, params) async {
      if (action == 'farmfinder.trace') {
        return {
          'traceId': 'trc-split-01',
          'algoVersion': 'ff-algo-1.5',
          'planId': 'farm_v2',
          'analysisStatus': 'pending_retry',
          'retryJobId': 'job-split-ui-01',
          'quotaType': 'rate_limit',
          'retryAfterSec': 25,
          'splitProgress': {'completed': 1, 'total': 2},
          'snapshotSaved': true,
          'summary': '청산농원 후보별 분할 분석 진행 중(1/2건 완료)입니다.',
          'candidates': [
            {
              'cropGroupName': '',
              'farmName': '청산농원 본원',
              'representative': '김청산',
              'cropItem': '사과',
              'roadAddress': '경상북도 의성군 안계면 용기길 101',
              'jibunAddress': '경상북도 의성군 안계면 용기리 101',
              'postalCode': '37310',
              'phone': '054-861-1111',
              'verificationStatus': '추정',
              'confidenceScore': 78,
              'confidenceReasons': [
                '행안부 도로명 검증',
                '동일 블록 전화 일치',
                '후보별 분할 분석',
              ],
              'reasoningSummary': '분할 분석 1번 후보 일치',
              'sourceUrls': ['https://farm-a.example.kr/chungsan-1'],
            },
            {
              'cropGroupName': '',
              'farmName': '청산농원 제2과원',
              'representative': '김청산',
              'cropItem': '사과',
              'roadAddress': '경상북도 의성군 봉양면 도원길 202',
              'jibunAddress': '',
              'postalCode': '37356',
              'phone': '',
              'verificationStatus': '추정',
              'confidenceScore': 75,
              'confidenceReasons': [
                '행안부 도로명 검증',
                '전화 귀속 근거 부족으로 비움',
                '분할 분석 대기',
              ],
              'reasoningSummary': '후보별 분할 분석 대기',
              'sourceUrls': [],
            },
          ],
          'verifiedAddresses': [],
          'traceSteps': [],
          'fromCache': false,
          'usageSummary': {'geminiCalls': 2, 'externalCalls': 4, 'model': 'gemini-4-hydrogen'},
        };
      }
      return {};
    };

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: FarmFinderPage(
          client: client,
          onAuthError: (_) async {},
          canWrite: true,
          canManage: true,
          queueCooldown: Duration.zero,
          queueSkipCooldown: Duration.zero,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('farmfinder-stage-trace')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('ff-trace-farm')), '청산농원');
    await tester.enterText(find.byKey(const Key('ff-trace-region')), '경북 의성');
    await tester.ensureVisible(find.byKey(const Key('ff-trace-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ff-trace-btn')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('ff-trace-pending-analysis-banner')), findsOneWidget);
    expect(find.text('분할 분석 1/2건 완료'), findsOneWidget);
    expect(find.textContaining('남은 1건만 웹 검색 없이 이어서 분석'), findsOneWidget);
    expect(find.byKey(const Key('ff-cand-reasons-0')), findsOneWidget);
    expect(find.byKey(const Key('ff-cand-reasons-1')), findsOneWidget);
    expect(find.text('행안부 도로명 검증'), findsNWidgets(2));
    expect(find.text('동일 블록 전화 일치'), findsOneWidget);
    expect(find.text('후보별 분할 분석'), findsOneWidget);
    expect(find.text('전화 귀속 근거 부족으로 비움'), findsOneWidget);
    expect(find.text('분할 분석 대기'), findsOneWidget);
  });

  testWidgets('Stage 2 AI agent loop chip sends agentMode=agent and Settings analyzes logs & applies recommendations', (tester) async {
    final client = _FakeClient()..token = 'a' * 64;
    addTearDown(client.close);
    Map<String, dynamic>? capturedTraceParams;
    Map<String, dynamic>? capturedConfigParams;

    client.callOverride = (action, params) async {
      if (action == 'farmfinder.config') {
        return {
          'googleSheetId': '1T26pUoB3u77KnELhB536r8vhsthrhAf1X14igLfGZdA',
          'googleSheetTab': '탐색결과',
          'sheetUrl': 'https://docs.google.com/spreadsheets/d/1T26pUoB3u77KnELhB536r8vhsthrhAf1X14igLfGZdA/edit',
          'geminiModel': 'gemini-4-hydrogen',
          'groqModel': 'openai/gpt-oss-20b',
          'discoverKeywords': '작목반 대표 농가',
          'discoverExtraKeywords': '공선출하회 영농조합 명인',
          'discoverNaverKeywords': '작목반 농원',
          'traceKeywords': '주소 연락처 전화',
          'traceAgentMode': 'rule',
          'traceEngineOrder': '',
          'envStatus': {'gemini': true, 'atfis': true, 'sheets': true},
          'settingsSchema': {
            'statusBadges': [
              {'key': 'gemini', 'label': 'Gemini', 'ok': true},
              {'key': 'atfis', 'label': 'aT FIS', 'ok': true},
            ],
            'sections': [
              {
                'id': 'strategy',
                'title': '주소 추적 전략 · 엔진 우선순서',
                'fields': [
                  {
                    'key': 'traceAgentMode',
                    'type': 'choice',
                    'label': '주소 추적 전략',
                    'value': 'rule',
                    'options': [
                      {'value': 'rule', 'label': '규칙 꼬리물기 (기본 · 저비용)', 'widgetKey': 'ff-setting-agent-rule'},
                      {'value': 'agent', 'label': 'AI 주도 에이전트 루프 (최대 3턴)', 'widgetKey': 'ff-setting-agent-ai'},
                    ],
                  },
                  {'key': 'discoverEngineOrder', 'widgetKey': 'ff-setting-discover-engine-order', 'type': 'text', 'label': '주산지 발굴 엔진 우선순서', 'value': ''},
                  {'key': 'traceEngineOrder', 'widgetKey': 'ff-setting-trace-engine-order', 'type': 'text', 'label': '주소 추적 엔진 우선순서', 'value': ''},
                ],
              },
              {
                'id': 'keywords',
                'title': '검색 키워드 설정',
                'fields': [
                  {'key': 'discoverKeywords', 'widgetKey': 'ff-setting-discover-keywords', 'type': 'text', 'label': '주산지 발굴 기본 키워드', 'value': ''},
                  {'key': 'traceKeywords', 'widgetKey': 'ff-setting-trace-keywords', 'type': 'text', 'label': '주소·연락처 추적 키워드', 'value': ''},
                ],
              },
              {
                'id': 'secrets',
                'title': '외부 API 인증키',
                'fields': const [],
              },
            ],
            'diagnoseKeys': ['gemini', 'atfis'],
          },
        };
      }
      if (action == 'farmfinder.trace') {
        capturedTraceParams = Map<String, dynamic>.from(params ?? {});
        return {
          'traceId': 'trc-agent-01',
          'algoVersion': 'ff-algo-1.6',
          'planId': 'farm_v2+agent',
          'analysisStatus': 'done',
          'summary': 'AI 에이전트 루프로 완료',
          'candidates': [],
          'verifiedAddresses': [],
          'traceSteps': [],
          'fromCache': false,
          'usageSummary': {'geminiCalls': 3, 'externalCalls': 4, 'model': 'gemini-4-hydrogen'},
        };
      }
      if (action == 'farmfinder.analyzeLogs') {
        return {
          'ok': true,
          'totalTraces': 12,
          'scoredCount': 6,
          'avgScore': 4.5,
          'engineStats': [
            {'engine': 'tavily', 'hitCount': 7, 'highScoreCount': 5, 'avgScore': 4.8},
            {'engine': 'naver', 'hitCount': 4, 'highScoreCount': 2, 'avgScore': 4.0},
          ],
          'keywordStats': [
            {'keyword': '스마트스토어', 'count': 5, 'highScoreCount': 4, 'avgScore': 4.7},
          ],
          'errorStats': [
            {'errorType': '전화오탐', 'count': 1},
          ],
          'bottleneckStats': [
            {'step': 'read_webpage', 'count': 4},
          ],
          'recommendations': {
            'sampleSufficient': true,
            'recommendedEngineOrder': ['tavily', 'naver', 'serper', 'google_rss', 'searxng'],
            'recommendedEngineOrderString': 'tavily,naver,serper,google_rss,searxng',
            'recommendedDiscoverKeywords': '공선출하회 작목반 대표 농가',
            'recommendedTraceKeywords': '스마트스토어 주소 연락처 전화',
            'summary': '추적로그 12건 · 채점 6건(평균 4.5점) · 상위 적중 엔진: tavily(7건)',
          },
        };
      }
      if (action == 'farmfinder.dailyReport') {
        return {
          'updatedAt': '2026-12-14 07:18:40',
          'scheduleLabel': '한국 시간 · 매일 07시대',
          'summary': {'traces': 54, 'pending': 15, 'partial': 0, 'overall': 27, 'individual': 2, 'orphan': 0},
          'latestGrades': [
            {'label': '검색 전체 · 미발견', 'count': 16},
          ],
          'recheckSummary': [
            {'label': '새로 발견', 'count': 1},
          ],
          'nextChecks': ['분석 대기 기록은 재분석 완료 여부를 확인하세요.'],
          'versions': [
            {'label': 'ff-algo-2.0 · 2단계 · 검색', 'runs': 5, 'pending': 0, 'partial': 0, 'medianSec': '24.5', 'avgCalls': '3.2', 'callCount': 5},
          ],
          'delays': [
            {'label': 'split_analyze', 'count': 8},
          ],
          'colabUrl': 'https://colab.research.google.com/drive/1eRQAvxMvR518blYYR_QVB2rU1p5gKdOh',
        };
      }
      if (action == 'farmfinder.configure') {
        capturedConfigParams = Map<String, dynamic>.from(params ?? {});
        return {
          'googleSheetId': '1T26pUoB3u77KnELhB536r8vhsthrhAf1X14igLfGZdA',
          'googleSheetTab': '탐색결과',
          'geminiModel': 'gemini-4-hydrogen',
          'groqModel': 'openai/gpt-oss-20b',
          'discoverKeywords': params?['discoverKeywords'] ?? '',
          'discoverExtraKeywords': params?['discoverExtraKeywords'] ?? '',
          'discoverNaverKeywords': params?['discoverNaverKeywords'] ?? '',
          'traceKeywords': params?['traceKeywords'] ?? '',
          'traceAgentMode': params?['traceAgentMode'] ?? 'rule',
          'traceEngineOrder': params?['traceEngineOrder'] ?? '',
          'envStatus': {'gemini': true, 'atfis': true, 'sheets': true},
        };
      }
      return {};
    };

    // 1) FarmFinderPage Stage 2 AI agent loop chip
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: FarmFinderPage(
          client: client,
          onAuthError: (_) async {},
          canWrite: true,
          canManage: true,
          queueCooldown: Duration.zero,
          queueSkipCooldown: Duration.zero,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('farmfinder-stage-trace')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('ff-trace-farm')), '청록농장');
    await tester.ensureVisible(find.byKey(const Key('ff-trace-agent-toggle')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ff-trace-agent-toggle')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('ff-trace-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ff-trace-btn')));
    await tester.pumpAndSettle();

    expect(capturedTraceParams?['agentMode'], 'agent');

    // 2) FarmFinderSettingsPage log analysis + apply recommendations + agent mode save
    await tester.pumpWidget(MaterialApp(
      home: FarmFinderSettingsPage(
        client: client,
        onAuthError: (_) async {},
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('aT FIS 연결됨'), findsOneWidget);

    final settingsScroll = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.byKey(const Key('ff-setting-agent-ai')), 250, scrollable: settingsScroll);
    await tester.tap(find.byKey(const Key('ff-setting-agent-ai')));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.byKey(const Key('ff-settings-daily-report')), 250, scrollable: settingsScroll);
    await tester.ensureVisible(find.byKey(const Key('ff-settings-daily-report')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ff-settings-daily-report')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('ff-daily-report-card')), findsOneWidget);
    expect(find.textContaining('2026-12-14 07:18:40'), findsOneWidget);
    expect(find.textContaining('추적 54건'), findsOneWidget);
    expect(find.byKey(const Key('ff-daily-report-refresh')), findsOneWidget);
    expect(find.byKey(const Key('ff-daily-report-colab')), findsOneWidget);

    await tester.scrollUntilVisible(find.byKey(const Key('ff-settings-analyze-logs')), 250, scrollable: settingsScroll);
    await tester.tap(find.byKey(const Key('ff-settings-analyze-logs')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('ff-log-analysis-card')), findsOneWidget);
    expect(find.textContaining('평균 4.5점'), findsWidgets);
    expect(find.textContaining('tavily,naver,serper,google_rss,searxng'), findsWidgets);

    await tester.scrollUntilVisible(find.byKey(const Key('ff-settings-apply-recs')), 200, scrollable: settingsScroll);
    await tester.ensureVisible(find.byKey(const Key('ff-settings-apply-recs')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ff-settings-apply-recs')));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.byKey(const Key('ff-settings-save')), 300, scrollable: settingsScroll);
    await tester.drag(find.byType(ListView), const Offset(0, -180));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ff-settings-save')));
    await tester.pumpAndSettle();

    expect(capturedConfigParams?['traceAgentMode'], 'agent');
    expect(capturedConfigParams?['traceEngineOrder'], 'tavily,naver,serper,google_rss,searxng');
    expect(capturedConfigParams?['traceKeywords'], '스마트스토어 주소 연락처 전화');
  });

  testWidgets('tapping running or queued queue items switches stage and auto-fills input fields', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final discGate = Completer<Map<String, dynamic>>();
    final client = _FakeClient()
      ..token = 'a' * 64
      ..callOverride = (action, params) {
        if (action == 'farmfinder.discover') return discGate.future;
        return Future.value({});
      };
    addTearDown(() {
      if (!discGate.isCompleted) discGate.complete({'overviewSummary': '', 'leaders': []});
      client.close();
    });

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: FarmFinderPage(
          client: client,
          canWrite: true,
          canManage: true,
          onAuthError: (_) async {},
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // 1) Stage 1 실행 중 항목 추가
    await tester.enterText(find.byKey(const Key('ff-region')), '충남 천안');
    await tester.enterText(find.byKey(const Key('ff-crop')), '오이');
    await tester.tap(find.byKey(const Key('ff-discover-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // 2) Stage 2 대기열 항목 추가
    await tester.tap(find.byKey(const Key('farmfinder-stage-trace')));
    await tester.pump();
    await tester.enterText(find.widgetWithText(TextField, '작목반 / 단체명'), '봉항작목반');
    await tester.enterText(find.byKey(const Key('ff-trace-farm')), '가온농장');
    await tester.enterText(find.widgetWithText(TextField, '대표자'), '김기만');
    await tester.enterText(find.byKey(const Key('ff-trace-region')), '천안시 동남구 병천면');
    await tester.enterText(find.byKey(const Key('ff-trace-crop')), '오이');
    await tester.ensureVisible(find.byKey(const Key('ff-trace-btn')));
    await tester.tap(find.byKey(const Key('ff-trace-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // 입력창을 다른 값으로 덮어쓴 뒤 대기열/실행 중 항목 탭 검증
    await tester.enterText(find.byKey(const Key('ff-trace-farm')), '다른농가');
    await tester.ensureVisible(find.byKey(const Key('ff-queue-item-0')));
    await tester.tap(find.byKey(const Key('ff-queue-item-0')));
    await tester.pump();
    expect(find.text('충남 천안'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('ff-queue-item-1')));
    await tester.tap(find.byKey(const Key('ff-queue-item-1')));
    await tester.pump();
    expect(find.text('가온농장'), findsOneWidget);
    expect(find.text('김기만'), findsOneWidget);
    expect(find.text('봉항작목반'), findsOneWidget);

    discGate.complete({'overviewSummary': '완료', 'leaders': []});
    await tester.pumpAndSettle();
  });

  testWidgets('exclude keyword fields send excludeKeywords and restore when tapping queue items', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1400);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final seenParams = <String, Map<String, dynamic>>{};
    final client = _FakeClient()
      ..token = 'a' * 64
      ..callOverride = (action, params) async {
        if (action == 'farmfinder.config') {
          return {'configured': true, 'geminiModel': 'gemini-2.5-flash'};
        }
        if (action == 'farmfinder.discover') {
          seenParams['discover'] = Map<String, dynamic>.from(params ?? const {});
          return {'overviewSummary': '완료', 'leaders': []};
        }
        if (action == 'farmfinder.trace') {
          seenParams['trace'] = Map<String, dynamic>.from(params ?? const {});
          return {'summary': '완료', 'candidates': []};
        }
        return {};
      };
    addTearDown(client.close);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: FarmFinderPage(
          client: client,
          canWrite: true,
          canManage: true,
          onAuthError: (_) async {},
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('ff-region')), '경북 의성');
    await tester.enterText(find.byKey(const Key('ff-crop')), '사과');
    await tester.enterText(find.byKey(const Key('ff-disc-exclude')), '스마트스토어, 쿠팡');
    await tester.tap(find.byKey(const Key('ff-discover-btn')));
    await tester.pumpAndSettle();

    expect(seenParams['discover']?['excludeKeywords'], '스마트스토어, 쿠팡');

    await tester.tap(find.byKey(const Key('farmfinder-stage-trace')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('ff-trace-farm')), '백운농원');
    await tester.enterText(find.byKey(const Key('ff-trace-exclude')), '카페, 도매');
    await tester.ensureVisible(find.byKey(const Key('ff-trace-btn')));
    await tester.tap(find.byKey(const Key('ff-trace-btn')));
    await tester.pumpAndSettle();

    expect(seenParams['trace']?['excludeKeywords'], '카페, 도매');

    await tester.enterText(find.byKey(const Key('ff-trace-exclude')), '');
    await tester.ensureVisible(find.byKey(const Key('ff-queue-item-0')));
    await tester.tap(find.byKey(const Key('ff-queue-item-0')));
    await tester.pumpAndSettle();
    expect(find.text('스마트스토어, 쿠팡'), findsOneWidget);
  });

  testWidgets('Stage 2 candidate cards show per-address sources and submit per-candidate quality feedback', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1600);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    Map<String, dynamic>? capturedFeedback;
    final client = _FakeClient()
      ..token = 'a' * 64
      ..callOverride = (action, params) async {
        if (action == 'farmfinder.config') {
          return {'configured': true, 'geminiModel': 'gemini-2.5-flash'};
        }
        if (action == 'farmfinder.trace') {
          return {
            'traceId': 'FF2-cand-fb-1',
            'algoVersion': 'ff-algo-1.8',
            'summary': '후보 2건',
            'candidates': [
              {
                'cropGroupName': '',
                'farmName': '백운농원',
                'representative': '홍길동',
                'cropItem': '사과',
                'roadAddress': '경상북도 의성군 봉양면 도원리길 12',
                'jibunAddress': '경상북도 의성군 봉양면 도원리 123',
                'postalCode': '37336',
                'phone': '054-833-1111',
                'verificationStatus': '추정',
                'confidenceScore': 78,
                'reasoningSummary': '블로그 확인',
                'sourceLabels': ['네이버 검색', '웹페이지 본문'],
                'sourceUrls': ['https://blog.naver.com/baekun/10'],
              },
              {
                'cropGroupName': '',
                'farmName': '백운농원',
                'representative': '홍길동',
                'cropItem': '사과',
                'roadAddress': '경기도 평택시 진위면 엘지로 10',
                'jibunAddress': '',
                'postalCode': '',
                'phone': '',
                'verificationStatus': '추정',
                'confidenceScore': 15,
                'reasoningSummary': '시군 불일치',
                'sourceLabels': [],
                'sourceUrls': [],
              },
            ],
          };
        }
        if (action == 'farmfinder.feedback') {
          capturedFeedback = Map<String, dynamic>.from(params ?? const {});
          return {'ok': true};
        }
        return {};
      };
    addTearDown(client.close);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: FarmFinderPage(
          client: client,
          canWrite: true,
          canManage: true,
          onAuthError: (_) async {},
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('farmfinder-stage-trace')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('ff-trace-farm')), '백운농원');
    await tester.ensureVisible(find.byKey(const Key('ff-trace-btn')));
    await tester.tap(find.byKey(const Key('ff-trace-btn')));
    await tester.pumpAndSettle();

    expect(find.text('네이버 검색'), findsOneWidget);
    expect(find.text('blog.naver.com'), findsOneWidget);
    expect(find.text('출처 미확인'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('ff-cand-fb-0-star-5')));
    await tester.tap(find.byKey(const Key('ff-cand-fb-0-star-5')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('ff-cand-fb-0-save')));
    await tester.tap(find.byKey(const Key('ff-cand-fb-0-save')));
    await tester.pumpAndSettle();

    expect(capturedFeedback?['traceId'], 'FF2-cand-fb-1');
    expect(capturedFeedback?['candidateIndex'], 1);
    expect(capturedFeedback?['errorType'], '');
    expect(capturedFeedback?['reviewVersion'], 2);
    expect(capturedFeedback?['candidateAddress'], '경상북도 의성군 봉양면 도원리길 12');
    expect(capturedFeedback?['candidateScore'], 78);
    expect(capturedFeedback?['score'], 5);
    expect('${capturedFeedback?['candidateSources']}', contains('blog.naver.com'));

    // 후보 카드 개별 숨기기(×) 확인
    await tester.ensureVisible(find.byKey(const Key('ff-cand-dismiss-1')));
    await tester.tap(find.byKey(const Key('ff-cand-dismiss-1')));
    await tester.pumpAndSettle();
    expect(find.text('경기도 평택시 진위면 엘지로 10'), findsNothing);

    // 완료된 검색 기록 개별 삭제(×) 확인 및 현재 열린 결과 정리 확인
    await tester.ensureVisible(find.byKey(const Key('ff-queue-remove-0')));
    await tester.tap(find.byKey(const Key('ff-queue-remove-0')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ff-queue-card')), findsNothing);
    expect(find.text('경상북도 의성군 봉양면 도원리길 12'), findsNothing);
  });

  testWidgets('cancelling a running Stage 2 search shows collected partial addresses, phones, and sources, and clear buttons erase each search input', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final traceGate = Completer<Map<String, dynamic>>();
    final client = _FakeClient()
      ..token = 'a' * 64
      ..callOverride = (action, params) {
        if (action == 'farmfinder.trace') return traceGate.future;
        if (action == 'farmfinder.progress' && params?['cancel'] == true) {
          return Future.value({
            'status': 'cancelled',
            'cancelRequested': true,
            'partialResult': {
              'inputSummary': '진부대파농원',
              'summary': '진부대파농원 · 검색 중단 시점까지 수집된 주소·연락처 후보 1건입니다.',
              'candidates': [
                {
                  'farmName': '진부대파농원',
                  'roadAddress': '강원특별자치도 평창군 진부면 진부중앙로 183',
                  'jibunAddress': '강원특별자치도 평창군 진부면 하진부리 120',
                  'phone': '033-335-7788',
                  'verificationStatus': '추정',
                  'confidenceScore': 68,
                  'reasoningSummary': '네이버 지도 업체정보에서 수집',
                  'sourceUrls': ['https://map.naver.com/p/jinbu'],
                  'sourceLabels': ['네이버 지도'],
                },
              ],
            },
          });
        }
        return Future.value({});
      };
    addTearDown(() {
      if (!traceGate.isCompleted) traceGate.complete({'candidates': []});
      client.close();
    });

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: FarmFinderPage(
          client: client,
          canWrite: true,
          canManage: true,
          onAuthError: (_) async {},
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // 1) Stage 1 입력창 오른쪽 끝 삭제(×) 버튼 동작 확인
    await tester.enterText(find.byKey(const Key('ff-region')), '강원 평창');
    await tester.enterText(find.byKey(const Key('ff-crop')), '대파');
    await tester.enterText(find.byKey(const Key('ff-hint')), '진부면');
    await tester.enterText(find.byKey(const Key('ff-disc-exclude')), '스마트스토어');
    await tester.pumpAndSettle();

    for (final k in const ['ff-region', 'ff-crop', 'ff-hint', 'ff-disc-exclude']) {
      expect(find.byKey(Key('$k-clear')), findsOneWidget);
      await tester.tap(find.byKey(Key('$k-clear')));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(find.byKey(Key(k))).controller?.text, isEmpty);
      expect(find.byKey(Key('$k-clear')), findsNothing);
    }

    // 2) Stage 2 입력창 오른쪽 끝 삭제(×) 버튼 확인 + 중단 시 중간 결과 표시 확인
    await tester.tap(find.byKey(const Key('farmfinder-stage-trace')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('ff-trace-group')), '진부작목반');
    await tester.enterText(find.byKey(const Key('ff-trace-exclude')), '도매');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ff-trace-group-clear')));
    await tester.tap(find.byKey(const Key('ff-trace-exclude-clear')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byKey(const Key('ff-trace-group'))).controller?.text, isEmpty);
    expect(tester.widget<TextField>(find.byKey(const Key('ff-trace-exclude'))).controller?.text, isEmpty);

    await tester.enterText(find.byKey(const Key('ff-trace-farm')), '진부대파농원');
    await tester.enterText(find.byKey(const Key('ff-trace-region')), '강원 평창');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('ff-trace-btn')));
    await tester.tap(find.byKey(const Key('ff-trace-btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // 실행 중 중단 버튼 클릭 -> 서버 partialResult(주소/전번/출처) 즉시 결과 화면에 표시
    expect(find.byKey(const Key('ff-trace-cancel-btn')), findsOneWidget);
    await tester.tap(find.byKey(const Key('ff-trace-cancel-btn')));
    await tester.pumpAndSettle();

    expect(find.text('중단 · 수집분 표시'), findsOneWidget);
    expect(find.text('중간결과'), findsOneWidget);
    expect(find.text('강원특별자치도 평창군 진부면 진부중앙로 183'), findsOneWidget);
    expect(find.text('033-335-7788'), findsOneWidget);
    expect(find.text('네이버 지도'), findsOneWidget);
    expect(find.text('map.naver.com'), findsOneWidget);
  });

  testWidgets('AI agent loop ON/OFF toggle sends agentMode and syncs immediately when returning from Settings', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1200);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    var serverAgentMode = 'rule';
    final sentAgentModes = <String>[];
    final client = _FakeClient()..token = 'b' * 64;
    addTearDown(client.close);
    client.callOverride = (action, params) async {
      if (action == 'farmfinder.config') {
        return {
          'googleSheetId': 'sheet-1',
          'googleSheetTab': '탐색결과',
          'sheetUrl': 'https://docs.google.com/spreadsheets/d/sheet-1',
          'geminiModel': 'gemini-2.5-flash',
          'traceAgentMode': serverAgentMode,
          'webhookConfigured': true,
          'canWrite': true,
          'envStatus': {'gemini': true, 'naver': true, 'gap': true, 'juso': true, 'sheets': true},
        };
      }
      if (action == 'farmfinder.trace') {
        final am = '${params?['agentMode'] ?? ''}';
        sentAgentModes.add(am);
        return {
          'modeUsed': 'eco',
          'traceId': 'trc-am-${sentAgentModes.length}',
          'algoVersion': 'ff-algo-2.0',
          'planId': am == 'agent' ? 'farm_v2+agent' : 'farm_v2',
          'agentModeUsed': am,
          'inputSummary': '하늘농원',
          'summary': '추적 완료',
          'candidates': [],
          'verifiedAddresses': [],
          'traceSteps': [],
          'fromCache': false,
          'usageSummary': {'geminiCalls': 1, 'externalCalls': 1, 'totalTokens': 300},
        };
      }
      return {};
    };

    var refreshToken = 0;
    late StateSetter hostSetState;
    await tester.pumpWidget(MaterialApp(
      home: StatefulBuilder(
        builder: (context, setState) {
          hostSetState = setState;
          return Scaffold(
            body: FarmFinderPage(
              client: client,
              onAuthError: (_) async {},
              canWrite: true,
              canManage: true,
              queueCooldown: Duration.zero,
              queueSkipCooldown: Duration.zero,
              configRefreshToken: refreshToken,
            ),
          );
        },
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('farmfinder-stage-trace')));
    await tester.pumpAndSettle();

    // Initially OFF ('rule') from server config
    var chip = tester.widget<FilterChip>(find.byKey(const Key('ff-trace-agent-toggle')));
    expect(chip.selected, isFalse);

    await tester.enterText(find.byKey(const Key('ff-trace-farm')), '하늘농원');
    await tester.enterText(find.byKey(const Key('ff-trace-region')), '충남 청양');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('ff-trace-btn')));
    await tester.tap(find.byKey(const Key('ff-trace-btn')));
    await tester.pumpAndSettle();
    expect(sentAgentModes.last, 'rule');
    expect(find.text('규칙 꼬리물기'), findsOneWidget);

    // Toggle ON directly on Stage 2 chip -> sends 'agent'
    await tester.ensureVisible(find.byKey(const Key('ff-trace-agent-toggle')));
    await tester.tap(find.byKey(const Key('ff-trace-agent-toggle')));
    await tester.pumpAndSettle();
    chip = tester.widget<FilterChip>(find.byKey(const Key('ff-trace-agent-toggle')));
    expect(chip.selected, isTrue);

    await tester.ensureVisible(find.byKey(const Key('ff-trace-btn')));
    await tester.tap(find.byKey(const Key('ff-trace-btn')));
    await tester.pumpAndSettle();
    expect(sentAgentModes.last, 'agent');
    expect(find.text('AI 에이전트'), findsOneWidget);

    // Simulate user changing Settings back to 'rule' and returning (configRefreshToken++)
    serverAgentMode = 'rule';
    hostSetState(() => refreshToken++);
    await tester.pumpAndSettle();
    chip = tester.widget<FilterChip>(find.byKey(const Key('ff-trace-agent-toggle')));
    expect(chip.selected, isFalse);
  });

  testWidgets('Option 2 mobile order, wide 2-column desktop layout, map queue hiding, and no 0/1/2단계 labels', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(700, 1400);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final client = _FakeClient()..token = 'c' * 64;
    addTearDown(client.close);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: FarmFinderPage(
          client: client,
          onAuthError: (_) async {},
          canWrite: true,
          canManage: true,
          queueCooldown: Duration.zero,
          queueSkipCooldown: Duration.zero,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // No 0단계 / 1단계 / 2단계 stage prefixes in tabs
    expect(find.text('주산지 지도'), findsOneWidget);
    expect(find.text('주산지 발굴'), findsOneWidget);
    expect(find.text('주소·연락처 추적'), findsOneWidget);
    expect(find.textContaining('0단계'), findsNothing);
    expect(find.textContaining('1단계'), findsNothing);
    expect(find.textContaining('2단계'), findsNothing);

    // Run a discovery search on mobile (<960px)
    await tester.enterText(find.byKey(const Key('ff-region')), '경북 의성');
    await tester.enterText(find.byKey(const Key('ff-crop')), '사과');
    await tester.tap(find.byKey(const Key('ff-discover-btn')));
    await tester.pumpAndSettle();

    // Option 2 mobile vertical order: Input < Queue < Result < Trace Steps
    final inputY = tester.getTopLeft(find.byKey(const Key('ff-region'))).dy;
    final queueY = tester.getTopLeft(find.byKey(const Key('ff-queue-card'))).dy;
    final resultY = tester.getTopLeft(find.text('의성 봉양 사과 대표 조직 1건을 찾았습니다.')).dy;
    final stepsY = tester.getTopLeft(find.byKey(const Key('ff-trace-steps-card'))).dy;
    expect(inputY, lessThan(queueY));
    expect(queueY, lessThan(resultY));
    expect(resultY, lessThan(stepsY));
    expect(find.byKey(const Key('ff-wide-two-column')), findsNothing);

    // Switch to Map tab -> queue list card is hidden
    await tester.tap(find.byKey(const Key('farmfinder-stage-map')));
    await tester.pump();
    expect(find.byKey(const Key('ff-queue-card')), findsNothing);

    // Switch back to Discovery and widen viewport to Desktop (>=960px) -> 2-column layout
    await tester.tap(find.byKey(const Key('farmfinder-stage-discover')));
    tester.view.physicalSize = const Size(1200, 900);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('ff-wide-two-column')), findsOneWidget);
    final leftX = tester.getTopLeft(find.byKey(const Key('ff-region'))).dx;
    final rightX = tester.getTopLeft(find.text('의성 봉양 사과 대표 조직 1건을 찾았습니다.')).dx;
    expect(leftX, lessThan(rightX));
  });

  testWidgets('per-address and overall star ratings stay visible and submittable when traceId is absent', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(700, 1600);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    Map<String, dynamic>? feedbackParams;
    final client = _FakeClient()..token = 'd' * 64;
    addTearDown(client.close);
    client.callOverride = (action, params) async {
      if (action == 'farmfinder.config') {
        return {
          'googleSheetId': 'sheet-1',
          'googleSheetTab': '탐색결과',
          'sheetUrl': 'https://docs.google.com/spreadsheets/d/sheet-1',
          'geminiModel': 'gemini-2.5-flash',
          'traceAgentMode': 'rule',
          'webhookConfigured': true,
          'canWrite': true,
          'envStatus': {'gemini': true, 'naver': true, 'gap': true, 'juso': true, 'sheets': true},
        };
      }
      if (action == 'farmfinder.trace') {
        // Simulate legacy/partial/cancelled result missing traceId completely
        return {
          'modeUsed': 'eco',
          'inputSummary': '서석농협가지작목반',
          'summary': '중단 시점 수집 결과',
          'partialSearch': true,
          'stoppedByUser': true,
          'candidates': [
            {
              'cropGroupName': '서석농협가지작목반',
              'farmName': '',
              'representative': '박정재',
              'cropItem': '가지',
              'roadAddress': '강원특별자치도 홍천군 서석면 구룡령로 12',
              'jibunAddress': '',
              'postalCode': '25134',
              'phone': '033-433-1234',
              'verificationStatus': '추정',
              'confidenceScore': 72,
              'confidenceReasons': ['주소 단서'],
              'reasoningSummary': '중간 수집 결과',
              'sourceUrls': ['https://example.kr/nh'],
              'sourceLabels': ['네이버 검색'],
            },
          ],
          'verifiedAddresses': [],
          'traceSteps': [],
          'fromCache': false,
          'usageSummary': {'geminiCalls': 0, 'externalCalls': 3},
        };
      }
      if (action == 'farmfinder.feedback') {
        feedbackParams = Map<String, dynamic>.from(params ?? const {});
        return {'ok': true, 'traceId': feedbackParams?['traceId']};
      }
      return {};
    };

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: FarmFinderPage(
          client: client,
          onAuthError: (_) async {},
          canWrite: true,
          canManage: true,
          queueCooldown: Duration.zero,
          queueSkipCooldown: Duration.zero,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('farmfinder-stage-trace')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('ff-trace-group')), '서석농협가지작목반');
    await tester.enterText(find.byKey(const Key('ff-trace-region')), '강원 홍천군');
    await tester.ensureVisible(find.byKey(const Key('ff-trace-btn')));
    await tester.tap(find.byKey(const Key('ff-trace-btn')));
    await tester.pumpAndSettle();

    // Both per-address and overall rating sections must render despite missing traceId
    expect(find.byKey(const Key('ff-cand-fb-0')), findsOneWidget);
    expect(find.byKey(const Key('ff-cand-fb-0-star-5')), findsOneWidget);
    expect(find.byKey(const Key('ff-fb-t-card')), findsOneWidget);
    expect(find.byKey(const Key('ff-fb-t-star-4')), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('ff-cand-fb-0-star-5')));
    await tester.tap(find.byKey(const Key('ff-cand-fb-0-star-5')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('ff-cand-fb-0-save')));
    await tester.tap(find.byKey(const Key('ff-cand-fb-0-save')));
    await tester.pumpAndSettle();

    expect(feedbackParams, isNotNull);
    final sentTraceId = '${feedbackParams?['traceId'] ?? ''}';
    expect(sentTraceId, isNotEmpty);
    expect(sentTraceId.length, lessThanOrEqualTo(64));
    expect(feedbackParams?['candidateIndex'], 1);
    expect(feedbackParams?['score'], 5);
  });

  testWidgets('Stage 1 discoverTarget chips send all/group/farm params and restore from queue selection', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1600);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final seenDiscoverParams = <Map<String, dynamic>>[];
    final client = _FakeClient()
      ..token = 'a' * 64
      ..callOverride = (action, params) async {
        if (action == 'farmfinder.config') {
          return {'configured': true, 'geminiModel': 'gemini-2.5-flash'};
        }
        if (action == 'farmfinder.discover') {
          seenDiscoverParams.add(Map<String, dynamic>.from(params ?? const {}));
          return {
            'traceId': 'FF1-target-${seenDiscoverParams.length}',
            'algoVersion': 'ff-algo-2.0',
            'discoverTarget': params?['discoverTarget'] ?? 'all',
            'overviewSummary': '탐색 완료',
            'leaders': [],
            'traceSteps': [],
          };
        }
        return {};
      };
    addTearDown(client.close);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: FarmFinderPage(
          client: client,
          canWrite: true,
          canManage: true,
          onAuthError: (_) async {},
          queueCooldown: Duration.zero,
          queueSkipCooldown: Duration.zero,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('ff-disc-target-all')), findsOneWidget);
    expect(find.byKey(const Key('ff-disc-target-group')), findsOneWidget);
    expect(find.byKey(const Key('ff-disc-target-farm')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('ff-region')), '강원 홍천군');
    await tester.enterText(find.byKey(const Key('ff-crop')), '가지');

    await tester.tap(find.byKey(const Key('ff-disc-target-farm')));
    await tester.pumpAndSettle();
    expect(find.text('개별 농가 발굴'), findsOneWidget);
    await tester.tap(find.byKey(const Key('ff-discover-btn')));
    await tester.pumpAndSettle();
    expect(seenDiscoverParams.last['discoverTarget'], 'farm');
    expect(find.text('강원 홍천군 · 가지 (개별 농가)'), findsOneWidget);

    await tester.tap(find.byKey(const Key('ff-disc-target-group')));
    await tester.pumpAndSettle();
    expect(find.text('작목반·단체 발굴'), findsOneWidget);
    await tester.tap(find.byKey(const Key('ff-discover-btn')));
    await tester.pumpAndSettle();
    expect(seenDiscoverParams.last['discoverTarget'], 'group');
    expect(find.text('강원 홍천군 · 가지 (작목반·단체)'), findsOneWidget);

    // Selecting the earlier 'farm' queue item restores _discTarget to 'farm'
    await tester.ensureVisible(find.text('강원 홍천군 · 가지 (개별 농가)'));
    await tester.tap(find.text('강원 홍천군 · 가지 (개별 농가)'));
    await tester.pumpAndSettle();
    expect(find.text('개별 농가 발굴'), findsOneWidget);
  });

  testWidgets('FarmFinderSettingsPage handles missing settingsSchema safely and calls diagnose with empty params', (tester) async {
    final client = _FakeClient()..token = 'a' * 64;
    addTearDown(client.close);
    Map<String, dynamic>? capturedDiagParams;
    client.callOverride = (action, params) async {
      if (action == 'farmfinder.config') {
        return {
          'googleSheetId': 'sheet-1',
          'googleSheetTab': '탐색결과',
          'canWrite': false,
          'envStatus': {'sheets': true},
        };
      }
      if (action == 'farmfinder.diagnose') {
        capturedDiagParams = Map<String, dynamic>.from(params ?? {});
        return {
          'items': [
            {'key': 'sheets', 'label': '시트', 'ok': true, 'status': '정상', 'detail': '확인'},
          ],
        };
      }
      return {};
    };

    await tester.pumpWidget(MaterialApp(
      home: FarmFinderSettingsPage(client: client, onAuthError: (_) async {}),
    ));
    await tester.pumpAndSettle();

    expect(find.text('관리자 설정 항목을 불러오지 못했습니다.'), findsOneWidget);
    final saveBtn = tester.widget<FilledButton>(find.byKey(const Key('ff-settings-save')));
    expect(saveBtn.onPressed, isNull);

    await tester.tap(find.byKey(const Key('ff-settings-diagnose')));
    await tester.pumpAndSettle();
    expect(capturedDiagParams, isEmpty);
    expect(find.text('시트 · 정상'), findsOneWidget);
  });

  testWidgets('FarmFinderPage displays local history immediately and updates card when newer remote item syncs',
      (tester) async {
    final remoteGate = Completer<Map<String, dynamic>>();
    final client = _FakeClient()..token = 'a' * 64;
    addTearDown(client.close);
    client.callOverride = (action, params) async {
      if (action == 'farmfinder.history.list') {
        return remoteGate.future;
      }
      return const {};
    };

    final store = MemoryFarmFinderHistoryStore();
    await store.save([
      {
        'id': 'local-older',
        'type': 'discover',
        'title': '강원 홍천 · 가지',
        'params': {'region': '강원 홍천군', 'cropItem': '가지'},
        'status': 'done',
        'createdAt': '2026-12-20T01:00:00Z',
        'completedAtMs': 1766192400000,
        'result': {
          'overviewSummary': '이전 로컬 요약',
          'leaders': [
            {'cropGroupName': '홍천예전작목반', 'representative': '김예전', 'subRegion': '강원 홍천군'},
          ],
        },
      },
    ]);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: FarmFinderPage(
          client: client,
          canWrite: true,
          canManage: true,
          onAuthError: (_) async {},
          historyStore: store,
          queueCooldown: Duration.zero,
          queueSkipCooldown: Duration.zero,
        ),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // Local cached result renders immediately while remote sync is still pending
    expect(find.textContaining('홍천예전작목반'), findsOneWidget);

    // Remote sync arrives with a newer search from another device
    remoteGate.complete({
      'items': [
        {
          'id': 'remote-newer',
          'type': 'discover',
          'title': '강원 춘천 · 가지',
          'params': {'region': '강원 춘천시', 'cropItem': '가지'},
          'status': 'done',
          'createdAt': '2026-12-25T05:00:00Z',
          'completedAtMs': 1766638800000,
          'result': {
            'overviewSummary': '다른 기기 최신 요약',
            'leaders': [
              {'cropGroupName': '춘천최신공선회', 'representative': '박최신', 'subRegion': '강원 춘천시'},
            ],
          },
        },
      ],
      'deletedIds': const [],
    });
    await tester.pumpAndSettle();

    // Displayed result card automatically updates to the newer synced item
    expect(find.textContaining('춘천최신공선회'), findsOneWidget);
  });
}

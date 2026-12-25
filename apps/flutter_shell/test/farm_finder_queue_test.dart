import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:farmfinder_app/src/serverless/background_search_keepalive.dart';
import 'package:farmfinder_app/src/serverless/client.dart';
import 'package:farmfinder_app/src/serverless/farm_finder_history_store.dart';
import 'package:farmfinder_app/src/serverless/farm_finder_queue.dart';

class _QueueTestClient extends AppsScriptPlatformClient {
  _QueueTestClient()
      : super(Uri.parse('https://script.google.com/macros/s/ff-q/exec'));

  final List<({String action, Map<String, dynamic> params})> calls = [];
  Future<Map<String, dynamic>> Function(
    String action,
    Map<String, dynamic> params,
  )? handler;

  @override
  Future<Map<String, dynamic>> call(
    String action, {
    Map<String, dynamic>? params,
    bool authenticated = true,
  }) async {
    final copied = Map<String, dynamic>.from(params ?? const {});
    calls.add((action: action, params: copied));
    if (handler != null) {
      return await handler!(action, copied);
    }
    return {};
  }
}

void main() {
  test('1단계+2단계 혼합 순차 실행(FIFO) 및 완료 결과 보존', () async {
    final client = _QueueTestClient()..token = 'a' * 64;
    addTearDown(client.close);

    final firstCompleter = Completer<Map<String, dynamic>>();
    final secondCompleter = Completer<Map<String, dynamic>>();
    final executionOrder = <String>[];
    final completedEvents = <(String id, bool wasFollowed)>[];

    client.handler = (action, params) {
      if (action == 'farmfinder.discover') {
        executionOrder.add('discover:${params['region']}');
        return firstCompleter.future;
      }
      if (action == 'farmfinder.trace') {
        executionOrder.add('trace:${params['farmName']}');
        return secondCompleter.future;
      }
      return Future.value({});
    };

    final queue = FarmFinderQueueController(
      client: client,
      onAuthError: (_) async {},
      onItemCompleted: (item, wasFollowed) {
        completedEvents.add((item.id, wasFollowed));
      },
      cooldown: Duration.zero,
      skipCooldown: Duration.zero,
      pollInterval: const Duration(hours: 1),
      tickInterval: const Duration(hours: 1),
    );
    addTearDown(queue.dispose);

    final item1 = queue.enqueue(
      type: FarmFinderJobType.discover,
      title: '경북 의성 · 사과',
      params: {'region': '경북 의성', 'cropItem': '사과', 'searchCount': 4},
    );
    await pumpEventQueue();
    expect(item1.status, FarmFinderJobStatus.running);
    expect(executionOrder, ['discover:경북 의성']);

    final item2 = queue.enqueue(
      type: FarmFinderJobType.trace,
      title: '청솔농원',
      params: {'farmName': '청솔농원', 'cropItem': '사과', 'searchCount': 4},
    );
    await pumpEventQueue();
    expect(item2.status, FarmFinderJobStatus.queued);
    expect(queue.queuedCount, 1);
    // 1번 완료 전까지 2번은 아직 시작되지 않음
    expect(executionOrder, ['discover:경북 의성']);

    firstCompleter.complete({'overviewSummary': '의성 사과 결과'});
    await pumpEventQueue();

    expect(item1.status, FarmFinderJobStatus.done);
    expect(item1.result?['overviewSummary'], '의성 사과 결과');
    expect(executionOrder, ['discover:경북 의성', 'trace:청솔농원']);
    expect(item2.status, FarmFinderJobStatus.running);

    secondCompleter.complete({'summary': '청솔농원 추적 완료'});
    await pumpEventQueue();

    expect(item2.status, FarmFinderJobStatus.done);
    expect(item2.result?['summary'], '청솔농원 추적 완료');
    // 완료 후에도 1번 결과 그대로 보존됨
    expect(item1.result?['overviewSummary'], '의성 사과 결과');
    expect(queue.isBusy, isFalse);
    expect(queue.doneCount, 2);
    expect(completedEvents, [(item1.id, true), (item2.id, false)]);
  });

  test('실행 중 skipCurrent() 호출 시 중단된 HTTP 요청 대기 없이 즉시 다음 대기 항목 실행', () async {
    final client = _QueueTestClient()..token = 'a' * 64;
    addTearDown(client.close);

    final hangingCompleter = Completer<Map<String, dynamic>>();
    final secondCompleter = Completer<Map<String, dynamic>>();

    client.handler = (action, params) {
      if (action == 'farmfinder.discover') {
        return hangingCompleter.future;
      }
      if (action == 'farmfinder.trace') {
        return secondCompleter.future;
      }
      return Future.value({});
    };

    final queue = FarmFinderQueueController(
      client: client,
      onAuthError: (_) async {},
      cooldown: Duration.zero,
      skipCooldown: Duration.zero,
      pollInterval: const Duration(hours: 1),
      tickInterval: const Duration(hours: 1),
    );
    addTearDown(queue.dispose);

    final item1 = queue.enqueue(
      type: FarmFinderJobType.discover,
      title: '충남 천안 · 오이',
      params: {'region': '충남 천안', 'cropItem': '오이'},
    );
    final item2 = queue.enqueue(
      type: FarmFinderJobType.trace,
      title: '손동진',
      params: {'farmName': '손동진', 'cropItem': '오이'},
    );
    await pumpEventQueue();
    expect(item1.status, FarmFinderJobStatus.running);
    expect(item2.status, FarmFinderJobStatus.queued);

    // 1번 요청은 아직 완료되지 않았지만 즉시 건너뛰기
    expect(queue.skipCurrent(), isTrue);
    await pumpEventQueue();

    expect(item1.status, FarmFinderJobStatus.cancelled);
    expect(item1.errorMessage, '사용자가 중단함');
    expect(item2.status, FarmFinderJobStatus.running);

    secondCompleter.complete({'summary': '손동진 추적 완료'});
    await pumpEventQueue();
    expect(item2.status, FarmFinderJobStatus.done);
    expect(queue.isBusy, isFalse);

    // 뒤늦게 버려진 HTTP 요청이 실패/완료되어도 상태나 예외에 영향 없음
    hangingCompleter.completeError(
      PlatformAuthFailure('CONNECTION_FAILED', '지연 실패'),
    );
    await pumpEventQueue();
    expect(item1.status, FarmFinderJobStatus.cancelled);
  });

  test('1번 항목 일반 실패 시 error 기록 후 2번 계속 실행 및 retryItem() 재시도 시 새 jobId 발급',
      () async {
    final client = _QueueTestClient()..token = 'a' * 64;
    addTearDown(client.close);

    var discoverAttempt = 0;
    final discoverJobIds = <String>[];
    client.handler = (action, params) async {
      if (action == 'farmfinder.discover') {
        discoverAttempt++;
        discoverJobIds.add('${params['jobId']}');
        if (discoverAttempt == 1) {
          throw PlatformAuthFailure('SERVER_ERROR', '일시적 오류');
        }
        return {'overviewSummary': '재시도 성공'};
      }
      if (action == 'farmfinder.trace') {
        return {'summary': '2번 정상 완료'};
      }
      return {};
    };

    final queue = FarmFinderQueueController(
      client: client,
      onAuthError: (_) async {},
      cooldown: Duration.zero,
      skipCooldown: Duration.zero,
      pollInterval: const Duration(hours: 1),
      tickInterval: const Duration(hours: 1),
    );
    addTearDown(queue.dispose);

    final item1 = queue.enqueue(
      type: FarmFinderJobType.discover,
      title: '충남 논산 · 딸기',
      params: {'region': '충남 논산', 'cropItem': '딸기'},
    );
    final item2 = queue.enqueue(
      type: FarmFinderJobType.trace,
      title: '놀뫼딸기작목반',
      params: {'cropGroupName': '놀뫼딸기작목반'},
    );
    await pumpEventQueue();

    expect(item1.status, FarmFinderJobStatus.error);
    expect(item1.errorMessage, '일시적 오류');
    expect(item2.status, FarmFinderJobStatus.done);
    expect(item2.result?['summary'], '2번 정상 완료');
    expect(queue.failedCount, 1);

    final firstJobId = discoverJobIds.single;
    expect(queue.retryItem(item1.id), isTrue);
    await pumpEventQueue();

    expect(item1.status, FarmFinderJobStatus.done);
    expect(item1.errorMessage, isEmpty);
    expect(item1.result?['overviewSummary'], '재시도 성공');
    expect(discoverJobIds.length, 2);
    expect(discoverJobIds[1], isNot(firstJobId));
  });

  test('인증 오류(SESSION_EXPIRED) 시 onAuthError 호출 및 남은 대기 항목 자동 중단', () async {
    final client = _QueueTestClient()..token = 'a' * 64;
    addTearDown(client.close);

    final authErrors = <Object>[];
    client.handler = (action, params) async {
      if (action == 'farmfinder.discover') {
        throw PlatformAuthFailure('SESSION_EXPIRED', '세션이 만료되었습니다.');
      }
      return {'summary': '실행되면 안 됨'};
    };

    final queue = FarmFinderQueueController(
      client: client,
      onAuthError: (e) async => authErrors.add(e),
      cooldown: Duration.zero,
      skipCooldown: Duration.zero,
      pollInterval: const Duration(hours: 1),
      tickInterval: const Duration(hours: 1),
    );
    addTearDown(queue.dispose);

    final item1 = queue.enqueue(
      type: FarmFinderJobType.discover,
      title: '전남 해남 · 배추',
      params: {'region': '전남 해남', 'cropItem': '배추'},
    );
    final item2 = queue.enqueue(
      type: FarmFinderJobType.trace,
      title: '해남배추작목반',
      params: {'cropGroupName': '해남배추작목반'},
    );
    await pumpEventQueue();

    expect(item1.status, FarmFinderJobStatus.error);
    expect(item2.status, FarmFinderJobStatus.queued);
    expect(authErrors.length, 1);
    expect(client.calls.where((c) => c.action == 'farmfinder.trace'), isEmpty);
    expect(queue.isBusy, isFalse);
  });

  test('removeItem()으로 대기 항목 제거 및 clearFinished() 동작 검증', () async {
    final client = _QueueTestClient()..token = 'a' * 64;
    addTearDown(client.close);

    final firstCompleter = Completer<Map<String, dynamic>>();
    client.handler = (action, params) {
      if (action == 'farmfinder.discover') return firstCompleter.future;
      return Future.value({});
    };

    final queue = FarmFinderQueueController(
      client: client,
      onAuthError: (_) async {},
      cooldown: Duration.zero,
      skipCooldown: Duration.zero,
      pollInterval: const Duration(hours: 1),
      tickInterval: const Duration(hours: 1),
    );
    addTearDown(queue.dispose);

    final item1 = queue.enqueue(
      type: FarmFinderJobType.discover,
      title: '경북 성주 · 참외',
      params: {'region': '경북 성주', 'cropItem': '참외'},
    );
    final item2 = queue.enqueue(
      type: FarmFinderJobType.trace,
      title: '삭제대상',
      params: {'farmName': '삭제대상'},
    );
    await pumpEventQueue();

    // 실행 중 항목은 제거 불가
    expect(queue.removeItem(item1.id), isFalse);
    // 대기 항목은 제거 가능
    expect(queue.removeItem(item2.id), isTrue);
    expect(queue.items.length, 1);

    firstCompleter.complete({'overviewSummary': '완료'});
    await pumpEventQueue();
    expect(item1.status, FarmFinderJobStatus.done);
    expect(queue.finishedCount, 1);

    // 대기열에 새 대기 항목 추가 후 clearFinished() 호출 시 완료 항목만 제거
    final item3Hanging = Completer<Map<String, dynamic>>();
    client.handler = (action, params) => item3Hanging.future;
    final item3 = queue.enqueue(
      type: FarmFinderJobType.discover,
      title: '충북 충주 · 사과',
      params: {'region': '충북 충주', 'cropItem': '사과'},
    );
    final item4 = queue.enqueue(
      type: FarmFinderJobType.trace,
      title: '유지될 대기',
      params: {'farmName': '유지될 대기'},
    );
    await pumpEventQueue();
    expect(item3.status, FarmFinderJobStatus.running);
    expect(item4.status, FarmFinderJobStatus.queued);

    queue.clearFinished();
    expect(queue.items.map((e) => e.id).toList(), [item3.id, item4.id]);

    item3Hanging.complete({'overviewSummary': '3번 완료'});
    await pumpEventQueue();
    await pumpEventQueue();
    expect(queue.finishedCount, 2);
    queue.clearFinished();
    expect(queue.items, isEmpty);
  });

  test('farmfinder.progress 폴링 시 사용자가 펼친 단계(toggleStepExpanded) 상태 유지',
      () async {
    final client = _QueueTestClient()..token = 'a' * 64;
    addTearDown(client.close);

    final jobCompleter = Completer<Map<String, dynamic>>();
    var pollSeq = 0;

    client.handler = (action, params) async {
      if (action == 'farmfinder.trace') {
        return jobCompleter.future;
      }
      if (action == 'farmfinder.progress') {
        pollSeq++;
        return {
          'status': 'running',
          'steps': [
            {
              'toolLabel': 'GAP 공식 대조',
              'querySummary': '천안 / 오이 / 손동진',
              'findingsSummary': '1건 확인',
              'durationMs': 500,
            },
            {
              'toolLabel': '네이버 추적',
              'querySummary': '병천면 손동진 오이',
              'findingsSummary': '2건 수집',
              'durationMs': 400,
            },
          ],
          'activeLabel': pollSeq == 1 ? 'Tavily 추적' : 'AI 교차 검증',
          'activeDetail': '분석 중',
        };
      }
      return {};
    };

    final queue = FarmFinderQueueController(
      client: client,
      onAuthError: (_) async {},
      cooldown: Duration.zero,
      skipCooldown: Duration.zero,
      pollInterval: const Duration(milliseconds: 20),
      tickInterval: const Duration(hours: 1),
    );
    addTearDown(queue.dispose);

    queue.enqueue(
      type: FarmFinderJobType.trace,
      title: '손동진',
      params: {'farmName': '손동진', 'cropItem': '오이'},
    );

    // 1차 폴링이 들어올 때까지 대기
    await Future<void>.delayed(const Duration(milliseconds: 45));
    expect(pollSeq, greaterThanOrEqualTo(1));
    expect(queue.liveSteps.length, 3);
    expect(queue.liveSteps[0].expanded, isFalse);

    // 사용자가 0번 단계(GAP 공식 대조)를 펼침
    queue.toggleStepExpanded(0);
    expect(queue.liveSteps[0].expanded, isTrue);

    // 다음 폴링이 여러 번 돌더라도 0번 단계의 펼침 상태는 그대로 유지되어야 함
    final beforePoll = pollSeq;
    await Future<void>.delayed(const Duration(milliseconds: 45));
    expect(pollSeq, greaterThan(beforePoll));
    expect(queue.liveSteps[0].title, 'GAP 공식 대조');
    expect(queue.liveSteps[0].expanded, isTrue);

    jobCompleter.complete({'summary': '끝'});
    await pumpEventQueue();
    expect(queue.isBusy, isFalse);
  });

  test('다른 앱 전환(백그라운드) 중 연결이 끊겨도 포그라운드 서비스 유지 및 복귀 후 서버 완료 결과 자동 회수',
      () async {
    final client = _QueueTestClient()..token = 'a' * 64;
    addTearDown(client.close);

    final keepAliveEvents = <String>[];
    final fakeKeepAlive = _FakeKeepAlive(keepAliveEvents);
    final traceCompleter = Completer<Map<String, dynamic>>();
    var progressPolls = 0;

    client.handler = (action, params) async {
      if (action == 'farmfinder.trace') {
        return traceCompleter.future;
      }
      if (action == 'farmfinder.progress' && params['includeResult'] == true) {
        progressPolls++;
        if (progressPolls <= 2) {
          return {
            'status': 'running',
            'steps': [
              {
                'toolLabel': '네이버 추적',
                'querySummary': '예산 정가네농장',
                'findingsSummary': '5건 수집',
                'durationMs': 1200,
              },
            ],
            'activeLabel': 'AI 교차 검증 · 후보 정리',
            'activeDetail': '분석 중',
          };
        }
        return {
          'status': 'done',
          'steps': [
            {
              'toolLabel': '네이버 추적',
              'querySummary': '예산 정가네농장',
              'findingsSummary': '5건 수집',
              'durationMs': 1200,
            },
          ],
          'finalResult': {
            'summary': '백그라운드 복귀 후 자동 회수 완료',
            'candidates': [],
          },
        };
      }
      return {'status': 'running', 'steps': []};
    };

    final queue = FarmFinderQueueController(
      client: client,
      onAuthError: (_) async {},
      cooldown: Duration.zero,
      skipCooldown: Duration.zero,
      pollInterval: const Duration(hours: 1),
      tickInterval: const Duration(hours: 1),
      recoveryPollInterval: const Duration(milliseconds: 10),
      maxRecoveryPolls: 10,
      keepAlive: fakeKeepAlive,
    );
    addTearDown(queue.dispose);

    final item = queue.enqueue(
      type: FarmFinderJobType.trace,
      title: '예산 · 정가네농장',
      params: {'farmName': '정가네농장', 'region': '예산', 'cropItem': '멜론'},
    );
    await pumpEventQueue();
    expect(item.status, FarmFinderJobStatus.running);
    expect(keepAliveEvents.first, startsWith('start:'));

    // 사용자가 다른 앱으로 전환한 상태에서 OS가 소켓을 끊음
    queue.onAppPaused();
    traceCompleter.completeError(
      PlatformAuthFailure('CONNECTION_FAILED', '인터넷 연결을 확인하고 다시 시도해 주세요.'),
    );
    await Future<void>.delayed(const Duration(milliseconds: 30));

    // 백그라운드에 있는 동안 실패 처리되지 않고 실행 상태를 유지해야 함
    expect(item.status, FarmFinderJobStatus.running);
    expect(progressPolls, 0);

    // 앱으로 복귀하면 서버 진행 상황을 폴링해 최종 결과를 중복 검색 없이 회수
    queue.onAppResumed();
    await Future<void>.delayed(const Duration(milliseconds: 120));

    expect(item.status, FarmFinderJobStatus.done);
    expect(item.result?['summary'], '백그라운드 복귀 후 자동 회수 완료');
    expect(client.calls.where((c) => c.action == 'farmfinder.trace').length, 1);
    expect(progressPolls, 3);
    expect(keepAliveEvents.any((e) => e.startsWith('update:')), isTrue);
    expect(keepAliveEvents.last, 'stop');
  });

  test('FileFarmFinderHistoryStore가 로컬 JSON 파일에 검색 기록을 저장하고 복원한다', () async {
    final tmpDir = await Directory.systemTemp.createTemp('ff_hist_test_');
    addTearDown(() async {
      if (await tmpDir.exists()) {
        await tmpDir.delete(recursive: true);
      }
    });

    final store = FileFarmFinderHistoryStore(
      storageKey: 'farmfinder.session.test',
      directoryResolver: () async => tmpDir.path,
    );
    expect(await store.load(), isEmpty);

    await store.save([
      {
        'id': 't_1',
        'type': 'trace',
        'title': '의성 · 푸른들농원',
        'status': 'done',
      },
    ]);

    final reloaded = FileFarmFinderHistoryStore(
      storageKey: 'farmfinder.session.test',
      directoryResolver: () async => tmpDir.path,
    );
    final items = await reloaded.load();
    expect(items.length, 1);
    expect(items.first['title'], '의성 · 푸른들농원');
  });

  test('앱을 완전히 닫았다 열어도 검색 기록이 유지되고 웹 검색 0회로 분석만 재시도(중복 탭 방지)한다',
      () async {
    final store = MemoryFarmFinderHistoryStore();

    // 1차 실행: Gemini+Groq 429로 분석 대기 상태 + 실패한 검색 1건
    final client1 = _QueueTestClient()..token = 'a' * 64;
    addTearDown(client1.close);
    client1.handler = (action, params) async {
      if (action == 'farmfinder.trace') {
        return {
          'summary': '푸른들농원 수집 단서 기반 결과입니다.',
          'analysisStatus': 'pending_retry',
          'retryJobId': 'job-429-01',
          'quotaType': 'rate_limit',
          'retryAfterSec': 45,
          'candidates': [
            {
              'farmName': '푸른들농원',
              'roadAddress': '경상북도 의성군 안계면 용기길 15',
              'phone': '054-861-2233',
              'verificationStatus': '추정',
              'confidenceScore': 75,
            },
          ],
          'usageSummary': {'geminiCalls': 1, 'externalCalls': 3},
        };
      }
      if (action == 'farmfinder.discover') {
        throw PlatformAuthFailure('SERVER_ERROR', '임시 오류');
      }
      return {};
    };

    final queue1 = FarmFinderQueueController(
      client: client1,
      onAuthError: (_) async {},
      cooldown: Duration.zero,
      skipCooldown: Duration.zero,
      pollInterval: const Duration(hours: 1),
      tickInterval: const Duration(hours: 1),
      historyStore: store,
    );
    final traceItem = queue1.enqueue(
      type: FarmFinderJobType.trace,
      title: '경북 의성 · 푸른들농원',
      params: {'farmName': '푸른들농원', 'region': '경북 의성'},
    );
    queue1.enqueue(
      type: FarmFinderJobType.discover,
      title: '경북 안동 · 사과',
      params: {'region': '경북 안동', 'cropItem': '사과'},
    );
    await pumpEventQueue();
    await queue1.flushHistory();
    expect(traceItem.isPendingAnalysis, isTrue);
    expect(queue1.items.length, 2);

    // 앱 완전 종료 시뮬레이션
    queue1.dispose();

    // 2차 실행: 새 컨트롤러에서 이전 검색 기록 복원 후 [분석만 다시 시도] 더블탭
    final client2 = _QueueTestClient()..token = 'a' * 64;
    addTearDown(client2.close);
    final retryCompleter = Completer<Map<String, dynamic>>();
    client2.handler = (action, params) {
      if (action == 'farmfinder.retryAnalyze') {
        expect(params['jobId'], 'job-429-01');
        return retryCompleter.future;
      }
      return Future.value({});
    };

    final queue2 = FarmFinderQueueController(
      client: client2,
      onAuthError: (_) async {},
      cooldown: Duration.zero,
      skipCooldown: Duration.zero,
      pollInterval: const Duration(hours: 1),
      tickInterval: const Duration(hours: 1),
      historyStore: store,
    );
    addTearDown(queue2.dispose);

    await queue2.restoreHistory();
    expect(queue2.items.length, 2);
    expect(queue2.items[0].title, '경북 의성 · 푸른들농원');
    expect(queue2.items[0].isPendingAnalysis, isTrue);
    expect(queue2.items[0].retryAfterSec, 45);
    expect(queue2.items[1].status, FarmFinderJobStatus.error);
    expect(queue2.items[1].title, '경북 안동 · 사과');

    // 분석 재시도를 동시에 두 번 호출해도 서버 호출은 1회만 발생
    final f1 = queue2.retryAnalyzeItem(queue2.items[0].id);
    final f2 = queue2.retryAnalyzeItem(queue2.items[0].id);
    expect(queue2.isRetryingAnalysis(queue2.items[0].id), isTrue);

    retryCompleter.complete({
      'summary': '웹 검색 0회 재분석 완료',
      'analysisStatus': 'done',
      'retriedAnalyze': true,
      'candidates': [
        {
          'farmName': '푸른들농원',
          'roadAddress': '경상북도 의성군 안계면 용기길 15',
          'phone': '054-861-2233',
          'verificationStatus': '추정',
          'confidenceScore': 78,
        },
      ],
      'usageSummary': {'geminiCalls': 1, 'externalCalls': 0},
    });
    expect(await f1, isTrue);
    expect(await f2, isFalse);
    await queue2.flushHistory();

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
    expect(queue2.items[0].isPendingAnalysis, isFalse);
    expect(queue2.items[0].result?['retriedAnalyze'], isTrue);
    expect(queue2.items[0].result?['summary'], '웹 검색 0회 재분석 완료');
  });

  test('cross-device remote sync upserts, pulls on second device, and propagates deletions', () async {
    final serverActive = <String, Map<String, dynamic>>{};
    final serverDeleted = <String>{};

    Future<Map<String, dynamic>> handleServer(
      String action,
      Map<String, dynamic>? params,
    ) async {
      if (action == 'farmfinder.trace') {
        return {
          'summary': '오감 영농조합법인 추적 완료',
          'candidates': [
            {
              'farmName': '오감 영농조합법인',
              'roadAddress': '강원특별자치도 평창군 진부면 진부중앙로 183',
              'phone': '033-335-0000',
              'confidenceScore': 88,
            },
          ],
        };
      }
      if (action == 'farmfinder.history.upsert') {
        final rawList = <Map<String, dynamic>>[];
        if (params?['item'] is Map) {
          rawList.add(Map<String, dynamic>.from(params!['item'] as Map));
        }
        if (params?['items'] is List) {
          for (final e in params!['items'] as List) {
            if (e is Map) rawList.add(Map<String, dynamic>.from(e));
          }
        }
        for (final it in rawList) {
          final id = '${it['id'] ?? ''}';
          if (id.isNotEmpty) {
            serverActive[id] = it;
            serverDeleted.remove(id);
          }
        }
        return {'ok': true, 'upserted': rawList.length};
      }
      if (action == 'farmfinder.history.delete') {
        final ids = <String>[];
        if (params?['id'] != null) ids.add('${params!['id']}');
        if (params?['ids'] is List) {
          ids.addAll((params!['ids'] as List).map((e) => '$e'));
        }
        for (final id in ids) {
          serverActive.remove(id);
          serverDeleted.add(id);
        }
        return {'ok': true, 'deleted': ids.length};
      }
      if (action == 'farmfinder.history.list') {
        return {
          'ok': true,
          'items': serverActive.values.toList(),
          'deletedIds': serverDeleted.toList(),
        };
      }
      return {};
    }

    // Device A: runs a search and completes
    final clientA = _QueueTestClient()
      ..token = 'a' * 64
      ..handler = handleServer;
    addTearDown(clientA.close);
    final queueA = FarmFinderQueueController(
      client: clientA,
      onAuthError: (_) async {},
      cooldown: Duration.zero,
      skipCooldown: Duration.zero,
      pollInterval: const Duration(hours: 1),
      tickInterval: const Duration(hours: 1),
      historyStore: MemoryFarmFinderHistoryStore(),
    );
    addTearDown(queueA.dispose);

    final doneA = Completer<void>();
    final itemA = queueA.enqueue(
      type: FarmFinderJobType.trace,
      title: '강원 평창 · 오감 영농조합법인',
      params: {'region': '강원 평창', 'farmName': '오감 영농조합법인'},
    );
    queueA.addListener(() {
      if (itemA.status == FarmFinderJobStatus.done && !doneA.isCompleted) {
        doneA.complete();
      }
    });
    await doneA.future;
    await queueA.flushRemoteSync();
    expect(serverActive.containsKey(itemA.id), isTrue);

    // Device B (empty local store): restores history from server
    final clientB = _QueueTestClient()
      ..token = 'b' * 64
      ..handler = handleServer;
    addTearDown(clientB.close);
    final storeB = MemoryFarmFinderHistoryStore();
    final queueB = FarmFinderQueueController(
      client: clientB,
      onAuthError: (_) async {},
      cooldown: Duration.zero,
      skipCooldown: Duration.zero,
      pollInterval: const Duration(hours: 1),
      tickInterval: const Duration(hours: 1),
      historyStore: storeB,
    );
    addTearDown(queueB.dispose);

    await queueB.restoreHistory();
    expect(queueB.items.length, 1);
    expect(queueB.items.first.id, itemA.id);
    expect(queueB.items.first.title, '강원 평창 · 오감 영농조합법인');

    // Device A deletes the item -> Device B syncs and removes it
    expect(queueA.removeItem(itemA.id), isTrue);
    await queueA.flushRemoteSync();
    expect(serverDeleted.contains(itemA.id), isTrue);

    await queueB.syncFromRemote(force: true);
    expect(queueB.items, isEmpty);
  });

  test('skipCurrent() sends cancel:true to farmfinder.progress and recovers partial collected results into onItemCancelled', () async {
    final traceGate = Completer<Map<String, dynamic>>();
    Map<String, dynamic>? progressParams;
    final client = _QueueTestClient()
      ..token = 'a' * 64
      ..handler = (action, params) {
        if (action == 'farmfinder.trace') return traceGate.future;
        if (action == 'farmfinder.progress') {
          progressParams = params;
          return Future.value({
            'status': 'cancelled',
            'cancelRequested': true,
            'partialResult': {
              'inputSummary': '진부대파농원',
              'summary': '수집 진행 중 단서 1건입니다.',
              'candidates': [
                {
                  'farmName': '진부대파농원',
                  'roadAddress': '강원특별자치도 평창군 진부면 진부중앙로 183',
                  'phone': '033-335-7788',
                  'verificationStatus': '추정',
                  'confidenceScore': 68,
                  'sourceUrls': ['https://naver.example.com/jinbu'],
                  'sourceLabels': ['네이버 지도'],
                },
              ],
            },
          });
        }
        return Future.value({'ok': true});
      };
    addTearDown(() {
      if (!traceGate.isCompleted) traceGate.complete({'candidates': []});
      client.close();
    });

    final cancelledCompleter = Completer<FarmFinderQueueItem>();
    final queue = FarmFinderQueueController(
      client: client,
      onAuthError: (_) async {},
      onItemCancelled: (item) {
        if (!cancelledCompleter.isCompleted) cancelledCompleter.complete(item);
      },
      cooldown: Duration.zero,
      skipCooldown: Duration.zero,
      pollInterval: const Duration(hours: 1),
      tickInterval: const Duration(hours: 1),
      enableRemoteSync: false,
      historyStore: MemoryFarmFinderHistoryStore(),
    );
    addTearDown(queue.dispose);

    final item = queue.enqueue(
      type: FarmFinderJobType.trace,
      title: '강원 평창 · 진부대파농원',
      params: {'region': '강원 평창', 'farmName': '진부대파농원'},
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(item.status, FarmFinderJobStatus.running);

    expect(queue.skipCurrent(), isTrue);
    final recoveredItem = await cancelledCompleter.future.timeout(const Duration(seconds: 2));

    expect(progressParams?['cancel'], isTrue);
    expect(progressParams?['includeResult'], isTrue);
    expect(recoveredItem.status, FarmFinderJobStatus.cancelled);
    expect(recoveredItem.result?['stoppedByUser'], isTrue);
    final cands = recoveredItem.result?['candidates'] as List? ?? [];
    expect(cands.length, 1);
    expect((cands.first as Map)['roadAddress'], '강원특별자치도 평창군 진부면 진부중앙로 183');
    expect((cands.first as Map)['phone'], '033-335-7788');
    expect((cands.first as Map)['sourceLabels'], contains('네이버 지도'));
  });

  test('jobTimeout watchdog cancels hung request and recovers partialResult without pending timers', () async {
    final traceGate = Completer<Map<String, dynamic>>();
    Map<String, dynamic>? progressParams;
    final client = _QueueTestClient()..token = 'e' * 64;
    client.handler = (action, params) async {
      if (action == 'farmfinder.trace') {
        return traceGate.future;
      }
      if (action == 'farmfinder.progress') {
        progressParams = Map<String, dynamic>.from(params);
        return {
          'status': 'running',
          'partialResult': {
            'traceId': 'FF2-partial-wd-1',
            'summary': '타임아웃 전 수집 결과',
            'candidates': [
              {
                'cropGroupName': '서석농협가지작목반',
                'roadAddress': '강원특별자치도 홍천군 서석면 구룡령로 12',
                'phone': '033-433-1234',
                'verificationStatus': '추정',
                'confidenceScore': 70,
              },
            ],
          },
        };
      }
      return {};
    };
    addTearDown(() {
      if (!traceGate.isCompleted) traceGate.complete({'candidates': []});
      client.close();
    });

    final completed = Completer<FarmFinderQueueItem>();
    final queue = FarmFinderQueueController(
      client: client,
      onAuthError: (_) async {},
      onItemCompleted: (item, _) {
        if (!completed.isCompleted) completed.complete(item);
      },
      cooldown: Duration.zero,
      skipCooldown: Duration.zero,
      pollInterval: const Duration(hours: 1),
      tickInterval: const Duration(hours: 1),
      jobTimeout: const Duration(milliseconds: 80),
      enableRemoteSync: false,
      historyStore: MemoryFarmFinderHistoryStore(),
    );
    addTearDown(queue.dispose);

    final item = queue.enqueue(
      type: FarmFinderJobType.trace,
      title: '강원 홍천 · 서석농협가지작목반',
      params: {'region': '강원 홍천군', 'cropGroupName': '서석농협가지작목반'},
    );

    final doneItem = await completed.future.timeout(const Duration(seconds: 2));
    expect(doneItem.id, item.id);
    expect(doneItem.status, FarmFinderJobStatus.done);
    expect(progressParams?['cancel'], isTrue);
    expect(progressParams?['includeResult'], isTrue);
    expect(doneItem.result?['partialSearch'], isTrue);
    expect(doneItem.result?['notice'], '서버 응답 시간이 초과되어 지금까지 수집된 자료만 표시했습니다.');
    final cands = doneItem.result?['candidates'] as List? ?? [];
    expect(cands.length, 1);
    expect((cands.first as Map)['roadAddress'], '강원특별자치도 홍천군 서석면 구룡령로 12');
  });

  test('restoreHistory(awaitRemoteSync: false) exposes local items immediately and elapsedTick isolates timer ticks', () async {
    final remoteGate = Completer<Map<String, dynamic>>();
    final traceGate = Completer<Map<String, dynamic>>();
    final client = _QueueTestClient()..token = 'f' * 64;
    client.handler = (action, params) async {
      if (action == 'farmfinder.history.list') return remoteGate.future;
      if (action == 'farmfinder.trace') return traceGate.future;
      return {};
    };
    final store = MemoryFarmFinderHistoryStore();
    await store.save([
      {
        'id': 'local-fast-1',
        'type': 'discover',
        'title': '강원 홍천 · 가지',
        'params': {'region': '강원 홍천군', 'cropItem': '가지'},
        'status': 'done',
        'createdAt': DateTime.now().toIso8601String(),
        'result': {'overviewSummary': '로컬 캐시 결과', 'leaders': const []},
      },
    ]);

    final queue = FarmFinderQueueController(
      client: client,
      onAuthError: (_) async {},
      cooldown: Duration.zero,
      skipCooldown: Duration.zero,
      pollInterval: const Duration(hours: 1),
      tickInterval: const Duration(milliseconds: 60),
      enableRemoteSync: true,
      historyStore: store,
    );
    addTearDown(queue.dispose);

    // Local history is immediately restored even while remote history.list is still pending
    await queue.restoreHistory(awaitRemoteSync: false);
    expect(queue.items.length, 1);
    expect(queue.items.first.id, 'local-fast-1');

    // Release remote sync with an additional item
    remoteGate.complete({
      'items': [
        {
          'id': 'remote-2',
          'type': 'discover',
          'title': '강원 춘천 · 가지',
          'params': {'region': '강원 춘천시', 'cropItem': '가지'},
          'status': 'done',
          'createdAt': DateTime.now().toIso8601String(),
          'result': {'overviewSummary': '원격 동기화 결과', 'leaders': const []},
        },
      ],
      'deletedIds': const [],
    });
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(queue.items.any((it) => it.id == 'remote-2'), isTrue);

    // Timer ticks bump elapsedTick without triggering full ChangeNotifier rebuilds
    queue.enqueue(
      type: FarmFinderJobType.trace,
      title: '홍천 · 구만리작목반',
      params: {'region': '강원 홍천군', 'cropGroupName': '구만리작목반'},
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    var mainNotifies = 0;
    var tickNotifies = 0;
    queue.addListener(() => mainNotifies++);
    queue.elapsedTick.addListener(() => tickNotifies++);
    await Future<void>.delayed(const Duration(milliseconds: 350));
    expect(tickNotifies, greaterThanOrEqualTo(2));
    expect(mainNotifies, 0);

    traceGate.complete({'summary': '완료', 'candidates': const [], 'fromCache': true});
    await Future<void>.delayed(const Duration(milliseconds: 30));
  });
}

class _FakeKeepAlive implements BackgroundSearchKeepAlive {
  _FakeKeepAlive(this.events);
  final List<String> events;

  @override
  Future<void> start({required String title, required String body}) async {
    events.add('start:$title|$body');
  }

  @override
  Future<void> update({required String title, required String body}) async {
    events.add('update:$title|$body');
  }

  @override
  Future<void> stop() async {
    events.add('stop');
  }
}

import 'dart:async';
import 'package:flutter/foundation.dart';
import 'background_search_keepalive.dart';
import 'client.dart';
import 'farm_finder_history_store.dart';

enum FarmFinderJobType { discover, trace }

enum FarmFinderJobStatus { queued, running, done, error, cancelled }

String formatFarmFinderDuration(int ms) {
  if (ms < 1000) {
    final tenths = (ms / 100).floor().clamp(1, 9);
    return '0.$tenths초';
  }
  return '${ms ~/ 1000}초';
}

class FarmFinderLiveStep {
  FarmFinderLiveStep({required this.title, required this.detail});

  final String title;
  final String detail;
  int durationMs = 0;
  bool expanded = false;
}

class FarmFinderQueueItem {
  FarmFinderQueueItem({
    required this.id,
    required this.type,
    required this.title,
    required Map<String, dynamic> params,
    DateTime? createdAt,
  })  : params = Map<String, dynamic>.from(params)
          ..putIfAbsent('jobId', () => id),
        createdAt = createdAt ?? DateTime.now();

  final String id;
  final FarmFinderJobType type;
  final String title;
  final Map<String, dynamic> params;
  final DateTime createdAt;

  FarmFinderJobStatus status = FarmFinderJobStatus.queued;
  DateTime? startedAt;
  DateTime? finishedAt;
  int elapsedMs = 0;
  Map<String, dynamic>? result;
  String errorMessage = '';

  bool get forceRefresh => params['forceRefresh'] == true;
  int get searchCount =>
      params['searchCount'] is num ? (params['searchCount'] as num).toInt() : 4;
  String get stageLabel => type == FarmFinderJobType.discover ? '발굴' : '추적';

  bool get isPendingAnalysis =>
      status == FarmFinderJobStatus.done &&
      result != null &&
      result!['analysisStatus'] == 'pending_retry';

  String get retryJobId =>
      '${result?['retryJobId'] ?? params['jobId'] ?? id}'.trim();

  String get quotaType => '${result?['quotaType'] ?? ''}'.trim();

  bool get isDailyQuota => quotaType == 'daily_quota';

  int get retryAfterSec => result?['retryAfterSec'] is num
      ? (result!['retryAfterSec'] as num).toInt()
      : 0;

  DateTime? get retryAvailableAt {
    final raw = '${result?['retryAvailableAt'] ?? ''}'.trim();
    return raw.isEmpty ? null : DateTime.tryParse(raw);
  }

  bool get isSnapshotExpired => result?['snapshotExpired'] == true;

  bool get canRetryAnalysis =>
      isPendingAnalysis && !isSnapshotExpired && retryJobId.isNotEmpty;

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.name,
        'title': title,
        'params': params,
        'createdAt': createdAt.toIso8601String(),
        'status': status.name,
        if (startedAt != null) 'startedAt': startedAt!.toIso8601String(),
        if (finishedAt != null) 'finishedAt': finishedAt!.toIso8601String(),
        'elapsedMs': elapsedMs,
        if (result != null) 'result': result,
        if (errorMessage.isNotEmpty) 'errorMessage': errorMessage,
      };

  static FarmFinderQueueItem? fromJson(Map<String, dynamic> raw) {
    final id = '${raw['id'] ?? ''}'.trim();
    final title = '${raw['title'] ?? ''}'.trim();
    if (id.isEmpty || title.isEmpty) return null;
    final typeName = '${raw['type'] ?? ''}';
    final type = typeName == FarmFinderJobType.trace.name
        ? FarmFinderJobType.trace
        : FarmFinderJobType.discover;
    final rawParams = raw['params'];
    final params = rawParams is Map
        ? Map<String, dynamic>.from(rawParams)
        : <String, dynamic>{};
    final createdAt = DateTime.tryParse('${raw['createdAt'] ?? ''}');
    final item = FarmFinderQueueItem(
      id: id,
      type: type,
      title: title,
      params: params,
      createdAt: createdAt,
    );
    final statusName = '${raw['status'] ?? ''}';
    item.status = FarmFinderJobStatus.values.firstWhere(
      (s) => s.name == statusName,
      orElse: () => FarmFinderJobStatus.cancelled,
    );
    item.startedAt = DateTime.tryParse('${raw['startedAt'] ?? ''}');
    item.finishedAt = DateTime.tryParse('${raw['finishedAt'] ?? ''}');
    item.elapsedMs =
        raw['elapsedMs'] is num ? (raw['elapsedMs'] as num).toInt() : 0;
    if (raw['result'] is Map) {
      item.result = Map<String, dynamic>.from(raw['result'] as Map);
    }
    item.errorMessage = '${raw['errorMessage'] ?? ''}';
    return item;
  }
}

class _JobSkippedSignal implements Exception {
  const _JobSkippedSignal();
}

class _JobDisposedSignal implements Exception {
  const _JobDisposedSignal();
}

class FarmFinderQueueController extends ChangeNotifier {
  FarmFinderQueueController({
    required this.client,
    required this.onAuthError,
    this.onItemCompleted,
    this.onItemFailed,
    this.onItemCancelled,
    this.cooldown = const Duration(milliseconds: 1200),
    this.skipCooldown = const Duration(milliseconds: 2500),
    this.pollInterval = const Duration(milliseconds: 1200),
    this.tickInterval = const Duration(milliseconds: 100),
    this.recoveryPollInterval = const Duration(seconds: 2),
    this.maxRecoveryPolls = 30,
    this.maxStoredItems = 25,
    this.jobTimeout = const Duration(seconds: 180),
    this.enableRemoteSync = true,
    BackgroundSearchKeepAlive? keepAlive,
    FarmFinderHistoryStore? historyStore,
  })  : _keepAlive = keepAlive ?? const AndroidBackgroundSearchKeepAlive(),
        _historyStore = historyStore;

  final AppsScriptPlatformClient client;
  final Future<void> Function(Object error) onAuthError;
  final void Function(FarmFinderQueueItem item, bool wasFollowed)?
      onItemCompleted;
  final void Function(FarmFinderQueueItem item, Object error)? onItemFailed;
  final void Function(FarmFinderQueueItem item)? onItemCancelled;
  final Duration cooldown;
  final Duration skipCooldown;
  final Duration pollInterval;
  final Duration tickInterval;
  final Duration recoveryPollInterval;
  final int maxRecoveryPolls;
  final int maxStoredItems;
  final Duration jobTimeout;
  final bool enableRemoteSync;
  final BackgroundSearchKeepAlive _keepAlive;
  final FarmFinderHistoryStore? _historyStore;

  static const _discThresholds = [0, 700, 2800, 4800];
  static const _authErrorCodes = {
    'AUTH_REQUIRED',
    'SESSION_EXPIRED',
    'ACCESS_DENIED',
    'IDENTITY_CHANGED',
  };

  final List<FarmFinderQueueItem> _items = [];
  final Set<String> _retryingAnalysisIds = {};
  Future<void> _persistChain = Future<void>.value();
  Future<void> _syncChain = Future<void>.value();
  bool _historyRestored = false;
  bool _remoteSyncing = false;
  Future<void>? _remoteSyncFuture;
  DateTime? _lastRemoteSyncAt;
  int _seq = 0;
  int _activeRunToken = 0;
  bool _draining = false;
  bool _disposed = false;
  bool _inBackground = false;
  bool _pausedWhileBusy = false;
  bool _cooldownPending = false;
  bool _lastWasSkipped = false;
  String? _followJobId;
  Completer<void>? _resumeCompleter;

  Timer? _tickTimer;
  Timer? _pollTimer;
  Timer? _watchdogTimer;
  bool _polling = false;
  bool _useServerProgress = false;
  DateTime? _startedAt;
  List<FarmFinderLiveStep> _liveSteps = [];
  List<int> _thresholds = _discThresholds;
  int _activeStep = 0;
  int _elapsedMs = 0;
  int _stepStartMs = 0;
  final ValueNotifier<int> elapsedTick = ValueNotifier<int>(0);
  String _lastKeepAliveKey = '';
  String _lastServerProgressSig = '';
  Completer<Map<String, dynamic>>? _activeDoneCompleter;

  void _bumpElapsedTick() {
    if (!_disposed) {
      elapsedTick.value++;
    }
  }

  List<FarmFinderQueueItem> get items =>
      List<FarmFinderQueueItem>.unmodifiable(_items);

  FarmFinderQueueItem? get runningItem {
    for (final it in _items) {
      if (it.status == FarmFinderJobStatus.running) return it;
    }
    return null;
  }

  bool get isBusy => _draining || runningItem != null;

  bool get historyRestored => _historyRestored;

  bool get isRemoteSyncing => _remoteSyncing;

  bool isRetryingAnalysis(String id) => _retryingAnalysisIds.contains(id);

  int get pendingAnalysisCount =>
      _items.where((it) => it.isPendingAnalysis).length;

  int get queuedCount =>
      _items.where((it) => it.status == FarmFinderJobStatus.queued).length;

  int get doneCount =>
      _items.where((it) => it.status == FarmFinderJobStatus.done).length;

  int get failedCount =>
      _items.where((it) => it.status == FarmFinderJobStatus.error).length;

  int get finishedCount => _items
      .where(
        (it) =>
            it.status == FarmFinderJobStatus.done ||
            it.status == FarmFinderJobStatus.error ||
            it.status == FarmFinderJobStatus.cancelled,
      )
      .length;

  List<FarmFinderLiveStep> get liveSteps =>
      List<FarmFinderLiveStep>.unmodifiable(_liveSteps);

  int get activeStep => _activeStep;
  int get elapsedMs => _elapsedMs;
  String? get followJobId => _followJobId;

  Future<void> flushHistory() => _persistChain;

  Future<void> flushRemoteSync() => _syncChain;

  String _nextJobId(FarmFinderJobType type) {
    final prefix = type == FarmFinderJobType.discover ? 'd' : 't';
    return '${prefix}_${DateTime.now().millisecondsSinceEpoch}_${++_seq}';
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  void _schedulePersist() {
    final store = _historyStore;
    if (store == null) return;
    final start = _items.length > maxStoredItems
        ? _items.length - maxStoredItems
        : 0;
    final snapshot = _items.sublist(start).map((e) => e.toJson()).toList();
    _persistChain = _persistChain.then((_) async {
      try {
        await store.save(snapshot);
      } catch (_) {}
    });
  }

  void _scheduleRemoteUpsert(List<FarmFinderQueueItem> items) {
    if (!enableRemoteSync || _disposed || client.token == null || items.isEmpty) {
      return;
    }
    final payload = items.map((e) => e.toJson()).toList();
    _syncChain = _syncChain.then((_) async {
      if (_disposed || client.token == null) return;
      try {
        await client.call(
          'farmfinder.history.upsert',
          params: payload.length == 1 ? {'item': payload.first} : {'items': payload},
        );
      } catch (_) {
        // Cross-device sync is best-effort; never interrupt active searches.
      }
    });
  }

  void _scheduleRemoteDelete(List<String> ids) {
    if (!enableRemoteSync || _disposed || client.token == null || ids.isEmpty) {
      return;
    }
    final cleanIds = ids.where((e) => e.trim().isNotEmpty).toList();
    if (cleanIds.isEmpty) return;
    _syncChain = _syncChain.then((_) async {
      if (_disposed || client.token == null) return;
      try {
        await client.call(
          'farmfinder.history.delete',
          params: cleanIds.length == 1 ? {'id': cleanIds.first} : {'ids': cleanIds},
        );
      } catch (_) {
        // Best-effort remote deletion.
      }
    });
  }

  bool _shouldPreferRemote(
    FarmFinderQueueItem local,
    FarmFinderQueueItem remote,
  ) {
    if (local.status == FarmFinderJobStatus.running) return false;
    if (local.isPendingAnalysis &&
        remote.status == FarmFinderJobStatus.done &&
        !remote.isPendingAnalysis) {
      return true;
    }
    final localTime = local.finishedAt ?? local.startedAt ?? local.createdAt;
    final remoteTime = remote.finishedAt ?? remote.startedAt ?? remote.createdAt;
    if (remoteTime.isAfter(localTime)) return true;
    if (local.result == null && remote.result != null) return true;
    return false;
  }

  Future<void> syncFromRemote({bool force = false}) {
    if (!enableRemoteSync || _disposed || client.token == null) {
      return Future<void>.value();
    }
    if (_remoteSyncing && _remoteSyncFuture != null) {
      return _remoteSyncFuture!;
    }
    if (!force &&
        _lastRemoteSyncAt != null &&
        DateTime.now().difference(_lastRemoteSyncAt!) <
            const Duration(seconds: 30)) {
      return Future<void>.value();
    }
    final fut = _runSyncFromRemote();
    _remoteSyncFuture = fut;
    return fut;
  }

  Future<void> _runSyncFromRemote() async {
    _remoteSyncing = true;
    _safeNotify();
    try {
      final res = await client.call(
        'farmfinder.history.list',
        params: {'limit': maxStoredItems},
      );
      if (_disposed) return;
      _lastRemoteSyncAt = DateTime.now();

      final deletedIds = (res['deletedIds'] is List)
          ? (res['deletedIds'] as List)
              .map((e) => '$e'.trim())
              .where((e) => e.isNotEmpty)
              .toSet()
          : <String>{};
      final rawRemote = (res['items'] is List) ? res['items'] as List : const [];

      var changed = false;
      if (deletedIds.isNotEmpty) {
        final before = _items.length;
        _items.removeWhere(
          (it) =>
              deletedIds.contains(it.id) &&
              it.status != FarmFinderJobStatus.running &&
              !_retryingAnalysisIds.contains(it.id),
        );
        if (_items.length != before) changed = true;
      }

      final remoteIds = <String>{};
      final indexById = <String, int>{
        for (var i = 0; i < _items.length; i++) _items[i].id: i,
      };

      for (final raw in rawRemote) {
        if (raw is! Map) continue;
        final remoteItem =
            FarmFinderQueueItem.fromJson(Map<String, dynamic>.from(raw));
        if (remoteItem == null) continue;
        remoteIds.add(remoteItem.id);
        final existingIdx = indexById[remoteItem.id];
        if (existingIdx == null) {
          if (remoteItem.status == FarmFinderJobStatus.running ||
              remoteItem.status == FarmFinderJobStatus.queued) {
            remoteItem.status = FarmFinderJobStatus.cancelled;
            remoteItem.errorMessage = '다른 기기에서 진행 중 중단됨';
          }
          _items.add(remoteItem);
          indexById[remoteItem.id] = _items.length - 1;
          changed = true;
        } else if (_shouldPreferRemote(_items[existingIdx], remoteItem)) {
          _items[existingIdx] = remoteItem;
          changed = true;
        }
      }

      if (changed) {
        _items.sort((a, b) {
          final cmp = a.createdAt.compareTo(b.createdAt);
          return cmp != 0 ? cmp : a.id.compareTo(b.id);
        });
        if (_items.length > maxStoredItems) {
          final keep = _items.length - maxStoredItems;
          var removed = 0;
          _items.removeWhere((it) {
            if (removed >= keep) return false;
            if (it.status == FarmFinderJobStatus.running) return false;
            removed++;
            return true;
          });
        }
        _safeNotify();
        _schedulePersist();
      }

      // Upload local finished items that do not yet exist on server
      final missingLocal = _items
          .where(
            (it) =>
                !remoteIds.contains(it.id) &&
                !deletedIds.contains(it.id) &&
                (it.status == FarmFinderJobStatus.done ||
                    it.status == FarmFinderJobStatus.error ||
                    it.status == FarmFinderJobStatus.cancelled),
          )
          .toList();
      if (missingLocal.isNotEmpty) {
        _scheduleRemoteUpsert(missingLocal);
      }
    } catch (_) {
      // Offline or older server without history endpoints: fail silently.
    } finally {
      _remoteSyncing = false;
      _remoteSyncFuture = null;
      _safeNotify();
    }
  }

  Future<void> restoreHistory({bool awaitRemoteSync = true}) async {
    if (_historyRestored || _disposed) {
      _historyRestored = true;
      return;
    }
    _historyRestored = true;
    final store = _historyStore;
    List<Map<String, dynamic>> rawItems = const [];
    if (store != null) {
      try {
        rawItems = await store.load();
      } catch (_) {
        rawItems = const [];
      }
    }
    if (_disposed) return;

    if (rawItems.isNotEmpty) {
      final existingIds = _items.map((e) => e.id).toSet();
      final restored = <FarmFinderQueueItem>[];
      var changed = false;

      for (final raw in rawItems) {
        final item = FarmFinderQueueItem.fromJson(raw);
        if (item == null || existingIds.contains(item.id)) continue;
        existingIds.add(item.id);
        if (item.status == FarmFinderJobStatus.running) {
          // 앱이 종료되기 직전 실행 중이던 검색은 서버에서 완료되었는지 1회 확인
          changed = true;
          final jobId = '${item.params['jobId'] ?? item.id}'.trim();
          Map<String, dynamic>? recovered;
          if (jobId.isNotEmpty && client.token != null) {
            try {
              final prog = await client.call(
                'farmfinder.progress',
                params: {'jobId': jobId, 'includeResult': true},
              );
              if (_disposed) return;
              if (prog['finalResult'] is Map) {
                recovered = Map<String, dynamic>.from(prog['finalResult'] as Map);
              } else if (prog['partialResult'] is Map) {
                recovered =
                    Map<String, dynamic>.from(prog['partialResult'] as Map);
              }
            } catch (_) {}
          }
          if (recovered != null) {
            item.status = FarmFinderJobStatus.done;
            item.result = recovered;
            item.finishedAt ??= DateTime.now();
            item.errorMessage = '';
          } else {
            item.status = FarmFinderJobStatus.cancelled;
            item.finishedAt ??= DateTime.now();
            item.errorMessage = '앱 종료로 중단됨 · 다시 시도할 수 있습니다';
          }
        } else if (item.status == FarmFinderJobStatus.queued) {
          changed = true;
          item.status = FarmFinderJobStatus.cancelled;
          item.finishedAt ??= DateTime.now();
          item.errorMessage = '앱 종료로 대기 중단됨 · 다시 시도할 수 있습니다';
        }
        restored.add(item);
      }

      if (_disposed) return;
      if (restored.isNotEmpty) {
        _seq += restored.length;
        _items.insertAll(0, restored);
        if (_items.length > maxStoredItems) {
          _items.removeRange(0, _items.length - maxStoredItems);
          changed = true;
        }
        _safeNotify();
        if (changed) {
          _schedulePersist();
        }
      }
    }

    if (enableRemoteSync && client.token != null && !_disposed) {
      if (awaitRemoteSync) {
        await syncFromRemote(force: true);
      } else {
        unawaited(syncFromRemote(force: true));
      }
    }
  }

  Future<bool> retryAnalyzeItem(String id) async {
    final idx = _items.indexWhere((it) => it.id == id);
    if (idx < 0) return false;
    final item = _items[idx];
    if (_retryingAnalysisIds.contains(id) || !item.canRetryAnalysis) {
      return false;
    }
    final jobId = item.retryJobId;
    _retryingAnalysisIds.add(id);
    _safeNotify();
    try {
      final res = await client.call(
        'farmfinder.retryAnalyze',
        params: {'jobId': jobId},
      );
      if (_disposed) return false;
      item.status = FarmFinderJobStatus.done;
      item.result = res;
      item.errorMessage = '';
      item.finishedAt = DateTime.now();
      _safeNotify();
      _schedulePersist();
      _scheduleRemoteUpsert([item]);
      onItemCompleted?.call(item, true);
      return true;
    } on PlatformAuthFailure catch (e) {
      if (_disposed) return false;
      if (e.code == 'SNAPSHOT_EXPIRED' && item.result != null) {
        final nextRes = Map<String, dynamic>.from(item.result!);
        nextRes['snapshotExpired'] = true;
        nextRes['notice'] = e.message;
        item.result = nextRes;
        _schedulePersist();
        _scheduleRemoteUpsert([item]);
      }
      onItemFailed?.call(item, e);
      if (_authErrorCodes.contains(e.code)) {
        await onAuthError(e);
      }
      return false;
    } catch (e) {
      if (_disposed) return false;
      onItemFailed?.call(item, e);
      return false;
    } finally {
      _retryingAnalysisIds.remove(id);
      _safeNotify();
    }
  }

  FarmFinderQueueItem enqueue({
    required FarmFinderJobType type,
    required String title,
    required Map<String, dynamic> params,
  }) {
    final id = _nextJobId(type);
    final item = FarmFinderQueueItem(
      id: id,
      type: type,
      title: title,
      params: params,
    );
    final wasIdle = !_draining && runningItem == null;
    if (wasIdle) {
      _followJobId = item.id;
    }
    _items.add(item);
    if (_items.length > maxStoredItems) {
      final dropIdx = _items.indexWhere(
        (it) => it.status != FarmFinderJobStatus.running && it.id != item.id,
      );
      if (dropIdx >= 0) _items.removeAt(dropIdx);
    }
    _safeNotify();
    _schedulePersist();
    if (!_draining) {
      unawaited(_drainQueue());
    }
    return item;
  }

  bool removeItem(String id) {
    final idx = _items.indexWhere((it) => it.id == id);
    if (idx < 0 ||
        _items[idx].status == FarmFinderJobStatus.running ||
        _retryingAnalysisIds.contains(id)) {
      return false;
    }
    _items.removeAt(idx);
    _safeNotify();
    _schedulePersist();
    _scheduleRemoteDelete([id]);
    return true;
  }

  void clearFinished() {
    final removedIds = <String>[];
    _items.removeWhere((it) {
      final shouldRemove = !_retryingAnalysisIds.contains(it.id) &&
          (it.status == FarmFinderJobStatus.done ||
              it.status == FarmFinderJobStatus.error ||
              it.status == FarmFinderJobStatus.cancelled);
      if (shouldRemove) removedIds.add(it.id);
      return shouldRemove;
    });
    if (removedIds.isNotEmpty) {
      _safeNotify();
      _schedulePersist();
      _scheduleRemoteDelete(removedIds);
    }
  }

  bool skipCurrent() {
    final current = runningItem;
    if (current == null) return false;
    final jobId = '${current.params['jobId'] ?? current.id}'.trim();
    _activeRunToken++;
    _stopProgress();
    _wakeResumeWaiter();
    current.status = FarmFinderJobStatus.cancelled;
    current.finishedAt = DateTime.now();
    current.elapsedMs = _elapsedMs;
    current.errorMessage = '사용자가 중단함';
    _lastWasSkipped = true;
    final completer = _activeDoneCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.completeError(const _JobSkippedSignal());
    }
    _safeNotify();
    _schedulePersist();
    _scheduleRemoteUpsert([current]);
    if (jobId.isNotEmpty && client.token != null) {
      unawaited(_recoverCancelledPartial(current, jobId));
    }
    return true;
  }

  Future<void> _recoverCancelledPartial(
    FarmFinderQueueItem item,
    String jobId,
  ) async {
    try {
      final prog = await client
          .call(
            'farmfinder.progress',
            params: {'jobId': jobId, 'includeResult': true, 'cancel': true},
          )
          .timeout(const Duration(seconds: 6));
      if (_disposed || item.status != FarmFinderJobStatus.cancelled) return;
      Map<String, dynamic>? recovered;
      if (prog['finalResult'] is Map) {
        recovered = Map<String, dynamic>.from(prog['finalResult'] as Map);
      } else if (prog['partialResult'] is Map) {
        recovered = Map<String, dynamic>.from(prog['partialResult'] as Map);
      }
      if (recovered == null) return;
      recovered['stoppedByUser'] = true;
      recovered['partialSearch'] = true;
      final existingNotice = '${recovered['notice'] ?? ''}'.trim();
      if (existingNotice.isEmpty || existingNotice.contains('시간 초과')) {
        recovered['notice'] = '검색을 중단하여 지금까지 수집된 자료까지만 표시했습니다.';
      }
      item.result = recovered;
      final count = item.type == FarmFinderJobType.discover
          ? (recovered['leaders'] as List? ?? const []).length
          : (recovered['candidates'] as List? ?? const []).length;
      item.errorMessage = count > 0
          ? '중단됨 · 수집 결과 $count건 표시'
          : '사용자가 중단함';
      _safeNotify();
      _schedulePersist();
      _scheduleRemoteUpsert([item]);
      onItemCancelled?.call(item);
    } catch (_) {
      // Best-effort recovery; never block or error out on user cancellation.
    }
  }

  bool retryItem(String id) {
    final idx = _items.indexWhere((it) => it.id == id);
    if (idx < 0) return false;
    final item = _items[idx];
    if (item.status != FarmFinderJobStatus.error &&
        item.status != FarmFinderJobStatus.cancelled) {
      return false;
    }
    item.status = FarmFinderJobStatus.queued;
    item.errorMessage = '';
    item.result = null;
    item.startedAt = null;
    item.finishedAt = null;
    item.elapsedMs = 0;
    item.params['jobId'] = _nextJobId(item.type);
    final wasIdle = !_draining && runningItem == null;
    if (wasIdle) {
      _followJobId = item.id;
    }
    _safeNotify();
    _schedulePersist();
    if (!_draining) {
      unawaited(_drainQueue());
    }
    return true;
  }

  void toggleStepExpanded(int index) {
    if (index < 0 || index >= _liveSteps.length) return;
    _liveSteps[index].expanded = !_liveSteps[index].expanded;
    _safeNotify();
  }

  void _wakeResumeWaiter() {
    final c = _resumeCompleter;
    if (c != null && !c.isCompleted) {
      c.complete();
    }
    _resumeCompleter = null;
  }

  Future<void> _waitForResumeOrTimeout(Duration maxWait) async {
    if (!_inBackground || _disposed) return;
    final c = _resumeCompleter ??= Completer<void>();
    await Future.any<void>([
      c.future,
      Future<void>.delayed(maxWait),
    ]);
  }

  void onAppPaused() {
    _inBackground = true;
    if (isBusy) _pausedWhileBusy = true;
  }

  void onAppResumed() {
    _inBackground = false;
    _wakeResumeWaiter();
    _syncElapsed();
    final running = runningItem;
    if (running != null && !_disposed) {
      unawaited(_pollServerProgress(running, _activeRunToken));
    } else if (!_disposed && enableRemoteSync && client.token != null) {
      unawaited(syncFromRemote());
    }
  }

  void markPausedWhileBusy() {
    onAppPaused();
  }

  void syncElapsed() {
    _syncElapsed();
  }

  String _keepAliveTitle(FarmFinderQueueItem item) {
    final remaining = queuedCount;
    return remaining > 0
        ? 'FarmFinder 검색 중 · 대기 $remaining건'
        : 'FarmFinder ${item.stageLabel} 검색 중';
  }

  String _keepAliveBody(FarmFinderQueueItem item, {String? stepLabel}) {
    final step = (stepLabel ?? '').trim();
    if (step.isNotEmpty) {
      return '${item.title} · $step';
    }
    return '${item.title} · 다른 앱을 사용해도 계속 진행됩니다.';
  }

  FarmFinderQueueItem? _nextQueuedItem() {
    for (final it in _items) {
      if (it.status == FarmFinderJobStatus.queued) return it;
    }
    return null;
  }

  bool _hasQueuedItems() => _nextQueuedItem() != null;

  List<FarmFinderLiveStep> _buildServerSteps(
    Map<String, dynamic> prog,
    int totalElapsedMs, {
    List<FarmFinderLiveStep> previous = const [],
  }) {
    final rawSteps = prog['steps'] as List? ?? const [];
    final out = <FarmFinderLiveStep>[];
    var usedMs = 0;
    for (final raw in rawSteps) {
      if (raw is! Map) continue;
      final title = '${raw['toolLabel'] ?? raw['toolName'] ?? ''}'.trim();
      final q = '${raw['querySummary'] ?? ''}'.trim();
      final f = '${raw['findingsSummary'] ?? ''}'.trim();
      final dMs =
          raw['durationMs'] is num ? (raw['durationMs'] as num).toInt() : 0;
      usedMs += dMs;
      final detail = [
        if (q.isNotEmpty) '질의: $q',
        if (f.isNotEmpty) '결과: $f',
      ].join('\n');
      final resolvedTitle = title.isEmpty ? '단계 ${out.length + 1}' : title;
      final st = FarmFinderLiveStep(title: resolvedTitle, detail: detail);
      st.durationMs = dMs;
      final idx = out.length;
      st.expanded =
          (idx < previous.length && previous[idx].title == resolvedTitle)
              ? previous[idx].expanded
              : false;
      out.add(st);
    }
    final activeLabel = '${prog['activeLabel'] ?? ''}'.trim();
    final activeDetail = '${prog['activeDetail'] ?? ''}'.trim();
    if (activeLabel.isNotEmpty) {
      final active = FarmFinderLiveStep(
        title: activeLabel,
        detail: activeDetail.isEmpty ? '진행 중…' : activeDetail,
      );
      active.durationMs = (totalElapsedMs - usedMs).clamp(0, 600000);
      final idx = out.length;
      active.expanded =
          (idx < previous.length && previous[idx].title == activeLabel)
              ? previous[idx].expanded
              : true;
      out.add(active);
    }
    return out;
  }

  void _startProgress(FarmFinderQueueItem item, int runToken) {
    _tickTimer?.cancel();
    _pollTimer?.cancel();
    _polling = false;
    _useServerProgress = false;
    final count = item.searchCount;
    _thresholds = const [0];
    if (item.type == FarmFinderJobType.discover) {
      final region = '${item.params['region'] ?? ''}'.trim();
      final crop = '${item.params['cropItem'] ?? ''}'.trim();
      _liveSteps = [
        FarmFinderLiveStep(
          title: '서버 검색 준비 중',
          detail: '$region · $crop · 최대 $count회 검색 요청 중',
        ),
      ];
    } else {
      _liveSteps = [
        FarmFinderLiveStep(
          title: '서버 추적 준비 중',
          detail: '${item.title} · 최대 $count회 검색 요청 중',
        ),
      ];
    }
    _liveSteps[0].expanded = true;
    _activeStep = 0;
    _elapsedMs = 0;
    _stepStartMs = 0;
    _startedAt = DateTime.now();
    _tickTimer = Timer.periodic(tickInterval, (_) => _syncElapsed());
    _pollTimer = Timer.periodic(
      pollInterval,
      (_) => unawaited(_pollServerProgress(item, runToken)),
    );
  }

  void _stopProgress() {
    _tickTimer?.cancel();
    _tickTimer = null;
    _pollTimer?.cancel();
    _pollTimer = null;
    _watchdogTimer?.cancel();
    _watchdogTimer = null;
    _polling = false;
    _startedAt = null;
    _lastKeepAliveKey = '';
    _lastServerProgressSig = '';
  }

  void _syncElapsed() {
    if (_disposed || _startedAt == null || _liveSteps.isEmpty) return;
    if (runningItem == null) return;
    final prevTotal = formatFarmFinderDuration(_elapsedMs);
    final prevStep =
        formatFarmFinderDuration(_liveSteps[_activeStep].durationMs);
    final prevActive = _activeStep;
    _elapsedMs =
        DateTime.now().difference(_startedAt!).inMilliseconds.clamp(0, 600000);
    if (_useServerProgress) {
      var doneMs = 0;
      for (var i = 0; i < _activeStep; i++) {
        doneMs += _liveSteps[i].durationMs;
      }
      _liveSteps[_activeStep].durationMs =
          (_elapsedMs - doneMs).clamp(0, 600000);
      if (formatFarmFinderDuration(_elapsedMs) != prevTotal ||
          formatFarmFinderDuration(_liveSteps[_activeStep].durationMs) !=
              prevStep) {
        _bumpElapsedTick();
      }
      return;
    }
    var nextActive = _activeStep;
    while (nextActive + 1 < _thresholds.length &&
        _elapsedMs >= _thresholds[nextActive + 1]) {
      _liveSteps[nextActive].durationMs =
          (_thresholds[nextActive + 1] - _stepStartMs).clamp(0, 600000);
      _liveSteps[nextActive].expanded = false;
      nextActive++;
      _stepStartMs = _thresholds[nextActive];
      _liveSteps[nextActive].expanded = true;
    }
    _activeStep = nextActive;
    _liveSteps[_activeStep].durationMs =
        (_elapsedMs - _stepStartMs).clamp(0, 600000);
    if (nextActive != prevActive) {
      _bumpElapsedTick();
      _safeNotify();
    } else if (formatFarmFinderDuration(_elapsedMs) != prevTotal ||
        formatFarmFinderDuration(_liveSteps[_activeStep].durationMs) !=
            prevStep) {
      _bumpElapsedTick();
    }
  }

  void _applyServerProgress(FarmFinderQueueItem item, Map<String, dynamic> prog) {
    final steps = _buildServerSteps(prog, _elapsedMs, previous: _liveSteps);
    if (steps.isEmpty) return;
    final activeLabel = '${prog['activeLabel'] ?? ''}'.trim();
    final sig =
        '${steps.length}|${steps.last.title}|${steps.last.detail}|$activeLabel';
    final wasServer = _useServerProgress;
    _useServerProgress = true;
    _liveSteps = steps;
    _activeStep = steps.length - 1;
    if (activeLabel.isNotEmpty) {
      final kaTitle = _keepAliveTitle(item);
      final kaBody = _keepAliveBody(item, stepLabel: activeLabel);
      final kaKey = '$kaTitle|$kaBody';
      if (kaKey != _lastKeepAliveKey) {
        _lastKeepAliveKey = kaKey;
        unawaited(_keepAlive.update(title: kaTitle, body: kaBody));
      }
    }
    if (!wasServer || sig != _lastServerProgressSig) {
      _lastServerProgressSig = sig;
      _bumpElapsedTick();
      _safeNotify();
    }
  }

  Future<void> _pollServerProgress(
    FarmFinderQueueItem item,
    int runToken,
  ) async {
    if (_disposed ||
        runToken != _activeRunToken ||
        _polling ||
        item.status != FarmFinderJobStatus.running) {
      return;
    }
    final jobId = '${item.params['jobId'] ?? item.id}'.trim();
    if (jobId.isEmpty) return;
    _polling = true;
    try {
      final prog = await client.call(
        'farmfinder.progress',
        params: {'jobId': jobId},
      );
      if (_disposed ||
          runToken != _activeRunToken ||
          item.status != FarmFinderJobStatus.running) {
        return;
      }
      final status = '${prog['status'] ?? ''}';
      if (status != 'running' && status != 'done') return;
      _applyServerProgress(item, prog);
    } catch (_) {
      // 폴링 실패 시 기존 추정 타이머 표시를 유지
    } finally {
      _polling = false;
    }
  }

  Future<Map<String, dynamic>> _callWithResumeRetry(
    FarmFinderQueueItem item,
    int runToken,
  ) async {
    _pausedWhileBusy = _inBackground;
    final action = item.type == FarmFinderJobType.discover
        ? 'farmfinder.discover'
        : 'farmfinder.trace';
    try {
      return await client.call(action, params: item.params);
    } on PlatformAuthFailure catch (e) {
      if (_disposed) throw const _JobDisposedSignal();
      if (runToken != _activeRunToken) throw const _JobSkippedSignal();
      if (e.code == 'CONNECTION_FAILED') {
        final jobId = '${item.params['jobId'] ?? ''}'.trim();
        if (jobId.isNotEmpty) {
          Map<String, dynamic>? partial;
          var consecutiveErrors = 0;
          for (var attempt = 0; attempt < maxRecoveryPolls; attempt++) {
            if (_inBackground) {
              // 백그라운드에서 네트워크가 일시 차단된 경우 앱 복귀까지 안전하게 대기
              await _waitForResumeOrTimeout(const Duration(seconds: 15));
              if (_disposed) throw const _JobDisposedSignal();
              if (runToken != _activeRunToken) throw const _JobSkippedSignal();
            }
            try {
              final prog = await client.call(
                'farmfinder.progress',
                params: {'jobId': jobId, 'includeResult': true},
              );
              consecutiveErrors = 0;
              if (_disposed) throw const _JobDisposedSignal();
              if (runToken != _activeRunToken) throw const _JobSkippedSignal();
              final status = '${prog['status'] ?? ''}';
              if (status == 'running' || status == 'done') {
                _applyServerProgress(item, prog);
              }
              if (prog['finalResult'] is Map) {
                return Map<String, dynamic>.from(prog['finalResult'] as Map);
              }
              if (prog['partialResult'] is Map) {
                partial =
                    Map<String, dynamic>.from(prog['partialResult'] as Map);
              }
              if (status == 'done') {
                // 서버 완료됐으나 finalResult가 캐시 제한으로 생략된 경우 캐시 조회 1회 시도
                try {
                  final cachedParams = Map<String, dynamic>.from(item.params)
                    ..['forceRefresh'] = false;
                  return await client.call(action, params: cachedParams);
                } catch (_) {
                  if (partial != null) return partial;
                  break;
                }
              }
              if (status == 'running') {
                if (recoveryPollInterval > Duration.zero) {
                  await Future<void>.delayed(recoveryPollInterval);
                }
                if (_disposed) throw const _JobDisposedSignal();
                if (runToken != _activeRunToken) {
                  throw const _JobSkippedSignal();
                }
                continue;
              }
              // status == pending/unknown -> 서버가 아직 못 받았거나 만료됨
              break;
            } on _JobSkippedSignal {
              rethrow;
            } on _JobDisposedSignal {
              rethrow;
            } on PlatformAuthFailure catch (pe) {
              if (_authErrorCodes.contains(pe.code)) rethrow;
              consecutiveErrors++;
              if (!_inBackground && consecutiveErrors >= 3) break;
              if (recoveryPollInterval > Duration.zero) {
                await Future<void>.delayed(recoveryPollInterval);
              }
              if (_disposed) throw const _JobDisposedSignal();
              if (runToken != _activeRunToken) throw const _JobSkippedSignal();
            } catch (_) {
              consecutiveErrors++;
              if (!_inBackground && consecutiveErrors >= 3) break;
              if (recoveryPollInterval > Duration.zero) {
                await Future<void>.delayed(recoveryPollInterval);
              }
              if (_disposed) throw const _JobDisposedSignal();
              if (runToken != _activeRunToken) throw const _JobSkippedSignal();
            }
          }
          if (partial != null) return partial;
        }
        if (_pausedWhileBusy) {
          if (_inBackground) {
            await _waitForResumeOrTimeout(const Duration(seconds: 30));
          }
          _pausedWhileBusy = false;
          await Future<void>.delayed(const Duration(milliseconds: 400));
          if (_disposed) throw const _JobDisposedSignal();
          if (runToken != _activeRunToken) throw const _JobSkippedSignal();
          // 백그라운드 전환 중 소켓이 끊겨도 서버에서 이미 완료·캐시된 결과를 안전하게 회수
          final retryParams = Map<String, dynamic>.from(item.params)
            ..['forceRefresh'] = false;
          return await client.call(action, params: retryParams);
        }
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>> _runItemCancellable(
    FarmFinderQueueItem item,
    int runToken,
  ) {
    final completer = Completer<Map<String, dynamic>>();
    _activeDoneCompleter = completer;
    _watchdogTimer?.cancel();
    _watchdogTimer = null;
    if (jobTimeout > Duration.zero) {
      _watchdogTimer = Timer(jobTimeout, () {
        unawaited(_handleJobTimeout(item, runToken, completer));
      });
    }
    _callWithResumeRetry(item, runToken).then(
      (res) {
        _watchdogTimer?.cancel();
        _watchdogTimer = null;
        if (!completer.isCompleted) completer.complete(res);
      },
      onError: (Object error, StackTrace st) {
        _watchdogTimer?.cancel();
        _watchdogTimer = null;
        if (!completer.isCompleted) completer.completeError(error, st);
      },
    );
    return completer.future;
  }

  Future<void> _handleJobTimeout(
    FarmFinderQueueItem item,
    int runToken,
    Completer<Map<String, dynamic>> completer,
  ) async {
    _watchdogTimer = null;
    if (_disposed || runToken != _activeRunToken || completer.isCompleted) {
      return;
    }
    final jobId = '${item.params['jobId'] ?? item.id}'.trim();
    if (jobId.isNotEmpty && client.token != null) {
      try {
        final call = client.call(
          'farmfinder.progress',
          params: {'jobId': jobId, 'includeResult': true, 'cancel': true},
        );
        final prog = jobTimeout >= const Duration(seconds: 10)
            ? await call.timeout(const Duration(seconds: 6))
            : await call;
        if (_disposed || runToken != _activeRunToken || completer.isCompleted) {
          return;
        }
        if (prog['finalResult'] is Map) {
          completer.complete(Map<String, dynamic>.from(prog['finalResult'] as Map));
          return;
        }
        if (prog['partialResult'] is Map) {
          final recovered = Map<String, dynamic>.from(prog['partialResult'] as Map);
          recovered['partialSearch'] = true;
          final existingNotice = '${recovered['notice'] ?? ''}'.trim();
          if (existingNotice.isEmpty) {
            recovered['notice'] = '서버 응답 시간이 초과되어 지금까지 수집된 자료만 표시했습니다.';
          }
          completer.complete(recovered);
          return;
        }
      } catch (_) {
        // Fall through to timeout error below.
      }
    }
    if (_disposed || runToken != _activeRunToken || completer.isCompleted) {
      return;
    }
    completer.completeError(
      PlatformAuthFailure(
        'CONNECTION_FAILED',
        '서버 응답 시간이 초과되었습니다(${jobTimeout.inSeconds}초). 잠시 후 다시 시도해 주세요.',
      ),
    );
  }

  Future<void> _drainQueue() async {
    if (_draining || _disposed) return;
    _draining = true;
    var keepAliveStarted = false;
    try {
      while (!_disposed) {
        final next = _nextQueuedItem();
        if (next == null) break;

        if (_cooldownPending) {
          final waitDuration = _lastWasSkipped ? skipCooldown : cooldown;
          _lastWasSkipped = false;
          _cooldownPending = false;
          if (waitDuration > Duration.zero) {
            await Future<void>.delayed(waitDuration);
            if (_disposed) break;
          }
          continue;
        }

        final runToken = ++_activeRunToken;
        next.status = FarmFinderJobStatus.running;
        next.startedAt = DateTime.now();
        next.finishedAt = null;
        next.elapsedMs = 0;
        next.errorMessage = '';
        next.result = null;
        _startProgress(next, runToken);
        if (!keepAliveStarted) {
          keepAliveStarted = true;
          unawaited(
            _keepAlive.start(
              title: _keepAliveTitle(next),
              body: _keepAliveBody(next),
            ),
          );
        } else {
          unawaited(
            _keepAlive.update(
              title: _keepAliveTitle(next),
              body: _keepAliveBody(next),
            ),
          );
        }
        _safeNotify();
        _schedulePersist();

        var skipNextCooldown = false;
        try {
          final res = await _runItemCancellable(next, runToken);
          if (_disposed) break;
          if (runToken != _activeRunToken) continue;
          _stopProgress();
          next.status = FarmFinderJobStatus.done;
          next.finishedAt = DateTime.now();
          next.elapsedMs = _elapsedMs;
          next.result = res;
          next.errorMessage = '';
          skipNextCooldown = res['fromCache'] == true;
          final wasFollowed = _followJobId == next.id;
          _safeNotify();
          _schedulePersist();
          _scheduleRemoteUpsert([next]);
          onItemCompleted?.call(next, wasFollowed);
        } on _JobSkippedSignal {
          // skipCurrent() 이미 상태/사유/_lastWasSkipped 갱신 완료
        } on _JobDisposedSignal {
          break;
        } catch (e) {
          if (_disposed) break;
          if (runToken != _activeRunToken) continue;
          _stopProgress();
          next.status = FarmFinderJobStatus.error;
          next.finishedAt = DateTime.now();
          next.elapsedMs = _elapsedMs;
          next.errorMessage =
              e is PlatformAuthFailure ? e.message : '요청을 처리하지 못했습니다.';
          _safeNotify();
          _schedulePersist();
          _scheduleRemoteUpsert([next]);
          onItemFailed?.call(next, e);
          if (e is PlatformAuthFailure && _authErrorCodes.contains(e.code)) {
            await onAuthError(e);
            break;
          }
        } finally {
          _activeDoneCompleter = null;
        }

        if (_hasQueuedItems() && !skipNextCooldown) {
          _cooldownPending = true;
        }
      }
    } finally {
      _stopProgress();
      if (keepAliveStarted) {
        unawaited(_keepAlive.stop());
      }
      _draining = false;
      _cooldownPending = false;
      _lastWasSkipped = false;
      _safeNotify();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _activeRunToken++;
    _stopProgress();
    _wakeResumeWaiter();
    unawaited(_keepAlive.stop());
    final completer = _activeDoneCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.completeError(const _JobDisposedSignal());
    }
    _activeDoneCompleter = null;
    elapsedTick.dispose();
    super.dispose();
  }
}

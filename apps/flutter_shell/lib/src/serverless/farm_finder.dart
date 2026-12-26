import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../ui/hangyeol_theme.dart';
import 'client.dart';
import 'farm_finder_history_store.dart';
import 'farm_finder_production_map.dart';
import 'farm_finder_queue.dart';

class FarmFinderPage extends StatefulWidget {
  const FarmFinderPage({
    super.key,
    required this.client,
    required this.onAuthError,
    required this.canWrite,
    required this.canManage,
    this.queueCooldown = const Duration(milliseconds: 1200),
    this.queueSkipCooldown = const Duration(milliseconds: 2500),
    this.historyStore,
    this.configRefreshToken = 0,
  });

  final AppsScriptPlatformClient client;
  final Future<void> Function(Object) onAuthError;
  final bool canWrite;
  final bool canManage;
  final Duration queueCooldown;
  final Duration queueSkipCooldown;
  final FarmFinderHistoryStore? historyStore;
  final int configRefreshToken;

  @override
  State<FarmFinderPage> createState() => _FarmFinderPageState();
}

class _TraceCandidateDraft {
  _TraceCandidateDraft(Map<String, dynamic> raw)
      : originalRoad = (raw['roadAddress'] as String?) ?? '',
        originalJibun = (raw['jibunAddress'] as String?) ?? '',
        originalPhone = (raw['phone'] as String?) ?? '',
        cropGroupName = (raw['cropGroupName'] as String?) ?? '',
        farmName = (raw['farmName'] as String?) ?? '',
        representative = (raw['representative'] as String?) ?? '',
        cropItem = (raw['cropItem'] as String?) ?? '',
        roadCtrl = TextEditingController(text: (raw['roadAddress'] as String?) ?? ''),
        jibunCtrl = TextEditingController(text: (raw['jibunAddress'] as String?) ?? ''),
        postalCtrl = TextEditingController(text: (raw['postalCode'] as String?) ?? ''),
        phoneCtrl = TextEditingController(text: (raw['phone'] as String?) ?? ''),
        memoCtrl = TextEditingController(),
        status = (raw['verificationStatus'] as String?) ?? '미확인',
        confidenceScore = (raw['confidenceScore'] as num?)?.toInt() ?? 0,
        confidenceReasons = List<String>.from(
          (raw['confidenceReasons'] as List? ?? [])
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty),
        ),
        reasoningSummary = (raw['reasoningSummary'] as String?) ?? '',
        sourceUrls = List<String>.from((raw['sourceUrls'] as List? ?? []).map((e) => e.toString())),
        sourceLabels = List<String>.from(
          (raw['sourceLabels'] as List? ?? [])
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty),
        );

  final String originalRoad;
  final String originalJibun;
  final String originalPhone;
  final String cropGroupName;
  final String farmName;
  final String representative;
  final String cropItem;
  final TextEditingController roadCtrl;
  final TextEditingController jibunCtrl;
  final TextEditingController postalCtrl;
  final TextEditingController phoneCtrl;
  final TextEditingController memoCtrl;
  String status;
  int confidenceScore;
  final List<String> confidenceReasons;
  String reasoningSummary;
  final List<String> sourceUrls;
  final List<String> sourceLabels;
  bool saving = false;
  bool verifying = false;
  bool saved = false;

  void dispose() {
    roadCtrl.dispose();
    jibunCtrl.dispose();
    postalCtrl.dispose();
    phoneCtrl.dispose();
    memoCtrl.dispose();
  }
}

class _FeedbackDraft {
  int score = 0;
  final correctAddress = TextEditingController();
  final evidenceUrl = TextEditingController();
  String errorType = '';
  final TextEditingController keywordsCtrl = TextEditingController();
  final TextEditingController memoCtrl = TextEditingController();
  bool submitting = false;
  int? submittedScore;
  bool expanded = false;

  void dispose() {
    correctAddress.dispose();
    evidenceUrl.dispose();
    keywordsCtrl.dispose();
    memoCtrl.dispose();
  }
}

class _FarmFinderPageState extends State<FarmFinderPage> with WidgetsBindingObserver {
  // Stage 1 controls
  final _regionCtrl = TextEditingController();
  final _cropCtrl = TextEditingController();
  final _hintCtrl = TextEditingController();
  final _discExcludeCtrl = TextEditingController();
  int _discSearchCount = 4;
  String _discTarget = 'all';
  bool _discForceRefresh = false;
  Map<String, dynamic>? _discResult;
  String _leaderFilter = '전체';
  final Map<int, TextEditingController> _leaderMemoCtrls = {};
  final Set<int> _savingLeaders = {};
  final Set<int> _savedLeaders = {};

  // Stage 2 controls
  final _traceGroupCtrl = TextEditingController();
  final _traceFarmCtrl = TextEditingController();
  final _traceRepCtrl = TextEditingController();
  final _traceRegionCtrl = TextEditingController();
  final _traceCropCtrl = TextEditingController();
  final _traceCluesCtrl = TextEditingController();
  final _traceUrlCtrl = TextEditingController();
  final _traceExcludeCtrl = TextEditingController();
  int _traceSearchCount = 4;
  bool _traceForceRefresh = false;
  bool _traceAgentLoop = false;
  bool _traceAgentManualOverride = false;
  Map<String, dynamic>? _traceResult;
  final List<_TraceCandidateDraft> _traceDrafts = [];

  int _stage = 0; // 0: Stage 1 Discovery, 1: Stage 2 Trace
  final _scrollCtrl = ScrollController();
  final _resultScrollCtrl = ScrollController();
  final _queueScrollCtrl = ScrollController();
  final _discInputKey = GlobalKey();
  final _traceInputKey = GlobalKey();
  Map<String, dynamic>? _config;
  String _error = '';

  late final FarmFinderQueueController _queue;
  bool _queueExpanded = true;
  String? _selectedDiscJobId;
  String? _selectedTraceJobId;
  final Map<String, _FeedbackDraft> _feedbackDrafts = {};

  static const _feedbackErrorTypes = [
    '직원 정답 확인',
    '오답 확정',
    '판단 어려움',
    '주소오탐',
    '전화오탐',
    '공공기관',
    '타농가·동명이인',
    '사무실주소',
    '미발견',
    '키워드부족',
  ];

  _FeedbackDraft _feedbackFor(String traceId) =>
      _feedbackDrafts.putIfAbsent(traceId, () => _FeedbackDraft());

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _queue = FarmFinderQueueController(
      client: widget.client,
      onAuthError: widget.onAuthError,
      onItemCompleted: _onQueueItemCompleted,
      onItemFailed: _onQueueItemFailed,
      onItemCancelled: _onQueueItemCancelled,
      cooldown: widget.queueCooldown,
      skipCooldown: widget.queueSkipCooldown,
      historyStore: widget.historyStore ??
          FileFarmFinderHistoryStore(storageKey: widget.client.storageKey),
    )..addListener(_onQueueChanged);
    _loadConfig();
    unawaited(_restoreSavedHistory());
  }

  void _onQueueChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.inactive) {
      _queue.onAppPaused();
    } else if (state == AppLifecycleState.resumed) {
      _queue.onAppResumed();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _queue.removeListener(_onQueueChanged);
    _queue.dispose();
    _regionCtrl.dispose();
    _cropCtrl.dispose();
    _hintCtrl.dispose();
    _discExcludeCtrl.dispose();
    _traceGroupCtrl.dispose();
    _traceFarmCtrl.dispose();
    _traceRepCtrl.dispose();
    _traceRegionCtrl.dispose();
    _traceCropCtrl.dispose();
    _traceCluesCtrl.dispose();
    _traceUrlCtrl.dispose();
    _traceExcludeCtrl.dispose();
    _scrollCtrl.dispose();
    _resultScrollCtrl.dispose();
    _queueScrollCtrl.dispose();
    for (final c in _leaderMemoCtrls.values) {
      c.dispose();
    }
    for (final d in _traceDrafts) {
      d.dispose();
    }
    for (final fb in _feedbackDrafts.values) {
      fb.dispose();
    }
    super.dispose();
  }

  String _formatDuration(int ms) => formatFarmFinderDuration(ms);


  void _clearLeaderMemos() {
    for (final c in _leaderMemoCtrls.values) {
      c.dispose();
    }
    _leaderMemoCtrls.clear();
    _savingLeaders.clear();
    _savedLeaders.clear();
  }

  void _clearTraceDrafts() {
    for (final d in _traceDrafts) {
      d.dispose();
    }
    _traceDrafts.clear();
  }

  Future<void> _fail(Object error) async {
    if (error is PlatformAuthFailure &&
        const {'AUTH_REQUIRED', 'SESSION_EXPIRED', 'ACCESS_DENIED', 'IDENTITY_CHANGED'}.contains(error.code)) {
      await widget.onAuthError(error);
    }
    if (mounted) {
      setState(() => _error = error is PlatformAuthFailure ? error.message : '요청을 처리하지 못했습니다.');
    }
  }

  @override
  void didUpdateWidget(covariant FarmFinderPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.configRefreshToken != widget.configRefreshToken) {
      _loadConfig(syncAgentFromSettings: true);
    }
  }

  Future<void> _loadConfig({bool syncAgentFromSettings = false}) async {
    try {
      final cfg = await widget.client.call('farmfinder.config');
      if (mounted) {
        setState(() {
          _config = cfg;
          if (syncAgentFromSettings || !_traceAgentManualOverride) {
            _traceAgentLoop = (cfg['traceAgentMode'] as String?) == 'agent';
            if (syncAgentFromSettings) {
              _traceAgentManualOverride = false;
            }
          }
        });
      }
    } catch (e) {
      await _fail(e);
    }
  }

  void _applyDiscoverResult(FarmFinderQueueItem item) {
    final res = item.result;
    if (res == null || !mounted) return;
    _clearLeaderMemos();
    setState(() {
      _discResult = res;
      _selectedDiscJobId = item.id;
      _leaderFilter = '전체';
      _error = '';
    });
  }

  void _applyTraceResult(FarmFinderQueueItem item) {
    final res = item.result;
    if (res == null || !mounted) return;
    _clearTraceDrafts();
    final list = res['candidates'] as List? ?? [];
    for (final raw in list) {
      _traceDrafts.add(_TraceCandidateDraft(Map<String, dynamic>.from(raw as Map)));
    }
    setState(() {
      _traceResult = res;
      _selectedTraceJobId = item.id;
      _error = '';
    });
  }

  void _populateInputsFromQueueItem(FarmFinderQueueItem item) {
    final p = item.params;
    if (item.type == FarmFinderJobType.discover) {
      _regionCtrl.text = '${p['region'] ?? ''}'.trim();
      _cropCtrl.text = '${p['cropItem'] ?? ''}'.trim();
      _hintCtrl.text = '${p['focusHint'] ?? ''}'.trim();
      _discExcludeCtrl.text = '${p['excludeKeywords'] ?? ''}'.trim();
      final sc = (p['searchCount'] as num?)?.toInt();
      if (sc != null && const [4, 6, 8].contains(sc)) {
        _discSearchCount = sc;
      }
      final dt = '${p['discoverTarget'] ?? ''}'.trim();
      _discTarget = (dt == 'group' || dt == 'farm') ? dt : 'all';
      _discForceRefresh = p['forceRefresh'] == true;
    } else {
      _traceGroupCtrl.text = '${p['cropGroupName'] ?? ''}'.trim();
      _traceFarmCtrl.text = '${p['farmName'] ?? ''}'.trim();
      _traceRepCtrl.text = '${p['representative'] ?? ''}'.trim();
      _traceRegionCtrl.text = '${p['region'] ?? ''}'.trim();
      _traceCropCtrl.text = '${p['cropItem'] ?? ''}'.trim();
      _traceCluesCtrl.text = '${p['extraClues'] ?? ''}'.trim();
      _traceUrlCtrl.text = '${p['sourceUrl'] ?? ''}'.trim();
      _traceExcludeCtrl.text = '${p['excludeKeywords'] ?? ''}'.trim();
      final sc = (p['searchCount'] as num?)?.toInt();
      if (sc != null && const [4, 6, 8].contains(sc)) {
        _traceSearchCount = sc;
      }
      _traceForceRefresh = p['forceRefresh'] == true;
      final am = '${p['agentMode'] ?? ''}'.trim();
      if (am == 'agent' || am == 'rule') {
        _traceAgentLoop = am == 'agent';
        _traceAgentManualOverride = true;
      }
    }
  }

  void _scrollToInputForm({bool unfocus = true}) {
    if (unfocus) {
      FocusManager.instance.primaryFocus?.unfocus();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = (_stage == 0 ? _discInputKey : _traceInputKey).currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          alignment: 0.0,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      } else if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          0,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _transferMapRegionToStage1(String region, String cropItem) {
    if (!mounted) return;
    setState(() {
      _regionCtrl.text = region.trim();
      if (cropItem.trim().isNotEmpty) {
        _cropCtrl.text = cropItem.trim();
      }
      _stage = 0;
      _error = '';
    });
    _scrollToInputForm();
  }

  void _selectQueueItem(FarmFinderQueueItem item) {
    if (!mounted) return;
    setState(() {
      _stage = item.type == FarmFinderJobType.discover ? 0 : 1;
      _populateInputsFromQueueItem(item);
      _error = '';
    });
    if ((item.status == FarmFinderJobStatus.done ||
            item.status == FarmFinderJobStatus.cancelled) &&
        item.result != null) {
      if (item.type == FarmFinderJobType.discover) {
        _applyDiscoverResult(item);
      } else {
        _applyTraceResult(item);
      }
    }
    _scrollToInputForm();
  }

  void _openQueueItemResult(FarmFinderQueueItem item) {
    if (item.result == null || !mounted) return;
    _selectQueueItem(item);
  }

  void _onQueueItemCancelled(FarmFinderQueueItem item) {
    if (!mounted || item.result == null) return;
    if (item.type == FarmFinderJobType.discover) {
      _applyDiscoverResult(item);
    } else {
      _applyTraceResult(item);
    }
  }

  void _onQueueItemCompleted(FarmFinderQueueItem item, bool wasFollowed) {
    if (!mounted || item.result == null) return;
    if (item.type == FarmFinderJobType.discover) {
      if (wasFollowed || _discResult == null) {
        _applyDiscoverResult(item);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('완료: ${item.title}'),
            action: SnackBarAction(
              label: '보기',
              onPressed: () => _openQueueItemResult(item),
            ),
          ),
        );
      }
    } else {
      if (wasFollowed || _traceResult == null) {
        _applyTraceResult(item);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('완료: ${item.title}'),
            action: SnackBarAction(
              label: '보기',
              onPressed: () => _openQueueItemResult(item),
            ),
          ),
        );
      }
    }
  }

  ({FarmFinderQueueItem? disc, FarmFinderQueueItem? trace}) _latestCompletedHistoryItems() {
    FarmFinderQueueItem? latestDisc;
    FarmFinderQueueItem? latestTrace;
    for (final it in _queue.items.reversed) {
      if (it.status == FarmFinderJobStatus.done && it.result != null) {
        if (it.type == FarmFinderJobType.discover && latestDisc == null) {
          latestDisc = it;
        } else if (it.type == FarmFinderJobType.trace && latestTrace == null) {
          latestTrace = it;
        }
        if (latestDisc != null && latestTrace != null) break;
      }
    }
    return (disc: latestDisc, trace: latestTrace);
  }

  void _applyLatestRestoredResults() {
    if (!mounted) return;
    final latest = _latestCompletedHistoryItems();
    if (_discResult == null && latest.disc != null) {
      _applyDiscoverResult(latest.disc!);
    }
    if (_traceResult == null && latest.trace != null) {
      _applyTraceResult(latest.trace!);
    }
  }

  Future<void> _restoreSavedHistory() async {
    await _queue.restoreHistory(awaitRemoteSync: false);
    _applyLatestRestoredResults();
    if (!mounted || !_queue.enableRemoteSync || widget.client.token == null) return;
    final initialDiscId = _selectedDiscJobId;
    final initialTraceId = _selectedTraceJobId;
    unawaited(
      _queue.syncFromRemote(force: true).then((_) {
        if (!mounted || _queue.isBusy) return;
        final latest = _latestCompletedHistoryItems();
        if (_selectedDiscJobId == initialDiscId) {
          if (latest.disc != null &&
              (latest.disc!.id != _selectedDiscJobId ||
                  !identical(_discResult, latest.disc!.result))) {
            _applyDiscoverResult(latest.disc!);
          } else if (latest.disc == null && _discResult != null) {
            _clearLeaderMemos();
            setState(() {
              _discResult = null;
              _selectedDiscJobId = null;
            });
          }
        }
        if (_selectedTraceJobId == initialTraceId) {
          if (latest.trace != null &&
              (latest.trace!.id != _selectedTraceJobId ||
                  !identical(_traceResult, latest.trace!.result))) {
            _applyTraceResult(latest.trace!);
          } else if (latest.trace == null && _traceResult != null) {
            _clearTraceDrafts();
            setState(() {
              _traceResult = null;
              _selectedTraceJobId = null;
            });
          }
        }
      }),
    );
  }

  FarmFinderQueueItem? _findQueueItemById(String? id) {
    if (id == null || id.isEmpty) return null;
    for (final it in _queue.items) {
      if (it.id == id) return it;
    }
    return null;
  }

  Future<void> _retryAnalyzeItem(FarmFinderQueueItem item) async {
    if (!widget.canWrite ||
        !item.canRetryAnalysis ||
        _queue.isRetryingAnalysis(item.id)) {
      return;
    }
    setState(() => _error = '');
    final ok = await _queue.retryAnalyzeItem(item.id);
    if (!mounted) return;
    if (ok && item.result != null) {
      if (item.type == FarmFinderJobType.discover) {
        _applyDiscoverResult(item);
      } else {
        _applyTraceResult(item);
      }
      final stillPending = item.isPendingAnalysis;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            stillPending
                ? 'AI가 여전히 한도 제한 중입니다. 수집 결과는 계속 보존됩니다.'
                : '웹 검색 없이 AI 분석을 완료했습니다.',
          ),
        ),
      );
    }
  }

  void _onQueueItemFailed(FarmFinderQueueItem item, Object error) {
    if (!mounted) return;
    final msg = item.errorMessage.isNotEmpty
        ? item.errorMessage
        : (error is PlatformAuthFailure ? error.message : '요청을 처리하지 못했습니다.');
    setState(() {
      if (item.result != null) {
        if (item.type == FarmFinderJobType.discover &&
            item.id == _selectedDiscJobId) {
          _discResult = item.result;
        } else if (item.type == FarmFinderJobType.trace &&
            item.id == _selectedTraceJobId) {
          _traceResult = item.result;
        }
      }
      if (item.id == _queue.followJobId ||
          !_queue.isBusy ||
          item.isPendingAnalysis) {
        _error = msg;
      }
    });
  }

  void _skipCurrentJob() {
    final running = _queue.runningItem;
    if (running == null) return;
    final label = running.type == FarmFinderJobType.discover
        ? '대표 조직 탐색'
        : '주소·연락처 추적';
    if (!_queue.skipCurrent()) return;
    setState(() => _error = '');
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$label(${running.title})을 중단했습니다.')),
    );
  }

  String _discoverTargetLabel(String target) {
    switch (target) {
      case 'group':
        return '작목반·단체';
      case 'farm':
        return '개별 농가';
      default:
        return '전체';
    }
  }

  void _enqueueDiscover() {
    if (!widget.canWrite) return;
    final region = _regionCtrl.text.trim();
    final crop = _cropCtrl.text.trim();
    if (region.isEmpty || crop.isEmpty) {
      setState(() => _error = '지역과 품목을 모두 입력해 주세요.');
      return;
    }
    final wasBusy = _queue.isBusy;
    final title = _discTarget == 'all'
        ? '$region · $crop'
        : '$region · $crop (${_discoverTargetLabel(_discTarget)})';
    setState(() => _error = '');
    _queue.enqueue(
      type: FarmFinderJobType.discover,
      title: title,
      params: {
        'region': region,
        'cropItem': crop,
        'focusHint': _hintCtrl.text.trim(),
        'excludeKeywords': _discExcludeCtrl.text.trim(),
        'discoverTarget': _discTarget,
        'searchCount': _discSearchCount,
        'mode': _discSearchCount >= 6 ? 'deep' : 'eco',
        'forceRefresh': _discForceRefresh,
      },
    );
    if (wasBusy && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('대기열에 추가했습니다: $title (대기 ${_queue.queuedCount}건)'),
        ),
      );
    }
    _scrollToInputForm();
  }

  void _enqueueTrace() {
    if (!widget.canWrite) return;
    final grp = _traceGroupCtrl.text.trim();
    final farm = _traceFarmCtrl.text.trim();
    final rep = _traceRepCtrl.text.trim();
    if (grp.isEmpty && farm.isEmpty && rep.isEmpty) {
      setState(() => _error = '작목반명, 농가명, 대표자 중 하나 이상 입력해 주세요.');
      return;
    }
    final wasBusy = _queue.isBusy;
    final title = [farm, grp, rep].where((s) => s.isNotEmpty).join(' · ');
    setState(() => _error = '');
    _queue.enqueue(
      type: FarmFinderJobType.trace,
      title: title,
      params: {
        'cropGroupName': grp,
        'farmName': farm,
        'representative': rep,
        'region': _traceRegionCtrl.text.trim(),
        'cropItem': _traceCropCtrl.text.trim(),
        'extraClues': _traceCluesCtrl.text.trim(),
        'sourceUrl': _traceUrlCtrl.text.trim(),
        'excludeKeywords': _traceExcludeCtrl.text.trim(),
        'searchCount': _traceSearchCount,
        'mode': _traceSearchCount >= 6 ? 'deep' : 'eco',
        'agentMode': _traceAgentLoop ? 'agent' : 'rule',
        'forceRefresh': _traceForceRefresh,
      },
    );
    if (wasBusy && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('대기열에 추가했습니다: $title (대기 ${_queue.queuedCount}건)'),
        ),
      );
    }
    _scrollToInputForm();
  }

  Future<void> _verifyDraftAddress(_TraceCandidateDraft draft) async {
    if (!widget.canWrite || draft.verifying) return;
    final keyword = draft.roadCtrl.text.trim().isNotEmpty ? draft.roadCtrl.text.trim() : draft.jibunCtrl.text.trim();
    if (keyword.isEmpty) {
      setState(() => _error = '검증할 도로명 또는 지번 주소를 입력해 주세요.');
      return;
    }
    setState(() {
      draft.verifying = true;
      _error = '';
    });
    try {
      final res = await widget.client.call('farmfinder.verifyAddress', params: {'keyword': keyword});
      if (!mounted) return;
      final addresses = List<Map<String, dynamic>>.from(
        (res['addresses'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)),
      );
      if (res['ok'] == true && addresses.isNotEmpty) {
        Map<String, dynamic>? chosen = addresses.first;
        if (addresses.length > 1) {
          chosen = await showDialog<Map<String, dynamic>>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('검증된 주소 선택'),
              content: SizedBox(
                width: 420,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final addr in addresses)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            (addr['roadAddress'] as String?)?.isNotEmpty == true
                                ? (addr['roadAddress'] as String)
                                : ((addr['jibunAddress'] as String?) ?? ''),
                            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                          ),
                          subtitle: Text(
                            [
                              if ((addr['buildingName'] as String?)?.isNotEmpty == true) addr['buildingName'],
                              if ((addr['postalCode'] as String?)?.isNotEmpty == true) '우편 ${addr['postalCode']}',
                              if (addr['matchType'] == 'place') '장소명 추정' else '주소 일치',
                            ].join(' · '),
                            style: const TextStyle(fontSize: 12),
                          ),
                          onTap: () => Navigator.of(ctx).pop(addr),
                        ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('취소')),
              ],
            ),
          );
          if (!mounted || chosen == null) return;
        }
        final top = chosen;
        final isPlace = top['matchType'] == 'place';
        setState(() {
          draft.roadCtrl.text = (top['roadAddress'] as String?) ?? draft.roadCtrl.text;
          draft.jibunCtrl.text = (top['jibunAddress'] as String?) ?? draft.jibunCtrl.text;
          draft.postalCtrl.text = (top['postalCode'] as String?) ?? draft.postalCtrl.text;
          draft.status = isPlace ? '추정' : '확정';
          draft.confidenceScore = isPlace ? 75 : 95;
          draft.reasoningSummary = isPlace ? 'VWorld 장소명 수동 확인 (직접 검증 권장)' : '도로명주소 API 수동 검증 일치';
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('주소 확인 완료: ${top['roadAddress'] ?? top['jibunAddress']}')),
        );
      } else {
        setState(() {
          _error = (res['error'] as String?) ?? '일치하는 도로명주소를 찾지 못했습니다.';
        });
      }
    } catch (e) {
      await _fail(e);
    } finally {
      if (mounted) setState(() => draft.verifying = false);
    }
  }

  Future<void> _saveToSheet({
    required Map<String, dynamic> payload,
    required VoidCallback onStart,
    required VoidCallback onDone,
    required VoidCallback onSuccess,
  }) async {
    if (!widget.canWrite) return;
    onStart();
    setState(() => _error = '');
    try {
      final res = await widget.client.call('farmfinder.saveSheet', params: payload);
      if (!mounted) return;
      if (res['ok'] == true) {
        onSuccess();
        final rowNo = res['rowNumber'];
        final dupWarn = res['duplicateWarning'] == true;
        final existRow = res['existingRowNumber'];
        final baseMsg = rowNo != null ? '구글 시트 $rowNo행에 저장했습니다.' : '구글 시트에 저장했습니다.';
        final msg = dupWarn && existRow != null ? '$baseMsg (기존 $existRow행과 유사 항목 있음)' : baseMsg;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      } else {
        setState(() => _error = (res['error'] as String?) ?? '시트 저장에 실패했습니다.');
      }
    } catch (e) {
      await _fail(e);
    } finally {
      if (mounted) onDone();
    }
  }

  String _shortHostLabel(String rawUrl) {
    final uri = Uri.tryParse(rawUrl.trim());
    final host = (uri?.host ?? '').replaceFirst(RegExp(r'^www\.'), '');
    return host.isNotEmpty ? host : '출처 링크';
  }

  Future<void> _submitFeedback({
    required String traceId,
    required String stageLabel,
    required String algoVersion,
    required _FeedbackDraft draft,
    int? candidateIndex,
    String? candidateAddress,
    String? candidatePhone,
    String? candidateSources,
    int? candidateScore,
  }) async {
    if (!widget.canWrite || draft.submitting || draft.score < 1 || draft.score > 5) return;
    final address = draft.correctAddress.text.trim();
    final url = draft.evidenceUrl.text.trim();
    final uri = Uri.tryParse(url);
    if (url.isNotEmpty && (uri == null || !['https', 'http'].contains(uri.scheme) || uri.host.isEmpty)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('웹 주소를 확인하세요.')));
      return;
    }
    if (address.isNotEmpty && draft.errorType == '판단 어려움') {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('정답 주소를 저장하려면 판단 보류를 해제하세요.')));
      return;
    }
    setState(() {
      draft.submitting = true;
      _error = '';
    });
    try {
      final params = <String, dynamic>{
        'traceId': traceId,
        'stage': stageLabel,
        'algoVersion': algoVersion,
        'score': draft.score,
        'errorType': draft.errorType,
        'reviewVersion': 2,
        if (address.isNotEmpty) 'correctAddress': address,
        if (url.isNotEmpty) 'evidenceUrl': url,
        'effectiveKeywords': draft.keywordsCtrl.text.trim(),
        'answerMemo': draft.memoCtrl.text.trim(),
      };
      if (candidateIndex != null) params['candidateIndex'] = candidateIndex;
      if (candidateAddress != null && candidateAddress.trim().isNotEmpty) {
        params['candidateAddress'] = candidateAddress.trim();
      }
      if (candidatePhone != null && candidatePhone.trim().isNotEmpty) {
        params['candidatePhone'] = candidatePhone.trim();
      }
      if (candidateSources != null && candidateSources.trim().isNotEmpty) {
        params['candidateSources'] = candidateSources.trim();
      }
      if (candidateScore != null) params['candidateScore'] = candidateScore;

      final res = await widget.client.call('farmfinder.feedback', params: params);
      if (!mounted) return;
      if (res['ok'] == true) {
        setState(() {
          draft.submittedScore = draft.score;
          draft.expanded = false;
        });
        final prefix = candidateIndex != null ? '후보 #$candidateIndex ' : '';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$prefix채점(${draft.score}점)을 시트(채점이력·추적로그)에 기록했습니다.')),
        );
      } else {
        setState(() => _error = (res['error'] as String?) ?? '채점 저장에 실패했습니다.');
      }
    } catch (e) {
      await _fail(e);
    } finally {
      if (mounted) setState(() => draft.submitting = false);
    }
  }

  Widget _answerFields(_FeedbackDraft draft, {String original = ''}) {
    return Material(
      type: MaterialType.transparency,
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: const Text('정답 주소 및 출처 입력', style: TextStyle(fontSize: 13)),
        children: [
          if (original.isNotEmpty) Text('채점 대상 원본 · $original'),
          TextField(
            controller: draft.correctAddress,
            maxLength: 160,
            decoration: const InputDecoration(labelText: '직접 확인한 정답 주소 (선택)'),
          ),
          TextField(
            controller: draft.evidenceUrl,
            keyboardType: TextInputType.url,
            maxLength: 500,
            decoration: const InputDecoration(labelText: '확인한 출처 URL (선택)'),
          ),
        ],
      ),
    );
  }

  String _resolveFeedbackTraceId(Map<String, dynamic> res, String stageLabel) {
    final direct = (res['traceId'] as String?)?.trim() ?? '';
    final retryId = (res['retryJobId'] as String?)?.trim() ?? '';
    final selectedId = stageLabel == '1단계' ? _selectedDiscJobId : _selectedTraceJobId;
    final String candidate;
    if (direct.isNotEmpty) {
      candidate = direct;
    } else if (retryId.isNotEmpty) {
      candidate = retryId;
    } else if (selectedId != null && selectedId.trim().isNotEmpty) {
      candidate = selectedId.trim();
    } else {
      final prefix = stageLabel == '1단계' ? 'FF1' : 'FF2';
      final summary = '${res['inputSummary'] ?? res['region'] ?? 'partial'}'.trim();
      candidate = '$prefix-local-${summary.hashCode.abs()}';
    }
    return candidate.length > 64 ? candidate.substring(0, 64) : candidate;
  }

  Widget _buildCandidateFeedbackSection({
    required Map<String, dynamic> res,
    required int index,
    required _TraceCandidateDraft cand,
  }) {
    if (!widget.canWrite) return const SizedBox.shrink();
    final traceId = _resolveFeedbackTraceId(res, '2단계');
    final algoVersion = (res['algoVersion'] as String?)?.trim() ?? '';
    final fb = _feedbackFor('$traceId#cand-$index');
    final addr = cand.originalRoad.trim().isEmpty ? cand.originalJibun : cand.originalRoad;
    final srcParts = <String>[
      ...cand.sourceLabels,
      ...cand.sourceUrls.map(_shortHostLabel),
    ];
    final seenSrc = <String>{};
    final uniqueSrc = srcParts.where((s) => s.isNotEmpty && seenSrc.add(s)).join(', ');

    return Container(
      key: Key('ff-cand-fb-$index'),
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.all(7),
      decoration: BoxDecoration(
        color: kHangyeolSurface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: kHangyeolBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.rate_review_outlined, size: 14, color: kHangyeolPrimary),
              const SizedBox(width: 4),
              const Text(
                '이 주소 채점',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: kHangyeolInk),
              ),
              const SizedBox(width: 6),
              for (var s = 1; s <= 5; s++)
                InkWell(
                  key: Key('ff-cand-fb-$index-star-$s'),
                  borderRadius: BorderRadius.circular(12),
                  onTap: fb.submitting
                      ? null
                      : () => setState(() {
                            fb.score = s;
                            fb.expanded = true;
                          }),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
                    child: Icon(
                      s <= fb.score ? Icons.star : Icons.star_border,
                      size: 18,
                      color: s <= fb.score ? const Color(0xffe09f1f) : kHangyeolSubtle,
                    ),
                  ),
                ),
              const Spacer(),
              if (fb.submittedScore != null)
                _badge('${fb.submittedScore}점 저장됨', bg: kHangyeolTint, fg: kHangyeolPrimary),
            ],
          ),
          if (fb.expanded) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (final t in _feedbackErrorTypes)
                  ChoiceChip(
                    label: Text(t, style: const TextStyle(fontSize: 11)),
                    selected: fb.errorType == t,
                    visualDensity: VisualDensity.compact,
                    onSelected: fb.submitting ? null : (_) => setState(() => fb.errorType = t),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            _answerFields(fb, original: addr),
            TextField(
              controller: fb.memoCtrl,
              decoration: const InputDecoration(
                isDense: true,
                labelText: '메모 (선택, 예: 실제 재배지 맞음 / 동명이인)',
              ),
            ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.tonalIcon(
                key: Key('ff-cand-fb-$index-save'),
                onPressed: fb.submitting || fb.score < 1
                    ? null
                    : () => _submitFeedback(
                          traceId: traceId,
                          stageLabel: '2단계',
                          algoVersion: algoVersion,
                          draft: fb,
                          candidateIndex: index + 1,
                          candidateAddress: addr,
                          candidatePhone: cand.originalPhone,
                          candidateSources: uniqueSrc,
                          candidateScore: cand.confidenceScore,
                        ),
                icon: Icon(fb.submitting ? Icons.hourglass_top : Icons.check, size: 15),
                label: Text(fb.submitting ? '저장 중…' : '이 주소 채점 저장'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFeedbackCard({
    required Map<String, dynamic> res,
    required String stageLabel,
  }) {
    if (!widget.canWrite) return const SizedBox.shrink();
    final traceId = _resolveFeedbackTraceId(res, stageLabel);
    final algoVersion = (res['algoVersion'] as String?)?.trim() ?? '';
    final draft = _feedbackFor(traceId);
    final keyPrefix = stageLabel == '1단계' ? 'ff-fb-d' : 'ff-fb-t';
    return Card(
      key: Key('$keyPrefix-card'),
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: kHangyeolBorder),
      ),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.rate_review_outlined, size: 16, color: kHangyeolPrimary),
                const SizedBox(width: 6),
                const Text(
                  '검색 품질 채점',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: kHangyeolInk),
                ),
                if (algoVersion.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  _badge(algoVersion, bg: kHangyeolSurface, fg: kHangyeolMuted),
                ],
                const Spacer(),
                if (draft.submittedScore != null)
                  _badge('${draft.submittedScore}점 저장됨', bg: kHangyeolTint, fg: kHangyeolPrimary),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                for (var s = 1; s <= 5; s++)
                  IconButton(
                    key: Key('$keyPrefix-star-$s'),
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                    padding: EdgeInsets.zero,
                    tooltip: '$s점',
                    onPressed: draft.submitting
                        ? null
                        : () {
                            setState(() {
                              draft.score = s;
                              draft.expanded = true;
                            });
                          },
                    icon: Icon(
                      s <= draft.score ? Icons.star : Icons.star_border,
                      size: 24,
                      color: s <= draft.score ? const Color(0xffe09f1f) : kHangyeolSubtle,
                    ),
                  ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    draft.score == 0
                        ? '별점을 눌러 검색 정확도를 기록하세요'
                        : '${draft.score}점 선택됨 · 세부 유형/키워드를 남길 수 있습니다',
                    style: const TextStyle(fontSize: 11, color: kHangyeolMuted),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            if (draft.expanded && draft.score > 0) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final t in _feedbackErrorTypes)
                    hangyeolChoicePill(
                      key: Key('$keyPrefix-err-$t'),
                      label: t,
                      selected: draft.errorType == t,
                      onSelected: (_) => setState(() => draft.errorType = t),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              if (stageLabel == '2단계') _answerFields(draft),
              TextField(
                key: Key('$keyPrefix-keywords'),
                controller: draft.keywordsCtrl,
                decoration: const InputDecoration(
                  labelText: '효과 키워드 (선택)',
                  hintText: '예: 스마트스토어, 직거래, 로컬푸드',
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                key: Key('$keyPrefix-memo'),
                controller: draft.memoCtrl,
                decoration: const InputDecoration(
                  labelText: '정답 단서 / 개선 메모 (선택)',
                  hintText: '실제 농가 주소·전화 또는 검색 개선 의견을 남기세요',
                ),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: draft.submitting ? null : () => setState(() => draft.expanded = false),
                    child: const Text('접기'),
                  ),
                  const SizedBox(width: 6),
                  FilledButton.icon(
                    key: Key('$keyPrefix-submit'),
                    onPressed: draft.submitting
                        ? null
                        : () => _submitFeedback(
                              traceId: traceId,
                              stageLabel: stageLabel,
                              algoVersion: algoVersion,
                              draft: draft,
                            ),
                    icon: const Icon(Icons.check, size: 16),
                    label: Text(draft.submitting ? '저장 중…' : '채점 저장'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _transferToTrace(Map<String, dynamic> leader) {
    final grp = ((leader['cropGroupName'] as String?) ?? '').trim();
    final rawFarm = ((leader['farmName'] as String?) ?? '').trim();
    final rep = ((leader['representative'] as String?) ?? '').trim();
    final sameAsGroup = grp.isNotEmpty &&
        rawFarm.isNotEmpty &&
        rep.isNotEmpty &&
        grp.replaceAll(RegExp(r'\s+'), '').toLowerCase() ==
            rawFarm.replaceAll(RegExp(r'\s+'), '').toLowerCase();
    setState(() {
      _traceGroupCtrl.text = grp;
      _traceFarmCtrl.text = sameAsGroup ? '' : rawFarm;
      _traceRepCtrl.text = rep;
      _traceRegionCtrl.text = (leader['subRegion'] as String?) ?? _regionCtrl.text.trim();
      _traceCropCtrl.text = (leader['cropItem'] as String?) ?? _cropCtrl.text.trim();
      _traceCluesCtrl.text = [leader['summary'], leader['phone']]
          .where((v) => v != null && v.toString().trim().isNotEmpty)
          .join(' / ');
      _traceUrlCtrl.text = (leader['sourceUrl'] as String?) ?? '';
      _traceSearchCount = 4; // 1->2단계 전달 시 기본 4회 검색 적용
      _stage = 1;
      _error = '';
    });
    _scrollToInputForm();
  }

  Future<void> _openExternalUrl(String raw) async {
    final uri = Uri.tryParse(raw);
    if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _copyText(String raw, String label) async {
    final value = raw.trim();
    if (value.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('복사할 $label 없습니다.')),
      );
      return;
    }
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$label 복사했습니다.')),
    );
  }

  Future<void> _openMap(String rawAddress) async {
    final addr = rawAddress.trim();
    if (addr.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('지도에서 열 주소를 입력해 주세요.')),
      );
      return;
    }
    final q = Uri.encodeComponent(addr);
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      final geoUri = Uri.parse('geo:0,0?q=$q');
      try {
        if (await launchUrl(geoUri, mode: LaunchMode.externalApplication)) return;
      } catch (_) {}
    }
    final webMapUri = Uri.parse('https://map.naver.com/p/search/$q');
    try {
      final launched = await launchUrl(webMapUri, mode: LaunchMode.externalApplication);
      if (!launched && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('지도 앱을 열 수 없습니다.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('지도 앱을 열 수 없습니다.')),
        );
      }
    }
  }

  Future<void> _callPhone(String rawPhone) async {
    final cleaned = rawPhone.replaceAll(RegExp(r'[^0-9+]'), '');
    if (cleaned.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('걸 수 있는 전화번호가 없습니다.')),
      );
      return;
    }
    final telUri = Uri(scheme: 'tel', path: cleaned);
    try {
      final launched = await launchUrl(telUri, mode: LaunchMode.externalApplication);
      if (!launched && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('전화 앱을 열 수 없습니다.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('전화 앱을 열 수 없습니다.')),
        );
      }
    }
  }

  Widget _badge(String text, {Color bg = kHangyeolTint, Color fg = kHangyeolPrimary}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Text(text, style: TextStyle(fontSize: 10.5, height: 1.15, fontWeight: FontWeight.w700, color: fg)),
    );
  }

  Widget _buildPendingAnalysisBanner({
    required Map<String, dynamic> res,
    required FarmFinderQueueItem? item,
    required String stageKey,
  }) {
    if (res['analysisStatus'] != 'pending_retry') {
      return const SizedBox.shrink();
    }
    final quotaType = '${res['quotaType'] ?? ''}'.trim();
    final retryAfterSec = res['retryAfterSec'] is num
        ? (res['retryAfterSec'] as num).toInt()
        : 0;
    final expired = res['snapshotExpired'] == true;
    final splitRaw = res['splitProgress'];
    final splitCompleted = splitRaw is Map && splitRaw['completed'] is num
        ? (splitRaw['completed'] as num).toInt()
        : 0;
    final splitTotal = splitRaw is Map && splitRaw['total'] is num
        ? (splitRaw['total'] as num).toInt()
        : 0;
    final hasSplit = splitTotal > 1;
    final splitRemain = (splitTotal - splitCompleted).clamp(0, splitTotal);
    final retrying = item != null && _queue.isRetryingAnalysis(item.id);
    final canRetry = widget.canWrite &&
        item != null &&
        item.canRetryAnalysis &&
        !retrying &&
        !expired;

    String detail;
    if (expired) {
      detail = '저장된 수집 자료가 만료(6시간 경과)되었습니다. 새로 검색해 주세요.';
    } else if (hasSplit && splitRemain > 0) {
      final quotaHint = quotaType == 'daily_quota'
          ? '일일 한도가 초기화되면'
          : (retryAfterSec > 0 ? '약 $retryAfterSec초 뒤' : '잠시 뒤');
      detail =
          '후보별 분할 분석 $splitCompleted/$splitTotal건 완료 · 이미 완료된 후보는 보존되며 $quotaHint [분석만 다시 시도]로 남은 $splitRemain건만 웹 검색 없이 이어서 분석합니다.';
    } else if (quotaType == 'daily_quota') {
      detail =
          '분석 모델의 일일 할당량이 소진되어 수집한 자료만 먼저 표시했습니다. 한도가 초기화되면 웹 검색을 다시 하지 않고 [분석만 다시 시도]로 이어갈 수 있습니다.';
    } else if (retryAfterSec > 0) {
      detail =
          '분석 모델이 일시적인 요청 제한(429)에 걸려 수집 자료를 먼저 표시했습니다. 약 $retryAfterSec초 뒤 웹 검색 없이 [분석만 다시 시도]를 눌러 마무리하세요.';
    } else {
      detail =
          '수집된 검색·검증 자료는 보존되어 있습니다. 웹 검색을 다시 실행하지 않고 [분석만 다시 시도]로 최종 분석을 이어갈 수 있습니다.';
    }

    return Card(
      key: Key('ff-$stageKey-pending-analysis-banner'),
      color: const Color(0xfffff8e1),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _badge(
                  '검색 완료 · AI 분석 대기',
                  bg: const Color(0xffffe082),
                  fg: const Color(0xff5d3a00),
                ),
                if (hasSplit)
                  _badge(
                    '분할 분석 $splitCompleted/$splitTotal건 완료',
                    bg: Colors.white,
                    fg: const Color(0xff0d47a1),
                  ),
                if (quotaType == 'daily_quota')
                  _badge(
                    '일일 한도 소진',
                    bg: Colors.white,
                    fg: Colors.red.shade700,
                  )
                else if (retryAfterSec > 0)
                  _badge(
                    '$retryAfterSec초 후 재시도 권장',
                    bg: Colors.white,
                    fg: const Color(0xff7a4f01),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              detail,
              style: const TextStyle(fontSize: 12, color: Color(0xff5d3a00)),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              key: Key('ff-$stageKey-retry-analyze-btn'),
              onPressed: canRetry ? () => _retryAnalyzeItem(item) : null,
              icon: retrying
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.auto_fix_high, size: 16),
              label: Text(
                retrying
                    ? 'AI 분석 재시도 중 (웹 검색 0회)…'
                    : (expired ? '수집 자료 만료됨' : '분석만 다시 시도 (웹 검색 0회)'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQueueItemTile(FarmFinderQueueItem item, int index) {
    final isOpen = item.status == FarmFinderJobStatus.done &&
        ((_stage == 0 && item.type == FarmFinderJobType.discover && item.id == _selectedDiscJobId) ||
            (_stage == 1 && item.type == FarmFinderJobType.trace && item.id == _selectedTraceJobId));
    final isPendingAnalysis = item.isPendingAnalysis;
    final isRetryingAnalysis = _queue.isRetryingAnalysis(item.id);

    Widget leadingIcon;
    if (isRetryingAnalysis) {
      leadingIcon = const SizedBox(
        width: 14,
        height: 14,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    } else if (isPendingAnalysis) {
      leadingIcon = const Icon(
        Icons.hourglass_top_rounded,
        size: 16,
        color: Color(0xffb26a00),
      );
    } else {
      switch (item.status) {
        case FarmFinderJobStatus.queued:
          leadingIcon = const Icon(Icons.schedule, size: 16, color: kHangyeolMuted);
        case FarmFinderJobStatus.running:
          leadingIcon = const SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 2),
          );
        case FarmFinderJobStatus.done:
          leadingIcon = const Icon(Icons.check_circle, size: 16, color: kHangyeolPrimary);
        case FarmFinderJobStatus.error:
          leadingIcon = Icon(Icons.error_outline, size: 16, color: Colors.red.shade700);
        case FarmFinderJobStatus.cancelled:
          leadingIcon = const Icon(Icons.cancel_outlined, size: 16, color: kHangyeolMuted);
      }
    }

    String subtitle;
    if (isRetryingAnalysis) {
      subtitle = 'AI 분석 재시도 중 (웹 검색 0회)…';
    } else if (isPendingAnalysis) {
      if (item.isSnapshotExpired) {
        subtitle = '수집 자료 만료됨 · 새로 검색 필요';
      } else if (item.isDailyQuota) {
        subtitle = '검색 완료 · AI 분석 대기 (일일 한도 소진)';
      } else if (item.retryAfterSec > 0) {
        subtitle = '검색 완료 · AI 분석 대기 (${item.retryAfterSec}초 후 권장)';
      } else {
        subtitle = '검색 완료 · AI 분석 대기';
      }
    } else {
      switch (item.status) {
        case FarmFinderJobStatus.queued:
          subtitle = '대기 중 · ${item.searchCount}회 검색';
        case FarmFinderJobStatus.running:
          subtitle = '진행 중 · ${_formatDuration(_queue.elapsedMs)}';
        case FarmFinderJobStatus.done:
          subtitle = '완료 · ${_formatDuration(item.elapsedMs)}';
        case FarmFinderJobStatus.error:
          subtitle = item.errorMessage.isNotEmpty ? '실패 · ${item.errorMessage}' : '실패';
        case FarmFinderJobStatus.cancelled:
          subtitle = item.errorMessage.isNotEmpty
              ? item.errorMessage
              : '중단됨 · ${_formatDuration(item.elapsedMs)}';
      }
    }

    final stageBg = item.type == FarmFinderJobType.discover
        ? kHangyeolTint
        : const Color(0xffe8eef5);
    final stageFg = item.type == FarmFinderJobType.discover
        ? kHangyeolPrimary
        : const Color(0xff1e4b7a);

    return Padding(
      padding: const EdgeInsets.only(bottom: 2.5),
      child: Material(
        color: isOpen ? kHangyeolTint : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(
            color: isOpen ? kHangyeolPrimary : kHangyeolBorder,
            width: isOpen ? 1.2 : 0.8,
          ),
        ),
        child: InkWell(
          key: Key('ff-queue-item-$index'),
          borderRadius: BorderRadius.circular(8),
          onTap: () => _selectQueueItem(item),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(
              children: [
                leadingIcon,
                const SizedBox(width: 6),
                _badge(item.stageLabel, bg: stageBg, fg: stageFg),
                const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              item.title,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.15,
                                fontWeight: isOpen || item.status == FarmFinderJobStatus.running
                                    ? FontWeight.w700
                                    : FontWeight.w600,
                                color: kHangyeolInk,
                              ),
                            ),
                          ),
                          if (item.status == FarmFinderJobStatus.cancelled && item.result != null) ...[
                            const SizedBox(width: 4),
                            _badge('중간결과', bg: const Color(0xfffff3cd), fg: const Color(0xff8a5a00)),
                          ],
                          if (isOpen) ...[
                            const SizedBox(width: 4),
                            _badge('열림', bg: kHangyeolPrimary, fg: Colors.white),
                          ],
                        ],
                      ),
                      if (!isPendingAnalysis && item.status == FarmFinderJobStatus.running)
                        ValueListenableBuilder<int>(
                          valueListenable: _queue.elapsedTick,
                          builder: (_, __, ___) => Text(
                            '진행 중 · ${_formatDuration(_queue.elapsedMs)}',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 10.5,
                              height: 1.15,
                              color: kHangyeolMuted,
                            ),
                          ),
                        )
                      else
                        Text(
                          subtitle,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            height: 1.15,
                            color: item.status == FarmFinderJobStatus.error
                                ? Colors.red.shade700
                                : (isPendingAnalysis
                                    ? const Color(0xff8a5a00)
                                    : kHangyeolMuted),
                          ),
                        ),
                    ],
                  ),
                ),
                if (item.status == FarmFinderJobStatus.queued)
                  IconButton(
                    key: Key('ff-queue-remove-$index'),
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                    padding: EdgeInsets.zero,
                    tooltip: '대기 취소',
                    icon: const Icon(Icons.close, size: 15.5, color: kHangyeolMuted),
                    onPressed: () => _removeQueueItem(item),
                  )
                else if (item.status == FarmFinderJobStatus.running)
                  TextButton(
                    key: Key('ff-queue-skip-$index'),
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.red.shade700,
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      minimumSize: const Size(0, 24),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: _skipCurrentJob,
                    child: const Text(
                      '건너뛰기',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                    ),
                  )
                else if (isPendingAnalysis) ...[
                  TextButton(
                    key: Key('ff-queue-retry-analyze-$index'),
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xff8a5a00),
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      minimumSize: const Size(0, 24),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: widget.canWrite &&
                            item.canRetryAnalysis &&
                            !isRetryingAnalysis
                        ? () => _retryAnalyzeItem(item)
                        : null,
                    child: Text(
                      isRetryingAnalysis ? '분석 중…' : '분석 재시도',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                    ),
                  ),
                  IconButton(
                    key: Key('ff-queue-remove-$index'),
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                    padding: EdgeInsets.zero,
                    tooltip: '목록에서 제거',
                    icon: const Icon(Icons.close, size: 15.5, color: kHangyeolMuted),
                    onPressed: isRetryingAnalysis ? null : () => _removeQueueItem(item),
                  ),
                ] else if (item.status == FarmFinderJobStatus.done)
                  IconButton(
                    key: Key('ff-queue-remove-$index'),
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                    padding: EdgeInsets.zero,
                    tooltip: '검색 기록 삭제',
                    icon: const Icon(Icons.close, size: 15.5, color: kHangyeolMuted),
                    onPressed: () => _removeQueueItem(item),
                  )
                else if (item.status == FarmFinderJobStatus.error ||
                    item.status == FarmFinderJobStatus.cancelled) ...[
                  IconButton(
                    key: Key('ff-queue-retry-$index'),
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                    padding: EdgeInsets.zero,
                    tooltip: '다시 시도',
                    icon: const Icon(Icons.refresh, size: 15.5, color: kHangyeolPrimary),
                    onPressed: () => _queue.retryItem(item.id),
                  ),
                  IconButton(
                    key: Key('ff-queue-remove-$index'),
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                    padding: EdgeInsets.zero,
                    tooltip: '목록에서 제거',
                    icon: const Icon(Icons.close, size: 15.5, color: kHangyeolMuted),
                    onPressed: () => _removeQueueItem(item),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _removeQueueItem(FarmFinderQueueItem item) {
    if (!_queue.removeItem(item.id)) return;
    if (!mounted) return;
    setState(() {
      if (item.id == _selectedDiscJobId) {
        _selectedDiscJobId = null;
        _discResult = null;
        _clearLeaderMemos();
      }
      if (item.id == _selectedTraceJobId) {
        _selectedTraceJobId = null;
        _traceResult = null;
        _clearTraceDrafts();
      }
    });
  }

  void _clearFinishedQueue() {
    _queue.clearFinished();
    if (!mounted) return;
    final remainingIds = _queue.items.map((it) => it.id).toSet();
    setState(() {
      if (_selectedDiscJobId != null && !remainingIds.contains(_selectedDiscJobId)) {
        _selectedDiscJobId = null;
        _discResult = null;
        _clearLeaderMemos();
      }
      if (_selectedTraceJobId != null && !remainingIds.contains(_selectedTraceJobId)) {
        _selectedTraceJobId = null;
        _traceResult = null;
        _clearTraceDrafts();
      }
    });
  }

  Widget _buildQueueListCard({double maxListHeight = 260}) {
    final items = _queue.items;
    if (items.isEmpty) return const SizedBox.shrink();
    final running = _queue.runningItem;
    final showQueueCard = items.length > 1 || running == null;
    if (!showQueueCard) return const SizedBox.shrink();

    final cancelledCount =
        items.where((it) => it.status == FarmFinderJobStatus.cancelled).length;
    final summaryParts = <String>[
      if (running != null) '진행 1',
      if (_queue.queuedCount > 0) '대기 ${_queue.queuedCount}',
      if (_queue.pendingAnalysisCount > 0) '분석대기 ${_queue.pendingAnalysisCount}',
      if (_queue.doneCount > 0) '완료 ${_queue.doneCount}',
      if (_queue.failedCount > 0) '실패 ${_queue.failedCount}',
      if (cancelledCount > 0) '중단 $cancelledCount',
    ];

    return Card(
      key: const Key('ff-queue-card'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 5, 6, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.history, size: 16, color: kHangyeolPrimary),
                const SizedBox(width: 5),
                const Text(
                  '검색 기록 · 대기열',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: kHangyeolInk),
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    summaryParts.join(' · '),
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, color: kHangyeolMuted),
                  ),
                ),
                IconButton(
                  key: const Key('ff-queue-sync-remote'),
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                  padding: EdgeInsets.zero,
                  tooltip: '다른 기기 검색 기록 동기화',
                  onPressed: _queue.isRemoteSyncing
                      ? null
                      : () => unawaited(_queue.syncFromRemote(force: true)),
                  icon: _queue.isRemoteSyncing
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.sync, size: 16.5, color: kHangyeolMuted),
                ),
                if (_queue.finishedCount > 0)
                  TextButton(
                    key: const Key('ff-queue-clear-done'),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      minimumSize: const Size(0, 24),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: _clearFinishedQueue,
                    child: const Text('기록 정리', style: TextStyle(fontSize: 11.5)),
                  ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                  padding: EdgeInsets.zero,
                  tooltip: _queueExpanded ? '대기열 접기' : '대기열 펼치기',
                  onPressed: () => setState(() => _queueExpanded = !_queueExpanded),
                  icon: Icon(
                    _queueExpanded ? Icons.expand_less : Icons.expand_more,
                    size: 18,
                    color: kHangyeolMuted,
                  ),
                ),
              ],
            ),
            if (_queueExpanded) ...[
              const SizedBox(height: 4),
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxListHeight),
                child: Scrollbar(
                  controller: _queueScrollCtrl,
                  thumbVisibility: items.length > 4,
                  child: ListView.builder(
                    controller: _queueScrollCtrl,
                    shrinkWrap: true,
                    primary: false,
                    itemCount: items.length,
                    itemBuilder: (context, i) => _buildQueueItemTile(items[i], i),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildLiveProgressCard() {
    final running = _queue.runningItem;
    if (running == null) return const SizedBox.shrink();
    return ValueListenableBuilder<int>(
      valueListenable: _queue.elapsedTick,
      builder: (_, __, ___) {
        final cur = _queue.runningItem;
        if (cur == null) return const SizedBox.shrink();
        return _buildLiveProgressSection(
          _queue.liveSteps,
          _queue.activeStep,
          _queue.elapsedMs,
          headerTitle: '${cur.stageLabel} · ${cur.title}',
          onCancel: _skipCurrentJob,
          onToggleStep: _queue.toggleStepExpanded,
        );
      },
    );
  }

  Widget _buildCompactRunningBanner() {
    final running = _queue.runningItem;
    if (running == null) return const SizedBox.shrink();
    return Card(
      key: const Key('ff-map-running-banner'),
      color: kHangyeolTint,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          children: [
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '검색 진행 중 · ${running.stageLabel} · ${running.title}',
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: kHangyeolInk),
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                minimumSize: const Size(0, 28),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: () => _selectQueueItem(running),
              child: const Text('보기', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLiveProgressSection(
    List<FarmFinderLiveStep> steps,
    int activeStep,
    int totalElapsedMs, {
    String headerTitle = '탐색 진행 중…',
    VoidCallback? onCancel,
    void Function(int index)? onToggleStep,
  }) {
    if (steps.isEmpty) return const SizedBox.shrink();
    final visibleCount = (activeStep + 1).clamp(1, steps.length);
    return Card(
      key: const Key('ff-live-progress'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    headerTitle,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: kHangyeolInk),
                  ),
                ),
                Text(
                  _formatDuration(totalElapsedMs),
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: kHangyeolPrimary),
                ),
                if (onCancel != null) ...[
                  const SizedBox(width: 6),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.red.shade700,
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      minimumSize: const Size(0, 24),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: onCancel,
                    icon: const Icon(Icons.stop_circle_outlined, size: 14),
                    label: const Text('중단', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 5),
            for (var i = 0; i < visibleCount; i++)
              Builder(builder: (context) {
                final step = steps[i];
                final isDone = i < activeStep;
                final isExpanded = step.expanded;
                return InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () {
                    if (onToggleStep != null) {
                      onToggleStep(i);
                    } else {
                      setState(() => step.expanded = !step.expanded);
                    }
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 3),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            if (isDone)
                              const Icon(Icons.check_circle, size: 15, color: kHangyeolPrimary)
                            else
                              const SizedBox(width: 13, height: 13, child: CircularProgressIndicator(strokeWidth: 2)),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '${i + 1}. ${step.title}',
                                style: TextStyle(
                                  fontSize: 12,
                                  height: 1.15,
                                  fontWeight: isDone ? FontWeight.w500 : FontWeight.w700,
                                  color: isDone ? Colors.black87 : kHangyeolInk,
                                ),
                              ),
                            ),
                            Text(
                              _formatDuration(step.durationMs),
                              style: const TextStyle(fontSize: 11, color: Colors.black54, fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(width: 3),
                            Icon(
                              isExpanded ? Icons.expand_less : Icons.expand_more,
                              size: 15,
                              color: Colors.black45,
                            ),
                          ],
                        ),
                        if (isExpanded) ...[
                          const SizedBox(height: 2),
                          Padding(
                            padding: const EdgeInsets.only(left: 22, right: 6, bottom: 1),
                            child: Text(
                              step.detail,
                              style: const TextStyle(fontSize: 11, height: 1.2, color: Colors.black54),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }

  Widget _buildTraceStepsSection(List<dynamic> steps, {int? totalDurationMs}) {
    if (steps.isEmpty) return const SizedBox.shrink();
    var sumMs = 0;
    for (final raw in steps) {
      final m = raw is Map ? raw : const {};
      final d = m['durationMs'];
      if (d is num) sumMs += d.toInt();
    }
    final totalMs = (totalDurationMs != null && totalDurationMs > 0) ? totalDurationMs : sumMs;
    final totalText = totalMs > 0 ? ' · ${_formatDuration(totalMs)}' : '';
    return Card(
      key: const Key('ff-trace-steps-card'),
      margin: EdgeInsets.zero,
      child: ExpansionTile(
        initiallyExpanded: false,
        dense: true,
        tilePadding: const EdgeInsets.symmetric(horizontal: 10),
        leading: const Icon(Icons.check_circle, size: 17, color: kHangyeolPrimary),
        title: Text(
          '탐색 · 검증 과정 완료 (${steps.length}단계$totalText)',
          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
        ),
        children: [
          for (final raw in steps)
            Builder(builder: (context) {
              final s = Map<String, dynamic>.from(raw as Map);
              final dMs = s['durationMs'] is num ? (s['durationMs'] as num).toInt() : null;
              final querySummary = '${s['querySummary'] ?? ''}'.trim();
              final findingsSummary = '${s['findingsSummary'] ?? ''}'.trim();
              final urls = (s['urls'] as List? ?? []).map((u) => '$u').where((u) => u.isNotEmpty).toList();
              return ExpansionTile(
                dense: true,
                tilePadding: const EdgeInsets.symmetric(horizontal: 12),
                childrenPadding: const EdgeInsets.fromLTRB(40, 0, 12, 6),
                leading: CircleAvatar(
                  radius: 10,
                  backgroundColor: kHangyeolTint,
                  child: Text('${s['stepNo'] ?? ''}', style: const TextStyle(fontSize: 10, color: kHangyeolPrimary, fontWeight: FontWeight.bold)),
                ),
                title: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${s['toolLabel'] ?? s['toolName'] ?? ''}',
                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (dMs != null)
                      Text(
                        _formatDuration(dMs),
                        style: const TextStyle(fontSize: 10.5, color: Colors.black54, fontWeight: FontWeight.w600),
                      ),
                  ],
                ),
                subtitle: findingsSummary.isNotEmpty
                    ? Text(findingsSummary, style: const TextStyle(fontSize: 10.5, color: Colors.black54), maxLines: 1, overflow: TextOverflow.ellipsis)
                    : null,
                children: [
                  if (querySummary.isNotEmpty)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text('질의: $querySummary', style: const TextStyle(fontSize: 10.5, color: Colors.black87)),
                    ),
                  if (findingsSummary.isNotEmpty)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Text('결과: $findingsSummary', style: const TextStyle(fontSize: 10.5, color: Colors.black54)),
                      ),
                    ),
                  for (final u in urls.take(3))
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 22), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                        onPressed: () => _openExternalUrl(u),
                        child: Text(u, style: const TextStyle(fontSize: 10), maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                ],
              );
            }),
        ],
      ),
    );
  }

  Widget _buildClearableSearchField({
    required String fieldKey,
    required TextEditingController controller,
    required String labelText,
  }) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        return TextField(
          key: Key(fieldKey),
          controller: controller,
          style: const TextStyle(fontSize: 13.5, height: 1.15),
          decoration: InputDecoration(
            labelText: labelText,
            labelStyle: const TextStyle(fontSize: 12.5),
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            suffixIconConstraints: const BoxConstraints(minWidth: 30, minHeight: 30),
            suffixIcon: value.text.isEmpty
                ? null
                : IconButton(
                    key: Key('$fieldKey-clear'),
                    tooltip: '입력 지우기',
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                    icon: const Icon(Icons.cancel, size: 16.5, color: kHangyeolMuted),
                    onPressed: controller.clear,
                  ),
          ),
        );
      },
    );
  }

  Widget _buildStage1InputCard() {
    return Card(
      key: _discInputKey,
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: _buildClearableSearchField(
                    fieldKey: 'ff-region',
                    controller: _regionCtrl,
                    labelText: '지역 (예: 경북 의성)',
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _buildClearableSearchField(
                    fieldKey: 'ff-crop',
                    controller: _cropCtrl,
                    labelText: '품목 (예: 사과)',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            _buildClearableSearchField(
              fieldKey: 'ff-hint',
              controller: _hintCtrl,
              labelText: '보조 키워드 (선택, 예: 봉양면 · 명인)',
            ),
            const SizedBox(height: 6),
            _buildClearableSearchField(
              fieldKey: 'ff-disc-exclude',
              controller: _discExcludeCtrl,
              labelText: '제외 키워드 (선택, 예: 스마트스토어, 쿠팡, 카페)',
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 5,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text('탐색 대상:', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                hangyeolChoicePill(
                  key: const Key('ff-disc-target-all'),
                  label: '전체',
                  selected: _discTarget == 'all',
                  onSelected: (_) => setState(() => _discTarget = 'all'),
                ),
                hangyeolChoicePill(
                  key: const Key('ff-disc-target-group'),
                  label: '작목반·단체',
                  selected: _discTarget == 'group',
                  onSelected: (_) => setState(() => _discTarget = 'group'),
                ),
                hangyeolChoicePill(
                  key: const Key('ff-disc-target-farm'),
                  label: '개별 농가',
                  selected: _discTarget == 'farm',
                  onSelected: (_) => setState(() => _discTarget = 'farm'),
                ),
              ],
            ),
            const SizedBox(height: 5),
            Wrap(
              spacing: 5,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text('검색 횟수:', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                for (final cnt in const [4, 6, 8])
                  hangyeolChoicePill(
                    label: '$cnt회',
                    selected: _discSearchCount == cnt,
                    onSelected: (_) => setState(() => _discSearchCount = cnt),
                  ),
                FilterChip(
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  label: const Text('새로 조회', style: TextStyle(fontSize: 11.5)),
                  selected: _discForceRefresh,
                  onSelected: (v) => setState(() => _discForceRefresh = v),
                ),
              ],
            ),
            const SizedBox(height: 7),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    key: const Key('ff-discover-btn'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 38),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    ),
                    onPressed: !widget.canWrite ? null : _enqueueDiscover,
                    icon: Icon(_queue.isBusy ? Icons.playlist_add : Icons.search, size: 18),
                    label: Text(
                      _queue.isBusy
                          ? '발굴 대기열에 추가'
                          : _discTarget == 'farm'
                              ? '개별 농가 발굴'
                              : _discTarget == 'group'
                                  ? '작목반·단체 발굴'
                                  : '대표 조직·농가 발굴',
                    ),
                  ),
                ),
                if (_queue.runningItem?.type == FarmFinderJobType.discover) ...[
                  const SizedBox(width: 6),
                  OutlinedButton.icon(
                    key: const Key('ff-discover-cancel-btn'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 38),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      foregroundColor: Colors.red.shade700,
                      side: BorderSide(color: Colors.red.shade300),
                    ),
                    onPressed: _skipCurrentJob,
                    icon: const Icon(Icons.stop_circle_outlined, size: 16),
                    label: const Text('중단'),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStage1ResultSection() {
    final res = _discResult;
    if (res == null) return const SizedBox.shrink();
    final leaders = List<Map<String, dynamic>>.from(
      (res['leaders'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)),
    );
    final types = <String>{'전체'};
    for (final l in leaders) {
      final t = (l['leaderType'] as String? ?? '').trim();
      if (t.isNotEmpty) types.add(t);
    }
    final filtered = leaders.asMap().entries.where((e) {
      if (_leaderFilter == '전체') return true;
      return (e.value['leaderType'] as String? ?? '').trim() == _leaderFilter;
    }).toList();
    final usage = Map<String, dynamic>.from(res['usageSummary'] as Map? ?? {});

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildPendingAnalysisBanner(
          res: res,
          item: _findQueueItemById(_selectedDiscJobId),
          stageKey: 'disc',
        ),
          if ((res['notice'] as String? ?? '').isNotEmpty)
            Card(
              color: const Color(0xfffff8e1),
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Text('${res['notice']}', style: const TextStyle(fontSize: 11.5, height: 1.25, color: Color(0xff7a4f01))),
              ),
            ),
          Card(
            color: kHangyeolTint,
            child: Padding(
              padding: const EdgeInsets.all(9),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 5,
                    runSpacing: 4,
                    children: [
                      _badge(
                        res['stoppedByUser'] == true
                            ? '중단 · 수집분 표시'
                            : (res['retriedAnalyze'] == true
                                ? 'AI 재분석 완료(웹 검색 0회)'
                                : (res['fromCache'] == true ? '캐시 재사용(0토큰)' : '신규 탐색')),
                        bg: res['stoppedByUser'] == true ? const Color(0xfffff3cd) : kHangyeolTint,
                        fg: res['stoppedByUser'] == true ? const Color(0xff8a5a00) : kHangyeolPrimary,
                      ),
                      if (res['partialSearch'] == true && res['stoppedByUser'] != true)
                        _badge('부분 검색', bg: const Color(0xfffff3cd), fg: const Color(0xff8a5a00)),
                      _badge('Gemini ${usage['geminiCalls'] ?? 0}회 · 외부 ${usage['externalCalls'] ?? 0}회', bg: Colors.white, fg: kHangyeolInk),
                      if ((usage['totalTokens'] as num? ?? 0) > 0)
                        _badge('토큰 ${usage['totalTokens']}', bg: Colors.white, fg: kHangyeolMuted),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text('${res['overviewSummary'] ?? ''}', style: const TextStyle(fontSize: 12.5, height: 1.25, color: kHangyeolInk)),
                ],
              ),
            ),
          ),
          _buildFeedbackCard(res: res, stageLabel: '1단계'),
          const SizedBox(height: 4),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final t in types)
                  Padding(
                    padding: const EdgeInsets.only(right: 5),
                    child: hangyeolChoicePill(
                      label: t,
                      selected: _leaderFilter == t,
                      onSelected: (_) => setState(() => _leaderFilter = t),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          if (filtered.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(12),
                child: Text('조건에 맞는 대표 조직·농가가 없습니다.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5)),
              ),
            ),
          for (final entry in filtered)
            Builder(builder: (context) {
              final idx = entry.key;
              final l = entry.value;
              final memoCtrl = _leaderMemoCtrls.putIfAbsent(idx, () => TextEditingController());
              final sourceUrl = (l['sourceUrl'] as String?) ?? '';
              final title = [l['cropGroupName'], l['farmName']].where((v) => v != null && v.toString().trim().isNotEmpty).join(' · ');
              return Card(
                margin: const EdgeInsets.symmetric(vertical: 3),
                child: Padding(
                  padding: const EdgeInsets.all(9),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          _badge('${l['leaderType'] ?? '조직'}'),
                          const SizedBox(width: 5),
                          if ((l['scaleOrBadge'] as String? ?? '').isNotEmpty)
                            _badge('${l['scaleOrBadge']}', bg: Colors.white, fg: kHangyeolMuted),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(title.isEmpty ? '${l['sourceTitle'] ?? '검색 결과'}' : title, style: const TextStyle(fontSize: 14, height: 1.2, fontWeight: FontWeight.w700, color: kHangyeolInk)),
                      const SizedBox(height: 2),
                      Text(
                        [
                          if ((l['representative'] as String? ?? '').isNotEmpty) '대표: ${l['representative']}',
                          if ((l['cropItem'] as String? ?? '').isNotEmpty) '품목: ${l['cropItem']}',
                          if ((l['subRegion'] as String? ?? '').isNotEmpty) '권역: ${l['subRegion']}',
                          if ((l['phone'] as String? ?? '').isNotEmpty) '전화: ${l['phone']}',
                        ].join('  |  '),
                        style: const TextStyle(fontSize: 11.5, height: 1.25, color: kHangyeolMuted),
                      ),
                      if ((l['summary'] as String? ?? '').isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text('${l['summary']}', style: const TextStyle(fontSize: 12.5, height: 1.25)),
                      ],
                      const SizedBox(height: 6),
                      TextField(
                        controller: memoCtrl,
                        style: const TextStyle(fontSize: 12.5),
                        decoration: const InputDecoration(
                          labelText: '시트 저장용 메모 (선택)',
                          labelStyle: TextStyle(fontSize: 12),
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 5,
                        runSpacing: 4,
                        children: [
                          OutlinedButton.icon(
                            key: Key('ff-transfer-$idx'),
                            onPressed: () => _transferToTrace(l),
                            icon: const Icon(Icons.pin_drop_outlined, size: 15),
                            label: const Text('주소·연락처 추적'),
                          ),
                          FilledButton.tonalIcon(
                            key: Key('ff-save-leader-$idx'),
                            onPressed: !widget.canWrite || _savingLeaders.contains(idx)
                                ? null
                                : () => _saveToSheet(
                                      payload: {
                                        'inputSummary': '${res['region']} · ${res['cropItem']}',
                                        'cropGroupName': (l['cropGroupName'] as String?) ?? '',
                                        'farmName': (l['farmName'] as String?) ?? '',
                                        'representative': (l['representative'] as String?) ?? '',
                                        'cropItem': (l['cropItem'] as String?) ?? '',
                                        'roadAddress': (l['subRegion'] as String?) ?? '',
                                        'phone': (l['phone'] as String?) ?? '',
                                        'verificationStatus': '주산지 발굴 요약',
                                        'reasoningSummary': (l['summary'] as String?) ?? '',
                                        'sourceUrls': sourceUrl,
                                        'memo': memoCtrl.text.trim(),
                                      },
                                      onStart: () => setState(() => _savingLeaders.add(idx)),
                                      onDone: () => setState(() => _savingLeaders.remove(idx)),
                                      onSuccess: () => setState(() => _savedLeaders.add(idx)),
                                    ),
                            icon: Icon(_savedLeaders.contains(idx) ? Icons.check : Icons.table_chart_outlined, size: 16),
                            label: Text(_savedLeaders.contains(idx) ? '저장됨' : '시트 저장'),
                          ),
                          if (sourceUrl.isNotEmpty)
                            TextButton.icon(
                              onPressed: () => _openExternalUrl(sourceUrl),
                              icon: const Icon(Icons.open_in_new, size: 16),
                              label: const Text('출처'),
                            ),
                          if ((l['phone'] as String? ?? '').trim().isNotEmpty) ...[
                            IconButton(
                              tooltip: '전화번호 복사',
                              icon: const Icon(Icons.content_copy, size: 18),
                              onPressed: () => _copyText(l['phone'] as String, '전화번호를'),
                            ),
                            IconButton(
                              tooltip: '전화 걸기',
                              icon: const Icon(Icons.call_outlined, size: 18),
                              onPressed: () => _callPhone(l['phone'] as String),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              );
            }),
        const SizedBox(height: 8),
        _buildTraceStepsSection(
          res['traceSteps'] as List? ?? [],
          totalDurationMs: usage['totalDurationMs'] is num ? (usage['totalDurationMs'] as num).toInt() : null,
        ),
      ],
    );
  }

  Widget _buildStage2InputCard() {
    return Card(
      key: _traceInputKey,
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildClearableSearchField(
              fieldKey: 'ff-trace-group',
              controller: _traceGroupCtrl,
              labelText: '작목반 / 단체명',
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: _buildClearableSearchField(
                    fieldKey: 'ff-trace-farm',
                    controller: _traceFarmCtrl,
                    labelText: '농가명',
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _buildClearableSearchField(
                    fieldKey: 'ff-trace-rep',
                    controller: _traceRepCtrl,
                    labelText: '대표자',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: _buildClearableSearchField(
                    fieldKey: 'ff-trace-region',
                    controller: _traceRegionCtrl,
                    labelText: '지역 (예: 경북 의성)',
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _buildClearableSearchField(
                    fieldKey: 'ff-trace-crop',
                    controller: _traceCropCtrl,
                    labelText: '품목',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            _buildClearableSearchField(
              fieldKey: 'ff-trace-clues',
              controller: _traceCluesCtrl,
              labelText: '추가 단서 (선택)',
            ),
            const SizedBox(height: 6),
            _buildClearableSearchField(
              fieldKey: 'ff-trace-url',
              controller: _traceUrlCtrl,
              labelText: '참고 URL (선택)',
            ),
            const SizedBox(height: 6),
            _buildClearableSearchField(
              fieldKey: 'ff-trace-exclude',
              controller: _traceExcludeCtrl,
              labelText: '제외 키워드 (선택, 예: 스마트스토어, 쿠팡, 도매)',
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 5,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text('검색 횟수:', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                for (final cnt in const [4, 6, 8])
                  hangyeolChoicePill(
                    label: '$cnt회',
                    selected: _traceSearchCount == cnt,
                    onSelected: (_) => setState(() => _traceSearchCount = cnt),
                  ),
                FilterChip(
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  label: const Text('새로 추적', style: TextStyle(fontSize: 11.5)),
                  selected: _traceForceRefresh,
                  onSelected: (v) => setState(() => _traceForceRefresh = v),
                ),
                FilterChip(
                  key: const Key('ff-trace-agent-toggle'),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  label: const Text('AI 에이전트 루프', style: TextStyle(fontSize: 11.5)),
                  selected: _traceAgentLoop,
                  onSelected: (v) => setState(() {
                    _traceAgentManualOverride = true;
                    _traceAgentLoop = v;
                  }),
                ),
              ],
            ),
            const SizedBox(height: 7),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    key: const Key('ff-trace-btn'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 38),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    ),
                    onPressed: !widget.canWrite ? null : _enqueueTrace,
                    icon: Icon(_queue.isBusy ? Icons.playlist_add : Icons.location_searching, size: 18),
                    label: Text(_queue.isBusy ? '추적 대기열에 추가' : '주소·연락처 추적'),
                  ),
                ),
                if (_queue.runningItem?.type == FarmFinderJobType.trace) ...[
                  const SizedBox(width: 6),
                  OutlinedButton.icon(
                    key: const Key('ff-trace-cancel-btn'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 38),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      foregroundColor: Colors.red.shade700,
                      side: BorderSide(color: Colors.red.shade300),
                    ),
                    onPressed: _skipCurrentJob,
                    icon: const Icon(Icons.stop_circle_outlined, size: 16),
                    label: const Text('중단'),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStage2ResultSection() {
    final res = _traceResult;
    if (res == null) return const SizedBox.shrink();
    final previous = _findQueueItemById(_selectedTraceJobId);
    final usage = Map<String, dynamic>.from(res['usageSummary'] as Map? ?? {});
    final verified = List<Map<String, dynamic>>.from(
      (res['verifiedAddresses'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildPendingAnalysisBanner(
          res: res,
          item: _findQueueItemById(_selectedTraceJobId),
          stageKey: 'trace',
        ),
          if (previous != null && widget.canWrite)
            TextButton.icon(
              key: const Key('ff-replay'),
              onPressed: _queue.runningItem != null
                  ? null
                  : () {
                      final params = Map<String, dynamic>.from(previous.params)
                        ..remove('jobId')
                        ..['forceRefresh'] = true
                        ..['compareTraceId'] = res['traceId'];
                      _queue.enqueue(type: FarmFinderJobType.trace, title: previous.title, params: params);
                    },
              icon: const Icon(Icons.replay),
              label: const Text('같은 조건으로 새로 검색'),
            ),
          if (res['reviewSummary'] is String)
            Text(res['reviewSummary'] as String),
          if ((res['notice'] as String? ?? '').isNotEmpty)
            Card(
              color: const Color(0xfffff8e1),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Text('${res['notice']}', style: const TextStyle(fontSize: 12, color: Color(0xff7a4f01))),
              ),
            ),
          Card(
            color: kHangyeolTint,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _badge(
                        res['stoppedByUser'] == true
                            ? '중단 · 수집분 표시'
                            : (res['retriedAnalyze'] == true
                                ? 'AI 재분석 완료(웹 검색 0회)'
                                : (res['fromCache'] == true ? '캐시 재사용(0토큰)' : '신규 추적')),
                        bg: res['stoppedByUser'] == true ? const Color(0xfffff3cd) : kHangyeolTint,
                        fg: res['stoppedByUser'] == true ? const Color(0xff8a5a00) : kHangyeolPrimary,
                      ),
                      if (res['partialSearch'] == true && res['stoppedByUser'] != true)
                        _badge('부분 검색', bg: const Color(0xfffff3cd), fg: const Color(0xff8a5a00)),
                      _badge('Gemini ${usage['geminiCalls'] ?? 0}회 · 외부 ${usage['externalCalls'] ?? 0}회', bg: Colors.white, fg: kHangyeolInk),
                      if ((res['planId'] as String? ?? '').isNotEmpty) ...[
                        _badge(
                          (res['agentModeUsed'] == 'agent' || (res['planId'] as String? ?? '').endsWith('+agent'))
                              ? 'AI 에이전트'
                              : '규칙 꼬리물기',
                          bg: (res['agentModeUsed'] == 'agent' || (res['planId'] as String? ?? '').endsWith('+agent'))
                              ? kHangyeolTint
                              : Colors.white,
                          fg: (res['agentModeUsed'] == 'agent' || (res['planId'] as String? ?? '').endsWith('+agent'))
                              ? kHangyeolPrimary
                              : kHangyeolMuted,
                        ),
                        _badge('전략 ${res['planId']}', bg: Colors.white, fg: kHangyeolMuted),
                      ],
                      if ((usage['totalTokens'] as num? ?? 0) > 0)
                        _badge('토큰 ${usage['totalTokens']}', bg: Colors.white, fg: kHangyeolMuted),
                      if (verified.isNotEmpty) _badge('행안부 확인 ${verified.length}건'),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text('${res['summary'] ?? ''}', style: const TextStyle(fontSize: 13, color: kHangyeolInk)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          for (var i = 0; i < _traceDrafts.length; i++)
            Builder(builder: (context) {
              final d = _traceDrafts[i];
              final statusColor = d.status == '확정'
                  ? kHangyeolPrimary
                  : d.status == '추정'
                      ? const Color(0xff8a5a00)
                      : kHangyeolMuted;
              final statusBg = d.status == '확정'
                  ? kHangyeolTint
                  : d.status == '추정'
                      ? const Color(0xfffff3cd)
                      : kHangyeolSurface;
              return Card(
                margin: const EdgeInsets.symmetric(vertical: 3),
                child: Padding(
                  padding: const EdgeInsets.all(9),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          _badge('${d.status} · ${d.confidenceScore}점', bg: statusBg, fg: statusColor),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              [d.cropGroupName, d.farmName, d.representative].where((v) => v.isNotEmpty).join(' · '),
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 13.5, height: 1.15, fontWeight: FontWeight.w700),
                            ),
                          ),
                          IconButton(
                            key: Key('ff-cand-dismiss-$i'),
                            visualDensity: VisualDensity.compact,
                            constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                            padding: EdgeInsets.zero,
                            tooltip: '이 후보 숨기기',
                            icon: const Icon(Icons.close, size: 15.5, color: kHangyeolMuted),
                            onPressed: () {
                              setState(() {
                                final removed = _traceDrafts.removeAt(i);
                                removed.dispose();
                              });
                            },
                          ),
                        ],
                      ),
                      if (d.confidenceReasons.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Wrap(
                          key: Key('ff-cand-reasons-$i'),
                          spacing: 4,
                          runSpacing: 3,
                          children: d.confidenceReasons.map((reason) {
                            final isCaution = reason.contains('부족') ||
                                reason.contains('생략') ||
                                reason.contains('대기') ||
                                reason.contains('제외') ||
                                reason.contains('미확인') ||
                                reason.contains('초과') ||
                                reason.contains('불일치') ||
                                reason.contains('주의');
                            return _badge(
                              reason,
                              bg: isCaution ? const Color(0xfffff3e0) : kHangyeolTint,
                              fg: isCaution ? const Color(0xff8a5a00) : kHangyeolPrimary,
                            );
                          }).toList(),
                        ),
                      ],
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              key: Key('ff-cand-road-$i'),
                              controller: d.roadCtrl,
                              style: const TextStyle(fontSize: 13),
                              onChanged: (_) {
                                if (d.status == '확정') setState(() => d.status = '추정');
                              },
                              decoration: const InputDecoration(
                                labelText: '도로명 주소 (직접 수정 시 재검증 권장)',
                                isDense: true,
                                contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                              ),
                            ),
                          ),
                          IconButton(
                            key: Key('ff-copy-road-$i'),
                            tooltip: '도로명 주소 복사',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.content_copy, size: 17),
                            onPressed: () => _copyText(d.roadCtrl.text, '도로명 주소를'),
                          ),
                          IconButton(
                            key: Key('ff-map-road-$i'),
                            tooltip: '지도 앱으로 열기',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.map_outlined, size: 19),
                            onPressed: () => _openMap(
                              d.roadCtrl.text.trim().isNotEmpty ? d.roadCtrl.text : d.jibunCtrl.text,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              key: Key('ff-cand-jibun-$i'),
                              controller: d.jibunCtrl,
                              style: const TextStyle(fontSize: 13),
                              onChanged: (_) {
                                if (d.status == '확정') setState(() => d.status = '추정');
                              },
                              decoration: const InputDecoration(
                                labelText: '지번 주소',
                                isDense: true,
                                contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                              ),
                            ),
                          ),
                          IconButton(
                            key: Key('ff-copy-jibun-$i'),
                            tooltip: '지번 주소 복사',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.content_copy, size: 17),
                            onPressed: () => _copyText(d.jibunCtrl.text, '지번 주소를'),
                          ),
                          IconButton(
                            key: Key('ff-map-jibun-$i'),
                            tooltip: '지도 앱으로 열기',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.map_outlined, size: 19),
                            onPressed: () => _openMap(
                              d.jibunCtrl.text.trim().isNotEmpty ? d.jibunCtrl.text : d.roadCtrl.text,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: d.postalCtrl,
                              style: const TextStyle(fontSize: 13),
                              decoration: const InputDecoration(
                                labelText: '우편번호',
                                isDense: true,
                                contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller: d.phoneCtrl,
                              style: const TextStyle(fontSize: 13),
                              decoration: const InputDecoration(
                                labelText: '전화번호',
                                isDense: true,
                                contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                              ),
                            ),
                          ),
                          IconButton(
                            key: Key('ff-copy-phone-$i'),
                            tooltip: '전화번호 복사',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.content_copy, size: 17),
                            onPressed: () => _copyText(d.phoneCtrl.text, '전화번호를'),
                          ),
                          IconButton(
                            key: Key('ff-call-phone-$i'),
                            tooltip: '전화 걸기',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.call_outlined, size: 19),
                            onPressed: () => _callPhone(d.phoneCtrl.text),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      TextField(
                        controller: d.memoCtrl,
                        style: const TextStyle(fontSize: 13),
                        decoration: const InputDecoration(
                          labelText: '메모',
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                        ),
                      ),
                      if (d.reasoningSummary.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text('근거: ${d.reasoningSummary}', style: const TextStyle(fontSize: 11.5, height: 1.2, color: kHangyeolMuted)),
                      ],
                      const SizedBox(height: 4),
                      Wrap(
                        key: Key('ff-cand-sources-$i'),
                        spacing: 5,
                        runSpacing: 3,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          const Text(
                            '출처:',
                            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: kHangyeolMuted),
                          ),
                          for (final lbl in d.sourceLabels)
                            _badge(lbl, bg: kHangyeolSurface, fg: kHangyeolInk),
                          for (final u in d.sourceUrls.take(3))
                            ActionChip(
                              avatar: const Icon(Icons.open_in_new, size: 13, color: kHangyeolPrimary),
                              label: Text(
                                _shortHostLabel(u),
                                style: const TextStyle(fontSize: 10.5, color: kHangyeolPrimary),
                              ),
                              visualDensity: VisualDensity.compact,
                              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              onPressed: () => _openExternalUrl(u),
                            ),
                          if (d.sourceLabels.isEmpty && d.sourceUrls.isEmpty)
                            const Text('출처 미확인', style: TextStyle(fontSize: 11.5, color: kHangyeolSubtle)),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          OutlinedButton.icon(
                            key: Key('ff-verify-addr-$i'),
                            onPressed: !widget.canWrite || d.verifying ? null : () => _verifyDraftAddress(d),
                            icon: const Icon(Icons.verified_outlined, size: 16),
                            label: Text(d.verifying ? '검증 중…' : '도로명 재검증'),
                          ),
                          FilledButton.tonalIcon(
                            key: Key('ff-save-trace-$i'),
                            onPressed: !widget.canWrite || d.saving
                                ? null
                                : () => _saveToSheet(
                                      payload: {
                                        'inputSummary': '${res['inputSummary'] ?? ''}',
                                        'cropGroupName': d.cropGroupName,
                                        'farmName': d.farmName,
                                        'representative': d.representative,
                                        'cropItem': d.cropItem,
                                        'roadAddress': d.roadCtrl.text.trim(),
                                        'jibunAddress': d.jibunCtrl.text.trim(),
                                        'postalCode': d.postalCtrl.text.trim(),
                                        'phone': d.phoneCtrl.text.trim(),
                                        'verificationStatus': d.status,
                                        'reasoningSummary': d.reasoningSummary,
                                        'sourceUrls': d.sourceUrls.join('\n'),
                                        'memo': d.memoCtrl.text.trim(),
                                      },
                                      onStart: () => setState(() => d.saving = true),
                                      onDone: () => setState(() => d.saving = false),
                                      onSuccess: () => setState(() => d.saved = true),
                                    ),
                            icon: Icon(d.saved ? Icons.check : Icons.table_chart_outlined, size: 16),
                            label: Text(d.saved ? '저장됨' : '시트 저장'),
                          ),
                        ],
                      ),
                      _buildCandidateFeedbackSection(res: res, index: i, cand: d),
                    ],
                  ),
                ),
              );
            }),
        const SizedBox(height: 6),
        _buildFeedbackCard(res: res, stageLabel: '2단계'),
        const SizedBox(height: 8),
        _buildTraceStepsSection(
          res['traceSteps'] as List? ?? [],
          totalDurationMs: (res['usageSummary'] as Map?)?['totalDurationMs'] is num
              ? ((res['usageSummary'] as Map)['totalDurationMs'] as num).toInt()
              : null,
        ),
      ],
    );
  }

  Widget _buildHeaderSection(Map<String, dynamic> envStatus) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: const [
            Expanded(
              child: Text('농가 찾기', style: TextStyle(fontSize: 16, height: 1.15, fontWeight: FontWeight.w700, color: kHangyeolInk)),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 5,
          runSpacing: 4,
          children: [
            hangyeolChoicePill(
              key: const Key('farmfinder-stage-map'),
              label: '주산지 지도',
              selected: _stage == 2,
              onSelected: (_) => setState(() => _stage = 2),
            ),
            hangyeolChoicePill(
              key: const Key('farmfinder-stage-discover'),
              label: '주산지 발굴',
              selected: _stage == 0,
              onSelected: (_) => setState(() => _stage = 0),
            ),
            hangyeolChoicePill(
              key: const Key('farmfinder-stage-trace'),
              label: '주소·연락처 추적',
              selected: _stage == 1,
              onSelected: (_) => setState(() => _stage = 1),
            ),
          ],
        ),
        if (!widget.canWrite && _stage != 2) ...[
          const SizedBox(height: 5),
          Card(
            color: kHangyeolSurface,
            margin: EdgeInsets.zero,
            child: const Padding(
              padding: EdgeInsets.all(8),
              child: Text(
                '열람 전용 계정(조회자)은 외부 API를 사용하는 농가 발굴·주소 추적·시트 저장을 실행할 수 없습니다.',
                style: TextStyle(fontSize: 11.5, height: 1.2, color: kHangyeolMuted),
              ),
            ),
          ),
        ],
        if (_config != null && envStatus['gemini'] != true && _stage != 2) ...[
          const SizedBox(height: 5),
          Card(
            color: const Color(0xfffff8e1),
            margin: EdgeInsets.zero,
            child: const Padding(
              padding: EdgeInsets.all(8),
              child: Text(
                'Gemini API 키가 아직 설정되지 않아 검색 원문/GAP 수집 정보 위주로 동작합니다. 설정 탭에서 키를 등록해 주세요.',
                style: TextStyle(fontSize: 11.5, height: 1.2, color: Color(0xff7a4f01)),
              ),
            ),
          ),
        ],
        if (_error.isNotEmpty) ...[
          const SizedBox(height: 5),
          Text(_error, style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 12)),
        ],
        if (_queue.isBusy) ...[
          const SizedBox(height: 5),
          const LinearProgressIndicator(),
        ],
      ],
    );
  }

  Widget _buildEmptyResultPlaceholder() {
    return Card(
      key: const Key('ff-wide-empty-result'),
      color: kHangyeolSurface,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.travel_explore_outlined, size: 30, color: kHangyeolMuted),
            const SizedBox(height: 6),
            Text(
              _stage == 0
                  ? '왼쪽에서 지역·품목을 입력해 주산지 발굴을 실행하거나 기록을 선택하세요.'
                  : '왼쪽에서 농가·단체 정보를 입력해 주소 추적을 실행하거나 기록을 선택하세요.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12.5, color: kHangyeolMuted),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final envStatus = Map<String, dynamic>.from(_config?['envStatus'] as Map? ?? {});
    final hasQueueCard = _queue.items.length > 1 || (_queue.items.isNotEmpty && _queue.runningItem == null);
    final isRunning = _queue.runningItem != null;
    final hasActiveResult = _stage == 0 ? _discResult != null : _traceResult != null;

    return ColoredBox(
      color: kHangyeolCanvas,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 960;

          if (_stage == 2) {
            return Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1120),
                child: ListView(
                  controller: _scrollCtrl,
                  padding: const EdgeInsets.fromLTRB(10, 6, 10, 36),
                  children: [
                    _buildHeaderSection(envStatus),
                    if (isRunning) ...[
                      const SizedBox(height: 6),
                      _buildCompactRunningBanner(),
                    ],
                    const SizedBox(height: 6),
                    FarmFinderProductionMapPanel(
                      client: widget.client,
                      kosisConfigured: envStatus['kosis'] == true,
                      canWrite: widget.canWrite,
                      onAuthError: _fail,
                      onTransferToStage1: _transferMapRegionToStage1,
                    ),
                  ],
                ),
              ),
            );
          }

          if (isWide) {
            return Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1280),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildHeaderSection(envStatus),
                      const SizedBox(height: 8),
                      Expanded(
                        child: Row(
                          key: const Key('ff-wide-two-column'),
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: 42,
                              child: ListView(
                                controller: _scrollCtrl,
                                padding: const EdgeInsets.only(bottom: 30),
                                children: [
                                  _stage == 0 ? _buildStage1InputCard() : _buildStage2InputCard(),
                                  if (hasQueueCard) ...[
                                    const SizedBox(height: 6),
                                    _buildQueueListCard(maxListHeight: 380),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              flex: 58,
                              child: ListView(
                                controller: _resultScrollCtrl,
                                padding: const EdgeInsets.only(bottom: 30),
                                children: [
                                  if (isRunning) ...[
                                    _buildLiveProgressCard(),
                                    if (hasActiveResult) const SizedBox(height: 6),
                                  ],
                                  if (hasActiveResult)
                                    (_stage == 0 ? _buildStage1ResultSection() : _buildStage2ResultSection())
                                  else if (!isRunning)
                                    _buildEmptyResultPlaceholder(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }

          // 모바일/좁은 화면: 검색창 → 검색목록(높이 제한) → 진행 중이면 실시간 과정 + 검색결과 → 완료된 검색과정(접힘)
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: SingleChildScrollView(
                controller: _scrollCtrl,
                padding: const EdgeInsets.fromLTRB(10, 6, 10, 36),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildHeaderSection(envStatus),
                    const SizedBox(height: 6),
                    _stage == 0 ? _buildStage1InputCard() : _buildStage2InputCard(),
                    if (hasQueueCard) ...[
                      const SizedBox(height: 6),
                      _buildQueueListCard(maxListHeight: 260),
                    ],
                    if (isRunning) ...[
                      const SizedBox(height: 6),
                      _buildLiveProgressCard(),
                    ],
                    if (hasActiveResult) ...[
                      const SizedBox(height: 6),
                      _stage == 0 ? _buildStage1ResultSection() : _buildStage2ResultSection(),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

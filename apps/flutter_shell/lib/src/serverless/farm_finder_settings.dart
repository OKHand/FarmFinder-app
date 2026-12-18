import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../ui/hangyeol_theme.dart';
import 'app_updates.dart';
import 'client.dart';

class FarmFinderSettingsPage extends StatefulWidget {
  const FarmFinderSettingsPage({
    super.key,
    required this.client,
    required this.onAuthError,
    this.googleEmail,
  });

  final AppsScriptPlatformClient client;
  final Future<void> Function(Object) onAuthError;
  final String? googleEmail;

  @override
  State<FarmFinderSettingsPage> createState() => _FarmFinderSettingsPageState();
}

class _FarmFinderSettingsPageState extends State<FarmFinderSettingsPage> {
  final _modelCtrl = TextEditingController();
  final _groqModelCtrl = TextEditingController();
  final _openrouterModelCtrl = TextEditingController();
  final _sheetIdCtrl = TextEditingController();
  final _sheetTabCtrl = TextEditingController();
  final _discoverKeywordsCtrl = TextEditingController();
  final _discoverExtraKeywordsCtrl = TextEditingController();
  final _discoverNaverKeywordsCtrl = TextEditingController();
  final _traceKeywordsCtrl = TextEditingController();
  final _discoverEngineOrderCtrl = TextEditingController();
  final _traceEngineOrderCtrl = TextEditingController();
  final _webhookCtrl = TextEditingController();
  final _searxngUrlCtrl = TextEditingController();
  final _geminiCtrl = TextEditingController();
  final _groqCtrl = TextEditingController();
  final _openrouterCtrl = TextEditingController();
  final _naverIdCtrl = TextEditingController();
  final _naverSecretCtrl = TextEditingController();
  final _serperCtrl = TextEditingController();
  final _tavilyCtrl = TextEditingController();
  final _firecrawlCtrl = TextEditingController();
  final _gapCtrl = TextEditingController();
  final _jusoCtrl = TextEditingController();
  final _kosisCtrl = TextEditingController();

  Map<String, dynamic>? _config;
  Map<String, dynamic>? _logAnalysis;
  Map<String, dynamic>? _dailyReport;
  List<Map<String, dynamic>> _diagnostics = [];
  String _traceAgentMode = 'rule';
  bool _busy = false;
  bool _diagnosing = false;
  bool _analyzingLogs = false;
  bool _loadingDailyReport = false;
  bool _clearGemini = false;
  bool _clearGroq = false;
  bool _clearOpenrouter = false;
  bool _clearNaver = false;
  bool _clearSerper = false;
  bool _clearTavily = false;
  bool _clearFirecrawl = false;
  bool _clearGap = false;
  bool _clearJuso = false;
  bool _clearKosis = false;
  bool _clearWebhook = false;
  bool _clearSearxng = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _modelCtrl.dispose();
    _groqModelCtrl.dispose();
    _openrouterModelCtrl.dispose();
    _sheetIdCtrl.dispose();
    _sheetTabCtrl.dispose();
    _discoverKeywordsCtrl.dispose();
    _discoverExtraKeywordsCtrl.dispose();
    _discoverNaverKeywordsCtrl.dispose();
    _traceKeywordsCtrl.dispose();
    _discoverEngineOrderCtrl.dispose();
    _traceEngineOrderCtrl.dispose();
    _webhookCtrl.dispose();
    _searxngUrlCtrl.dispose();
    _geminiCtrl.dispose();
    _groqCtrl.dispose();
    _openrouterCtrl.dispose();
    _naverIdCtrl.dispose();
    _naverSecretCtrl.dispose();
    _serperCtrl.dispose();
    _tavilyCtrl.dispose();
    _firecrawlCtrl.dispose();
    _gapCtrl.dispose();
    _jusoCtrl.dispose();
    _kosisCtrl.dispose();
    super.dispose();
  }

  Future<void> _fail(Object error) async {
    if (error is PlatformAuthFailure &&
        const {'AUTH_REQUIRED', 'SESSION_EXPIRED', 'ACCESS_DENIED', 'IDENTITY_CHANGED'}.contains(error.code)) {
      await widget.onAuthError(error);
    }
    if (mounted) {
      setState(() => _error = error is PlatformAuthFailure ? error.message : '설정을 처리하지 못했습니다.');
    }
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      final cfg = await widget.client.call('farmfinder.config');
      if (!mounted) return;
      _applyConfig(cfg);
    } catch (e) {
      await _fail(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _applyConfig(Map<String, dynamic> cfg) {
    setState(() {
      _config = cfg;
      _modelCtrl.text = (cfg['geminiModel'] as String?) ?? 'gemini-4-hydrogen';
      _groqModelCtrl.text = (cfg['groqModel'] as String?) ?? 'openai/gpt-oss-20b';
      _openrouterModelCtrl.text = (cfg['openrouterModel'] as String?) ?? 'openrouter/free';
      _sheetIdCtrl.text = (cfg['googleSheetId'] as String?) ?? '';
      _sheetTabCtrl.text = (cfg['googleSheetTab'] as String?) ?? '탐색결과';
      _discoverKeywordsCtrl.text = (cfg['discoverKeywords'] as String?) ?? '작목반 대표 농가';
      _discoverExtraKeywordsCtrl.text = (cfg['discoverExtraKeywords'] as String?) ?? '공선출하회 영농조합 명인';
      _discoverNaverKeywordsCtrl.text = (cfg['discoverNaverKeywords'] as String?) ?? '작목반 농원';
      _traceKeywordsCtrl.text = (cfg['traceKeywords'] as String?) ?? '주소 연락처 전화';
      _discoverEngineOrderCtrl.text = (cfg['discoverEngineOrder'] as String?) ?? '';
      _traceEngineOrderCtrl.text = (cfg['traceEngineOrder'] as String?) ?? '';
      _traceAgentMode = (cfg['traceAgentMode'] as String?) == 'agent' ? 'agent' : 'rule';
      _searxngUrlCtrl.text = (cfg['searxngUrl'] as String?) ?? '';
    });
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      final params = <String, dynamic>{
        'geminiModel': _modelCtrl.text.trim(),
        'groqModel': _groqModelCtrl.text.trim(),
        'openrouterModel': _openrouterModelCtrl.text.trim(),
        'googleSheetId': _sheetIdCtrl.text.trim(),
        'googleSheetTab': _sheetTabCtrl.text.trim(),
        'discoverKeywords': _discoverKeywordsCtrl.text.trim(),
        'discoverExtraKeywords': _discoverExtraKeywordsCtrl.text.trim(),
        'discoverNaverKeywords': _discoverNaverKeywordsCtrl.text.trim(),
        'traceKeywords': _traceKeywordsCtrl.text.trim(),
        'traceAgentMode': _traceAgentMode,
        'discoverEngineOrder': _discoverEngineOrderCtrl.text.trim(),
        'traceEngineOrder': _traceEngineOrderCtrl.text.trim(),
        if (_clearSearxng) 'clearSearxng': true else if (_searxngUrlCtrl.text.trim().isNotEmpty) 'searxngUrl': _searxngUrlCtrl.text.trim(),
        if (_clearWebhook) 'clearWebhook': true else if (_webhookCtrl.text.trim().isNotEmpty) 'webhookUrl': _webhookCtrl.text.trim(),
        if (_clearGemini) 'clearGemini': true else if (_geminiCtrl.text.trim().isNotEmpty) 'geminiApiKey': _geminiCtrl.text.trim(),
        if (_clearGroq) 'clearGroq': true else if (_groqCtrl.text.trim().isNotEmpty) 'groqApiKey': _groqCtrl.text.trim(),
        if (_clearOpenrouter) 'clearOpenrouter': true else if (_openrouterCtrl.text.trim().isNotEmpty) 'openrouterApiKey': _openrouterCtrl.text.trim(),
        if (_clearNaver)
          'clearNaver': true
        else ...{
          if (_naverIdCtrl.text.trim().isNotEmpty) 'naverClientId': _naverIdCtrl.text.trim(),
          if (_naverSecretCtrl.text.trim().isNotEmpty) 'naverClientSecret': _naverSecretCtrl.text.trim(),
        },
        if (_clearSerper) 'clearSerper': true else if (_serperCtrl.text.trim().isNotEmpty) 'serperApiKey': _serperCtrl.text.trim(),
        if (_clearTavily) 'clearTavily': true else if (_tavilyCtrl.text.trim().isNotEmpty) 'tavilyApiKey': _tavilyCtrl.text.trim(),
        if (_clearFirecrawl) 'clearFirecrawl': true else if (_firecrawlCtrl.text.trim().isNotEmpty) 'firecrawlApiKey': _firecrawlCtrl.text.trim(),
        if (_clearGap) 'clearGap': true else if (_gapCtrl.text.trim().isNotEmpty) 'dataGoKrApiKey': _gapCtrl.text.trim(),
        if (_clearJuso) 'clearJuso': true else if (_jusoCtrl.text.trim().isNotEmpty) 'jusoApiKey': _jusoCtrl.text.trim(),
        if (_clearKosis) 'clearKosis': true else if (_kosisCtrl.text.trim().isNotEmpty) 'kosisApiKey': _kosisCtrl.text.trim(),
      };
      final next = await widget.client.call('farmfinder.configure', params: params);
      if (!mounted) return;
      _webhookCtrl.clear();
      _geminiCtrl.clear();
      _groqCtrl.clear();
      _openrouterCtrl.clear();
      _naverIdCtrl.clear();
      _naverSecretCtrl.clear();
      _serperCtrl.clear();
      _tavilyCtrl.clear();
      _firecrawlCtrl.clear();
      _gapCtrl.clear();
      _jusoCtrl.clear();
      _kosisCtrl.clear();
      _clearGemini = false;
      _clearGroq = false;
      _clearOpenrouter = false;
      _clearNaver = false;
      _clearSerper = false;
      _clearTavily = false;
      _clearFirecrawl = false;
      _clearGap = false;
      _clearJuso = false;
      _clearKosis = false;
      _clearWebhook = false;
      _clearSearxng = false;
      _applyConfig(next);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('농가 찾기 설정을 저장했습니다.')),
      );
    } catch (e) {
      await _fail(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _diagnose() async {
    if (_diagnosing || _busy) return;
    setState(() {
      _diagnosing = true;
      _error = '';
    });
    try {
      final res = await widget.client.call('farmfinder.diagnose', params: {
        'keys': ['gemini', 'groq', 'openrouter', 'tavily', 'firecrawl', 'duckduckgo', 'searxng', 'naver', 'serper', 'gap', 'atfis', 'enviagro', 'kosis', 'juso', 'sheets'],
      });
      if (!mounted) return;
      setState(() {
        _diagnostics = List<Map<String, dynamic>>.from(
          (res['items'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)),
        );
      });
    } catch (e) {
      await _fail(e);
    } finally {
      if (mounted) setState(() => _diagnosing = false);
    }
  }

  Future<void> _analyzeLogs() async {
    if (_analyzingLogs || _busy) return;
    setState(() {
      _analyzingLogs = true;
      _error = '';
    });
    try {
      final res = await widget.client.call('farmfinder.analyzeLogs', params: {'limit': 300});
      if (!mounted) return;
      setState(() => _logAnalysis = res);
    } catch (e) {
      await _fail(e);
    } finally {
      if (mounted) setState(() => _analyzingLogs = false);
    }
  }

  void _applyLogRecommendations() {
    final recs = Map<String, dynamic>.from(_logAnalysis?['recommendations'] as Map? ?? {});
    final discOrderStr = '${recs['recommendedDiscoverEngineOrderString'] ?? ''}'.trim();
    final orderStr = '${recs['recommendedEngineOrderString'] ?? ''}'.trim();
    final discKw = '${recs['recommendedDiscoverKeywords'] ?? ''}'.trim();
    final traceKw = '${recs['recommendedTraceKeywords'] ?? ''}'.trim();
    setState(() {
      if (discOrderStr.isNotEmpty) _discoverEngineOrderCtrl.text = discOrderStr;
      if (orderStr.isNotEmpty) _traceEngineOrderCtrl.text = orderStr;
      if (discKw.isNotEmpty) _discoverKeywordsCtrl.text = discKw;
      if (traceKw.isNotEmpty) _traceKeywordsCtrl.text = traceKw;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('추천 엔진 순서·키워드를 입력란에 반영했습니다. [설정 저장]을 눌러 적용하세요.')),
    );
  }

  Future<void> _clearCache() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      await widget.client.call('farmfinder.clearCache');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('농가 찾기 서버 캐시를 초기화했습니다.')),
      );
    } catch (e) {
      await _fail(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadDailyReport({bool refresh = false}) async {
    if (_loadingDailyReport || _busy) return;
    setState(() {
      _loadingDailyReport = true;
      _error = '';
    });
    try {
      final res = await widget.client.call(
        'farmfinder.dailyReport',
        params: refresh ? {'refresh': true} : const {},
      );
      if (!mounted) return;
      setState(() => _dailyReport = res);
      if (refresh) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('일일 자동진단 리포트를 최신 로그로 다시 집계했습니다.')),
        );
      }
    } catch (e) {
      await _fail(e);
    } finally {
      if (mounted) setState(() => _loadingDailyReport = false);
    }
  }

  Future<void> _openSheetUrl(String raw) async {
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.scheme != 'https') return;
    if (uri.host != 'docs.google.com' && uri.host != 'colab.research.google.com') return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Widget _statusBadge(String label, bool active) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: active ? kHangyeolTint : kHangyeolSurface,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: active ? kHangyeolPrimary : kHangyeolBorder),
      ),
      child: Text(
        '$label ${active ? "연결됨" : "미설정"}',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: active ? kHangyeolPrimary : kHangyeolMuted,
        ),
      ),
    );
  }

  Widget _secretField({
    required TextEditingController controller,
    required String label,
    required bool configured,
    required bool clearFlag,
    required ValueChanged<bool> onClearChanged,
    String? hint,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: controller,
          obscureText: true,
          decoration: InputDecoration(
            labelText: label,
            hintText: hint ?? (configured ? '저장됨 (비워두면 기존 키 유지)' : '새 값 입력'),
          ),
        ),
        if (configured)
          Row(
            children: [
              Checkbox(
                value: clearFlag,
                onChanged: _busy ? null : (v) => setState(() => onClearChanged(v ?? false)),
              ),
              const Text('저장된 키 삭제', style: TextStyle(fontSize: 12, color: kHangyeolMuted)),
            ],
          ),
      ],
    );
  }

  Widget _buildLogAnalysisCard() {
    final report = _logAnalysis;
    if (report == null) return const SizedBox.shrink();
    final recs = Map<String, dynamic>.from(report['recommendations'] as Map? ?? {});
    final engineStats = (report['engineStats'] as List? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final keywordStats = (report['keywordStats'] as List? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final errorStats = (report['errorStats'] as List? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final bottleneckStats = (report['bottleneckStats'] as List? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();

    return Card(
      key: const Key('ff-log-analysis-card'),
      color: kHangyeolSurface,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '추적로그 분석 결과 (${report['totalTraces'] ?? 0}건 · 채점 ${report['scoredCount'] ?? 0}건 · 평균 ${report['avgScore'] ?? 0}점)',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: kHangyeolInk),
            ),
            const SizedBox(height: 6),
            Text(
              '${recs['summary'] ?? ''}',
              style: const TextStyle(fontSize: 12, color: kHangyeolMuted),
            ),
            if (engineStats.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                '상위 적중 엔진: ${engineStats.take(4).map((e) => '${e['engine']}(${e['hitCount']}건/${e['avgScore']}점)').join(' · ')}',
                style: const TextStyle(fontSize: 12, color: kHangyeolInk),
              ),
            ],
            if (keywordStats.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                '효과 키워드: ${keywordStats.take(5).map((k) => '${k['keyword']}(${k['count']}회)').join(', ')}',
                style: const TextStyle(fontSize: 12, color: kHangyeolInk),
              ),
            ],
            if (errorStats.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                '채점 오류 유형: ${errorStats.take(4).map((e) => '${e['errorType']}(${e['count']}건)').join(', ')}',
                style: const TextStyle(fontSize: 12, color: kHangyeolMuted),
              ),
            ],
            if (bottleneckStats.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                '주요 병목 단계: ${bottleneckStats.take(3).map((b) => '${b['step']}(${b['count']}회)').join(', ')}',
                style: const TextStyle(fontSize: 12, color: kHangyeolMuted),
              ),
            ],
            const SizedBox(height: 8),
            if ('${recs['recommendedDiscoverEngineOrderString'] ?? ''}'.trim().isNotEmpty)
              Text(
                '추천 발굴 엔진 순서: ${recs['recommendedDiscoverEngineOrderString'] ?? ''}',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: kHangyeolPrimary),
              ),
            Text(
              '추천 추적 엔진 순서: ${recs['recommendedEngineOrderString'] ?? ''}',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: kHangyeolPrimary),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const Key('ff-settings-apply-recs'),
              onPressed: _busy ? null : _applyLogRecommendations,
              icon: const Icon(Icons.auto_fix_high, size: 16),
              label: const Text('추천 순서·키워드 입력란에 채우기'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDailyReportCard() {
    final report = _dailyReport;
    if (report == null) return const SizedBox.shrink();
    final summary = Map<String, dynamic>.from(report['summary'] as Map? ?? {});
    final latestGrades = (report['latestGrades'] as List? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final recheckSummary = (report['recheckSummary'] as List? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final nextChecks = (report['nextChecks'] as List? ?? []).map((e) => '$e').where((e) => e.isNotEmpty).toList();
    final versions = (report['versions'] as List? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final delays = (report['delays'] as List? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final updatedAt = '${report['updatedAt'] ?? ''}'.trim();
    final scheduleLabel = '${report['scheduleLabel'] ?? '한국 시간 · 매일 07시대'}'.trim();
    final colabUrl = '${report['colabUrl'] ?? ''}'.trim();

    return Card(
      key: const Key('ff-daily-report-card'),
      color: kHangyeolSurface,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    '일일 자동진단 리포트',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: kHangyeolInk),
                  ),
                ),
                Text(
                  updatedAt.isNotEmpty ? updatedAt : '미집계',
                  style: const TextStyle(fontSize: 11, color: kHangyeolMuted),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(scheduleLabel, style: const TextStyle(fontSize: 11, color: kHangyeolMuted)),
            const SizedBox(height: 8),
            Text(
              '추적 ${summary['traces'] ?? 0}건 (대기 ${summary['pending'] ?? 0} · 부분 ${summary['partial'] ?? 0}) · 전체평가 ${summary['overall'] ?? 0}건 · 후보평가 ${summary['individual'] ?? 0}건',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: kHangyeolInk),
            ),
            if (latestGrades.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                '최신 채점: ${latestGrades.take(5).map((g) => '${g['label']} ${g['count']}건').join(' · ')}',
                style: const TextStyle(fontSize: 12, color: kHangyeolInk),
              ),
            ],
            if (recheckSummary.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                '재검색 전후: ${recheckSummary.map((r) => '${r['label']} ${r['count']}건').join(' · ')}',
                style: const TextStyle(fontSize: 12, color: kHangyeolPrimary),
              ),
            ],
            if (versions.isNotEmpty) ...[
              const SizedBox(height: 6),
              const Text('버전별 성과 (최근)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: kHangyeolInk)),
              const SizedBox(height: 2),
              ...versions.reversed.take(5).map(
                (v) => Text(
                  '• ${v['label']}: ${v['runs']}건 (대기 ${v['pending'] ?? 0}) · 중앙 ${v['medianSec']}초 · 호출 ${v['avgCalls']}',
                  style: const TextStyle(fontSize: 11.5, color: kHangyeolMuted),
                ),
              ),
            ],
            if (delays.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                '주요 병목: ${delays.take(4).map((d) => '${d['label']}(${d['count']}건)').join(', ')}',
                style: const TextStyle(fontSize: 12, color: kHangyeolMuted),
              ),
            ],
            if (nextChecks.isNotEmpty) ...[
              const SizedBox(height: 6),
              const Text('다음 점검 항목', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: kHangyeolInk)),
              const SizedBox(height: 2),
              ...nextChecks.map(
                (line) => Text('• $line', style: const TextStyle(fontSize: 11.5, color: kHangyeolInk)),
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  key: const Key('ff-daily-report-refresh'),
                  onPressed: _busy || _loadingDailyReport ? null : () => _loadDailyReport(refresh: true),
                  icon: const Icon(Icons.refresh, size: 16),
                  label: const Text('지금 다시 집계'),
                ),
                if (colabUrl.isNotEmpty)
                  OutlinedButton.icon(
                    key: const Key('ff-daily-report-colab'),
                    onPressed: () => _openSheetUrl(colabUrl),
                    icon: const Icon(Icons.open_in_new, size: 16),
                    label: const Text('Colab 심층진단 열기'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final envStatus = Map<String, dynamic>.from(_config?['envStatus'] as Map? ?? {});
    final sheetUrl = _config?['sheetUrl'] as String? ?? '';
    return Scaffold(
      appBar: AppBar(title: const Text('농가 찾기 API·시트 설정')),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 48),
              children: [
                if (_busy || _diagnosing || _analyzingLogs || _loadingDailyReport) const LinearProgressIndicator(),
                if (_error.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(_error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  ),
                Card(
                  margin: const EdgeInsets.only(bottom: 14),
                  child: ListTile(
                    key: const Key('settings-app-update'),
                    leading: const Icon(Icons.system_update_outlined, color: kHangyeolPrimary),
                    title: const Text(
                      '앱 업데이트',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: kHangyeolInk),
                    ),
                    subtitle: const Text(
                      '이 기기에 맞는 최신 설치 파일 확인',
                      style: TextStyle(fontSize: 12, color: kHangyeolMuted),
                    ),
                    trailing: const Icon(Icons.chevron_right, size: 18, color: kHangyeolSubtle),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => AppUpdatePage(
                          client: widget.client,
                          onAuthError: widget.onAuthError,
                          googleEmail: widget.googleEmail,
                        ),
                      ),
                    ),
                  ),
                ),
                const Text(
                  '연결 상태 (조회 시 외부 API를 자동 호출하지 않습니다)',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: kHangyeolInk),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _statusBadge('Gemini', envStatus['gemini'] == true),
                    _statusBadge('Groq 보조', envStatus['groq'] == true),
                    _statusBadge('OpenRouter 보조', envStatus['openrouter'] == true),
                    _statusBadge('Tavily', envStatus['tavily'] == true),
                    _statusBadge('DuckDuckGo', (envStatus['duckduckgo'] as bool?) ?? true),
                    _statusBadge('SearXNG', envStatus['searxng'] == true),
                    _statusBadge('네이버', envStatus['naver'] == true),
                    _statusBadge('Serper', envStatus['serper'] == true),
                    _statusBadge('GAP', envStatus['gap'] == true),
                    _statusBadge('aT FIS', (envStatus['atfis'] as bool?) ?? true),
                    _statusBadge('친환경인증', (envStatus['enviagro'] as bool?) ?? true),
                    _statusBadge('KOSIS 통계', envStatus['kosis'] == true),
                    _statusBadge('도로명주소', envStatus['juso'] == true),
                    _statusBadge('시트 웹훅', envStatus['sheets'] == true),
                  ],
                ),
                if (sheetUrl.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => _openSheetUrl(sheetUrl),
                      icon: const Icon(Icons.open_in_new, size: 16),
                      label: const Text('저장 대상 Google 스프레드시트 열기'),
                    ),
                  ),
                ],
                const Divider(height: 24),
                const Text('기본 · 시트 설정', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                TextField(controller: _modelCtrl, decoration: const InputDecoration(labelText: 'Gemini 모델 (예: gemini-4-hydrogen)')),
                const SizedBox(height: 10),
                TextField(
                  key: const Key('ff-setting-groq-model'),
                  controller: _groqModelCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Groq 보조 모델 (예: openai/gpt-oss-20b)',
                    hintText: 'openai/gpt-oss-20b',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const Key('ff-setting-openrouter-model'),
                  controller: _openrouterModelCtrl,
                  decoration: const InputDecoration(
                    labelText: 'OpenRouter 보조 모델 (예: openrouter/free)',
                    hintText: 'openrouter/free',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(controller: _sheetIdCtrl, decoration: const InputDecoration(labelText: '구글 시트 ID')),
                const SizedBox(height: 10),
                TextField(controller: _sheetTabCtrl, decoration: const InputDecoration(labelText: '시트 탭 이름')),
                const SizedBox(height: 10),
                _secretField(
                  controller: _webhookCtrl,
                  label: '구글 시트 Apps Script 웹훅 URL',
                  configured: envStatus['sheets'] == true,
                  clearFlag: _clearWebhook,
                  onClearChanged: (v) => _clearWebhook = v,
                  hint: 'https://script.google.com/macros/s/.../exec',
                ),
                const Divider(height: 24),
                const Text('주소 추적 전략 · 엔진 우선순서', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      key: const Key('ff-setting-agent-rule'),
                      label: const Text('규칙 꼬리물기 (기본 · 저비용)'),
                      selected: _traceAgentMode == 'rule',
                      onSelected: _busy ? null : (_) => setState(() => _traceAgentMode = 'rule'),
                    ),
                    ChoiceChip(
                      key: const Key('ff-setting-agent-ai'),
                      label: const Text('AI 주도 에이전트 루프 (최대 3턴)'),
                      selected: _traceAgentMode == 'agent',
                      onSelected: _busy ? null : (_) => setState(() => _traceAgentMode = 'agent'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const Key('ff-setting-discover-engine-order'),
                  controller: _discoverEngineOrderCtrl,
                  decoration: const InputDecoration(
                    labelText: '주산지 발굴 엔진 우선순서 (비우면 자동 기본 순서)',
                    hintText: '예: naver,tavily,google_rss,serper,searxng',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const Key('ff-setting-trace-engine-order'),
                  controller: _traceEngineOrderCtrl,
                  decoration: const InputDecoration(
                    labelText: '주소 추적 엔진 우선순서 (비우면 자동 기본 순서)',
                    hintText: '예: naver,tavily,serper,google_rss,searxng',
                  ),
                ),
                const Divider(height: 24),
                const Text('검색 키워드 설정 (비우면 기본값 복원)', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                TextField(
                  key: const Key('ff-setting-discover-keywords'),
                  controller: _discoverKeywordsCtrl,
                  decoration: const InputDecoration(
                    labelText: '주산지 발굴 기본 키워드',
                    hintText: '작목반 대표 농가',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const Key('ff-setting-discover-extra-keywords'),
                  controller: _discoverExtraKeywordsCtrl,
                  decoration: const InputDecoration(
                    labelText: '주산지 발굴 확장 키워드 (6~8회 검색 시 추가)',
                    hintText: '공선출하회 영농조합 명인',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const Key('ff-setting-discover-naver-keywords'),
                  controller: _discoverNaverKeywordsCtrl,
                  decoration: const InputDecoration(
                    labelText: '주산지 발굴 네이버 키워드',
                    hintText: '작목반 농원',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const Key('ff-setting-trace-keywords'),
                  controller: _traceKeywordsCtrl,
                  decoration: const InputDecoration(
                    labelText: '주소·연락처 추적 키워드',
                    hintText: '주소 연락처 전화',
                  ),
                ),
                const Divider(height: 24),
                const Text('추적로그 · 채점이력 분석 및 최적화', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      key: const Key('ff-settings-daily-report'),
                      onPressed: _busy || _loadingDailyReport ? null : () => _loadDailyReport(),
                      icon: const Icon(Icons.summarize_outlined),
                      label: Text(_loadingDailyReport ? '자동진단 불러오는 중…' : '일일 자동진단 보기'),
                    ),
                    OutlinedButton.icon(
                      key: const Key('ff-settings-analyze-logs'),
                      onPressed: _busy || _analyzingLogs ? null : _analyzeLogs,
                      icon: const Icon(Icons.analytics_outlined),
                      label: Text(_analyzingLogs ? '로그 분석 중…' : '추적로그·채점이력 분석 실행'),
                    ),
                  ],
                ),
                if (_dailyReport != null) ...[
                  const SizedBox(height: 8),
                  _buildDailyReportCard(),
                ],
                if (_logAnalysis != null) ...[
                  const SizedBox(height: 8),
                  _buildLogAnalysisCard(),
                ],
                const Divider(height: 24),
                const Text('외부 API 인증키 (서버 ScriptProperties 보관)', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                _secretField(
                  controller: _geminiCtrl,
                  label: 'Gemini API 키',
                  configured: envStatus['gemini'] == true,
                  clearFlag: _clearGemini,
                  onClearChanged: (v) => _clearGemini = v,
                ),
                const SizedBox(height: 10),
                _secretField(
                  controller: _groqCtrl,
                  label: 'Groq API 키 (Gemini 한도 초과 시 보조 · 선택)',
                  configured: envStatus['groq'] == true,
                  clearFlag: _clearGroq,
                  onClearChanged: (v) => _clearGroq = v,
                  hint: 'gsk_...',
                ),
                const SizedBox(height: 10),
                _secretField(
                  controller: _openrouterCtrl,
                  label: 'OpenRouter API 키 (Gemini·Groq 실패 시 · 선택)',
                  configured: envStatus['openrouter'] == true,
                  clearFlag: _clearOpenrouter,
                  onClearChanged: (v) => _clearOpenrouter = v,
                  hint: 'sk-or-v1-...',
                ),
                const SizedBox(height: 10),
                _secretField(
                  controller: _jusoCtrl,
                  label: '행안부 도로명주소 / 브이월드 API 키 (JUSO_API_KEY)',
                  configured: envStatus['juso'] == true,
                  clearFlag: _clearJuso,
                  onClearChanged: (v) => _clearJuso = v,
                ),
                const SizedBox(height: 10),
                _secretField(
                  controller: _gapCtrl,
                  label: '공공데이터포털 GAP API 키 (DATA_GO_KR_API_KEY)',
                  configured: envStatus['gap'] == true,
                  clearFlag: _clearGap,
                  onClearChanged: (v) => _clearGap = v,
                ),
                const SizedBox(height: 10),
                _secretField(
                  controller: _kosisCtrl,
                  label: 'KOSIS 국가통계포털 OpenAPI 인증키 (FF_KOSIS_API_KEY)',
                  configured: envStatus['kosis'] == true,
                  clearFlag: _clearKosis,
                  onClearChanged: (v) => _clearKosis = v,
                ),
                const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text(
                    '주산지 지도(재배면적·농가수) 조회에 사용',
                    style: TextStyle(fontSize: 11.5, color: kHangyeolSubtle),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _naverIdCtrl,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: '네이버 Client ID',
                    hintText: envStatus['naver'] == true ? '저장됨 (비워두면 유지)' : '새 값 입력',
                  ),
                ),
                const SizedBox(height: 10),
                _secretField(
                  controller: _naverSecretCtrl,
                  label: '네이버 Client Secret',
                  configured: envStatus['naver'] == true,
                  clearFlag: _clearNaver,
                  onClearChanged: (v) => _clearNaver = v,
                ),
                const SizedBox(height: 10),
                _secretField(
                  controller: _tavilyCtrl,
                  label: 'Tavily 웹 검색 API 키 (우선 사용 · 선택)',
                  configured: envStatus['tavily'] == true,
                  clearFlag: _clearTavily,
                  onClearChanged: (v) => _clearTavily = v,
                  hint: 'tvly-...',
                ),
                const SizedBox(height: 10),
                _secretField(
                  controller: _serperCtrl,
                  label: 'Serper 웹 검색 API 키 (후순위 보조 · 선택)',
                  configured: envStatus['serper'] == true,
                  clearFlag: _clearSerper,
                  onClearChanged: (v) => _clearSerper = v,
                ),
                const SizedBox(height: 10),
                _secretField(
                  controller: _firecrawlCtrl,
                  label: 'Firecrawl 본문 추출 API 키 (JS·차단 페이지 보조 · 선택)',
                  configured: envStatus['firecrawl'] == true,
                  clearFlag: _clearFirecrawl,
                  onClearChanged: (v) => _clearFirecrawl = v,
                  hint: 'fc-...',
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _searxngUrlCtrl,
                  decoration: const InputDecoration(
                    labelText: 'SearXNG 인스턴스 URL (선택 · 비워두면 공개 서버 사용)',
                    hintText: 'https://search.lumy.live',
                  ),
                ),
                if (envStatus['searxng'] == true)
                  Row(
                    children: [
                      Checkbox(
                        value: _clearSearxng,
                        onChanged: _busy ? null : (v) => setState(() => _clearSearxng = v ?? false),
                      ),
                      const Text('저장된 SearXNG 주소 삭제', style: TextStyle(fontSize: 12, color: kHangyeolMuted)),
                    ],
                  ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        key: const Key('ff-settings-save'),
                        onPressed: _busy ? null : _save,
                        icon: const Icon(Icons.save_outlined),
                        label: const Text('설정 저장'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const Key('ff-settings-diagnose'),
                        onPressed: _busy || _diagnosing ? null : _diagnose,
                        icon: const Icon(Icons.health_and_safety_outlined),
                        label: const Text('연결 진단 실행'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  key: const Key('ff-settings-clear-cache'),
                  onPressed: _busy ? null : _clearCache,
                  icon: const Icon(Icons.cleaning_services_outlined),
                  label: const Text('탐색 캐시 비우기'),
                ),
                if (_diagnostics.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  const Text('연결 진단 결과', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  for (final d in _diagnostics)
                    Card(
                      child: ListTile(
                        dense: true,
                        leading: Icon(
                          d['ok'] == true ? Icons.check_circle_outline : Icons.error_outline,
                          color: d['ok'] == true ? kHangyeolPrimary : const Color(0xffb3261e),
                        ),
                        title: Text('${d['label']} · ${d['status']}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                        subtitle: Text('${d['detail'] ?? ''}', style: const TextStyle(fontSize: 12)),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

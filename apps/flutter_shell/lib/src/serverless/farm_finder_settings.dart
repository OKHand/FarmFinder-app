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
    this.onSaved,
  });

  final AppsScriptPlatformClient client;
  final Future<void> Function(Object) onAuthError;
  final String? googleEmail;
  final VoidCallback? onSaved;

  @override
  State<FarmFinderSettingsPage> createState() => _FarmFinderSettingsPageState();
}

class _FarmFinderSettingsPageState extends State<FarmFinderSettingsPage> {
  final Map<String, TextEditingController> _textCtrls = {};
  final Map<String, String> _choiceValues = {};
  final Map<String, bool> _clearFlags = {};

  Map<String, dynamic>? _config;
  List<Map<String, dynamic>> _statusBadges = const [];
  List<Map<String, dynamic>> _sections = const [];
  List<String> _diagnoseKeys = const [];
  Map<String, dynamic>? _logAnalysis;
  Map<String, dynamic>? _dailyReport;
  List<Map<String, dynamic>> _diagnostics = [];
  bool _busy = false;
  bool _diagnosing = false;
  bool _analyzingLogs = false;
  bool _loadingDailyReport = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final ctrl in _textCtrls.values) {
      ctrl.dispose();
    }
    super.dispose();
  }

  TextEditingController _ctrlFor(String key) {
    return _textCtrls.putIfAbsent(key, TextEditingController.new);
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
    final schema = cfg['settingsSchema'] is Map
        ? Map<String, dynamic>.from(cfg['settingsSchema'] as Map)
        : null;
    final badges = (schema?['statusBadges'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final sections = (schema?['sections'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final diagKeys = (schema?['diagnoseKeys'] as List? ?? const [])
        .map((e) => '$e'.trim())
        .where((e) => e.isNotEmpty)
        .toList();

    for (final section in sections) {
      final fields = (section['fields'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e));
      for (final field in fields) {
        final key = '${field['key'] ?? ''}'.trim();
        final type = '${field['type'] ?? 'text'}'.trim();
        if (key.isEmpty) continue;
        if (type == 'choice') {
          _choiceValues[key] = '${field['value'] ?? cfg[key] ?? ''}';
        } else if (type == 'secret') {
          _ctrlFor(key);
        } else {
          final val = field.containsKey('value')
              ? '${field['value'] ?? ''}'
              : '${cfg[key] ?? ''}';
          _ctrlFor(key).text = val;
        }
        final clearKey = '${field['clearKey'] ?? ''}'.trim();
        if (clearKey.isNotEmpty) {
          _clearFlags.putIfAbsent(clearKey, () => false);
        }
      }
    }

    setState(() {
      _config = cfg;
      _statusBadges = badges;
      _sections = sections;
      _diagnoseKeys = diagKeys;
    });
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      final params = <String, dynamic>{};
      final secretKeys = <String>[];

      for (final section in _sections) {
        final fields = (section['fields'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e));
        for (final field in fields) {
          final key = '${field['key'] ?? ''}'.trim();
          final type = '${field['type'] ?? 'text'}'.trim();
          final clearKey = '${field['clearKey'] ?? ''}'.trim();
          if (key.isEmpty) continue;

          if (type == 'choice') {
            params[key] = _choiceValues[key] ?? '${field['value'] ?? ''}';
          } else if (type == 'secret') {
            secretKeys.add(key);
            final val = _textCtrls[key]?.text.trim() ?? '';
            if (clearKey.isNotEmpty && _clearFlags[clearKey] == true) {
              params[clearKey] = true;
            } else if (val.isNotEmpty) {
              params[key] = val;
            }
          } else {
            final val = _textCtrls[key]?.text.trim() ?? '';
            if (clearKey.isNotEmpty) {
              if (_clearFlags[clearKey] == true) {
                params[clearKey] = true;
              } else if (val.isNotEmpty) {
                params[key] = val;
              }
            } else {
              params[key] = val;
            }
          }
        }
      }

      final next = await widget.client.call('farmfinder.configure', params: params);
      if (!mounted) return;
      for (final k in secretKeys) {
        _textCtrls[k]?.clear();
      }
      for (final k in _clearFlags.keys.toList()) {
        _clearFlags[k] = false;
      }
      _applyConfig(next);
      widget.onSaved?.call();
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
      final res = await widget.client.call(
        'farmfinder.diagnose',
        params: _diagnoseKeys.isNotEmpty ? {'keys': _diagnoseKeys} : const {},
      );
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
    final mapping = <String, String>{
      'recommendedDiscoverEngineOrderString': 'discoverEngineOrder',
      'recommendedEngineOrderString': 'traceEngineOrder',
      'recommendedDiscoverKeywords': 'discoverKeywords',
      'recommendedTraceKeywords': 'traceKeywords',
    };
    setState(() {
      mapping.forEach((recKey, fieldKey) {
        final val = '${recs[recKey] ?? ''}'.trim();
        if (val.isNotEmpty) {
          _ctrlFor(fieldKey).text = val;
        }
      });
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

  Widget _buildDynamicField(Map<String, dynamic> field) {
    final key = '${field['key'] ?? ''}'.trim();
    final type = '${field['type'] ?? 'text'}'.trim();
    final label = '${field['label'] ?? key}'.trim();
    final hint = field['hint'] != null ? '${field['hint']}' : null;
    final helper = field['helper'] != null ? '${field['helper']}' : null;
    final widgetKeyStr = '${field['widgetKey'] ?? ''}'.trim();
    final widgetKey = widgetKeyStr.isNotEmpty ? Key(widgetKeyStr) : null;
    final clearKey = '${field['clearKey'] ?? ''}'.trim();
    final clearLabel = '${field['clearLabel'] ?? '저장된 키 삭제'}'.trim();
    final configured = field['configured'] == true;

    if (type == 'choice') {
      final options = (field['options'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      final selectedVal = _choiceValues[key] ?? '${field['value'] ?? ''}';
      return Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          for (final opt in options)
            ChoiceChip(
              key: '${opt['widgetKey'] ?? ''}'.trim().isNotEmpty
                  ? Key('${opt['widgetKey']}'.trim())
                  : null,
              label: Text('${opt['label'] ?? opt['value'] ?? ''}'),
              selected: selectedVal == '${opt['value'] ?? ''}',
              onSelected: _busy
                  ? null
                  : (_) => setState(() => _choiceValues[key] = '${opt['value'] ?? ''}'),
            ),
        ],
      );
    }

    final isSecret = type == 'secret';
    final ctrl = _ctrlFor(key);
    final effectiveHint = hint ??
        (isSecret ? (configured ? '저장됨 (비워두면 기존 키 유지)' : '새 값 입력') : null);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          key: widgetKey,
          controller: ctrl,
          obscureText: isSecret,
          decoration: InputDecoration(
            labelText: label,
            hintText: effectiveHint,
          ),
        ),
        if (clearKey.isNotEmpty && configured)
          Row(
            children: [
              Checkbox(
                value: _clearFlags[clearKey] == true,
                onChanged: _busy
                    ? null
                    : (v) => setState(() => _clearFlags[clearKey] = v ?? false),
              ),
              Text(clearLabel, style: const TextStyle(fontSize: 12, color: kHangyeolMuted)),
            ],
          ),
        if (helper != null && helper.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              helper,
              style: const TextStyle(fontSize: 11.5, color: kHangyeolSubtle),
            ),
          ),
      ],
    );
  }

  Widget _buildLogDiagnosticsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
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

  List<Widget> _buildSchemaSections() {
    if (_sections.isEmpty) {
      if (_busy || _config == null) return const [];
      return [
        const Divider(height: 24),
        Card(
          color: kHangyeolSurface,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '관리자 설정 항목을 불러오지 못했습니다.',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: kHangyeolInk),
                ),
                const SizedBox(height: 4),
                const Text(
                  '관리자 권한으로 로그인되어 있는지 또는 서버가 최신 버전인지 확인한 뒤 다시 불러와 주세요.',
                  style: TextStyle(fontSize: 12, color: kHangyeolMuted),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _load,
                  icon: const Icon(Icons.refresh, size: 16),
                  label: const Text('설정 다시 불러오기'),
                ),
              ],
            ),
          ),
        ),
      ];
    }

    final widgets = <Widget>[];
    var logSectionInserted = false;

    for (final section in _sections) {
      final sectionId = '${section['id'] ?? ''}'.trim();
      final title = '${section['title'] ?? ''}'.trim();
      final fields = (section['fields'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();

      if (sectionId == 'secrets' && !logSectionInserted) {
        widgets.add(_buildLogDiagnosticsSection());
        logSectionInserted = true;
      }

      widgets.add(const Divider(height: 24));
      if (title.isNotEmpty) {
        widgets.add(Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)));
        widgets.add(const SizedBox(height: 8));
      }
      for (var i = 0; i < fields.length; i++) {
        if (i > 0) widgets.add(const SizedBox(height: 10));
        widgets.add(_buildDynamicField(fields[i]));
      }
    }

    if (!logSectionInserted) {
      widgets.add(_buildLogDiagnosticsSection());
    }
    return widgets;
  }

  @override
  Widget build(BuildContext context) {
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
                if (_statusBadges.isNotEmpty) ...[
                  const Text(
                    '연결 상태 (조회 시 외부 API를 자동 호출하지 않습니다)',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: kHangyeolInk),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final badge in _statusBadges)
                        _statusBadge('${badge['label'] ?? badge['key'] ?? ''}', badge['ok'] == true),
                    ],
                  ),
                ],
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
                ..._buildSchemaSections(),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        key: const Key('ff-settings-save'),
                        onPressed: _busy || _sections.isEmpty ? null : _save,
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

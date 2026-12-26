import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:url_launcher/url_launcher.dart';
import 'serverless/auth_browser.dart';
import 'serverless/client.dart';
import 'serverless/farm_finder.dart';
import 'serverless/farm_finder_settings.dart';
import 'ui/hangyeol_theme.dart';

abstract class SessionVault {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class SecureSessionVault implements SessionVault {
  final _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );
  @override
  Future<String?> read(String key) => _storage.read(key: key);
  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);
  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

class FarmFinderApp extends StatelessWidget {
  const FarmFinderApp({
    super.key,
    required this.apiUrl,
    this.client,
    this.vault,
    this.launch,
  });

  final String apiUrl;
  final AppsScriptPlatformClient? client;
  final SessionVault? vault;
  final Future<bool> Function(Uri)? launch;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'FarmFinder',
        debugShowCheckedModeBanner: false,
        locale: const Locale('ko'),
        supportedLocales: const [Locale('ko')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: buildHangyeolTheme(),
        home: _FarmFinderAuthHome(
          apiUrl: apiUrl,
          client: client,
          vault: vault,
          launch: launch,
        ),
      );
}

class _FarmFinderAuthHome extends StatefulWidget {
  const _FarmFinderAuthHome({
    required this.apiUrl,
    this.client,
    this.vault,
    this.launch,
  });

  final String apiUrl;
  final AppsScriptPlatformClient? client;
  final SessionVault? vault;
  final Future<bool> Function(Uri)? launch;

  @override
  State<_FarmFinderAuthHome> createState() => _FarmFinderAuthHomeState();
}

class _FarmFinderAuthHomeState extends State<_FarmFinderAuthHome>
    with WidgetsBindingObserver {
  AppsScriptPlatformClient? _client;
  late SessionVault _vault;
  Map<String, dynamic>? _user;
  GoogleDeviceLogin? _attempt;
  Timer? _timer;
  bool _busy = false;
  bool _polling = false;
  bool _openingSheet = false;
  int _configRefreshToken = 0;
  String? _cachedSheetUrl;
  DateTime? _lastAuthRefreshAt;
  String _error = '';

  String _userCacheKey(AppsScriptPlatformClient client) => '${client.storageKey}.user';

  Future<void> _saveCachedUser(
    AppsScriptPlatformClient client,
    Map<String, dynamic> user, {
    String? expectedToken,
  }) async {
    if (expectedToken != null && client.token != expectedToken) return;
    if (client.token == null) return;
    try {
      await _vault.write(_userCacheKey(client), jsonEncode(user));
    } catch (_) {}
  }

  Future<Map<String, dynamic>?> _readCachedUser(AppsScriptPlatformClient client) async {
    try {
      final raw = await _vault.read(_userCacheKey(client));
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is Map && (decoded['email'] as String?)?.isNotEmpty == true) {
        return Map<String, dynamic>.from(decoded);
      }
    } catch (_) {}
    return null;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _vault = widget.vault ?? SecureSessionVault();
    try {
      _client = widget.client ?? AppsScriptPlatformClient(Uri.parse(widget.apiUrl));
      _restore();
    } catch (_) {
      _error = '회사 연결 주소가 설정되지 않은 빌드입니다.';
    }
  }

  Future<void> _restore() async {
    final client = _client!;
    setState(() => _busy = true);
    try {
      final results = await Future.wait<dynamic>([
        _vault.read(client.storageKey),
        _readCachedUser(client),
      ]);
      final savedToken = results[0] as String?;
      client.token = savedToken;
      final cachedUser = results[1] as Map<String, dynamic>?;
      if (savedToken != null) {
        if (cachedUser != null) {
          if (mounted) {
            setState(() {
              _user = cachedUser;
              _busy = false;
            });
          }
          unawaited(_refreshUser(force: true, silentNetworkError: true));
          return;
        }
        final user = await client.me();
        _lastAuthRefreshAt = DateTime.now();
        unawaited(_saveCachedUser(client, user, expectedToken: savedToken));
        if (mounted) {
          setState(() => _user = user);
        }
      }
    } catch (error) {
      await _handle(error);
    } finally {
      if (mounted && _busy) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _handle(Object error) async {
    if (error is PlatformAuthFailure &&
        const {'AUTH_REQUIRED', 'SESSION_EXPIRED', 'ACCESS_DENIED', 'IDENTITY_CHANGED'}
            .contains(error.code)) {
      _client?.token = null;
      _cachedSheetUrl = null;
      try {
        if (_client != null) {
          await _vault.delete(_client!.storageKey);
          await _vault.delete(_userCacheKey(_client!));
        }
      } catch (_) {}
      if (mounted) {
        setState(() {
          _user = null;
          _attempt = null;
        });
      }
    }
    if (mounted) {
      setState(
        () => _error = error is PlatformAuthFailure
            ? error.message
            : '기기의 로그인 정보를 처리하지 못했습니다. 다시 시도해 주세요.',
      );
    }
  }

  Future<void> _start() async {
    if (_busy || _client == null) return;
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      final attempt = await _client!.startLogin();
      if (!mounted) return;
      setState(() => _attempt = attempt);
      _timer?.cancel();
      _timer = Timer.periodic(const Duration(seconds: 5), (_) => _poll());
      await _openLogin(attempt);
    } catch (error) {
      await _handle(error);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _openLogin(GoogleDeviceLogin attempt) async {
    if (DateTime.now().isAfter(attempt.expiresAt)) {
      _cancel();
      if (mounted) {
        setState(() => _error = '로그인 요청이 만료되었습니다. 다시 시작해 주세요.');
      }
      return;
    }
    if (mounted) {
      setState(() => _error = '');
    }
    try {
      final opened = await (widget.launch?.call(attempt.browserUrl) ??
          openIsolatedLoginBrowser(attempt.browserUrl));
      if (!opened) {
        throw PlatformAuthFailure(
          'BROWSER_UNAVAILABLE',
          'Google 로그인 창을 열지 못했습니다. “로그인 창 다시 열기”를 눌러 주세요.',
        );
      }
    } catch (error) {
      await _handle(error);
    }
  }

  Future<void> _poll() async {
    final attempt = _attempt;
    if (attempt == null || _polling || _client == null) return;
    if (DateTime.now().isAfter(attempt.expiresAt)) {
      _cancel();
      if (mounted) {
        setState(() => _error = '로그인 요청이 만료되었습니다. 다시 시작해 주세요.');
      }
      return;
    }
    _polling = true;
    try {
      final user = await _client!.poll(attempt);
      if (!mounted || _attempt != attempt) {
        _client!.token = null;
        return;
      }
      if (user != null) {
        final newToken = _client!.token!;
        await _vault.write(_client!.storageKey, newToken);
        unawaited(_saveCachedUser(_client!, user, expectedToken: newToken));
        _lastAuthRefreshAt = DateTime.now();
        _timer?.cancel();
        setState(() {
          _user = user;
          _attempt = null;
          _error = '';
        });
      }
    } catch (error) {
      await _handle(error);
      if (error is PlatformAuthFailure &&
          const {'LOGIN_EXPIRED', 'ACCESS_DENIED'}.contains(error.code)) {
        _cancel();
      }
    } finally {
      _polling = false;
    }
  }

  void _cancel() {
    _timer?.cancel();
    if (mounted) {
      setState(() => _attempt = null);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_attempt != null) {
        _poll();
      } else if (_user != null) {
        _refreshUser(silentNetworkError: true);
      }
    }
  }

  Future<void> _refreshUser({bool force = false, bool silentNetworkError = false}) async {
    final client = _client;
    if (client == null) return;
    final token = client.token;
    if (token == null) return;
    if (!force &&
        _lastAuthRefreshAt != null &&
        DateTime.now().difference(_lastAuthRefreshAt!) < const Duration(seconds: 60)) {
      return;
    }
    try {
      final user = await client.me();
      _lastAuthRefreshAt = DateTime.now();
      unawaited(_saveCachedUser(client, user, expectedToken: token));
      if (mounted && token == client.token) {
        final userChanged = jsonEncode(_user) != jsonEncode(user);
        if (userChanged || _error.isNotEmpty) {
          setState(() {
            _user = user;
            _error = '';
          });
        }
      }
    } catch (error) {
      if (token == client.token) {
        final isAuthRevoked = error is PlatformAuthFailure &&
            const {'AUTH_REQUIRED', 'SESSION_EXPIRED', 'ACCESS_DENIED', 'IDENTITY_CHANGED'}
                .contains(error.code);
        if (isAuthRevoked || !silentNetworkError || _user == null) {
          await _handle(error);
        }
      }
    }
  }

  Future<void> _logout() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _client!.logout();
      _cachedSheetUrl = null;
      if (mounted) {
        setState(() {
          _user = null;
          _error = '';
        });
      }
      await _vault.delete(_client!.storageKey);
      await _vault.delete(_userCacheKey(_client!));
    } catch (error) {
      await _handle(error);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _openSettings() async {
    final client = _client;
    if (client == null) return;
    var savedAny = false;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => FarmFinderSettingsPage(
          client: client,
          onAuthError: _handle,
          googleEmail: _user?['email'] as String?,
          onSaved: () {
            savedAny = true;
            _cachedSheetUrl = null;
          },
        ),
      ),
    );
    if (mounted && savedAny) {
      setState(() => _configRefreshToken++);
    }
  }

  Future<void> _openSavedSheet() async {
    final client = _client;
    if (client == null || _openingSheet) return;
    setState(() => _openingSheet = true);
    try {
      var rawUrl = (_cachedSheetUrl ?? '').trim();
      if (rawUrl.isEmpty) {
        final cfg = await client.call('farmfinder.config');
        if (!mounted) return;
        rawUrl = (cfg['sheetUrl'] as String?)?.trim() ?? '';
        if (rawUrl.isNotEmpty) _cachedSheetUrl = rawUrl;
      }
      final uri = Uri.tryParse(rawUrl);
      if (uri == null || uri.scheme != 'https' || uri.host != 'docs.google.com') {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('저장 시트 주소를 확인하지 못했습니다.')),
        );
        return;
      }
      final opened = await (widget.launch?.call(uri) ??
          launchUrl(uri, mode: LaunchMode.externalApplication));
      if (!opened && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('저장 시트를 열지 못했습니다. 브라우저 설정을 확인해 주세요.')),
        );
      }
    } catch (error) {
      await _handle(error);
    } finally {
      if (mounted) {
        setState(() => _openingSheet = false);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    if (widget.client == null) {
      _client?.close();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = _user;
    final attempt = _attempt;
    if (user == null) {
      return Scaffold(
        appBar: AppBar(
          title: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.travel_explore, size: 20, color: kHangyeolPrimary),
              SizedBox(width: 6),
              Text('FarmFinder'),
            ],
          ),
        ),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.travel_explore, size: 56, color: kHangyeolPrimary),
                    const SizedBox(height: 18),
                    const Text(
                      'FarmFinder 로그인',
                      style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      '한결씨드 직원 Google 계정으로 로그인합니다. 기존 앱과 API·캐시·시트 설정을 공유합니다.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 20),
                    if (attempt != null) ...[
                      const Text(
                        '브라우저에서 회사 Google 계정을 확인하고\n아래 2자리 번호를 눌러 승인해 주세요.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      Container(
                        key: const Key('login-match-code'),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        decoration: BoxDecoration(
                          color: const Color(0xffe7efe9),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: SelectableText(
                          attempt.userCode,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 36,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 6,
                            color: kHangyeolPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        '번호를 직접 입력할 필요 없이 같은 숫자 버튼을 누른 뒤\n앱으로 돌아오면 연결됩니다.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      FilledButton(onPressed: _poll, child: const Text('로그인 확인')),
                      TextButton(
                        onPressed: () => _openLogin(attempt),
                        child: const Text('로그인 창 다시 열기'),
                      ),
                      TextButton(onPressed: _cancel, child: const Text('로그인 취소')),
                      ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        title: const Text(
                          '로그인 화면이 열리지 않나요?',
                          style: TextStyle(fontSize: 14),
                        ),
                        children: [
                          const Text(
                            '“현재 파일을 열 수 없습니다”가 나오면 Chrome을 최신 버전으로 업데이트한 뒤 다시 시도하거나, 주소를 복사해 Chrome 시크릿·Edge InPrivate·삼성 인터넷 비밀 모드에서 여세요. 회사 Google 계정 하나로 로그인한 뒤 위 2자리 번호를 눌러 주세요.',
                            style: TextStyle(fontSize: 13),
                          ),
                          TextButton.icon(
                            key: const Key('copy-google-login-url'),
                            onPressed: () async {
                              await Clipboard.setData(
                                ClipboardData(text: attempt.url.toString()),
                              );
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('로그인 주소를 복사했습니다. 다른 브라우저에서 열어 주세요.'),
                                  ),
                                );
                              }
                            },
                            icon: const Icon(Icons.copy_outlined),
                            label: const Text('로그인 주소 복사'),
                          ),
                        ],
                      ),
                    ] else
                      FilledButton.icon(
                        key: const Key('google-login'),
                        onPressed: _busy || _client == null ? null : _start,
                        icon: const Icon(Icons.login),
                        label: Text(_busy ? '확인 중…' : 'Google 로그인'),
                      ),
                    if (_error.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Text(
                        _error,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Theme.of(context).colorScheme.error),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    final perms = (user['permissions'] as List? ?? []);
    final manage = perms.contains('staff.manage');
    final canWrite = perms.contains('records.writeOwn');
    final roleLabel = const {
          'owner': '최초 관리자',
          'admin': '관리자',
          'member': '직원',
          'viewer': '조회자',
        }[user['role']] ??
        '${user['role'] ?? ''}';

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 54,
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: kHangyeolDivider),
        ),
        titleSpacing: 14,
        title: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.travel_explore, size: 20, color: kHangyeolPrimary),
                SizedBox(width: 6),
                Text('FarmFinder'),
              ],
            ),
            const SizedBox(height: 1),
            Text(
              '${user['email']} · $roleLabel',
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w400,
                color: kHangyeolMuted,
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(top: 16, right: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  key: const Key('open-farmfinder-sheet'),
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(minWidth: 36, minHeight: 32),
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  tooltip: '저장 시트 열기',
                  onPressed: _openingSheet ? null : _openSavedSheet,
                  icon: const Icon(Icons.table_chart_outlined, size: 20),
                ),
                if (manage)
                  IconButton(
                    key: const Key('open-farmfinder-settings'),
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(minWidth: 36, minHeight: 32),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    tooltip: '농가 찾기 API·시트 설정',
                    onPressed: _openSettings,
                    icon: const Icon(Icons.settings_outlined, size: 20),
                  ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(minWidth: 36, minHeight: 32),
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  tooltip: '계정·권한 새로 확인',
                  onPressed: () => _refreshUser(force: true),
                  icon: const Icon(Icons.refresh, size: 20),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(minWidth: 36, minHeight: 32),
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  tooltip: '로그아웃',
                  onPressed: _busy ? null : _logout,
                  icon: const Icon(Icons.logout, size: 20),
                ),
              ],
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (_error.isNotEmpty)
              Padding(
                padding: const EdgeInsets.all(6),
                child: Text(
                  _error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            Expanded(
              child: FarmFinderPage(
                key: ValueKey('farmfinder-${user['email']}'),
                client: _client!,
                onAuthError: _handle,
                canWrite: canWrite,
                canManage: manage,
                configRefreshToken: _configRefreshToken,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

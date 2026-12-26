import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:farmfinder_app/src/app.dart';
import 'package:farmfinder_app/src/serverless/client.dart';

class _MemoryVault implements SessionVault {
  final Map<String, String> store = {};
  @override
  Future<String?> read(String key) async => store[key];
  @override
  Future<void> write(String key, String value) async => store[key] = value;
  @override
  Future<void> delete(String key) async => store.remove(key);
}

class _StubClient extends AppsScriptPlatformClient {
  _StubClient({required this.role})
      : super(Uri.parse('https://script.google.com/macros/s/shared-api/exec'));

  final String role;
  final List<String> actions = [];
  bool approved = false;

  @override
  Future<Map<String, dynamic>> call(
    String action, {
    Map<String, dynamic>? params,
    bool authenticated = true,
  }) async {
    actions.add(action);
    switch (action) {
      case 'auth.start':
        return {
          'deviceCode': 'a' * 64,
          'userCode': '42',
          'verificationUrl':
              'https://script.google.com/macros/s/shared-login/exec?device=${'a' * 64}',
          'expiresAt': DateTime.now().add(const Duration(minutes: 5)).millisecondsSinceEpoch,
        };
      case 'auth.poll':
        if (!approved) return {'status': 'pending'};
        return {
          'status': 'approved',
          'token': 'b' * 64,
          'user': _userPayload(),
        };
      case 'auth.me':
        return {'user': _userPayload()};
      case 'auth.logout':
        return {'ok': true};
      case 'farmfinder.config':
        return {
          'googleSheetId': '1AutoManagedSheetId_1234567890abcdef',
          'googleSheetTab': '탐색결과',
          'sheetUrl':
              'https://docs.google.com/spreadsheets/d/1AutoManagedSheetId_1234567890abcdef/edit',
          'geminiModel': 'gemini-4-hydrogen',
          'groqModel': 'openai/gpt-oss-20b',
          'webhookConfigured': false,
          'managedSheetConfigured': true,
          'canWrite': role != 'viewer',
          'envStatus': {
            'gemini': true,
            'groq': true,
            'naver': true,
            'serper': false,
            'tavily': true,
            'duckduckgo': true,
            'searxng': false,
            'gap': true,
            'juso': true,
            'sheets': true,
          },
        };
      default:
        return {};
    }
  }

  Map<String, dynamic> _userPayload() {
    final perms = switch (role) {
      'owner' => ['erp.read', 'records.writeOwn', 'staff.manage', 'staff.manageAdmins'],
      'admin' => ['erp.read', 'records.writeOwn', 'staff.manage'],
      'member' => ['erp.read', 'records.writeOwn'],
      _ => ['erp.read'],
    };
    return {
      'email': '$role@hangyeolseed.com',
      'name': '테스트 $role',
      'role': role,
      'active': true,
      'permissions': perms,
    };
  }
}

void main() {
  test('standalone client uses dedicated farmfinder.session storageKey prefix', () {
    final client = AppsScriptPlatformClient(
      Uri.parse('https://script.google.com/macros/s/shared-api/exec'),
    );
    addTearDown(client.close);
    expect(client.storageKey, startsWith('farmfinder.session.'));
  });

  testWidgets('Google device login restores directly into FarmFinder workspace and supports logout',
      (tester) async {
    final client = _StubClient(role: 'admin');
    final vault = _MemoryVault();
    Uri? openedUrl;

    await tester.pumpWidget(
      FarmFinderApp(
        apiUrl: client.url.toString(),
        client: client,
        vault: vault,
        launch: (uri) async {
          openedUrl = uri;
          return true;
        },
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('FarmFinder 로그인'), findsOneWidget);
    expect(find.byKey(const Key('google-login')), findsOneWidget);

    await tester.tap(find.byKey(const Key('google-login')));
    await tester.pumpAndSettle();

    expect(openedUrl?.host, 'accounts.google.com');
    expect(find.byKey(const Key('login-match-code')), findsOneWidget);
    expect(find.text('42'), findsOneWidget);

    client.approved = true;
    await tester.tap(find.text('로그인 확인'));
    await tester.pumpAndSettle();

    expect(vault.store[client.storageKey], 'b' * 64);
    expect(find.text('admin@hangyeolseed.com · 관리자'), findsOneWidget);
    expect(find.byKey(const Key('open-farmfinder-sheet')), findsOneWidget);
    expect(find.byKey(const Key('open-farmfinder-settings')), findsOneWidget);
    expect(find.byKey(const Key('farmfinder-open-settings')), findsNothing);
    expect(
      tester.getTopLeft(find.byKey(const Key('open-farmfinder-sheet'))).dx,
      lessThan(tester.getTopLeft(find.byKey(const Key('open-farmfinder-settings'))).dx),
    );
    expect(find.byKey(const Key('ff-region')), findsOneWidget);
    expect(find.byKey(const Key('ff-discover-btn')), findsOneWidget);

    await tester.tap(find.byKey(const Key('open-farmfinder-sheet')));
    await tester.pumpAndSettle();
    expect(
      openedUrl?.toString(),
      'https://docs.google.com/spreadsheets/d/1AutoManagedSheetId_1234567890abcdef/edit',
    );

    await tester.tap(find.byTooltip('로그아웃'));
    await tester.pumpAndSettle();

    expect(vault.store.containsKey(client.storageKey), isFalse);
    expect(find.text('FarmFinder 로그인'), findsOneWidget);
  });

  testWidgets('viewer session hides admin settings button and opens read-only FarmFinder',
      (tester) async {
    final client = _StubClient(role: 'viewer');
    final vault = _MemoryVault()..store[client.storageKey] = 'c' * 64;

    await tester.pumpWidget(
      FarmFinderApp(
        apiUrl: client.url.toString(),
        client: client,
        vault: vault,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('viewer@hangyeolseed.com · 조회자'), findsOneWidget);
    expect(find.byKey(const Key('open-farmfinder-sheet')), findsOneWidget);
    expect(find.byKey(const Key('open-farmfinder-settings')), findsNothing);
    expect(find.byKey(const Key('farmfinder-open-settings')), findsNothing);
    expect(find.byKey(const Key('ff-region')), findsOneWidget);
    final discoverBtn = tester.widget<FilledButton>(find.byKey(const Key('ff-discover-btn')));
    expect(discoverBtn.onPressed, isNull);
  });

  testWidgets('cached user profile mounts workspace immediately while auth.me revalidates in background',
      (tester) async {
    final meGate = Completer<Map<String, dynamic>>();
    final baseClient = _StubClient(role: 'admin');
    final client = _DelayedMeClient(baseClient, meGate);
    final vault = _MemoryVault()
      ..store[client.storageKey] = 'd' * 64
      ..store['${client.storageKey}.user'] = jsonEncode({
        'email': 'admin@hangyeolseed.com',
        'name': '테스트 admin',
        'role': 'admin',
        'active': true,
        'permissions': ['erp.read', 'records.writeOwn', 'staff.manage'],
      });

    await tester.pumpWidget(
      FarmFinderApp(
        apiUrl: client.url.toString(),
        client: client,
        vault: vault,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // Workspace is already visible before auth.me resolves
    expect(find.text('admin@hangyeolseed.com · 관리자'), findsOneWidget);
    expect(find.byKey(const Key('ff-region')), findsOneWidget);

    // If background revalidation fails with SESSION_EXPIRED, user is returned to login
    meGate.completeError(PlatformAuthFailure('SESSION_EXPIRED', '로그인이 만료되었습니다.'));
    await tester.pumpAndSettle();

    expect(find.text('FarmFinder 로그인'), findsOneWidget);
    expect(vault.store.containsKey(client.storageKey), isFalse);
    expect(vault.store.containsKey('${client.storageKey}.user'), isFalse);
  });

  testWidgets('transient offline background refresh keeps workspace clean and manual refresh bypasses 60s throttle',
      (tester) async {
    final baseClient = _StubClient(role: 'member');
    var meCalls = 0;
    var failNext = true;
    final client = _ProgrammableMeClient(baseClient, () async {
      meCalls++;
      if (failNext) {
        throw PlatformAuthFailure('CONNECTION_FAILED', '인터넷 연결을 확인하고 다시 시도해 주세요.');
      }
      return {
        'user': {
          'email': 'member@hangyeolseed.com',
          'name': '테스트 직원',
          'role': 'admin',
          'active': true,
          'permissions': ['erp.read', 'records.writeOwn', 'staff.manage'],
        },
      };
    });
    final vault = _MemoryVault()
      ..store[client.storageKey] = 'e' * 64
      ..store['${client.storageKey}.user'] = jsonEncode({
        'email': 'member@hangyeolseed.com',
        'name': '테스트 직원',
        'role': 'member',
        'active': true,
        'permissions': ['erp.read', 'records.writeOwn'],
      });

    await tester.pumpWidget(
      FarmFinderApp(
        apiUrl: client.url.toString(),
        client: client,
        vault: vault,
      ),
    );
    await tester.pumpAndSettle();

    // Background offline refresh failure on optimistic cached session does not stick a red error banner
    expect(meCalls, 1);
    expect(find.text('member@hangyeolseed.com · 직원'), findsOneWidget);
    expect(find.text('인터넷 연결을 확인하고 다시 시도해 주세요.'), findsNothing);

    // Manual toolbar refresh while still offline DOES show the error banner
    await tester.tap(find.byTooltip('계정·권한 새로 확인'));
    await tester.pumpAndSettle();
    expect(meCalls, 2);
    expect(find.text('인터넷 연결을 확인하고 다시 시도해 주세요.'), findsOneWidget);

    // Network recovers: manual toolbar refresh within 60s bypasses throttle, updates role, and clears error banner
    failNext = false;
    await tester.tap(find.byTooltip('계정·권한 새로 확인'));
    await tester.pumpAndSettle();
    expect(meCalls, 3);
    expect(find.text('member@hangyeolseed.com · 관리자'), findsOneWidget);
    expect(find.text('인터넷 연결을 확인하고 다시 시도해 주세요.'), findsNothing);
  });
}

class _DelayedMeClient extends AppsScriptPlatformClient {
  _DelayedMeClient(this._delegate, this._meGate) : super(_delegate.url);
  final _StubClient _delegate;
  final Completer<Map<String, dynamic>> _meGate;

  @override
  Future<Map<String, dynamic>> call(
    String action, {
    Map<String, dynamic>? params,
    bool authenticated = true,
  }) {
    if (action == 'auth.me') return _meGate.future;
    return _delegate.call(action, params: params, authenticated: authenticated);
  }
}

class _ProgrammableMeClient extends AppsScriptPlatformClient {
  _ProgrammableMeClient(this._delegate, this._onMe) : super(_delegate.url);
  final _StubClient _delegate;
  final Future<Map<String, dynamic>> Function() _onMe;

  @override
  Future<Map<String, dynamic>> call(
    String action, {
    Map<String, dynamic>? params,
    bool authenticated = true,
  }) {
    if (action == 'auth.me') return _onMe();
    return _delegate.call(action, params: params, authenticated: authenticated);
  }
}

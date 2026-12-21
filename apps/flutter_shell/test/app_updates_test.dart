import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:farmfinder_app/src/serverless/app_updates.dart';
import 'package:farmfinder_app/src/serverless/client.dart';
import 'package:farmfinder_app/src/serverless/farm_finder_settings.dart';

class _FakeUpdateClient extends AppsScriptPlatformClient {
  _FakeUpdateClient({this.release})
      : super(Uri.parse('https://script.google.com/macros/s/ff-upd/exec'));

  Map<String, dynamic>? release;
  final List<({String action, Map<String, dynamic>? params})> calls = [];

  @override
  Future<Map<String, dynamic>> call(
    String action, {
    Map<String, dynamic>? params,
    bool authenticated = true,
  }) async {
    calls.add((action: action, params: params));
    if (action == 'farmfinder.updates.check') {
      return {'release': release};
    }
    if (action == 'farmfinder.config') {
      return {
        'googleSheetId': '1AutoManagedSheetId_1234567890abcdef',
        'googleSheetTab': '탐색결과',
        'sheetUrl': 'https://docs.google.com/spreadsheets/d/1AutoManagedSheetId_1234567890abcdef/edit',
        'geminiModel': 'gemini-4-hydrogen',
        'groqModel': 'openai/gpt-oss-20b',
        'webhookConfigured': false,
        'managedSheetConfigured': true,
        'canWrite': true,
        'envStatus': {'gemini': true, 'gap': true, 'juso': true, 'sheets': true},
        'settingsSchema': {
          'statusBadges': [
            {'key': 'gemini', 'label': 'Gemini', 'ok': true},
            {'key': 'sheets', 'label': '시트 웹훅', 'ok': true},
          ],
          'sections': const [],
          'diagnoseKeys': const [],
        },
      };
    }
    return {};
  }
}

Map<String, dynamic> _sampleRelease({
  String platform = 'android',
  String version = '1.0.1',
  int build = 2,
  bool withDrive = false,
}) {
  final file = platform == 'android' ? 'farmfinder-android.apk' : 'farmfinder-windows.zip';
  final tag = 'v$version-b$build';
  return {
    'platform': platform,
    'version': version,
    'build': build,
    'bytes': 12345678,
    'sha256': 'a' * 64,
    'commit': 'b' * 40,
    'downloadUrl': 'https://github.com/OKHand/FarmFinder-app/releases/download/$tag/$file',
    'releaseUrl': 'https://github.com/OKHand/FarmFinder-app/releases/tag/$tag',
    'publishedAt': '2026-12-08T00:00:00Z',
    'notes': '새 버전 업데이트 테스트',
    if (withDrive) ...{
      'driveFileId': '1uXRa5xNAZjpg_on3figofTldEPoTYapN',
      'driveFolderId': '19Nebx9Mc5oWqOMNBDuQ_2RLDy537x5jo',
      'driveDownloadUrl': 'https://drive.google.com/uc?export=download&id=1uXRa5xNAZjpg_on3figofTldEPoTYapN',
      'drivePageUrl': 'https://drive.google.com/file/d/1uXRa5xNAZjpg_on3figofTldEPoTYapN/view',
    },
  };
}

void main() {
  test('AppUpdateRelease.parse accepts official FarmFinder GitHub & Drive URLs and rejects invalid ones', () {
    final gh = AppUpdateRelease.parse(_sampleRelease(platform: 'windows'), UpdatePlatform.windows);
    expect(gh.isDrive, isFalse);
    expect(gh.download.host, 'github.com');
    expect(gh.newerThan(const InstalledAppBuild(version: '1.0.0', build: 1)), isTrue);
    expect(gh.newerThan(const InstalledAppBuild(version: '1.0.1', build: 2)), isFalse);

    final drv = AppUpdateRelease.parse(
      _sampleRelease(platform: 'android', withDrive: true),
      UpdatePlatform.android,
    );
    expect(drv.isDrive, isTrue);
    expect(drv.download.host, 'drive.google.com');

    expect(
      () => AppUpdateRelease.parse(
        {
          ..._sampleRelease(platform: 'android'),
          'downloadUrl': 'https://github.com/OKHand/Hangyeol/releases/download/v1/hangyeol-online.apk',
        },
        UpdatePlatform.android,
      ),
      throwsA(isA<PlatformAuthFailure>()),
    );
  });

  testWidgets('AppUpdatePage checks farmfinder.updates.check and opens Drive download with authuser',
      (tester) async {
    final client = _FakeUpdateClient(
      release: _sampleRelease(platform: 'android', version: '1.0.1', build: 2, withDrive: true),
    );
    Uri? launched;

    await tester.pumpWidget(
      MaterialApp(
        home: AppUpdatePage(
          client: client,
          onAuthError: (_) async {},
          platform: UpdatePlatform.android,
          installed: const InstalledAppBuild(version: '1.0.0', build: 1),
          googleEmail: 'hangyeolseed@gmail.com',
          launch: (uri) async {
            launched = uri;
            return true;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(client.calls.single.action, 'farmfinder.updates.check');
    expect(find.byKey(const Key('update-status')), findsOneWidget);
    expect(find.text('새 버전이 있습니다.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('update-download')));
    await tester.pumpAndSettle();
    expect(launched?.queryParameters['authuser'], 'hangyeolseed@gmail.com');
    expect(launched?.queryParameters['id'], '1uXRa5xNAZjpg_on3figofTldEPoTYapN');
  });

  testWidgets('FarmFinderSettingsPage places app update tile at the very top and opens AppUpdatePage',
      (tester) async {
    final client = _FakeUpdateClient();

    await tester.pumpWidget(
      MaterialApp(
        home: FarmFinderSettingsPage(
          client: client,
          onAuthError: (_) async {},
          googleEmail: 'hangyeolseed@gmail.com',
        ),
      ),
    );
    await tester.pumpAndSettle();

    final updateTile = find.byKey(const Key('settings-app-update'));
    expect(updateTile, findsOneWidget);
    expect(
      tester.getTopLeft(updateTile).dy,
      lessThan(tester.getTopLeft(find.text('연결 상태 (조회 시 외부 API를 자동 호출하지 않습니다)')).dy),
    );

    await tester.tap(updateTile);
    await tester.pumpAndSettle();
    expect(find.text('앱 업데이트'), findsWidgets);
  });
}

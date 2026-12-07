# FarmFinder (Standalone Windows & Android App)

한결씨드 농가·작목반 탐색기(`FarmFinder`) 기능을 독립 실행형 Windows / Android 앱으로 분리한 Flutter 클라이언트입니다.

## 주요 특징
- **완전한 기능 복제**: 1차 지역·품목 대표 조직 탐색, 2차 농가/작목반 주소·연락처 심층 추적, 순차 검색 대기열(Phase 1 Queue), GAP/VWorld/행안부 주소 검증, API 키·검색 키워드 설정 및 진단, Google 시트 저장.
- **기존 백엔드·캐시·시트 100% 공유**: `한결씨드 온라인`과 동일한 Apps Script 백엔드(`APPS_SCRIPT_API_URL`)에 연결하여 직원 Google 로그인, 서버 API 키, `CacheService` 검색 캐시, 전용 Google 시트(`FarmFinder 탐색결과`)를 그대로 공유합니다.
- **독립 설치 및 세션 격리**:
  - Android 패키지 ID: `com.hangyeolseed.farmfinder` (전용 릴리즈 서명 키 적용, `한결씨드 온라인`과 동시 설치 가능)
  - Windows 실행 파일: `FarmFinder/farmfinder.exe` (독립 세션 키 `farmfinder.session.*` 사용)
- **클라이언트 전용 공개 저장소**: 서버 코드, API 키, 서명 키스토어 등 비밀 정보는 저장소에 포함되지 않습니다.

## GitHub Actions 빌드
1. **PR / Push 검증** ([`.github/workflows/checks.yml`](.github/workflows/checks.yml)): `flutter analyze` 및 `flutter test` 실행
2. **릴리즈 패키징 및 배포** ([`.github/workflows/build-packages.yml`](.github/workflows/build-packages.yml)):
   - Android 서명 릴리즈 APK (`farmfinder-android.apk`)
   - Windows 포터블 ZIP (`farmfinder-windows.zip`)
   - GitHub Releases 자동 게시 및 `SHA256SUMS.txt` 첨부

param([Parameter(Mandatory=$true)][string]$OutputDirectory)
$ErrorActionPreference = 'Stop'
$project = Split-Path $PSScriptRoot -Parent
$release = Join-Path $project 'build/windows/x64/runner/Release'
if (-not (Test-Path (Join-Path $release 'farmfinder.exe'))) { throw 'FarmFinder Windows executable was not built.' }

$bundle = Join-Path $OutputDirectory 'FarmFinder'
New-Item $bundle -ItemType Directory -Force | Out-Null
Copy-Item (Join-Path $release '*') $bundle -Recurse -Force

# Bundle Microsoft's redistributable CRT app-locally for ordinary Windows PCs.
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
$vsRoot = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if ($LASTEXITCODE -ne 0 -or -not $vsRoot) { throw 'Visual C++ runtime location is unavailable.' }
$versions = Get-ChildItem (Join-Path $vsRoot 'VC/Redist/MSVC') -Directory | Where-Object { $_.Name -match '^\d+\.\d+\.\d+' } | Sort-Object { [version]$_.Name } -Descending
$crt = $null
foreach ($version in $versions) {
  $candidate = Join-Path $version.FullName 'x64/Microsoft.VC143.CRT'
  if (Test-Path $candidate) { $crt = $candidate; break }
}
if (-not $crt) { throw 'VS2022 x64 redistributable runtime was not found.' }
Copy-Item (Join-Path $crt '*.dll') $bundle -Force

foreach ($required in @('flutter_windows.dll','msvcp140.dll','vcruntime140.dll','vcruntime140_1.dll','data')) {
  if (-not (Test-Path (Join-Path $bundle $required))) { throw "Missing portable runtime: $required" }
}

$nativeFiles = Get-ChildItem $bundle -File | Where-Object { $_.Extension -in @('.exe','.dll') }
foreach ($file in $nativeFiles) {
  $reader = [IO.BinaryReader]::new([IO.File]::OpenRead($file.FullName))
  try {
    if ($reader.ReadUInt16() -ne 0x5a4d) { throw "Invalid native binary: $($file.Name)" }
    $reader.BaseStream.Position = 0x3c
    $offset = $reader.ReadUInt32()
    $reader.BaseStream.Position = $offset
    if ($reader.ReadUInt32() -ne 0x00004550 -or $reader.ReadUInt16() -ne 0x8664) { throw "Non-x64 native binary: $($file.Name)" }
  } finally { $reader.Dispose() }
}

$readme = @'
FarmFinder · Windows 10/11 64비트 (독립 실행형)

1. ZIP 파일을 마우스 오른쪽 버튼으로 눌러 '모두 압축 풀기'를 선택합니다.
2. FarmFinder 폴더 안의 farmfinder.exe를 실행합니다.
3. Google 로그인 -> 별도 Edge InPrivate 창에서 회사 계정 로그인 -> 앱에 표시된 2자리 번호 선택 -> 앱 복귀로 진행합니다.

- 기존 '한결씨드 온라인' 앱과 동일한 서버 API, Google 로그인 계정, API 키, 검색 캐시, Google 시트 저장소를 공유합니다.
- 실행 파일만 따로 옮기지 마시고, 옆의 DLL 파일과 data 폴더를 함께 보관해 주세요.
- '한결씨드 온라인' Windows 앱과 같은 PC에 나란히 설치·실행할 수 있습니다.
'@
[IO.File]::WriteAllText((Join-Path $bundle '먼저 읽어주세요.txt'), $readme, [Text.UTF8Encoding]::new($true))

# Verify that the packaged app starts cleanly and displays its expected title.
$process = Start-Process -FilePath (Join-Path $bundle 'farmfinder.exe') -WorkingDirectory $bundle -PassThru
try {
  Start-Sleep -Seconds 10
  $process.Refresh()
  if ($process.HasExited) { throw "Packaged app stopped at startup (exit $($process.ExitCode))." }
  if ($process.MainWindowHandle -eq 0) { throw 'Packaged app has no main window.' }
  if ($process.MainWindowTitle -ne 'FarmFinder') { throw "Packaged app displayed an unexpected title: $($process.MainWindowTitle)" }
  $started = $true
} finally {
  if (-not $process.HasExited) { Stop-Process -Id $process.Id -Force }
}

$zip = Join-Path $OutputDirectory 'farmfinder-windows.zip'
Compress-Archive -Path $bundle -DestinationPath $zip -CompressionLevel Optimal -Force
$summary = @{
  packaged = $true
  startupPassed = $started
  x64BinariesChecked = $nativeFiles.Count
  executable = 'FarmFinder/farmfinder.exe'
  sha256 = (Get-FileHash $zip -Algorithm SHA256).Hash.ToLowerInvariant()
  bytes = (Get-Item $zip).Length
}
$summary | ConvertTo-Json -Compress | Set-Content (Join-Path $OutputDirectory 'package-result.json') -Encoding utf8
Write-Host 'Portable FarmFinder Windows ZIP packaged and startup checked.'

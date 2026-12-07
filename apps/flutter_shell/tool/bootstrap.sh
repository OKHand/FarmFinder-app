#!/usr/bin/env bash
set -euo pipefail
project="$(cd "$(dirname "$0")/.." && pwd)"
generated="$(mktemp -d /tmp/farmfinder-native-XXXXXX)"
trap 'rm -rf "$generated"' EXIT
if [[ ! -d "$project/android" || ! -d "$project/windows" ]]; then
  flutter create --no-pub --platforms=android,windows --org com.hangyeolseed --project-name farmfinder_app "$generated"
  for target in android windows; do
    [[ -d "$project/$target" ]] || cp -R "$generated/$target" "$project/$target"
  done
  [[ -f "$project/.metadata" ]] || cp "$generated/.metadata" "$project/.metadata"
fi
python3 - "$project" <<'PY'
import pathlib, sys
root = pathlib.Path(sys.argv[1])
p = root / 'android/app/src/main/AndroidManifest.xml'
s = p.read_text(encoding='utf-8')
if 'android.permission.INTERNET' not in s:
    s = s.replace('<application', '<uses-permission android:name="android.permission.INTERNET"/><application', 1)
p.write_text(s, encoding='utf-8')
p = root / 'android/app/src/debug/AndroidManifest.xml'
p.write_text('<manifest xmlns:android="http://schemas.android.com/apk/res/android"><uses-permission android:name="android.permission.INTERNET"/><application android:usesCleartextTraffic="true"/></manifest>', encoding='utf-8')
PY
if [[ -d "$project/tool/native/icons" ]]; then
  for dir in mipmap-mdpi mipmap-hdpi mipmap-xhdpi mipmap-xxhdpi mipmap-xxxhdpi mipmap-anydpi-v26 drawable values; do
    if [[ -d "$project/tool/native/icons/$dir" && -d "$project/android/app/src/main/res" ]]; then
      mkdir -p "$project/android/app/src/main/res/$dir"
      cp -f "$project/tool/native/icons/$dir/"* "$project/android/app/src/main/res/$dir/"
    fi
  done
  if [[ -f "$project/tool/native/icons/app_icon.ico" && -d "$project/windows/runner/resources" ]]; then
    cp -f "$project/tool/native/icons/app_icon.ico" "$project/windows/runner/resources/app_icon.ico"
  fi
fi
cd "$project"
flutter pub get

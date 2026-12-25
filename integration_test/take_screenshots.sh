#!/bin/bash
# 가상 폰에서 앱을 켜고, 앱이 "SHOT 이름"이라고 알릴 때마다 화면을 찍는다. (.github/workflows/android.yml)
set -u
app=kr.asanbus.asan_bus
mkdir -p screenshots
adb shell settings put system time_12_24 24
adb shell cmd alarm set-timezone Asia/Seoul
adb shell settings put global sysui_demo_allowed 1
demo() { adb shell am broadcast -a com.android.systemui.demo -e command "$@" >/dev/null; }
demo enter
demo notifications -e visible false
demo battery -e level 100 -e plugged false
demo network -e wifi show -e level 4 -e fully true -e mobile hide
# 아산 온양온천역 앞 (경도 위도 순서)
( while true; do adb emu geo fix 127.0030 36.7806 >/dev/null; sleep 2; done ) &
geo=$!
( while true; do
    adb shell pm grant $app android.permission.ACCESS_FINE_LOCATION 2>/dev/null
    adb shell pm grant $app android.permission.ACCESS_COARSE_LOCATION 2>/dev/null
    sleep 1
  done ) &
grant=$!
flutter test integration_test/screenshots_test.dart -d emulator-5554 -r expanded 2>&1 | while IFS= read -r line; do
  printf '%s\n' "$line"
  case "$line" in
    *"SHOT "*)
      name=$(printf '%s' "${line##*SHOT }" | tr -cd 'a-z0-9-')
      demo clock -e hhmm "$(TZ=Asia/Seoul date +%H%M)" </dev/null
      sleep 0.5
      adb exec-out screencap -p > "screenshots/$name.png" </dev/null ;;
  esac
done
code=${PIPESTATUS[0]}
kill $geo $grant
ls -l screenshots
exit $code

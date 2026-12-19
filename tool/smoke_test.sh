#!/usr/bin/env bash
# Emülatörde APK'yı açıp menü, antrenman ve savaş ekranlarını dener.
PKG="${PKG:?}"
APK="${APK:?}"
OUT=ci_out
mkdir -p "$OUT"
adb wait-for-device
adb install -r -g "$APK" > "$OUT/install.txt" 2>&1
cat "$OUT/install.txt"
adb shell wm size
adb shell wm density
ACT=$(adb shell cmd package resolve-activity --brief "$PKG" | tail -1 | tr -d '\r')
echo "activity: $ACT"

run_case () {
  name="$1"; route="$2"; wait="$3"
  adb shell am force-stop "$PKG"
  adb logcat -c
  RF="/sdcard/Android/data/$PKG/files"
  adb shell mkdir -p "$RF"
  if [ -n "$route" ]; then
    adb shell "echo $route > $RF/smoke_route.txt"
    adb shell am start -n "$ACT" --es smoke "$route" --es route "$route"
  else
    adb shell rm -f "$RF/smoke_route.txt"
    adb shell am start -n "$ACT"
  fi
  sleep "$wait"
  adb exec-out screencap -p > "$OUT/${name}.png"
  # biraz etkileşim: ekranın sol altındaki ateş düğmesine bas
  if [ -n "$route" ]; then
    read W H < <(adb shell wm size | grep -oE '[0-9]+x[0-9]+' | tail -1 | tr 'x' ' ')
    if [ "$W" -lt "$H" ]; then T=$W; W=$H; H=$T; fi
    D=$(adb shell wm density | grep -oE '[0-9]+' | tail -1)
    # Sol kenardaki kamera boşluğu (~50dp) hesaba katılır
    dp () { echo $(( $1 * D / 160 )); }
    FX=$(dp 117); FY=$(( H - $(dp 72) ))
    SX=$(dp 205); SY=$(( H - $(dp 144) ))
    for i in 1 2 3 4 5 6; do adb shell input tap $FX $FY; sleep 0.3; done
    adb exec-out screencap -p > "$OUT/${name}_fire1.png"
    adb shell input tap $SX $SY; sleep 1
    adb shell input swipe $FX $FY $FX $FY 1500
    adb exec-out screencap -p > "$OUT/${name}_fire2.png"
    adb shell input tap $SX $SY; sleep 1
    adb shell input tap $FX $FY; sleep 0.2
    adb exec-out screencap -p > "$OUT/${name}_fire3.png"
    sleep 2
    for i in 1 2 3; do adb shell input tap $FX $FY; sleep 1.6; done
    sleep 4
    adb exec-out screencap -p > "$OUT/${name}_after.png"
  fi
  adb logcat -d > "$OUT/${name}_logcat.txt"
  grep -E "SMOKE|I flutter" "$OUT/${name}_logcat.txt" | head -20
  if adb shell pidof "$PKG" > /dev/null; then echo "ALIVE $name" >> "$OUT/status.txt"; else echo "DEAD $name" >> "$OUT/status.txt"; fi
  grep -nE "FATAL|AndroidRuntime|DART_ERROR|FLUTTER_ERROR|SIGSEGV|SIGABRT|E flutter|Exception" "$OUT/${name}_logcat.txt" | head -60 > "$OUT/${name}_errors.txt"
}

run_case menu "" 25
run_case training "/smoke-training" 25
run_case battle "/smoke-battle" 30
adb shell rm -f "/sdcard/Android/data/$PKG/files/smoke_route.txt"
cat "$OUT/status.txt"
exit 0

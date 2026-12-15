#!/usr/bin/env bash
# Measures Home's scrolling on a connected phone that already has a profile
# build of Ascent. It installs nothing and changes no data: it reopens the
# app, flings Home for 16 s twice and prints the frame times.
set -euo pipefail
APP=${1:-com.arun.ascent.debug}
cd "$(dirname "$0")/.."
front() { adb shell dumpsys activity activities | grep -m1 topResumedActivity; }
check() { front | grep -q "$APP" || { echo "Ascent is not in front; stopped."; exit 3; }; }
up() { check; adb shell input swipe 1050 1900 1050 700 90; sleep .7; }
down() { check; adb shell input swipe 1050 900 1050 1900 90; sleep .7; }

adb shell am force-stop "$APP"; sleep 1; adb logcat -c
adb shell monkey -p "$APP" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
sleep 9; check
url=$(adb logcat -d | grep -oE 'http://127.0.0.1:[0-9]+/[^ ]*' | tail -1 | tr -d '\r')
port=$(sed -E 's#.*:([0-9]+)/.*#\1#' <<<"$url")
adb forward tcp:45999 "tcp:$port" >/dev/null
trap 'adb forward --remove tcp:45999' EXIT
for pass in first second; do
  echo "$pass pass:"
  dart scripts/frame_times.dart "ws://127.0.0.1:45999/${url#*//*/}ws" 16 &
  sleep 1
  # Pull down only when well away from the top: a long pull there opens
  # Capture, which would be measured instead of the scroll.
  up; up; down; up; down; up; up; down; up; down; up; down
  wait $!
done

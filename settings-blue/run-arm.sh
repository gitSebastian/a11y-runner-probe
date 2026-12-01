#!/bin/bash
# run-arm.sh <probe executable> <records dir> <arm label> [probe arguments...]
# Runs the settings-blue probe once under whatever accent colour is set now (the workflow sets
# AppleAccentColor between arms; this script never changes it). Captures the probe window from
# the shell with screencapture -l (the window server's real drawing) while the window is key and
# again when it is not, next to the probe's own in-process captures (CGWindowListCreateImage and
# cacheDisplay). Extra arguments go to the probe (e.g. -AppleAccentColor 1: an argument-domain
# default, this process only). Output names: <arm>-<active|nonkey>-<screencapture|cgwindow|cache>.png, <arm>.out.
set -u
exe="${1:?probe executable}"
rec="${2:?records dir}"
arm="${3:?arm label}"
shift 3
mkdir -p "$rec" || exit 2
rm -f "$rec/$arm.go-nonkey" "$rec/$arm.go-quit"

echo "ARM $arm AppleAccentColor=$(defaults read -g AppleAccentColor 2>&1) AppleHighlightColor=$(defaults read -g AppleHighlightColor 2>&1) probe-args='$*'"
PROBE_OUT="$rec" PROBE_TAG="$arm" "$exe" "$@" > "$rec/$arm.out" 2>&1 &
pid=$!

# wait_for <line prefix>: up to 30 s for the probe to print it
wait_for() {
  for _ in $(seq 1 150); do
    grep -q "^$1" "$rec/$arm.out" && return 0
    kill -0 "$pid" 2>/dev/null || { echo "PROBE EXITED before '$1'"; return 1; }
    sleep 0.2
  done
  echo "TIMEOUT waiting for '$1'"
  return 1
}

# shoot <phase>: screencapture of the probe window only, no shadow, no sound
shoot() {
  out="$rec/$arm-$1-screencapture.png"
  screencapture -l "$wid" -o -x "$out" 2> "$rec/$arm-$1-screencapture.err"
  code=$?
  size=$(stat -f %z "$out" 2>/dev/null || echo 0)
  echo "CAPTURE $arm-$1-screencapture.png method=screencapture-l exit=$code bytes=$size stderr=$(tr '\n' ' ' < "$rec/$arm-$1-screencapture.err")"
}

if wait_for "READY active"; then
  wid="$(grep -m1 '^WINDOW ' "$rec/$arm.out" | cut -d' ' -f2)"
  echo "LAUNCH $arm pid=$pid window=${wid:-none}"
  [ -n "${wid:-}" ] && shoot active
  # one whole-screen shot per arm: shows whether screen capture is permitted at all
  screencapture -x "$rec/$arm-fullscreen.png" 2>&1; echo "CAPTURE $arm-fullscreen.png method=screencapture-full exit=$?"
  touch "$rec/$arm.go-nonkey"
  if wait_for "READY nonkey"; then
    [ -n "${wid:-}" ] && shoot nonkey
  fi
fi
touch "$rec/$arm.go-quit"
for _ in $(seq 1 50); do kill -0 "$pid" 2>/dev/null || break; sleep 0.2; done
kill "$pid" 2>/dev/null
wait "$pid" 2>/dev/null
rm -f "$rec/$arm.go-nonkey" "$rec/$arm.go-quit"
echo "---- $arm.out"
cat "$rec/$arm.out"
echo "---- end $arm"

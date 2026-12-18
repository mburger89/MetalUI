#!/bin/zsh
# Runs one real-touch probe on an iOS Simulator: a SwiftUI app plus an XCUITest that taps it with real touches and
# the real software keyboard (iOS stage 2, Task 2; developer-only, never in CI).
#   run-ui-probe.sh <probe directory> [simulator name or UDID] [TestName]
# <probe directory> holds App.swift (the SwiftUI probe app, `@main`) and Tests.swift (an XCTestCase). Shared code is
# in ui/Support/ (AppSupport.swift is compiled into the app, TestSupport.swift into the test). The simulator
# defaults to "iPhone 17"; give a UDID when two runtimes carry that name. TestName (a test method, or
# `Class/method`; several separated by commas) limits the run.
# What it does: substitutes ui/project.yml, generates an Xcode project with xcodegen in a temporary directory,
# builds, runs `xcodebuild test`, prints the log the app and the test wrote to $PROBE_LOG, then removes the
# app, the project and any simulator this script booted. Screenshots the test takes (Probe.shot) are kept in
# $PROBE_SHOTS_OUT when that is set, else deleted with the work directory.
# Software keyboard: the Simulator's "Connect Hardware Keyboard" preference (`defaults ... ConnectHardwareKeyboard`)
# must be off, or the software keyboard never shows. This script sets it to 0 for the run and puts the old value back
# (or deletes the key if there was none). A run that fails with the simulator service dropped is retried once.
# XCUITest waits for the app to idle before each tap and query and gives up after 60 s; a run that shows many
# "App animations complete notification not received" lines in the build output is slow for that reason, not wrong.
# PROBE_REBOOT=1 shuts the simulator down and boots it again first (a simulator that has run a few hundred taps
# starts to answer "App animations complete" late; a fresh boot does not). It stays booted afterwards.
# PROBE_LOG_OUT=<file> also keeps the log when the run is cut short or fails.
# Logs go to stdout; build output to stderr.
set -e
PROBE=${1:?usage: run-ui-probe.sh <probe directory> [simulator] [TestName]}
SIM=${2:-iPhone 17}
ONLY=${3:-}
PROBE=${PROBE:A}
HERE=${0:A:h}
NAME=${PROBE:t}
WORK=$(mktemp -d "${TMPDIR:-/tmp}/ios-ui-probe.XXXXXX")
LOG=$WORK/probe.log
SHOTS=$WORK/shots
UDID=""
BOOTED_BY_US=0
PREF=com.apple.iphonesimulator
OLD=$(defaults read $PREF ConnectHardwareKeyboard 2>/dev/null || echo __none__)
cleanup() {
  set +e
  pkill -P $$ 2>/dev/null
  [[ -n "$PROBE_LOG_OUT" && -f $LOG ]] && cp $LOG "$PROBE_LOG_OUT"
  [[ -n "$UDID" ]] && xcrun simctl uninstall "$UDID" com.example.uiprobe.$NAME 2>/dev/null
  [[ $BOOTED_BY_US == 1 && -z "$PROBE_KEEP_BOOTED" ]] && xcrun simctl shutdown "$UDID" 2>/dev/null
  if [[ $OLD == __none__ ]]; then defaults delete $PREF ConnectHardwareKeyboard 2>/dev/null
  else defaults write $PREF ConnectHardwareKeyboard -bool $( [[ $OLD == 1 ]] && echo true || echo false ); fi
  [[ -n "$PROBE_SHOTS_OUT" && -d $SHOTS ]] && { mkdir -p "$PROBE_SHOTS_OUT"; cp -R $SHOTS/. "$PROBE_SHOTS_OUT"/; }
  rm -rf "$WORK"
}
trap cleanup EXIT
trap 'exit 143' TERM INT

if [[ $SIM == [0-9A-F]*-*-*-*-* ]]; then UDID=$SIM
else
  UDID=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
n=sys.argv[1]
for rt,ds in sorted(json.load(sys.stdin)["devices"].items(), reverse=True):
    if "iOS" in rt:
        for d in ds:
            if d["name"]==n: print(d["udid"]); sys.exit(0)
sys.exit(1)' "$SIM") || { echo "no available iOS device named $SIM" >&2; exit 1; }
fi
STATE=$(xcrun simctl list devices -j | python3 -c '
import json,sys
for ds in json.load(sys.stdin)["devices"].values():
    for d in ds:
        if d["udid"]==sys.argv[1]: print(d["state"])' "$UDID")
defaults write $PREF ConnectHardwareKeyboard -bool false
# NOTE: a run that connects the hardware keyboard (PROBE_HWKB, removed) left the simulator device without a software keyboard for
# every later run; `typeKey` reaches the app with the software keyboard showing, so never connect it. A fresh device cures it.
if [[ -n "$PROBE_REBOOT" && $STATE == Booted ]]; then xcrun simctl shutdown "$UDID" >&2; STATE=Shutdown; BOOTED_BY_US=0; fi
if [[ $STATE != Booted && $STATE != Booting ]]; then
  BOOTED_BY_US=1
  xcrun simctl boot "$UDID" >&2
fi
xcrun simctl bootstatus "$UDID" -b >&2

mkdir -p $WORK/proj
sed -e "s|@NAME@|$NAME|g" -e "s|@PROBE@|$PROBE|g" -e "s|@SUPPORT@|$HERE/ui/Support|g" $HERE/ui/project.yml > $WORK/proj/project.yml
( cd $WORK/proj && xcodegen generate --quiet >&2 )
ARGS=(test -project $WORK/proj/Probe.xcodeproj -scheme Probe -destination "id=$UDID" -derivedDataPath $WORK/dd)
for t in ${(s:,:)ONLY}; do ARGS+=(-only-testing:"ProbeUITests/$t"); done
run() {
  : > $LOG
  TEST_RUNNER_PROBE_LOG=$LOG TEST_RUNNER_PROBE_SHOTS=$SHOTS xcodebuild $ARGS >$WORK/xcodebuild.out 2>&1
}
if ! run; then
  if grep -q "Failed to\|CoreSimulatorService\|lost connection\|Test runner never began\|crashed" $WORK/xcodebuild.out && [[ ! -s $LOG ]]; then
    echo "retrying once" >&2; run || { tail -60 $WORK/xcodebuild.out >&2; cat $LOG; exit 1; }
  else
    tail -60 $WORK/xcodebuild.out >&2; cat $LOG; exit 1
  fi
fi
grep -E "error:|\*\* TEST" $WORK/xcodebuild.out >&2 || true
cat $LOG

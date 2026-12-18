#!/bin/zsh
# Drives real VoiceOver (or another assistive client) over a probe app in ONE simulator, by UDID.
#   run.sh <UDID> <probe.swift> <TestName> [VAR=value ...]
#     TestName    a method of T/Probe.swift (testWalk, testActivate, ...), or "sleep": no XCTest at all, only wait SLEEP seconds
#                 (default 12). XCTest switches the app's accessibility on by itself, so a client measured WITH a UI test running
#                 is not measured alone: use "sleep" for V1, V3, V5 and V7.
#     VAR=value   given to the app (SIMCTL_CHILD_VAR, e.g. MODE=walk REVEAL=1 ACTIVATE=false) and to the test (WALK=20)
#     <probe.swift> may be "app:<path/to/Some.app>": a ready-made app (Task 6: Examples/iOSDemo's build/iOSDemo.app) is installed
#                 instead of a compiled probe; its bundle id is read from its Info.plist. The app is NOT uninstalled afterwards.
#   environment:  CLIENTS="VoiceOverTouch"   comma-separated names for client.swift, switched on before the test, always
#                                            switched off again on exit (default VoiceOverTouch; CLIENTS=none for none)
#                 VO_DD=<dir>                derived data (default $TMPDIR/vo-harness-dd; the first run builds the UI tests, about a
#                                            minute; later runs reuse it. `rm -rf` it when you are done: it is 300 MB)
#                 CLIENTS_BEFORE_LAUNCH=1    switch the clients on before the app starts (default: 3 s after it started)
#                 ALLOW_SWITCH_CONTROL=1     needed for AssistiveTouchScanner (its alert survives; reboot the device afterwards)
# Prints the app's log, then the test's own "3F" lines. Private calls (client.swift) act inside the simulator only.
# If stage 2's docs/probes/ios/run-ui-probe.sh exists, prefer it for tests that need no assistive client.
set -e
UDID=${1:?usage: run.sh <UDID> <probe.swift> <TestName> [VAR=value ...]}; PROBE=${2:?probe}; TEST=${3:?test}; shift 3
HERE=${0:A:h}; DD=${VO_DD:-${TMPDIR:-/tmp}/vo-harness-dd}; CLIENTS=${CLIENTS-VoiceOverTouch}
WORK=$(mktemp -d "${TMPDIR:-/tmp}/vo-run.XXXXXX"); APPLOG=$WORK/app.log; LAUNCH_PID=""
[[ $CLIENTS == *AssistiveTouchScanner* && -z "$ALLOW_SWITCH_CONTROL" ]] && { echo "refusing Switch Control without ALLOW_SWITCH_CONTROL=1" >&2; exit 2; }
clients() { [[ $CLIENTS == none || -z $CLIENTS ]] && return; local a=(); for c in ${(s:,:)CLIENTS}; do a+=("$c=$1"); done
  xcrun simctl spawn "$UDID" $WORK/client $a; }
BID=""; PREBUILT=""
cleanup() { set +e; clients 0 >/dev/null 2>&1
  # Switch Control ignores a bare SetEnabled(0) once its alert is up: also clear the preferences (the app-accessibility flags stay set across a reboot), and the alert needs a reboot.
  [[ $CLIENTS == *AssistiveTouchScanner* ]] && { for k in AssistiveTouchScannerEnabled ApplicationAccessibilityEnabled AccessibilityEnabled; do xcrun simctl spawn "$UDID" defaults write com.apple.Accessibility $k -bool false; done; clients 0 >/dev/null 2>&1; echo "Switch Control was on: reboot $UDID (simctl shutdown, boot) to clear its alert" >&2; }
  [[ -n $LAUNCH_PID ]] && kill $LAUNCH_PID 2>/dev/null
  [[ -n $BID ]] && { xcrun simctl terminate "$UDID" $BID 2>/dev/null; [[ -n $PREBUILT ]] || xcrun simctl uninstall "$UDID" $BID 2>/dev/null; }; rm -rf "$WORK"; }
trap cleanup EXIT
STATE=$(xcrun simctl list devices -j | python3 -c '
import json,sys
for ds in json.load(sys.stdin)["devices"].values():
    for d in ds:
        if d["udid"]==sys.argv[1]: print(d["state"])' "$UDID")
[[ $STATE == Booted ]] || { echo "boot $UDID first (xcrun simctl boot $UDID); this script never boots or shuts down a device" >&2; exit 1; }
xcrun -sdk iphonesimulator swiftc -target arm64-apple-ios18.0-simulator $HERE/client.swift -o $WORK/client
PREBUILT=""
if [[ $PROBE == app:* ]]; then PREBUILT=${PROBE#app:}; PREBUILT=${PREBUILT:A}
  BID=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" $PREBUILT/Info.plist); xcrun simctl install "$UDID" $PREBUILT >&2
else
BID=$($HERE/build-app.sh "$PROBE" "$WORK")
xcrun simctl install "$UDID" $WORK/Probe.app >&2
fi
if [[ $TEST != sleep ]]; then
mkdir -p $WORK/proj; cp -R $HERE/project.yml $HERE/H $HERE/T $WORK/proj/
(cd $WORK/proj && xcodegen generate --quiet --spec project.yml >&2)
(cd $WORK/proj && xcodebuild build-for-testing -quiet -scheme T -project VO.xcodeproj -destination "platform=iOS Simulator,id=$UDID" -derivedDataPath $DD >$WORK/build.log 2>&1) || { grep -e "error:" $WORK/build.log | head -10; exit 1; }
fi
for kv in "$@"; do export "$kv" "SIMCTL_CHILD_$kv" "TEST_RUNNER_$kv"; done
export TEST_RUNNER_BID=$BID
[[ -n "$CLIENTS_BEFORE_LAUNCH" ]] && { clients 1; sleep 3; }
xcrun simctl launch --console-pty --terminate-running-process "$UDID" $BID >$APPLOG 2>&1 &
LAUNCH_PID=$!
sleep 3
[[ -z "$CLIENTS_BEFORE_LAUNCH" ]] && clients 1
sleep 3
if [[ $TEST == sleep ]]; then sleep ${SLEEP:-12}; else
(cd $WORK/proj && perl -e 'alarm shift; exec @ARGV' ${TEST_TIMEOUT:-240} xcodebuild test-without-building -scheme T -project VO.xcodeproj -destination "platform=iOS Simulator,id=$UDID" -derivedDataPath $DD -only-testing:T/Probe/$TEST >$WORK/test.log 2>&1) || true; fi
sleep 1
echo "===== app log"; grep -v -e '^objc\[' -e "^$BID: [0-9]*\$" -e '^$' $APPLOG
[[ $TEST == sleep ]] && exit 0
echo "===== test (3F lines; Test Case result)"; grep -e ' 3F ' -e 'Test Case' -e 'error:' $WORK/test.log | sed -E 's/^[0-9-]+ [0-9:.+]+ [A-Za-z]+\[[0-9:]+\] //'

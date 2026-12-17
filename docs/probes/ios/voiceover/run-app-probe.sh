#!/bin/zsh
# Runs one probe app on ONE named simulator (by UDID, never by name: iOS 27.2 and 27.3 both have an "iPhone Air").
#   run-app-probe.sh <UDID> <probe.swift> [seconds]
# Compiles with `-parse-as-library` for arm64-apple-ios18.0-simulator, wraps it in an .app, boots the device if
# needed, installs, launches with --console-pty and prints the app's stdout (the pid line is dropped). The EXIT trap
# uninstalls the app and shuts the device down again if this script booted it (unless PROBE_KEEP_BOOTED is set).
set -e
UDID=${1:?usage: run-app-probe.sh <UDID> <probe.swift> [seconds]}
PROBE=${2:?probe}; PROBE=${PROBE:A}
NAME=${PROBE:t:r}; BID="com.example.vo.${NAME//[^A-Za-z0-9]/}"
WORK=$(mktemp -d "${TMPDIR:-/tmp}/vo-probe.XXXXXX")
BOOTED=0
cleanup() { set +e; xcrun simctl uninstall "$UDID" $BID 2>/dev/null
  [[ $BOOTED == 1 && -z "$PROBE_KEEP_BOOTED" ]] && xcrun simctl shutdown "$UDID" 2>/dev/null; rm -rf "$WORK"; }
trap cleanup EXIT
BID=$(${0:A:h}/build-app.sh "$PROBE" "$WORK")
APP=$WORK/Probe.app
STATE=$(xcrun simctl list devices -j | python3 -c '
import json,sys
for ds in json.load(sys.stdin)["devices"].values():
    for d in ds:
        if d["udid"]==sys.argv[1]: print(d["state"])' "$UDID")
[[ -n $STATE ]] || { echo "no device $UDID" >&2; exit 1; }
if [[ $STATE != Booted ]]; then BOOTED=1; xcrun simctl boot "$UDID" >&2 || true; fi
xcrun simctl bootstatus "$UDID" -b >&2
xcrun simctl install "$UDID" $APP >&2
set +e
perl -e 'alarm shift; exec @ARGV' ${3:-120} xcrun simctl launch --console-pty --terminate-running-process "$UDID" $BID | grep -v -e "^$BID: [0-9]*\$" -e "^objc\["
exit ${pipestatus[1]}

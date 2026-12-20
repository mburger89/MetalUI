#!/bin/zsh
# Runs one SwiftUI probe on an iOS Simulator (ruling UK-B).
#   run-probe.sh <probe.swift> [device name]     device defaults to "iPhone 18 Pro"
# Compiles the file for arm64-apple-ios18.0-simulator (`-parse-as-library`, so the probe carries its own
# `@main App`), wraps it in an .app (scene manifest, both device families), boots the device,
# installs and launches it with `--console-pty --terminate-running-process`, and prints the app's
# stdout. The probe calls `exit(0)` when done. The device is shut down again if this script booted it,
# unless PROBE_KEEP_BOOTED is set (any value). An EXIT trap uninstalls the app, shuts down a device this
# script booted and removes the work directory even when a step fails; the launch is cut off after
# PROBE_TIMEOUT seconds (default 120). PROBE_ORIENTATIONS=all also allows both landscape orientations.
set -e
PROBE=${1:?usage: run-probe.sh <probe.swift> [device]}
DEVICE=${2:-iPhone 18 Pro}
PROBE=${PROBE:A}
NAME=${PROBE:t:r}
BID="com.example.probe.${NAME//[^A-Za-z0-9]/}"
BOOTED_BY_US=0
UDID=""
WORK=$(mktemp -d "${TMPDIR:-/tmp}/ios-probe.XXXXXX")
cleanup() {
  set +e
  [[ -n "$UDID" ]] && xcrun simctl uninstall "$UDID" $BID 2>/dev/null
  [[ $BOOTED_BY_US == 1 && -z "$PROBE_KEEP_BOOTED" ]] && xcrun simctl shutdown "$UDID" 2>/dev/null
  rm -rf "$WORK"
}
trap cleanup EXIT
APP=$WORK/Probe.app
mkdir -p $APP
# Orientations: Portrait only, unless PROBE_ORIENTATIONS=all (a probe that rotates the scene, iOS stage 5 arm IR13).
ORIENT='<string>UIInterfaceOrientationPortrait</string>'
[[ ${PROBE_ORIENTATIONS:-} == all ]] && ORIENT='<string>UIInterfaceOrientationPortrait</string><string>UIInterfaceOrientationLandscapeLeft</string><string>UIInterfaceOrientationLandscapeRight</string>'

xcrun -sdk iphonesimulator swiftc -parse-as-library -target arm64-apple-ios18.0-simulator \
  "$PROBE" -o $APP/Probe >&2
cat > $APP/Info.plist <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$BID</string>
<key>CFBundleExecutable</key><string>Probe</string>
<key>CFBundleName</key><string>Probe</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>MinimumOSVersion</key><string>18.0</string>
<key>CFBundleSupportedPlatforms</key><array><string>iPhoneSimulator</string></array>
<key>UIDeviceFamily</key><array><integer>1</integer><integer>2</integer></array>
<key>UILaunchScreen</key><dict/>
<key>UIApplicationSceneManifest</key><dict>
<key>UIApplicationSupportsMultipleScenes</key><false/>
<key>UISceneConfigurations</key><dict/>
</dict>
<key>UISupportedInterfaceOrientations</key><array>$ORIENT</array>
<key>UISupportedInterfaceOrientations~ipad</key><array>$ORIENT</array>
</dict></plist>
P
codesign -s - --force $APP >&2
# Resolve the UDID once: a name can exist under two runtimes, so take the first iOS match.
UDID=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
n=sys.argv[1]
for rt,ds in json.load(sys.stdin)["devices"].items():
    if "iOS" in rt:
        for d in ds:
            if d["name"]==n: print(d["udid"]); sys.exit(0)
sys.exit(1)' "$DEVICE") || { echo "no available iOS device named $DEVICE" >&2; exit 1; }
STATE=$(xcrun simctl list devices -j | python3 -c '
import json,sys
for ds in json.load(sys.stdin)["devices"].values():
    for d in ds:
        if d["udid"]==sys.argv[1]: print(d["state"])' "$UDID")
if [[ $STATE != Booted && $STATE != Booting ]]; then
  BOOTED_BY_US=1
  xcrun simctl boot "$UDID" >&2 || [[ $(xcrun simctl list devices | grep "$UDID") == *Boot* ]]
fi
xcrun simctl bootstatus "$UDID" -b >&2
xcrun simctl install "$UDID" $APP >&2
# simctl prints "<bundle id>: <pid>" first; the pid differs per run, so it is dropped.
set +e
perl -e 'alarm shift; exec @ARGV' ${PROBE_TIMEOUT:-120} xcrun simctl launch --console-pty --terminate-running-process "$UDID" $BID | grep -v "^$BID: [0-9]*\$"
exit ${pipestatus[1]}

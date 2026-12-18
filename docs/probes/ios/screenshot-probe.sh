#!/bin/zsh
# Screenshots a SwiftUI app's pages on an iOS Simulator (iOS stage 3), for putting beside MetalUI's.
#   screenshot-probe.sh <probe.swift> <device name or UDID> <out dir> <page>...
# Builds and installs the file as run-probe.sh does, launches it once per page with `PAGE=<page>` in its environment
# (and `DARK=1` when GALLERY_DARK is set), waits 3 s and writes <out dir>/<page>.png. The device is shut down again if this
# script booted it, unless PROBE_KEEP_BOOTED is set.
set -e
PROBE=${1:?usage: screenshot-probe.sh <probe.swift> <device> <out dir> <page>...}
DEVICE=${2:?a device name}
OUT=${3:?an output directory}
shift 3
mkdir -p "$OUT"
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
<key>UISupportedInterfaceOrientations</key><array><string>UIInterfaceOrientationPortrait</string></array>
<key>UISupportedInterfaceOrientations~ipad</key><array><string>UIInterfaceOrientationPortrait</string></array>
</dict></plist>
P
codesign -s - --force $APP >&2
# Resolve the UDID once: a name can exist under two runtimes, so take the first iOS match; a UDID is used as given.
if [[ $DEVICE =~ ^[0-9A-Fa-f]{8}-([0-9A-Fa-f]{4}-){3}[0-9A-Fa-f]{12}$ ]]; then UDID=$DEVICE; else
UDID=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
n=sys.argv[1]
for rt,ds in json.load(sys.stdin)["devices"].items():
    if "iOS" in rt:
        for d in ds:
            if d["name"]==n: print(d["udid"]); sys.exit(0)
sys.exit(1)' "$DEVICE") || { echo "no available iOS device named $DEVICE" >&2; exit 1; }
fi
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
[[ -n "$GALLERY_DARK" ]] && export SIMCTL_CHILD_DARK=1
for page in "$@"; do
  SIMCTL_CHILD_PAGE=$page xcrun simctl launch --terminate-running-process "$UDID" $BID >/dev/null
  sleep 3
  xcrun simctl io "$UDID" screenshot "$OUT/$page.png" >/dev/null 2>&1
  echo "$OUT/$page.png"
done

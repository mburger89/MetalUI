#!/bin/zsh
# Runs one SwiftUI probe on an iOS Simulator (ruling UK-B).
#   run-probe.sh <probe.swift> [device name]     device defaults to "iPhone 18 Pro"
# Compiles the file for arm64-apple-ios18.0-simulator (`-parse-as-library`, so the probe carries its own
# `@main App`), wraps it in an .app (scene manifest, both device families), boots the device,
# installs and launches it with `--console-pty --terminate-running-process`, and prints the app's
# stdout. The probe calls `exit(0)` when done. The device is shut down again if this script booted it.
set -e
PROBE=${1:?usage: run-probe.sh <probe.swift> [device]}
DEVICE=${2:-iPhone 18 Pro}
PROBE=${PROBE:A}
NAME=${PROBE:t:r}
BID="com.example.probe.${NAME//[^A-Za-z0-9]/}"
WORK=$(mktemp -d "${TMPDIR:-/tmp}/ios-probe.XXXXXX")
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
BOOTED_BY_US=0
if ! xcrun simctl list devices booted | grep -q "$DEVICE ("; then
  xcrun simctl boot "$DEVICE" >&2
  BOOTED_BY_US=1
fi
xcrun simctl bootstatus "$DEVICE" -b >&2
xcrun simctl install "$DEVICE" $APP >&2
set +e
# simctl prints "<bundle id>: <pid>" first; the pid differs per run, so it is dropped.
xcrun simctl launch --console-pty --terminate-running-process "$DEVICE" $BID | grep -v "^$BID: [0-9]*\$"
RC=${pipestatus[1]}
xcrun simctl uninstall "$DEVICE" $BID >&2
[[ $BOOTED_BY_US == 1 && -z "$PROBE_KEEP_BOOTED" ]] && xcrun simctl shutdown "$DEVICE" >&2
rm -rf $WORK
exit $RC

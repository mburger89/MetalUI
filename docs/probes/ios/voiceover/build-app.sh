#!/bin/zsh
# build-app.sh <probe.swift> <out dir>: compiles one probe to <out dir>/Probe.app and prints its bundle id.
set -e
PROBE=${1:A}; OUT=${2:A}; NAME=${PROBE:t:r}; BID="com.example.vo.${NAME//[^A-Za-z0-9]/}"
APP=$OUT/Probe.app; rm -rf $APP; mkdir -p $APP
xcrun -sdk iphonesimulator swiftc -parse-as-library -target arm64-apple-ios18.0-simulator "$PROBE" -o $APP/Probe >&2
cat > $APP/Info.plist <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$BID</string><key>CFBundleExecutable</key><string>Probe</string>
<key>CFBundleName</key><string>Probe</string><key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string><key>CFBundleShortVersionString</key><string>1.0</string>
<key>MinimumOSVersion</key><string>18.0</string>
<key>CFBundleSupportedPlatforms</key><array><string>iPhoneSimulator</string></array>
<key>UIDeviceFamily</key><array><integer>1</integer><integer>2</integer></array>
<key>UILaunchScreen</key><dict/>
<key>UIApplicationSceneManifest</key><dict><key>UIApplicationSupportsMultipleScenes</key><false/><key>UISceneConfigurations</key><dict/></dict>
<key>UISupportedInterfaceOrientations</key><array><string>UIInterfaceOrientationPortrait</string></array>
</dict></plist>
P
codesign -s - --force $APP >&2
echo $BID

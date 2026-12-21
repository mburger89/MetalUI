#!/bin/zsh
# Assembles build/iOSDemo.app (ruling UK-A) by hand, so no project generator is needed:
#   build-app.sh simulator   an arm64 app for the iOS Simulator, ad-hoc signed
# Install and launch it with `xcrun simctl install booted build/iOSDemo.app` and
# `xcrun simctl launch booted com.example.iOSDemo`.
set -e
cd "${0:A:h}"
[[ "$1" == "simulator" ]] || { echo "usage: build-app.sh simulator" >&2; exit 2; }
SDK=$(xcrun --sdk iphonesimulator --show-sdk-path)
swift build --triple arm64-apple-ios18.0-simulator --sdk $SDK ${SWIFT_JOBS:+--jobs=$SWIFT_JOBS}
B=.build/debug
APP=build/iOSDemo.app
rm -rf build; mkdir -p $APP
cp $B/iOSDemo $APP/iOSDemo
# SwiftPM resource bundles (the shader library) sit beside the executable.
for b in $B/*.bundle(N); do cp -R $b $APP/; done
cat > $APP/Info.plist <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.example.iOSDemo</string>
<key>CFBundleExecutable</key><string>iOSDemo</string>
<key>CFBundleName</key><string>iOSDemo</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>MinimumOSVersion</key><string>18.0</string>
<key>CFBundleSupportedPlatforms</key><array><string>iPhoneSimulator</string></array>
<key>UIDeviceFamily</key><array><integer>1</integer><integer>2</integer></array>
<key>UILaunchScreen</key><dict/>
<key>UIApplicationSceneManifest</key><dict>
<key>UIApplicationSupportsMultipleScenes</key><false/>
<key>UISceneConfigurations</key><dict>
<key>UIWindowSceneSessionRoleApplication</key><array><dict>
<key>UISceneConfigurationName</key><string>MetalUI</string>
<key>UISceneDelegateClassName</key><string>MetalUISceneDelegate</string>
</dict></array>
</dict>
</dict>
<key>UISupportedInterfaceOrientations</key><array>
<string>UIInterfaceOrientationPortrait</string>
<string>UIInterfaceOrientationPortraitUpsideDown</string>
<string>UIInterfaceOrientationLandscapeLeft</string>
<string>UIInterfaceOrientationLandscapeRight</string>
</array>
<key>UISupportedInterfaceOrientations~ipad</key><array>
<string>UIInterfaceOrientationPortrait</string>
<string>UIInterfaceOrientationPortraitUpsideDown</string>
<string>UIInterfaceOrientationLandscapeLeft</string>
<string>UIInterfaceOrientationLandscapeRight</string>
</array>
</dict></plist>
P
codesign -s - --force --deep $APP
echo $APP

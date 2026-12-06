#!/bin/zsh
# SPIKE: assemble IOSSpike.app for the iOS Simulator by hand.
set -e
cd "$(dirname $0)"
SDK=$(xcrun --sdk iphonesimulator --show-sdk-path)
swift build --triple arm64-apple-ios18.0-simulator --sdk $SDK
B=.build/debug
APP=build/IOSSpike.app
rm -rf build; mkdir -p $APP
cp $B/IOSSpike $APP/IOSSpike
for b in $B/*.bundle; do cp -R $b $APP/; done
cat > $APP/Info.plist <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.example.IOSSpike</string>
<key>CFBundleExecutable</key><string>IOSSpike</string>
<key>CFBundleName</key><string>IOSSpike</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>MinimumOSVersion</key><string>18.0</string>
<key>CFBundleSupportedPlatforms</key><array><string>iPhoneSimulator</string></array>
<key>UIDeviceFamily</key><array><integer>1</integer></array>
<key>UILaunchScreen</key><dict/>
<key>UISupportedInterfaceOrientations</key><array><string>UIInterfaceOrientationPortrait</string></array>
</dict></plist>
P
codesign -s - --force --deep $APP
echo $APP

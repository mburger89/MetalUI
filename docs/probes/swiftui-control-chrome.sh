#!/bin/zsh
# driver: zsh swiftui-control-chrome.sh <probe-binary> <workdir>   (see swiftui-control-chrome.swift)
P=$1; W=$2; mkdir -p $W; rm -rf $W/cc.app; mkdir -p $W/cc.app/Contents/MacOS; cp $P $W/cc.app/Contents/MacOS/ccprobe
cat > $W/cc.app/Contents/Info.plist <<PL
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict><key>CFBundleExecutable</key><string>ccprobe</string><key>CFBundleIdentifier</key><string>test.ccprobe</string><key>CFBundlePackageType</key><string>APPL</string></dict></plist>
PL
codesign -s - --force $W/cc.app >/dev/null 2>&1
for scheme in light dark; do for key in key notkey; do
  rm -f $W/id.txt
  open -n --stdout $W/out-$scheme-$key.txt $W/cc.app --args show $scheme $key $W/id.txt
  for i in {1..40}; do [ -s $W/id.txt ] && break; perl -e 'select(undef,undef,undef,0.25)'; done
  perl -e 'select(undef,undef,undef,0.5)'
  screencapture -x -o -l $(cat $W/id.txt) $W/$scheme-$key.png
  sips --matchTo "/System/Library/ColorSync/Profiles/sRGB Profile.icc" $W/$scheme-$key.png --out $W/$scheme-$key-srgb.png >/dev/null
  echo "== $scheme $key: $(head -1 $W/out-$scheme-$key.txt)"
  $P read $W/$scheme-$key-srgb.png
  perl -e 'select(undef,undef,undef,4.5)'
done; done

#!/bin/zsh
# driver: zsh swiftui-control-tint.sh <probe-binary> <workdir> [sweep]
P=$1; W=$2; S=$3; mkdir -p $W; rm -rf $W/ct.app; mkdir -p $W/ct.app/Contents/MacOS; cp $P $W/ct.app/Contents/MacOS/ctprobe
cat > $W/ct.app/Contents/Info.plist <<PL
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict><key>CFBundleExecutable</key><string>ctprobe</string><key>CFBundleIdentifier</key><string>test.ctprobe</string><key>CFBundlePackageType</key><string>APPL</string></dict></plist>
PL
codesign -s - --force $W/ct.app >/dev/null 2>&1
for scheme in light dark; do for key in key notkey; do
  rm -f $W/id.txt
  open -n --stdout $W/out-$scheme-$key.txt $W/ct.app --args show $scheme $key $W/id.txt $S
  for i in {1..40}; do [ -s $W/id.txt ] && break; perl -e 'select(undef,undef,undef,0.25)'; done
  perl -e 'select(undef,undef,undef,0.5)'
  screencapture -x -o -l $(cat $W/id.txt) $W/$scheme-$key.png
  echo "== $scheme $key: $(cat $W/out-$scheme-$key.txt | head -1)"
  $P read $W/$scheme-$key.png $scheme $key $S
  perl -e 'select(undef,undef,undef,4.5)'
done; done

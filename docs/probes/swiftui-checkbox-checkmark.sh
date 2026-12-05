#!/bin/zsh
# driver: zsh cbdrive.sh <probe-binary> <workdir>
P=$1; W=$2; mkdir -p $W; rm -rf $W/cb.app; mkdir -p $W/cb.app/Contents/MacOS; cp $P $W/cb.app/Contents/MacOS/cbprobe
cat > $W/cb.app/Contents/Info.plist <<PL
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict><key>CFBundleExecutable</key><string>cbprobe</string><key>CFBundleIdentifier</key><string>test.cbprobe</string><key>CFBundlePackageType</key><string>APPL</string></dict></plist>
PL
codesign -s - --force $W/cb.app >/dev/null 2>&1
for scheme in light dark; do for key in key notkey; do
  rm -f $W/id.txt
  open -n --stdout $W/out-$scheme-$key.txt $W/cb.app --args show $scheme $key $W/id.txt
  for i in {1..40}; do [ -s $W/id.txt ] && break; perl -e 'select(undef,undef,undef,0.25)'; done
  perl -e 'select(undef,undef,undef,0.5)'
  screencapture -x -o -l $(cat $W/id.txt) $W/$scheme-$key.png
  echo "== $scheme $key: $(cat $W/out-$scheme-$key.txt | head -1)"
  $P read $W/$scheme-$key.png $scheme $key
  perl -e 'select(undef,undef,undef,4.5)'
done; done

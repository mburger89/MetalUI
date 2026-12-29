#!/bin/zsh
# driver: zsh swiftui-textfield-tint.sh <probe-binary> <workdir>
P=$1; W=$2; mkdir -p $W; rm -rf $W/tt.app; mkdir -p $W/tt.app/Contents/MacOS; cp $P $W/tt.app/Contents/MacOS/ttprobe
cat > $W/tt.app/Contents/Info.plist <<PL
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict><key>CFBundleExecutable</key><string>ttprobe</string><key>CFBundleIdentifier</key><string>test.ttprobe</string><key>CFBundlePackageType</key><string>APPL</string></dict></plist>
PL
codesign -s - --force $W/tt.app >/dev/null 2>&1
for scheme in light dark; do for key in key notkey; do
  d=$W/$scheme-$key; rm -rf $d; mkdir -p $d
  open -n --stdout $d/out.txt $W/tt.app --args $scheme $key $d
  for i in {1..3000}; do
    [ -e $d/finished ] && break
    if [ -s $d/request ]; then
      read -r id name < $d/request; rm $d/request
      screencapture -x -o -l $id $d/$name.png; touch $d/done
    fi
    sleep 0.05
  done
  cat $d/out.txt
done; done

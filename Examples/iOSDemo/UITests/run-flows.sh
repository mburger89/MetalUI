#!/bin/zsh
# Runs the stage 2 XCUITest flows against MetalUI's iOSDemo on one simulator (iOS stage 2, Task 13; developer-only, never CI).
#   run-flows.sh <simulator UDID> [Class/testName,...]
# Needs build/iOSDemo.app (build-app.sh simulator). Installs it, runs the flows through a generated Xcode project (xcodegen) in a
# temporary directory with its own DerivedData, prints what the app and the tests logged to $FLOW_LOG, keeps screenshots in
# $FLOW_SHOTS_OUT when set, then uninstalls the app and removes the directory. Software keyboard: the Simulator's "Connect Hardware
# Keyboard" preference is set to 0 for the run and put back. The simulator is shut down afterwards when this script booted it.
set -e
UDID=${1:?usage: run-flows.sh <simulator UDID> [tests]}
ONLY=${2:-}
HERE=${0:A:h}
APP=$HERE/../build/iOSDemo.app
[[ -d $APP ]] || { echo "build $APP first" >&2; exit 1; }
WORK=$(mktemp -d "${TMPDIR:-/tmp}/ios-flows.XXXXXX")
PREF=com.apple.iphonesimulator
OLD=$(defaults read $PREF ConnectHardwareKeyboard 2>/dev/null || echo __none__)
BOOTED=0
cleanup() {
  set +e
  xcrun simctl uninstall $UDID com.example.iOSDemo 2>/dev/null
  [[ $BOOTED == 1 && -z "$FLOW_KEEP_BOOTED" ]] && xcrun simctl shutdown $UDID 2>/dev/null
  if [[ $OLD == __none__ ]]; then defaults delete $PREF ConnectHardwareKeyboard 2>/dev/null
  else defaults write $PREF ConnectHardwareKeyboard -bool $( [[ $OLD == 1 ]] && echo true || echo false ); fi
  [[ -n "$FLOW_SHOTS_OUT" && -d $WORK/shots ]] && { mkdir -p "$FLOW_SHOTS_OUT"; cp -R $WORK/shots/. "$FLOW_SHOTS_OUT"/; }
  [[ -n "$FLOW_OUT" && -f $WORK/flow.log ]] && cp $WORK/flow.log "$FLOW_OUT"
  rm -rf $WORK
}
trap cleanup EXIT
defaults write $PREF ConnectHardwareKeyboard -bool false
STATE=$(xcrun simctl list devices -j | python3 -c 'import json,sys
for ds in json.load(sys.stdin)["devices"].values():
    for d in ds:
        if d["udid"]==sys.argv[1]: print(d["state"])' $UDID)
[[ $STATE == Booted ]] || { BOOTED=1; xcrun simctl boot $UDID >&2; }
xcrun simctl bootstatus $UDID -b >&2
xcrun simctl install $UDID $APP
mkdir -p $WORK/proj $WORK/shots
sed -e "s|@HOST@|$HERE/Host|" -e "s|@TESTS@|$HERE/Flows|" $HERE/project.yml > $WORK/proj/project.yml
( cd $WORK/proj && xcodegen generate --quiet >&2 )
ARGS=(test -project $WORK/proj/Flows.xcodeproj -scheme Flows -destination "id=$UDID" -derivedDataPath $WORK/dd -jobs 3)
for t in ${(s:,:)ONLY}; do ARGS+=(-only-testing:"FlowUITests/$t"); done
: > $WORK/flow.log
set +e
TEST_RUNNER_FLOW_LOG=$WORK/flow.log TEST_RUNNER_FLOW_SHOTS=$WORK/shots xcodebuild $ARGS > $WORK/xcodebuild.out 2>&1
RC=$?
set -e
grep -E "error:|Test Case.*(passed|failed)|\*\* TEST" $WORK/xcodebuild.out >&2 || true
[[ $RC == 0 ]] || tail -30 $WORK/xcodebuild.out >&2
cat $WORK/flow.log
exit $RC

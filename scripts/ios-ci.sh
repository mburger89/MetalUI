#!/bin/zsh
# The iOS gate (ruling UK-A): the root `MetalUI` scheme builds for the iOS simulator and for
# a device, then `Examples/iOSDemo`'s tests (every iOS-only test lives there) run on a
# simulator. Run from anywhere; CI runs it as the `ios` job.
#
# IOS_SIMULATOR=<name or UDID> picks the simulator for the tests; without it the first
# available iPhone. Parallel worktrees set it so each runs on its own simulator.
set -e
ROOT=${0:A:h:h}
cd $ROOT

xcodebuild -scheme MetalUI -destination 'generic/platform=iOS Simulator' build -quiet
xcodebuild -scheme MetalUI -destination 'generic/platform=iOS' build -quiet CODE_SIGNING_ALLOWED=NO

if [[ -n "$IOS_SIMULATOR" ]]; then
  DEST="platform=iOS Simulator,name=$IOS_SIMULATOR"
  # A UDID names a device by id, not by name.
  [[ "$IOS_SIMULATOR" =~ '^[0-9A-Fa-f]{8}-([0-9A-Fa-f]{4}-){3}[0-9A-Fa-f]{12}$' ]] && DEST="platform=iOS Simulator,id=$IOS_SIMULATOR"
else
  NAME=$(xcrun simctl list devices available iPhone | sed -n 's/^ *\(iPhone[^(]*[^ (]\) (.*/\1/p' | head -1)
  [[ -n "$NAME" ]] || { echo "ios-ci: no available iPhone simulator" >&2; exit 1; }
  DEST="platform=iOS Simulator,name=$NAME"
fi

cd Examples/iOSDemo
# `Examples/iOSDemo` is a separate package, so its tests would not see MetalUI's `package` symbols (the hosting seam, the harness
# hooks stage 5's tests use). Xcode names a package's targets by its own name and appends that last, so a manifest flag cannot
# win; this setting gives every target of the build one package name (stage 5, ruling UR-J).
# The cost pins count allocations; hashing order changes them by hundreds, so the test process runs with it fixed (as the root run does).
TEST_RUNNER_SWIFT_DETERMINISTIC_HASHING=1 xcodebuild test -scheme iOSDemo -destination "$DEST" -quiet SWIFT_PACKAGE_NAME=metalui

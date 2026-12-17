// DEVELOPER TOOL, SIMULATOR ONLY. Switches assistive clients on and off by the private libAccessibility calls
// `_AXS<Name>SetEnabled(Int32)` and prints `_AXS<Name>Enabled()`. It is built for the iOS Simulator and runs inside one
// device through `xcrun simctl spawn <UDID>`, so it can never act on the Mac. Nothing in Sources or CI uses it.
//
//   client <Name>=<0|1> ...   set, then print the state of the same names after the run loop turned for a second
//   client <Name> ...         print only
//   names: VoiceOverTouch FullKeyboardAccess CommandAndControl AssistiveTouchScanner (Switch Control) ZoomTouch
//
// Switch Control (AssistiveTouchScanner=1) puts a system alert over every app that survives in SpringBoard: reboot the device
// to clear it, and never leave it on. run.sh refuses it unless ALLOW_SWITCH_CONTROL=1.
import Foundation

#if !targetEnvironment(simulator)
#error("client.swift is a simulator-only tool")
#endif

let names = ["VoiceOverTouch", "FullKeyboardAccess", "CommandAndControl", "AssistiveTouchScanner", "ZoomTouch"]
guard let lib = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW) else { print("no libAccessibility"); exit(1) }
func setter(_ n: String) -> (@convention(c) (Int32) -> Void)? { dlsym(lib, "_AXS\(n)SetEnabled").map { unsafeBitCast($0, to: (@convention(c) (Int32) -> Void).self) } }
func getter(_ n: String) -> (@convention(c) () -> Int32)? { dlsym(lib, "_AXS\(n)Enabled").map { unsafeBitCast($0, to: (@convention(c) () -> Int32).self) } }
var asked: [String] = []
for a in CommandLine.arguments.dropFirst() {
    let p = a.split(separator: "=").map(String.init); let n = p[0]
    guard names.contains(n) else { print("unknown client \(n); known: \(names.joined(separator: " "))"); exit(2) }
    asked.append(n)
    if p.count == 2 { guard let f = setter(n) else { print("no setter for \(n)"); exit(3) }; f(Int32(p[1]) ?? 0) }
}
RunLoop.current.run(until: Date().addingTimeInterval(1))
for n in asked { print("\(n) -> \(getter(n)?() ?? -1)") }

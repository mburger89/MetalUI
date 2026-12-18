// DEVELOPER TOOL, SIMULATOR ONLY (IOS-A4). An accessibility client of our own: finds the element at a screen point through
// AccessibilityUtilities' `AXElement` (the class Switch Control and Voice Control act through) and performs an action on it.
// Built for the iOS Simulator and run with `xcrun simctl spawn <UDID> axpress ...`, so it can never act on the Mac. Nothing in
// Sources or CI uses it.
//   axpress <x> <y> [press|activate|longpress|<action number>] ...    default: press
//   axpress --info <x> <y>                                            only describe the element
// It switches automation on for the run (the AX server only answers then) and off again before it exits.
import Foundation
import ObjectiveC
guard dlopen("/System/Library/PrivateFrameworks/AccessibilityUtilities.framework/AccessibilityUtilities", RTLD_NOW) != nil else { print("no AccessibilityUtilities"); exit(1) }
let lib = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW)
func automation(_ on: Int32) { if let s = dlsym(lib, "_AXSSetAutomationEnabled") { unsafeBitCast(s, to: (@convention(c) (Int32) -> Void).self)(on) } }
var args = Array(CommandLine.arguments.dropFirst()); let infoOnly = args.first == "--info"; if infoOnly { args.removeFirst() }
guard args.count >= 2, let x = Double(args[0]), let y = Double(args[1]) else { print("usage: axpress [--info] x y [press|activate|longpress|N ...]"); exit(2) }
automation(1); defer { automation(0) }
RunLoop.current.run(until: Date().addingTimeInterval(1))
guard let cls = NSClassFromString("AXElement") else { print("no AXElement"); automation(0); exit(1) }
typealias At = @convention(c) (AnyObject, Selector, CGPoint, Bool, Bool) -> AnyObject?
let at = unsafeBitCast(class_getMethodImplementation(object_getClass(cls), NSSelectorFromString("elementAtCoordinate:withVisualPadding:allowSameProcess:")), to: At.self)
guard let el = at(cls, NSSelectorFromString("elementAtCoordinate:withVisualPadding:allowSameProcess:"), CGPoint(x: x, y: y), false, true) as? NSObject else { print("no element at (\(x), \(y))"); automation(0); exit(3) }
func str(_ k: String) -> String { el.responds(to: NSSelectorFromString(k)) ? String(describing: el.value(forKey: k) ?? "nil") : "?" }
print("element at (\(x), \(y)): class \(type(of: el)) label=\(str("label")) identifier=\(str("identifier")) traits=\(str("traits")) frame=\(str("frame")) pid=\(str("pid"))")
if !infoOnly {
    for a in (args.count > 2 ? Array(args.dropFirst(2)) : ["press"]) {
        switch a {
        case "press", "activate", "longpress":
            let s = a == "press" ? "press" : a == "activate" ? "_performActivate" : "longPress"
            if el.responds(to: NSSelectorFromString(s)) { _ = el.perform(NSSelectorFromString(s)); print("\(s) sent") } else { print("\(s): not supported") }
        default:
            typealias P = @convention(c) (AnyObject, Selector, Int32) -> Bool
            let f = unsafeBitCast(class_getMethodImplementation(type(of: el), NSSelectorFromString("performAction:")), to: P.self)
            print("performAction(\(a)) -> \(f(el, NSSelectorFromString("performAction:"), Int32(a) ?? 0))") }
        RunLoop.current.run(until: Date().addingTimeInterval(0.7)) }
}

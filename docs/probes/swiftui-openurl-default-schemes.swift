// SwiftUI probe: what the DEFAULT `OpenURLAction` does per scheme, read through `callAsFunction(_:completion:)`'s
// `accepted` answer and a recorder on every `NSWorkspace` open method. Nothing is opened.
//
// HOW TO RUN (refuses to run unless LaunchServices opens are denied):
//
//   xcrun swiftc -swift-version 6 docs/probes/swiftui-openurl-default-schemes.swift -o "$SCRATCH/openurl-probe"
//   sandbox-exec -p '(version 1)(allow default)(deny lsopen)(deny appleevent-send)' "$SCRATCH/openurl-probe"
//
// Each line: the arm, the `NSWorkspace` calls recorded, then `accepted=` from the completion handler
// (`-` when it never ran). The recorder answers success, so an arm that reaches it reads `accepted=true`.
//
// RECORDED 2026-12-29, sandboxed as above, run twice: stdout byte-identical.
//
// --- default action
//   A https: openURL:configuration:https,accepted=true
//   B file, existing text file: accepted=false
//   C file, missing: accepted=false
//   D file, existing directory: accepted=false
//   E FILE scheme upper case: accepted=false
//   F custom unregistered scheme: openURL:configuration:metalui-probe-nobody,accepted=true
//   G x-apple.systempreferences: openURL:configuration:x-apple.systempreferences,accepted=true
//   H vnc: openURL:configuration:vnc,accepted=true
//   I smb: openURL:configuration:smb,accepted=true
// --- custom actions
//   J .systemAction, file: openURL:configuration:file,accepted=true
//   K .systemAction(file) for https: openURL:configuration:file,accepted=true
//   L .discarded, https: accepted=false
//   M .handled, https: accepted=true
//
// READING. The default action refuses `file:` (any case; a file, a missing path, a directory): no `NSWorkspace`
// call and `accepted=false`, as `.discarded` answers. Every other scheme tried is opened. `.systemAction` from a
// custom action, and `.systemAction(file)`, do open `file:`. Not measured: the SwiftUI default on a link to an app
// bundle by another scheme, and iOS.

import SwiftUI
import AppKit
import ObjectiveC

enum Log {
    nonisolated(unsafe) static var lines: [String] = []
    static func add(_ s: String) { lines.append(s) }
    static func take() -> String {
        defer { lines = [] }
        return lines.isEmpty ? "-" : lines.joined(separator: ",")
    }
}

@MainActor func spin(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

@MainActor func interceptWorkspace() {
    var count: UInt32 = 0
    let methods = class_copyMethodList(NSWorkspace.self, &count)!
    typealias Done = @convention(block) (AnyObject?, AnyObject?) -> Void
    for i in 0..<Int(count) {
        let method = methods[i]
        let block: Any
        switch NSStringFromSelector(method_getName(method)) {
        case "openURL:":
            block = { @Sendable (_: AnyObject, url: NSURL) -> Bool in
                Log.add("openURL:\(url.scheme ?? "nil")"); return true } as @convention(block) @Sendable (AnyObject, NSURL) -> Bool
        case "openURL:configuration:completionHandler:":
            block = { @Sendable (_: AnyObject, url: NSURL, _: AnyObject, done: AnyObject?) in
                Log.add("openURL:configuration:\(url.scheme ?? "nil")")
                if let done { unsafeBitCast(done, to: Done.self)(NSRunningApplication.current, nil) }
            } as @convention(block) @Sendable (AnyObject, NSURL, AnyObject, AnyObject?) -> Void
        case "openURL:options:configuration:error:":
            block = { @Sendable (_: AnyObject, url: NSURL, _: UInt, _: AnyObject, _: AnyObject?) -> AnyObject? in
                Log.add("openURL:options:\(url.scheme ?? "nil")"); return nil } as @convention(block) @Sendable (AnyObject, NSURL, UInt, AnyObject, AnyObject?) -> AnyObject?
        case "openURLs:withApplicationAtURL:configuration:completionHandler:":
            block = { @Sendable (_: AnyObject, _: NSArray, _: NSURL, _: AnyObject, _: AnyObject?) in
                Log.add("openURLs:withApplication") } as @convention(block) @Sendable (AnyObject, NSArray, NSURL, AnyObject, AnyObject?) -> Void
        case "activateFileViewerSelectingURLs:":
            block = { @Sendable (_: AnyObject, _: NSArray) in Log.add("reveal") } as @convention(block) @Sendable (AnyObject, NSArray) -> Void
        default: continue
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }
    free(methods)
}

@MainActor func isSandboxed() -> Bool {
    typealias Check = @convention(c) (pid_t, UnsafePointer<CChar>?, Int32) -> Int32
    guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "sandbox_check") else { return false }
    return "lsopen".withCString { _ in unsafeBitCast(symbol, to: Check.self)(getpid(), "lsopen", 0) } == 1
}

struct Opener: View {
    @Environment(\.openURL) private var openURL
    let url: URL
    var body: some View {
        Text("x").onAppear { openURL(url) { accepted in Log.add("accepted=\(accepted)") } }
    }
}

@MainActor func arm(_ label: String, _ string: String, _ action: OpenURLAction? = nil) {
    _ = Log.take()
    let subject = Opener(url: URL(string: string)!)
    let w = NSWindow(contentRect: CGRect(x: 200, y: 200, width: 100, height: 100),
                     styleMask: [.titled], backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    w.contentView = NSHostingView(rootView: action.map { AnyView(subject.environment(\.openURL, $0)) } ?? AnyView(subject))
    w.orderFront(nil)
    spin(1.0)
    print("  \(label): \(Log.take())")
    w.orderOut(nil)
    w.contentView = nil
}

@MainActor func run() {
    guard isSandboxed() else { print("not sandboxed: refusing to run"); return }
    NSApplication.shared.setActivationPolicy(.accessory)
    interceptWorkspace()
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("openurl-probe-\(getpid())")
    try! FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("harmless.txt")
    try! Data("harmless\n".utf8).write(to: file)
    let fileString = file.absoluteString
    print("--- default action")
    arm("A https", "https://example.invalid/")
    arm("B file, existing text file", fileString)
    arm("C file, missing", "file:///nonexistent-openurl-probe/a.txt")
    arm("D file, existing directory", directory.absoluteString)
    arm("E FILE scheme upper case", "FILE" + fileString.dropFirst(4))
    arm("F custom unregistered scheme", "metalui-probe-nobody://x")
    arm("G x-apple.systempreferences", "x-apple.systempreferences:com.apple.preference.security")
    arm("H vnc", "vnc://example.invalid")
    arm("I smb", "smb://example.invalid/share")
    print("--- custom actions")
    let system = OpenURLAction { _ in .systemAction }
    arm("J .systemAction, file", fileString, system)
    arm("K .systemAction(file) for https", "https://example.invalid/", OpenURLAction { _ in .systemAction(file) })
    arm("L .discarded, https", "https://example.invalid/", OpenURLAction { _ in .discarded })
    arm("M .handled, https", "https://example.invalid/", OpenURLAction { _ in .handled })
}

MainActor.assumeIsolated { run() }

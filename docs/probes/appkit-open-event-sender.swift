// AppKit probe: what `NSAppleEventManager.shared().currentAppleEvent` carries
// inside `application(_:open:)`, per way of opening, at cold launch and warm.
//
// HOW TO RUN. Compile (`swiftc docs/probes/appkit-open-event-sender.swift -o
// probe`), then copy the binary into two bundles in a folder outside /tmp (Launch
// Services gives no default-handler claim to an app under /tmp):
//   Receiver.app: CFBundleIdentifier com.metaluiprobe.openreceiver,
//     LSUIElement, CFBundleDocumentTypes for extension `muiprobe`,
//     CFBundleURLTypes for scheme `muiprobe`; executable Contents/MacOS/Receiver
//   Sender.app: CFBundleIdentifier com.metaluiprobe.opensender, LSUIElement
// `codesign -s - -f` and `lsregister -f` both (`lsregister -u` after). The
// receiver appends to `receiver.log` beside its bundle and quits after 6 s idle.
// Each arm is run cold (receiver not running) and again warm:
//   A1 open -g -a Receiver.app a.muiprobe      A2 open -g a.muiprobe
//   A3 open -g muiprobe://host/x
//   A4..A8 open -g -n -W Sender.app --args send (app F | default F |
//           default muiprobe://host/y | app F --exit | open F)
//   A9 ./probe send app F (no bundle)          A10 open -g muiprobe://self<abs F>
//
// RECORDED 2026-12-29, macOS 27 (Darwin 27.3.0), two runs; identical except one
// A7 warm read (the sender had or had not exited yet). "spid" is
// keySenderPIDAttr ('spid', an Int32), resolved with NSRunningApplication. In
// every arm `addr`, `from` and `tokn` named the same process as `spid`; `acat`
// (the relaying sender) was always com.apple.coreservices.uiagent; the next
// main-queue turn read currentAppleEvent=nil. Cold arms arrive before
// didFinishLaunching with the event set.
//
//   arm                                cold spid            warm spid
//   A1 `open -a` (aevt/odoc)           unresolved (exited)  `open`, no app
//   A2 `open file` (aevt/odoc)         unresolved           `open`, no app
//   A3 `open scheme://` (GURL/GURL)    unresolved           unresolved
//   A4 app, open-with-app              the sender app       the sender app
//   A5 app, open(file)                 the sender app       the sender app
//   A6 app, open(url) (GURL)           the sender app       the sender app
//   A7 app that exits at once          unresolved           the app, or unresolved
//   A8 app spawning /usr/bin/open      unresolved           `open`, no app
//   A9 unbundled tool                  name "probe", bundle nil (both)
//   A10 the receiver opening itself    -                    the receiver itself
//
// NOT MEASURED (needs a person clicking): a Finder double-click, a drop on the
// Dock icon, Spotlight, Open Recent.

import AppKit

let receiverID = "com.metaluiprobe.openreceiver"

func fourCC(_ code: UInt32) -> String {
    String(bytes: [24, 16, 8, 0].map { UInt8((code >> $0) & 0xff) }, encoding: .macOSRoman) ?? "?"
}

func processPath(_ pid: pid_t) -> String {
    var buffer = [CChar](repeating: 0, count: 4096)
    let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
    return length > 0 ? String(cString: buffer) : "-"
}

func describe(_ pid: pid_t) -> String {
    let app = NSRunningApplication(processIdentifier: pid)
    return "pid=\(pid == getpid() ? "SELF" : "other") bundle=\(app?.bundleIdentifier ?? "nil") "
        + "name=\(app?.localizedName ?? "nil") app=\(app != nil) path=\((processPath(pid) as NSString).lastPathComponent)"
}

@MainActor
func eventLines() -> [String] {
    guard let event = NSAppleEventManager.shared().currentAppleEvent else { return ["  currentAppleEvent=nil"] }
    var lines = ["  event=\(fourCC(event.eventClass))/\(fourCC(event.eventID))"]
    for key in ["spid", "addr", "from", "tokn", "acat", "seid", "orig"] {
        let code = key.utf8.reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        guard let value = event.attributeDescriptor(forKeyword: code) else {
            lines.append("  \(key): absent")
            continue
        }
        var text = "  \(key): type=\(fourCC(value.descriptorType)) bytes=\(value.data.count)"
        if key == "spid" || key == "seid" { text += " int=\(key == "seid" ? "\(value.int32Value == Int32(getuid()) ? "me" : "other")" : "")" }
        if key == "spid" { text += describe(value.int32Value) }
        if value.descriptorType == 0x746F_6B6E, value.data.count == 32 {  // 'tokn': audit_token_t, val[5] = pid
            let pid = value.data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 20, as: Int32.self) }
            text += " tokenPID: \(describe(pid))"
        } else if key == "addr" || key == "from" {
            if let pidValue = value.coerce(toDescriptorType: 0x6B70_6964) {  // 'kpid'
                let pid = pidValue.data.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }
                text += " asPID: \(describe(pid))"
            }
        }
        lines.append(text)
    }
    return lines
}

@MainActor
final class Receiver: NSObject, NSApplicationDelegate {
    var launched = false
    var quit: DispatchWorkItem?
    let log = URL(fileURLWithPath: Bundle.main.bundlePath).deletingLastPathComponent()
        .appendingPathComponent("receiver.log")

    func write(_ lines: [String]) {
        let text = lines.joined(separator: "\n") + "\n"
        if let handle = try? FileHandle(forWritingTo: log) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(text.utf8))
            try? handle.close()
        } else {
            try? Data(text.utf8).write(to: log)
        }
    }

    func scheduleQuit() {
        quit?.cancel()
        let item = DispatchWorkItem { exit(0) }
        quit = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: item)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        var lines = [" open \(launched ? "warm" : "COLD") urls=\(urls.map { $0.scheme == "file" ? $0.lastPathComponent : $0.absoluteString })"]
        lines += eventLines()
        write(lines)
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                self.write(["  next turn: currentAppleEvent=\(NSAppleEventManager.shared().currentAppleEvent == nil ? "nil" : "set")"])
            }
        }
        // `muiprobe://self/...` asks this app to open a file itself (Alloy's own open).
        if let url = urls.first, url.host == "self" {
            NSWorkspace.shared.open(
                [URL(fileURLWithPath: url.path)], withApplicationAt: Bundle.main.bundleURL,
                configuration: NSWorkspace.OpenConfiguration())
        }
        scheduleQuit()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        launched = true
        write([" didFinishLaunching"])
        scheduleQuit()
    }
}

/// `send <how> <target>`: how = app (open with the receiver), default (the
/// system's handler), open (spawn `/usr/bin/open`); `--exit` leaves at once after asking.
@MainActor
final class Sender: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        send(CommandLine.arguments)
    }
}

@MainActor
func send(_ args: [String]) {
    let how = args[2]
    let target = args[3].contains("://") ? URL(string: args[3])! : URL(fileURLWithPath: args[3])
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.activates = false
    let done: @Sendable (NSRunningApplication?, Error?) -> Void = { _, error in
        if let error { print("send error: \(error.localizedDescription)") }
        fflush(stdout)
        DispatchQueue.main.asyncAfter(deadline: .now() + (args.contains("--exit") ? 0 : 3)) { exit(0) }
    }
    if how == "open" {  // this app runs /usr/bin/open itself
        let receiver = NSWorkspace.shared.urlForApplication(withBundleIdentifier: receiverID)!
        let tool = try! Process.run(
            URL(fileURLWithPath: "/usr/bin/open"), arguments: ["-g", "-a", receiver.path, args[3]])
        tool.waitUntilExit()
        done(nil, nil)
    } else if how == "app" {
        let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: receiverID)!
        NSWorkspace.shared.open([target], withApplicationAt: app, configuration: configuration, completionHandler: done)
    } else {
        NSWorkspace.shared.open(target, configuration: configuration, completionHandler: done)
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 8) { exit(1) }
}

MainActor.assumeIsolated {
    let application = NSApplication.shared
    if CommandLine.arguments.count > 3, CommandLine.arguments[1] == "send" {
        if Bundle.main.bundleIdentifier == nil {
            send(CommandLine.arguments)
            RunLoop.main.run()
        } else {
            let sender = Sender()
            application.delegate = sender
            application.setActivationPolicy(.accessory)
            application.run()
        }
    } else {
        let receiver = Receiver()
        application.delegate = receiver
        application.run()
    }
}

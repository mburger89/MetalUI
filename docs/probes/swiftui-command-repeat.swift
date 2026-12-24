// SwiftUI probe: does a held keyboard shortcut (auto-repeat) run its action once per repeat? (Plexus: holding Cmd+R on a
// `Commands` button adds one job per repeat; MetalUI's `Window.dispatchCommandShortcut` runs it on every keyDown.)
//
// HOW TO RUN (ruling SA-O; an `App` needs -parse-as-library; needs a window server; about 4 minutes):
//
//   xcrun swiftc -parse-as-library docs/probes/swiftui-command-repeat.swift -o /tmp/command-repeat-probe
//   /tmp/command-repeat-probe                  # menu, group, replaced Undo, in-window buttons, onKeyPress
//   MODE=std-undo /tmp/command-repeat-probe    # the standard Edit > Undo item over the window's UndoManager
//
// METHOD. Each arm is one press: a keyDown, five more keyDowns marked `isARepeat: true`, one keyUp; `control-no-repeat` is
// the same six keyDowns unmarked. Events are made with `NSEvent.keyEvent` for the probe's own window and delivered by
// `NSApp.sendEvent`, `NSApp.postEvent` (the event queue, the path a real key takes), `NSApp.mainMenu.performKeyEquivalent`
// or `window.performKeyEquivalent`. `CGEvent.postToPid` is built in but runs only with post-event access, which this process
// did not have. `ran` counts action runs; the letters are `NSApp.currentEvent?.isARepeat` as each run saw it. ONLY the
// postEvent rows' letters mean anything: the other paths do not make the event current, so F or ? there is stale.
//
// RECORDED 2026-12-24, macOS 27.3.1, Apple Swift 6.4.4. THE SCREEN WAS LOCKED: the window never became key and the app was
// never active (`key=false active=false`). Two runs per mode, stdout byte-identical. Not measured with a key window, with
// hardware or CGEvent keys, or with the mouse held on a button.
//
// THE READING
// 1. EVERY REPEAT RUNS THE ACTION: 6 of 6 for a `CommandMenu` button, a `CommandGroup(after:)` button, a
//    `CommandGroup(replacing: .undoRedo)` button on Cmd+Z, and an in-window `Button.keyboardShortcut`, at 200 ms and 30 ms
//    spacing, on every path that reaches it (menu items: not `window.pKE`; window buttons: not `mainMenu.pKE`).
// 2. `.buttonRepeatBehavior(.enabled)` and `(.disabled)` change nothing for a shortcut: 6 of 6 either way.
// 3. THE STANDARD Undo item repeats too: 6 undos of 6 (its item retargeted at the probe window, the window not being key;
//    before the retarget it ran 0 times on every path).
// 4. AN ACTION CAN TELL a repeat only through AppKit: `NSApp.currentEvent?.isARepeat` read F then T T T T T.
//    `onKeyPress` says it in `KeyPress.phase` (d, r r r r r, u), measured with a plain key only.
//
// RESULT IN METALUI (ruling `KF-AV`, record 527): the default stays (one run per repeat, as here), and because SwiftUI has no
// way to say otherwise `.keyboardShortcut(..., repeats: false)` is MetalUI's own (class M, no divergence).
//
// OUTPUT, verbatim:
//
//   mode=arms key=false active=false cgPostAccess=false
//   menu via sendEvent:  repeat@200ms ran=6 [??????]  repeat@30ms ran=6 [??????]  control-no-repeat@200ms ran=6 [??????]
//   menu via postEvent:  repeat@200ms ran=6 [FTTTTT]  repeat@30ms ran=6 [FTTTTT]  control-no-repeat@200ms ran=6 [FFFFFF]
//   menu via mainMenu.pKE:  repeat@200ms ran=6 [FFFFFF] ret=111111  repeat@30ms ran=6 [FFFFFF] ret=111111  control-no-repeat@200ms ran=6 [FFFFFF] ret=111111
//   menu via window.pKE:  repeat@200ms ran=0 [] ret=000000  repeat@30ms ran=0 [] ret=000000  control-no-repeat@200ms ran=0 [] ret=000000
//   group via sendEvent:  repeat@200ms ran=6 [FFFFFF]  repeat@30ms ran=6 [FFFFFF]  control-no-repeat@200ms ran=6 [FFFFFF]
//   group via postEvent:  repeat@200ms ran=6 [FTTTTT]  repeat@30ms ran=6 [FTTTTT]  control-no-repeat@200ms ran=6 [FFFFFF]
//   group via mainMenu.pKE:  repeat@200ms ran=6 [FFFFFF] ret=111111  repeat@30ms ran=6 [FFFFFF] ret=111111  control-no-repeat@200ms ran=6 [FFFFFF] ret=111111
//   group via window.pKE:  repeat@200ms ran=0 [] ret=000000  repeat@30ms ran=0 [] ret=000000  control-no-repeat@200ms ran=0 [] ret=000000
//   undo-replaced via sendEvent:  repeat@200ms ran=6 [FFFFFF]  repeat@30ms ran=6 [FFFFFF]  control-no-repeat@200ms ran=6 [FFFFFF]
//   undo-replaced via postEvent:  repeat@200ms ran=6 [FTTTTT]  repeat@30ms ran=6 [FTTTTT]  control-no-repeat@200ms ran=6 [FFFFFF]
//   undo-replaced via mainMenu.pKE:  repeat@200ms ran=6 [FFFFFF] ret=111111  repeat@30ms ran=6 [FFFFFF] ret=111111  control-no-repeat@200ms ran=6 [FFFFFF] ret=111111
//   undo-replaced via window.pKE:  repeat@200ms ran=0 [] ret=000000  repeat@30ms ran=0 [] ret=000000  control-no-repeat@200ms ran=0 [] ret=000000
//   window via sendEvent:  repeat@200ms ran=6 [FFFFFF]  repeat@30ms ran=6 [FFFFFF]  control-no-repeat@200ms ran=6 [FFFFFF]
//   window via postEvent:  repeat@200ms ran=6 [FTTTTT]  repeat@30ms ran=6 [FTTTTT]  control-no-repeat@200ms ran=6 [FFFFFF]
//   window via mainMenu.pKE:  repeat@200ms ran=0 [] ret=000000  repeat@30ms ran=0 [] ret=000000  control-no-repeat@200ms ran=0 [] ret=000000
//   window via window.pKE:  repeat@200ms ran=6 [FFFFFF] ret=111111  repeat@30ms ran=6 [FFFFFF] ret=111111  control-no-repeat@200ms ran=6 [FFFFFF] ret=111111
//   menu+repeatEnabled via sendEvent:  repeat@200ms ran=6 [FFFFFF]  repeat@30ms ran=6 [FFFFFF]  control-no-repeat@200ms ran=6 [FFFFFF]
//   menu+repeatEnabled via postEvent:  repeat@200ms ran=6 [FTTTTT]  repeat@30ms ran=6 [FTTTTT]  control-no-repeat@200ms ran=6 [FFFFFF]
//   menu+repeatEnabled via mainMenu.pKE:  repeat@200ms ran=6 [FFFFFF] ret=111111  repeat@30ms ran=6 [FFFFFF] ret=111111  control-no-repeat@200ms ran=6 [FFFFFF] ret=111111
//   menu+repeatEnabled via window.pKE:  repeat@200ms ran=0 [] ret=000000  repeat@30ms ran=0 [] ret=000000  control-no-repeat@200ms ran=0 [] ret=000000
//   menu+repeatDisabled via sendEvent:  repeat@200ms ran=6 [FFFFFF]  repeat@30ms ran=6 [FFFFFF]  control-no-repeat@200ms ran=6 [FFFFFF]
//   menu+repeatDisabled via postEvent:  repeat@200ms ran=6 [FTTTTT]  repeat@30ms ran=6 [FTTTTT]  control-no-repeat@200ms ran=6 [FFFFFF]
//   menu+repeatDisabled via mainMenu.pKE:  repeat@200ms ran=6 [FFFFFF] ret=111111  repeat@30ms ran=6 [FFFFFF] ret=111111  control-no-repeat@200ms ran=6 [FFFFFF] ret=111111
//   menu+repeatDisabled via window.pKE:  repeat@200ms ran=0 [] ret=000000  repeat@30ms ran=0 [] ret=000000  control-no-repeat@200ms ran=0 [] ret=000000
//   window+repeatEnabled via sendEvent:  repeat@200ms ran=6 [FFFFFF]  repeat@30ms ran=6 [FFFFFF]  control-no-repeat@200ms ran=6 [FFFFFF]
//   window+repeatEnabled via postEvent:  repeat@200ms ran=6 [FTTTTT]  repeat@30ms ran=6 [FTTTTT]  control-no-repeat@200ms ran=6 [FFFFFF]
//   window+repeatEnabled via mainMenu.pKE:  repeat@200ms ran=0 [] ret=000000  repeat@30ms ran=0 [] ret=000000  control-no-repeat@200ms ran=0 [] ret=000000
//   window+repeatEnabled via window.pKE:  repeat@200ms ran=6 [FFFFFF] ret=111111  repeat@30ms ran=6 [FFFFFF] ret=111111  control-no-repeat@200ms ran=6 [FFFFFF] ret=111111
//   window+repeatDisabled via sendEvent:  repeat@200ms ran=6 [FFFFFF]  repeat@30ms ran=6 [FFFFFF]  control-no-repeat@200ms ran=6 [FFFFFF]
//   window+repeatDisabled via postEvent:  repeat@200ms ran=6 [FTTTTT]  repeat@30ms ran=6 [FTTTTT]  control-no-repeat@200ms ran=6 [FFFFFF]
//   window+repeatDisabled via mainMenu.pKE:  repeat@200ms ran=0 [] ret=000000  repeat@30ms ran=0 [] ret=000000  control-no-repeat@200ms ran=0 [] ret=000000
//   window+repeatDisabled via window.pKE:  repeat@200ms ran=6 [FFFFFF] ret=111111  repeat@30ms ran=6 [FFFFFF] ret=111111  control-no-repeat@200ms ran=6 [FFFFFF] ret=111111
//   onKeyPress via sendEvent:  repeat@200ms ran=7 [drrrrru]  repeat@30ms ran=7 [drrrrru]  control-no-repeat@200ms ran=7 [ddddddu]
//   onKeyPress via postEvent:  repeat@200ms ran=7 [drrrrru]  repeat@30ms ran=7 [drrrrru]  control-no-repeat@200ms ran=7 [ddddddu]
//   onKeyPress via mainMenu.pKE:  repeat@200ms ran=0 [] ret=000000  repeat@30ms ran=0 [] ret=000000  control-no-repeat@200ms ran=0 [] ret=000000
//   onKeyPress via window.pKE:  repeat@200ms ran=0 [] ret=000000  repeat@30ms ran=0 [] ret=000000  control-no-repeat@200ms ran=0 [] ret=000000
//
// OUTPUT, `MODE=std-undo`, verbatim:
//
//   mode=std-undo key=false active=false cgPostAccess=false
//   standard Cmd+Z item: title=Undo action=undo:
//   window not key: standard item retargeted at the probe window
//   standard Undo via sendEvent: ran=6 (1 down + 5 repeats) isARepeat-in-action=??????
//   standard Undo via postEvent: ran=6 (1 down + 5 repeats) isARepeat-in-action=FTTTTT
//   standard Undo via mainMenu.pKE: ran=6 (1 down + 5 repeats) isARepeat-in-action=FFFFFF returned=111111
//   standard Undo via window.pKE: ran=0 (1 down + 5 repeats) isARepeat-in-action= returned=000000

import SwiftUI
import AppKit

@MainActor var count: [String: Int] = [:]
/// `NSApp.currentEvent?.isARepeat` as the action saw it, one letter per run: F, T, or ? (no key event current).
@MainActor var seen: [String: String] = [:]
let standardUndo = ProcessInfo.processInfo.environment["MODE"] == "std-undo"

@MainActor func hit(_ name: String) {
    count[name, default: 0] += 1
    var flag = "?"
    if let e = NSApp.currentEvent, e.type == .keyDown || e.type == .keyUp { flag = e.isARepeat ? "T" : "F" }
    seen[name, default: ""] += flag
}

struct ProbeCommands: Commands {
    var body: some Commands {
        CommandMenu("Probe") {
            Button("MenuR") { hit("menu") }.keyboardShortcut("r")
            Button("MenuEnabled") { hit("menu+repeatEnabled") }.keyboardShortcut("e").buttonRepeatBehavior(.enabled)
            Button("MenuDisabled") { hit("menu+repeatDisabled") }.keyboardShortcut("d").buttonRepeatBehavior(.disabled)
        }
        CommandGroup(after: .newItem) {
            Button("GroupG") { hit("group") }.keyboardShortcut("g")
        }
        if !standardUndo {
            CommandGroup(replacing: .undoRedo) {
                Button("MyUndo") { hit("undo-replaced") }.keyboardShortcut("z")
            }
        }
    }
}

struct Content: View {
    @FocusState var focused: Bool
    var body: some View {
        VStack {
            Button("WindowT") { hit("window") }.keyboardShortcut("t")
            Button("WindowY") { hit("window+repeatEnabled") }.keyboardShortcut("y").buttonRepeatBehavior(.enabled)
            Button("WindowU") { hit("window+repeatDisabled") }.keyboardShortcut("u").buttonRepeatBehavior(.disabled)
            Text("key press target").focusable().focused($focused)
                .onKeyPress(characters: CharacterSet(charactersIn: "k"), phases: [.down, .repeat, .up]) { p in
                    count["onKeyPress", default: 0] += 1
                    seen["onKeyPress", default: ""] += p.phase == .down ? "d" : p.phase == .repeat ? "r" : p.phase == .up ? "u" : "?"
                    return .handled
                }
        }
        .padding().frame(width: 300)
        .onAppear { focused = true }
    }
}

@MainActor final class Driver: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.setActivationPolicy(.regular); NSApp.activate(ignoringOtherApps: true)
        Task { @MainActor in await pause(1.5); await run() }
    }
}

@main struct ProbeApp: App {
    @NSApplicationDelegateAdaptor(Driver.self) var driver
    init() { setvbuf(stdout, nil, _IONBF, 0) }
    var body: some Scene {
        Window("Probe", id: "p") { Content() }
            .commands { ProbeCommands() }
    }
}

@MainActor func pause(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }

struct Key { let char: String; let code: UInt16; let flags: NSEvent.ModifierFlags }
enum Path: String, CaseIterable { case send = "sendEvent", post = "postEvent", menu = "mainMenu.pKE", window = "window.pKE", cg = "CGEvent.postToPid" }

/// One press: a keyDown, `extra` more keyDowns (with `isARepeat` as given), one keyUp. Returns the pKE answers.
@MainActor func press(_ k: Key, _ path: Path, _ w: NSWindow, extra: Int, repeats: Bool, gap: Double) async -> String {
    var answers = ""
    for i in 0...(extra + 1) {
        let up = i == extra + 1
        let isRepeat = repeats && i > 0 && !up
        if path == .cg {
            let e = CGEvent(keyboardEventSource: nil, virtualKey: k.code, keyDown: !up)!
            e.flags = k.flags.contains(.command) ? .maskCommand : []
            e.setIntegerValueField(.keyboardEventAutorepeat, value: isRepeat ? 1 : 0)
            e.postToPid(getpid())
        } else {
            let e = NSEvent.keyEvent(with: up ? .keyUp : .keyDown, location: .zero, modifierFlags: k.flags,
                                     timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil,
                                     characters: k.char, charactersIgnoringModifiers: k.char, isARepeat: isRepeat, keyCode: k.code)!
            switch path {
            case .send: NSApp.sendEvent(e)
            case .post: NSApp.postEvent(e, atStart: false)
            case .menu: if !up { answers += NSApp.mainMenu!.performKeyEquivalent(with: e) ? "1" : "0" }
            case .window: if !up { answers += w.performKeyEquivalent(with: e) ? "1" : "0" }
            case .cg: break
            }
        }
        await pause(gap)
    }
    await pause(0.6)
    return answers
}

@MainActor func run() async {
    guard let w = NSApp.windows.first(where: { $0.contentView != nil && $0.isVisible }) else { print("no window"); exit(1) }
    w.makeKeyAndOrderFront(nil); await pause(0.5)
    let canPost = CGPreflightPostEventAccess()
    print("mode=\(standardUndo ? "std-undo" : "arms") key=\(w.isKeyWindow) active=\(NSApp.isActive) cgPostAccess=\(canPost)")
    let paths = Path.allCases.filter { $0 != .cg || canPost }

    if standardUndo {
        let um = w.undoManager!
        um.groupsByEvent = false
        let item = NSApp.mainMenu!.items.compactMap(\.submenu).flatMap(\.items).first { $0.keyEquivalent == "z" && $0.keyEquivalentModifierMask == .command }
        print("standard Cmd+Z item: title=\(item?.title ?? "-") action=\(item?.action.map(NSStringFromSelector) ?? "-")")
        // `undo:` has no target, so it reaches a window only while one is key. With the screen locked no window is: aim the
        // item at the probe's own window (NSWindow implements `undo:` over its undoManager).
        if !w.isKeyWindow { item?.target = w; print("window not key: standard item retargeted at the probe window") }
        final class Target: NSObject {}
        let target = Target()
        for path in paths {
            um.removeAllActions(); count["undo"] = 0; seen["undo"] = ""
            for _ in 0..<20 {
                um.beginUndoGrouping(); um.registerUndo(withTarget: target) { _ in MainActor.assumeIsolated { hit("undo") } }; um.endUndoGrouping()
            }
            let a = await press(Key(char: "z", code: 6, flags: .command), path, w, extra: 5, repeats: true, gap: 0.2)
            print("standard Undo via \(path.rawValue): ran=\(count["undo"]!) (1 down + 5 repeats) isARepeat-in-action=\(seen["undo"]!)\(a.isEmpty ? "" : " returned=\(a)")")
        }
        exit(0)
    }

    let cmd: NSEvent.ModifierFlags = .command
    let arms: [(String, Key)] = [
        ("menu", Key(char: "r", code: 15, flags: cmd)),
        ("group", Key(char: "g", code: 5, flags: cmd)),
        ("undo-replaced", Key(char: "z", code: 6, flags: cmd)),
        ("window", Key(char: "t", code: 17, flags: cmd)),
        ("menu+repeatEnabled", Key(char: "e", code: 14, flags: cmd)),
        ("menu+repeatDisabled", Key(char: "d", code: 2, flags: cmd)),
        ("window+repeatEnabled", Key(char: "y", code: 16, flags: cmd)),
        ("window+repeatDisabled", Key(char: "u", code: 32, flags: cmd)),
        ("onKeyPress", Key(char: "k", code: 40, flags: [])),
    ]
    for (name, key) in arms {
        for path in paths {
            // spaced repeats; repeats 30 ms apart (the fastest system rate); control: the same downs not marked as repeats.
            var line = "\(name) via \(path.rawValue):"
            for (label, repeats, gap) in [("repeat@200ms", true, 0.2), ("repeat@30ms", true, 0.03), ("control-no-repeat@200ms", false, 0.2)] {
                count[name] = 0; seen[name] = ""
                let a = await press(key, path, w, extra: 5, repeats: repeats, gap: gap)
                line += "  \(label) ran=\(count[name]!) [\(seen[name]!)]\(a.isEmpty ? "" : " ret=\(a)")"
            }
            print(line)
        }
    }
    exit(0)
}

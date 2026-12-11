// SwiftUI probe: does a focused text field or a menu item win a chord both want? (record 501, ruling KF-AR,
// docs/superpowers/2026-10-08-key-focus-decisions.md; Alloy's Option+Command+Down "Next Repo" item.)
//
// HOW TO RUN (ruling SA-O; an `App` needs -parse-as-library; needs a window server and an unlocked screen):
//
//   xcrun swiftc -parse-as-library docs/probes/swiftui-menu-chord-field.swift -o /tmp/menu-chord-probe
//   /tmp/menu-chord-probe items     # a CommandMenu item on each chord
//   /tmp/menu-chord-probe none      # the same window with no item: what the field does alone
//
// METHOD. A titled window with one `TextField` (arms F) and one `TextEditor` (arms E), the field focused by
// `makeFirstResponder`, its text "abc def\nghi jkl" and the caret at offset 2 (the field editor's `selectedRange`).
// Each chord is an `NSEvent.keyEvent` keyDown with its real flags (arrows carry `.function` and `.numericPad`) sent through
// `NSApp.sendEvent`, so the window's and the main menu's key-equivalent passes run as for a real key. In `items` mode a
// `CommandMenu` holds `Button`s with `.keyboardShortcut` on each chord (and one disabled item on Command+Right). Per arm
// the probe prints whether an item fired and the caret before and after.
//
// RECORDED: see the OUTPUT block below, filled by two identical runs per mode.

import SwiftUI
import AppKit

@MainActor var fired: [String] = []
let items = CommandLine.arguments.dropFirst().first == "items"

struct Chord { let name: String; let code: UInt16; let chars: String; let flags: NSEvent.ModifierFlags }
let arrow: NSEvent.ModifierFlags = [.function, .numericPad]
let chords: [Chord] = [
    Chord(name: "opt+cmd+Down", code: 125, chars: "\u{F701}", flags: arrow.union([.option, .command])),
    Chord(name: "cmd+Down", code: 125, chars: "\u{F701}", flags: arrow.union([.command])),
    Chord(name: "opt+cmd+Up", code: 126, chars: "\u{F700}", flags: arrow.union([.option, .command])),
    Chord(name: "Down", code: 125, chars: "\u{F701}", flags: arrow),
    Chord(name: "cmd+Left", code: 123, chars: "\u{F702}", flags: arrow.union([.command])),
    Chord(name: "cmd+Right (item disabled)", code: 124, chars: "\u{F703}", flags: arrow.union([.command])),
]

struct ProbeCommands: Commands {
    var body: some Commands {
        if items {
            CommandMenu("Probe") {
                Button("OptCmdDown") { fired.append("opt+cmd+Down") }.keyboardShortcut(.downArrow, modifiers: [.command, .option])
                Button("CmdDown") { fired.append("cmd+Down") }.keyboardShortcut(.downArrow, modifiers: [.command])
                Button("OptCmdUp") { fired.append("opt+cmd+Up") }.keyboardShortcut(.upArrow, modifiers: [.command, .option])
                Button("Down") { fired.append("Down") }.keyboardShortcut(.downArrow, modifiers: [])
                Button("CmdLeft") { fired.append("cmd+Left") }.keyboardShortcut(.leftArrow, modifiers: [.command])
                Button("CmdRightDisabled") { fired.append("cmd+Right (item disabled)") }
                    .keyboardShortcut(.rightArrow, modifiers: [.command]).disabled(true)
            }
        }
    }
}

struct Content: View {
    @State var a = "abc def\nghi jkl"
    @State var b = "abc def\nghi jkl"
    var body: some View {
        VStack {
            TextField("f", text: $a).frame(width: 300)
            TextEditor(text: $b).frame(width: 300, height: 80)
        }.padding()
    }
}

@main struct ProbeApp: App {
    init() { setvbuf(stdout, nil, _IONBF, 0); NSApplication.shared.setActivationPolicy(.regular) }
    var body: some Scene {
        WindowGroup { Content().onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { Task { @MainActor in run() } } } }
            .commands { ProbeCommands() }
    }
}

@MainActor func spin(_ s: Double) { RunLoop.current.run(until: Date(timeIntervalSinceNow: s)) }
@MainActor func views(_ v: NSView, _ out: inout [NSView]) { out.append(v); for s in v.subviews { views(s, &out) } }

@MainActor func caret(_ w: NSWindow) -> String {
    guard let t = w.firstResponder as? NSTextView else { return "?" }
    let r = t.selectedRange
    return "\(r.location)+\(r.length)"
}

@MainActor func run() {
    NSApp.setActivationPolicy(.regular); NSApp.activate(ignoringOtherApps: true)
    guard let w = NSApp.windows.first(where: { $0.contentView != nil && $0.isVisible }) else { print("no window"); exit(1) }
    w.makeKeyAndOrderFront(nil); spin(0.5)
    var all: [NSView] = []; views(w.contentView!, &all)
    print("mode=\(items ? "items" : "none") key=\(w.isKeyWindow)")
    for (label, target) in [("TextField", all.first { $0 is NSTextField && ($0 as! NSTextField).isEditable }),
                            ("TextEditor", all.first { $0 is NSTextView })] {
        guard let target else { print("\(label): not found"); continue }
        for c in chords {
            _ = w.makeFirstResponder(target); spin(0.2)
            if let tv = w.firstResponder as? NSTextView { tv.setSelectedRange(NSRange(location: 2, length: 0)) }
            let before = caret(w); fired = []
            if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: c.flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                        windowNumber: w.windowNumber, context: nil, characters: c.chars, charactersIgnoringModifiers: c.chars,
                                        isARepeat: false, keyCode: c.code) { NSApp.sendEvent(e) }
            spin(0.3)
            print("\(label) \(c.name): fired=\(fired.isEmpty ? "-" : fired.joined(separator: ",")) caret \(before) -> \(caret(w))")
        }
    }
    exit(0)
}

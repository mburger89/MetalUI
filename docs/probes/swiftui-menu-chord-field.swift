// SwiftUI probe: does a focused text field or a menu item win a chord both want? (record 501, ruling KF-AR,
// docs/superpowers/2026-10-08-key-focus-decisions.md; Alloy's Option+Command+Down "Next Repo" item.)
//
// HOW TO RUN (ruling SA-O; an `App` needs -parse-as-library; needs a window server and an unlocked screen):
//
//   xcrun swiftc -parse-as-library docs/probes/swiftui-menu-chord-field.swift -o /tmp/menu-chord-probe
//   MODE=items /tmp/menu-chord-probe     # a CommandMenu item on each chord
//   MODE=none /tmp/menu-chord-probe      # the same window with no item: what the field does alone
//
// METHOD. A titled window with one `TextField` (arms F) and one `TextEditor` (arms E), the field focused by
// `makeFirstResponder`, its text "abc def\nghi jkl" and the caret at offset 2 (the field editor's `selectedRange`).
// Each chord is an `NSEvent.keyEvent` keyDown with its real flags (arrows carry `.function` and `.numericPad`) sent through
// `NSApp.sendEvent`, so the window's and the main menu's key-equivalent passes run as for a real key. In `items` mode a
// `CommandMenu` holds `Button`s with `.keyboardShortcut` on each chord (and one disabled item on Command+Right). Per arm
// the probe prints whether an item fired and the caret before and after.
//
// RECORDED 2026-12-10, macOS 27.2, Apple Swift 6.4.2, 1x 1920x1080 display, screen unlocked; two runs per mode, stdout
// byte-identical (the mode is the MODE environment variable: a positional argument is taken by AppKit as a file to open and
// no window appears). The caret starts at offset 2 of "abc def\nghi jkl".
//
// THE READING
// 1. A MENU ITEM WINS IN EVERY ARM, in a TextField and a TextEditor alike: opt+cmd+Down, cmd+Down, opt+cmd+Up, a plain Down
//    (an item with no modifier) and cmd+Left each ran their item and moved no caret.
// 2. A DISABLED ITEM STILL TAKES ITS KEY: cmd+Right with a disabled item on it ran nothing and moved no caret (with no item it
//    moves to the line end, 7).
// 3. WITH NO ITEM: cmd+Down goes to the end (15), plain Down to 10, cmd+Left to 0, cmd+Right to 7, and opt+cmd+Down and
//    opt+cmd+Up DO NOTHING (the caret stays at 2): they are not cmd+Down and cmd+Up.
// 4. NOT MEASURED: an in-window `Button.keyboardShortcut` against a field (the items here are `CommandMenu` buttons).
//
// OUTPUT, `MODE=items`, verbatim:
//
//   mode=items key=true
//   TextField opt+cmd+Down: fired=opt+cmd+Down caret 2+0 -> 2+0
//   TextField cmd+Down: fired=cmd+Down caret 2+0 -> 2+0
//   TextField opt+cmd+Up: fired=opt+cmd+Up caret 2+0 -> 2+0
//   TextField Down: fired=Down caret 2+0 -> 2+0
//   TextField cmd+Left: fired=cmd+Left caret 2+0 -> 2+0
//   TextField cmd+Right (item disabled): fired=- caret 2+0 -> 2+0
//   TextEditor opt+cmd+Down: fired=opt+cmd+Down caret 2+0 -> 2+0
//   TextEditor cmd+Down: fired=cmd+Down caret 2+0 -> 2+0
//   TextEditor opt+cmd+Up: fired=opt+cmd+Up caret 2+0 -> 2+0
//   TextEditor Down: fired=Down caret 2+0 -> 2+0
//   TextEditor cmd+Left: fired=cmd+Left caret 2+0 -> 2+0
//   TextEditor cmd+Right (item disabled): fired=- caret 2+0 -> 2+0
//
// OUTPUT, `MODE=none`, verbatim:
//
//   mode=none key=true
//   TextField opt+cmd+Down: fired=- caret 2+0 -> 2+0
//   TextField cmd+Down: fired=- caret 2+0 -> 15+0
//   TextField opt+cmd+Up: fired=- caret 2+0 -> 2+0
//   TextField Down: fired=- caret 2+0 -> 10+0
//   TextField cmd+Left: fired=- caret 2+0 -> 0+0
//   TextField cmd+Right (item disabled): fired=- caret 2+0 -> 7+0
//   TextEditor opt+cmd+Down: fired=- caret 2+0 -> 2+0
//   TextEditor cmd+Down: fired=- caret 2+0 -> 15+0
//   TextEditor opt+cmd+Up: fired=- caret 2+0 -> 2+0
//   TextEditor Down: fired=- caret 2+0 -> 10+0
//   TextEditor cmd+Left: fired=- caret 2+0 -> 0+0
//   TextEditor cmd+Right (item disabled): fired=- caret 2+0 -> 7+0

import SwiftUI
import AppKit

@MainActor var fired: [String] = []
let items = ProcessInfo.processInfo.environment["MODE"] == "items"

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

@MainActor final class Driver: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.setActivationPolicy(.regular); NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { run() }
    }
}

@main struct ProbeApp: App {
    @NSApplicationDelegateAdaptor(Driver.self) var driver
    init() { setvbuf(stdout, nil, _IONBF, 0); }
    var body: some Scene {
        Window("Probe", id: "p") { Content() }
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
    guard let w = NSApp.windows.first(where: { $0.contentView != nil && $0.isVisible }) else { print("no window", NSApp.windows.map { "\($0.title) vis=\($0.isVisible) cv=\($0.contentView != nil)" }); exit(1) }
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

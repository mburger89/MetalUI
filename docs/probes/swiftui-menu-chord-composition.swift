// SwiftUI probe: does a menu item run while a focused field holds marked text? (record 504, ruling KF-AS; Alloy's command
// palette and quick-open waiting out an IME composition.)
//
// HOW TO RUN (ruling SA-O; -parse-as-library; needs a window server and an unlocked screen):
//
//   xcrun swiftc -parse-as-library docs/probes/swiftui-menu-chord-composition.swift -o /tmp/menu-chord-composition-probe
//   /tmp/menu-chord-composition-probe
//
// METHOD. As swiftui-menu-chord-field.swift (record 501): a TextField and a TextEditor, a CommandMenu with items on
// shift+cmd+P and opt+cmd+Down, real NSEvents through NSApp.sendEvent. Per arm the field editor is given marked text
// (`setMarkedText("に")`, no real input method attached: the limit of KF-AB) or none, then the chord is posted; the probe
// prints whether an item fired and whether the marked text survived.
//
// RECORDED 2026-12-11, macOS 27.2, 1x 1920x1080, screen unlocked; two runs, stdout byte-identical. Text accumulates across arms
// (the probe's `unmarkText` commits the previous arm's marked text); only `fired` and `hasMarked` are the reading.
//
//   key=true
//   TextField marked shift+cmd+P: fired=shift+cmd+P hasMarked=true text="abにc def\nghi jkl"
//   TextField marked opt+cmd+Down: fired=opt+cmd+Down hasMarked=true text="abににc def\nghi jkl"
//   TextField plain  shift+cmd+P: fired=shift+cmd+P hasMarked=false text="abににc def\nghi jkl"
//   TextField plain  opt+cmd+Down: fired=opt+cmd+Down hasMarked=false text="abににc def\nghi jkl"
//   TextEditor marked shift+cmd+P: fired=shift+cmd+P hasMarked=true text="abにc def\nghi jkl"
//   TextEditor marked opt+cmd+Down: fired=opt+cmd+Down hasMarked=false text="abにc def\nghi jkl"
//   TextEditor plain  shift+cmd+P: fired=shift+cmd+P hasMarked=false text="abにc def\nghi jkl"
//   TextEditor plain  opt+cmd+Down: fired=opt+cmd+Down hasMarked=false text="abにc def\nghi jkl"
//
// THE READING. SwiftUI's menu item RUNS while the field editor holds marked text, for both chords, in a TextField and a
// TextEditor: the item is offered before the field editor's keyDown, so a composition does not hold it back. The marked text
// of the TextField survived (hasMarked=true after the item ran; the TextEditor's opt+cmd+Down arm reads false, the field
// editor having lost its mark). No real input method was attached (KF-AB's limit).

import SwiftUI
import AppKit

@MainActor var fired: [String] = []

struct Chord { let name: String; let code: UInt16; let chars: String; let flags: NSEvent.ModifierFlags }
let arrow: NSEvent.ModifierFlags = [.function, .numericPad]
let chords: [Chord] = [
    Chord(name: "shift+cmd+P", code: 35, chars: "P", flags: [.command, .shift]),
    Chord(name: "opt+cmd+Down", code: 125, chars: "\u{F701}", flags: arrow.union([.option, .command])),
]

struct ProbeCommands: Commands {
    var body: some Commands {
        CommandMenu("Probe") {
            Button("Palette") { fired.append("shift+cmd+P") }.keyboardShortcut("p", modifiers: [.command, .shift])
            Button("OptCmdDown") { fired.append("opt+cmd+Down") }.keyboardShortcut(.downArrow, modifiers: [.command, .option])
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
    print("key=\(w.isKeyWindow)")
    for (label, target) in [("TextField", all.first { $0 is NSTextField && ($0 as! NSTextField).isEditable }),
                            ("TextEditor", all.first { $0 is NSTextView })] {
        guard let target else { print("\(label): not found"); continue }
        for composing in [true, false] {
            for c in chords {
                _ = w.makeFirstResponder(target); spin(0.2)
                guard let tv = w.firstResponder as? NSTextView else { print("\(label): no field editor"); continue }
                tv.unmarkText(); tv.setSelectedRange(NSRange(location: 2, length: 0))
                if composing {
                    tv.setMarkedText("に", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
                }
                fired = []
                if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: c.flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                            windowNumber: w.windowNumber, context: nil, characters: c.chars, charactersIgnoringModifiers: c.chars.lowercased(),
                                            isARepeat: false, keyCode: c.code) { NSApp.sendEvent(e) }
                spin(0.3)
                let tv2 = w.firstResponder as? NSTextView
                print("\(label) \(composing ? "marked" : "plain ") \(c.name): fired=\(fired.isEmpty ? "-" : fired.joined(separator: ",")) hasMarked=\(tv2?.hasMarkedText() ?? false) text=\(tv2?.string.debugDescription ?? "?")")
            }
        }
    }
    exit(0)
}

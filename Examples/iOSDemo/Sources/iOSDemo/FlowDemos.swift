// The demos the XCUITest flows (`Examples/iOSDemo/UITests`, iOS stage 2 Task 13) drive, and the probe arms that run MetalUI's side of
// `docs/probes/ios/ui` P1 and P6. Selected by `METALUI_DEMO=<name>` in main.swift. Every one has accessibility identifiers
// so XCUITest finds its controls; with `PROBE_LOG` set the app writes `FlowLog` lines the test reads back.
#if os(iOS)
import Foundation
import MetalUI
import MetalUIDemoContent
import MetalUITerminal
import MetalUITerminalUI
import UIKit

/// Appends a line to `PROBE_LOG` (the test's file), as the SwiftUI probes' `ProbeLog` does.
enum FlowLog {
    static func write(_ line: String) {
        print(line)
        guard let path = ProcessInfo.processInfo.environment["PROBE_LOG"] else { return }
        let data = Data((line + "\n").utf8)
        if let handle = FileHandle(forWritingAtPath: path) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: URL(fileURLWithPath: path))
        }
    }
}

/// Logs the first responder's `UITextInput` state whenever it changes: `TI text="..." sel=a,b marked=... kb=...`. The flows read the
/// last line instead of querying accessibility (no wait for the app to idle).
@MainActor
final class TextInputWatcher {
    static let shared = TextInputWatcher()
    private var last = ""
    private var timer: Timer?

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
    }

    static func responder() -> (UIView & UITextInput)? {
        let windows = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.windows }.flatMap { $0 }
        func walk(_ view: UIView) -> (UIView & UITextInput)? {
            if view.isFirstResponder, let input = view as? (UIView & UITextInput) { return input }
            for sub in view.subviews { if let found = walk(sub) { return found } }
            return nil
        }
        for window in windows { if let found = walk(window) { return found } }
        return nil
    }

    private func poll() {
        guard let input = Self.responder() else {
            if last != "none" { last = "none"; FlowLog.write("TI none") }
            return
        }
        let begin = input.beginningOfDocument
        let all = input.textRange(from: begin, to: input.endOfDocument)
        let text = all.flatMap { input.text(in: $0) } ?? ""
        var sel = "-"
        var caret = ""
        if let range = input.selectedTextRange {
            sel = "\(input.offset(from: begin, to: range.start)),\(input.offset(from: begin, to: range.end))"
            let rect = input.convert(input.caretRect(for: range.end), to: nil)   // window points
            let first = input.convert(input.caretRect(for: range.start), to: nil)
            caret = String(format: " caret=%.1f,%.1f,%.1f,%.1f start=%.1f,%.1f,%.1f,%.1f", rect.minX, rect.minY, rect.width, rect.height,
                           first.minX, first.minY, first.width, first.height)
        }
        var marked = "-"
        if let range = input.markedTextRange {
            marked = "\(input.offset(from: begin, to: range.start)),\(input.offset(from: begin, to: range.end))"
        }
        let line = "TI text=\(text.debugDescription) sel=\(sel) marked=\(marked)\(caret)"
        if line != last { last = line; FlowLog.write(line) }
    }
}

/// The caret geometry of every UTF-16 boundary of the first responder, `x` the caret's midX, for P1: `geom y=<midY> x=0:21.00;...`.
@MainActor
func flowGeometryLine() -> String? {
    guard let input = TextInputWatcher.responder() else { return nil }
    let begin = input.beginningOfDocument
    guard let all = input.textRange(from: begin, to: input.endOfDocument) else { return nil }
    let count = input.offset(from: begin, to: input.endOfDocument)
    var xs: [String] = []
    var midY = 0.0
    for i in 0...count {
        guard let position = input.position(from: begin, offset: i) else { continue }
        let rect = input.caretRect(for: position)
        midY = rect.midY
        xs.append(String(format: "%d:%.2f", i, rect.midX))
    }
    _ = all
    return String(format: "geom y=%.2f x=", midY) + xs.joined(separator: ";")
}

// MARK: Reporting frames (P6)

/// A frame reporter: each `report(name)` logs the element's frame and safe-area insets under the P6 case, so MetalUI's numbers print
/// in the shape of the SwiftUI probe's `P6 <case> <moment> <name>: x y w h insets ...`.
@MainActor
final class FrameReports {
    static let shared = FrameReports()
    var mode = "plain"
    var frames: [String: String] = [:]
    private var observers: [NSObjectProtocol] = []

    func dump(_ moment: String) {
        for (name, value) in frames.sorted(by: { $0.key < $1.key }) { FlowLog.write("P6 \(mode) \(moment) \(name): \(value)") }
        if let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.windows.first }).first {
            FlowLog.write(String(format: "P6 \(mode) \(moment) UIKit window=%.2f %.2f %.2f %.2f safeAreaInsets t%.2f l%.2f b%.2f r%.2f",
                                 window.frame.minX, window.frame.minY, window.frame.width, window.frame.height,
                                 window.safeAreaInsets.top, window.safeAreaInsets.left, window.safeAreaInsets.bottom, window.safeAreaInsets.right))
        }
    }

    func install() {
        for name in [UIResponder.keyboardDidShowNotification, UIResponder.keyboardDidHideNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { note in
                let frame = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect) ?? .zero
                let moment = name == UIResponder.keyboardDidShowNotification ? "keyboard-up" : "keyboard-down"
                MainActor.assumeIsolated {
                    FlowLog.write(String(format: "P6 \(FrameReports.shared.mode) kbnote \(moment) end=%.2f %.2f %.2f %.2f", frame.minX, frame.minY, frame.width, frame.height))
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { MainActor.assumeIsolated { FrameReports.shared.dump(moment) } }
                }
            })
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { MainActor.assumeIsolated { FrameReports.shared.dump("before") } }
    }
}

extension ElementGroup {
    /// Reports this group's frame in the window (global) and its safe-area insets under `name`.
    @MainActor func reportFrame(_ name: String) -> GeometryChangeScope<Self> {
        onGeometryChange(for: String.self, of: { proxy in
            let f = proxy.frame(in: .global)
            let i = proxy.safeAreaInsets
            func n(_ p: Pixels) -> String { String(format: "%.2f", Double(p.value)) }
            return "\(n(f.origin.x)) \(n(f.origin.y)) \(n(f.size.width)) \(n(f.size.height)) insets t\(n(i.top)) l\(n(i.leading)) b\(n(i.bottom)) r\(n(i.trailing))"
        }, action: { value in FrameReports.shared.frames[name] = value })
    }
}

/// A component as a window root, filling the window.
@MainActor func flowRoot<G: ElementGroup>(@ElementBuilder _ page: () -> G) -> some Element {
    VStack(spacing: Pixels(0)) { page() }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(.background)
}

// MARK: P6 layouts

struct P6Page: Component {
    let mode: String
    @State var text = "field"

    var field: some ElementGroup {
        TextField("", text: $text).accessibilityIdentifier("field").reportFrame("field")
    }

    var stack: some ProposalElementGroup {
        VStack(spacing: Pixels(0)) {
            Spacer().frame(height: Pixels(["container", "all"].contains(mode) ? 72 : 10))
            field
            Spacer()
            Text("marker").frame(maxWidth: .infinity).frame(height: Pixels(40)).background(.orange).reportFrame("marker")
        }
        .reportFrame("stack")
    }

    var content: some ProposalElementGroup {
        switch mode {
        case "container": stack.ignoresSafeArea(.container)
        case "keyboard": stack.ignoresSafeArea(.keyboard)
        case "all": stack.ignoresSafeArea()
        case "containerBottom": stack.ignoresSafeArea(.container, edges: .bottom)
        default: stack
        }
    }
}

// MARK: The flows' pages

/// P1's field: one `TextField` with the text from `TEXT`; buttons put the caret at the start or the end first (`u-start`...) and a
/// timer logs `geom` once focused. Tap points come from `geom`.
struct P1Page: Component {
    let text: String
    @State var value = ""
    @State var selection: TextSelection?

    var content: some ElementGroup {
        VStack(alignment: .leading, spacing: Pixels(12)) {
            Button("Focus") { }.accessibilityIdentifier("focus")
            TextField("", text: $value).accessibilityIdentifier("field")
                .onAppear { value = text }
        }.padding(Edges(all: Pixels(20)))
    }
}

/// A field at the bottom of the window, a field at the top and an echo line.
struct BottomFieldPage: Component {
    @State var top = ""
    @State var bottom = ""

    var content: some ElementGroup {
        VStack(spacing: Pixels(8)) {
            TextField("top", text: $top).accessibilityIdentifier("top-field")
            Text("echo: \(bottom)").accessibilityIdentifier("echo")
            Spacer()
            TextField("bottom", text: $bottom).accessibilityIdentifier("bottom-field")
        }.padding(Edges(all: Pixels(16)))
    }
}

/// A scroller of rows with a bar holding a field above the bottom edge.
struct BarPage: Component {
    @State var bar = ""

    var content: some ElementGroup {
        ProposalScrollView {
            VStack(spacing: Pixels(4)) {
                ForEach(Array(0..<40), id: \.self) { Text("row \($0)").padding(Pixels(8)) }
            }
        }
        .safeAreaInset(edge: .bottom) {
            TextField("bar", text: $bar).accessibilityIdentifier("bar-field").padding(Pixels(8)).background(.surfaceSecondary)
        }
    }
}

/// A button that opens a sheet with a field.
struct SheetPage: Component {
    @State var shown = false
    @State var text = ""

    var content: some ElementGroup {
        VStack(spacing: Pixels(12)) {
            Button("Open sheet") { shown = true }.accessibilityIdentifier("open-sheet")
            Text("sheet text: \(text)").accessibilityIdentifier("sheet-echo")
        }
        .padding(Edges(all: Pixels(20)))
        .sheet(isPresented: $shown) {
            VStack(spacing: Pixels(8)) {
                TextField("in the sheet", text: $text).accessibilityIdentifier("sheet-field")
                Button("Done") { shown = false }.accessibilityIdentifier("sheet-done")
            }.padding(Pixels(16)).frame(width: Pixels(300))
        }
    }
}

/// A field, a `SecureField` and a `TextEditor`, each with an echo.
struct FieldsPage: Component {
    @State var plain = ""
    @State var secret = ""
    @State var editor = "one\ntwo"

    var content: some ElementGroup {
        VStack(alignment: .leading, spacing: Pixels(10)) {
            TextField("plain", text: $plain).accessibilityIdentifier("plain-field")
            Text("plain: \(plain)").accessibilityIdentifier("plain-echo")
            SecureField("secret", text: $secret).accessibilityIdentifier("secure-field")
            Text("secret count: \(secret.count)").accessibilityIdentifier("secure-echo")
            TextEditor("", text: $editor).frame(height: Pixels(120)).accessibilityIdentifier("editor")
            Text("editor: \(editor.count)").accessibilityIdentifier("editor-echo")
        }.padding(Edges(all: Pixels(20)))
    }
}

/// A terminal with no shell (a pty cannot run on iOS): what is typed comes back, Return starts a new prompt and Backspace erases. The
/// bytes the view sends are logged as `TERM in=<hex>`.
@MainActor
final class LoopbackTerminal {
    static let shared = LoopbackTerminal()
    let source: TerminalSnapshotSource

    init() {
        source = TerminalSnapshotSource(emulator: TerminalEmulator(cols: 40, rows: 20), queue: DispatchQueue(label: "loopback.terminal"))
        feed(Array("loopback terminal\r\n$ ".utf8))
    }

    func feed(_ bytes: [UInt8]) { bytes.withUnsafeBytes { source.feed($0) } }

    func send(_ bytes: [UInt8]) {
        FlowLog.write("TERM in=" + bytes.map { String(format: "%02x", $0) }.joined())
        var out: [UInt8] = []
        for byte in bytes {
            switch byte {
            case 13: out += Array("\r\n$ ".utf8)
            case 127: out += [8, 32, 8]
            default: out.append(byte)
            }
        }
        feed(out)
    }
}

@MainActor
func loopbackTerminalContent() -> some Element {
    VStack(spacing: Pixels(0)) {
        TerminalView(snapshotSource: LoopbackTerminal.shared.source, theme: .xterm, accessibilityLabel: "Loopback terminal",
                     onInput: { LoopbackTerminal.shared.send($0) }, onResize: { _ in }, onLink: { _ in nil })
            .font(.system(size: 13, design: .monospaced))
    }
}

/// `METALUI_FLOW_TIMING=1`: every frame's `FrameTiming` sample is logged as `FT idx=<n> input=<kind> ms: total=.. drawable=.. layout=.. prepaint=..
/// paint=.. skips=<n>` (iOS stage 2, Task 13; the platform reports no presentation time, so the committed time ends a frame).
@MainActor
func installFlowTiming(on window: Window) {
    let timing = FrameTiming(capacity: 4096)
    window.frameTiming = timing
    timing.onFrame = { s in
        func ms(_ a: UInt64, _ b: UInt64) -> String { String(format: "%.2f", b >= a ? Double(b - a) / 1e6 : 0) }
        FlowLog.write("FT idx=\(s.frameIndex) input=\(s.inputKind.map { "\($0)" } ?? "-") ms: total=\(ms(s.buildStart, s.commit)) "
                      + "drawable=\(ms(s.buildStart, s.drawableAcquired)) layout=\(ms(s.drawableAcquired, s.layoutEnd)) "
                      + "prepaint=\(ms(s.layoutEnd, s.prepaintEnd)) paint=\(ms(s.prepaintEnd, s.paintEnd)) skips=\(s.drawableSkips)")
    }
}
#endif

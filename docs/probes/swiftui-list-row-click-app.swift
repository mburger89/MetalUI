// SwiftUI probe APP (interactive, driven by real clicks): a `List(selection:)` row label with and without a tap gesture.
// RESULTS ARE NOT RECORDED: this is the instrument for human check `LRC` (docs/verification/human-checks.md); a headless
// probe cannot drive SwiftUI gestures inside a List cell (synthetic NSEvents never reach the tap; record 480). Until a
// person has run it, MetalUI's behaviour (`DD-AK`) rests on Alloy's report, not on a measurement.
//
// BUILD AND RUN:
//   xcrun swiftc -parse-as-library docs/probes/swiftui-list-row-click-app.swift -o <dir>/rowclick && <dir>/rowclick
// Env: ROWCLICK_LOG (log file, default ./rowclick.log), ROWCLICK_QUIT_AFTER (seconds, default 900). Quits on Cmd-Q.
//
// One window "RowClick Probe", 900 x 600 at the top-left. Three columns, each a `List(selection:)` with
// `.contextMenu(forSelectionType: String.self, menu:, primaryAction:)`:
//   A  plain label            B  label with .simultaneousGesture(TapGesture().onEnded { toggle isExpanded })
//   C  label with .onTapGesture { toggle isExpanded }
// Rows per column: group G1 (children a, b), group G2 (children a, b), leaf L. Ids are "<col>.G1", "<col>.G1/a", ...
// Every event is one line, "<seq> <event>", on stdout, in the log file and (last 8) in the window.
import SwiftUI
import AppKit

@MainActor final class Logger: ObservableObject {
    static let shared = Logger()
    @Published var lines: [String] = []
    var seq = 0
    var handle: FileHandle?
    func log(_ s: String) {
        seq += 1
        let line = String(format: "%03d ", seq) + s
        print(line)
        handle?.write((line + "\n").data(using: .utf8)!)
        lines.append(line)
        if lines.count > 8 { lines.removeFirst(lines.count - 8) }
    }
}

@MainActor final class Column: ObservableObject {
    let name: String
    init(_ n: String) { name = n }
    @Published var sel: Set<String> = [] { didSet { if oldValue != sel { Logger.shared.log("\(name) selection \(oldValue.sorted()) -> \(sel.sorted())") } } }
    @Published var expanded: Set<String> = []
    func bind(_ id: String) -> Binding<Bool> {
        Binding(get: { self.expanded.contains(id) }, set: { v in
            Logger.shared.log("\(self.name) isExpanded[\(id)] = \(v)")
            if v { self.expanded.insert(id) } else { self.expanded.remove(id) } })
    }
}

enum Kind { case plain, simul, tap }

struct Label3: View {
    let id: String
    let kind: Kind
    let toggle: Binding<Bool>?
    var body: some View {
        let t = Text(id).font(.system(size: 18)).frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
        switch kind {
        case .plain: t
        case .simul:
            t.simultaneousGesture(TapGesture().onEnded {
                Logger.shared.log("tap(simultaneousGesture) \(id)"); toggle?.wrappedValue.toggle() })
        case .tap:
            t.onTapGesture { Logger.shared.log("tap(onTapGesture) \(id)"); toggle?.wrappedValue.toggle() }
        }
    }
}

struct Group3: View {
    let col: Column
    let kind: Kind
    let g: String
    var body: some View {
        let id = "\(col.name).\(g)"
        DisclosureGroup(isExpanded: col.bind(id)) {
            ForEach(["a", "b"], id: \.self) { Label3(id: "\(id)/\($0)", kind: .plain, toggle: nil) }
        } label: { Label3(id: id, kind: kind, toggle: col.bind(id)) }
    }
}

struct ColumnView: View {
    @ObservedObject var col: Column
    let kind: Kind
    let title: String
    var body: some View {
        VStack(spacing: 4) {
            Text(title).font(.headline)
            List(selection: $col.sel) {
                Group3(col: col, kind: kind, g: "G1")
                Group3(col: col, kind: kind, g: "G2")
                Label3(id: "\(col.name).L", kind: .plain, toggle: nil)
            }
            .contextMenu(forSelectionType: String.self) { items in
                Button("Menu \(items.count)") { Logger.shared.log("\(col.name) menu item \(items.sorted())") }
            } primaryAction: { items in
                Logger.shared.log("\(col.name) primaryAction \(items.sorted())")
            }
        }
    }
}

struct RootView: View {
    @ObservedObject var logger = Logger.shared
    let cols = [Column("A"), Column("B"), Column("C")]
    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                ColumnView(col: cols[0], kind: .plain, title: "A  plain label")
                ColumnView(col: cols[1], kind: .simul, title: "B  simultaneousGesture(TapGesture)")
                ColumnView(col: cols[2], kind: .tap, title: "C  onTapGesture")
            }
            Text(logger.lines.joined(separator: "\n"))
                .font(.system(size: 13, design: .monospaced))
                .frame(maxWidth: .infinity, minHeight: 130, alignment: .topLeading)
                .padding(6).background(Color.black.opacity(0.08))
        }
        .padding(8)
    }
}

final class Delegate: NSObject, NSApplicationDelegate {
    var window: NSWindow?
    func applicationDidFinishLaunching(_ n: Notification) {
        let env = ProcessInfo.processInfo.environment
        let path = env["ROWCLICK_LOG"] ?? "rowclick.log"
        FileManager.default.createFile(atPath: path, contents: nil)
        let lg = Logger.shared
        lg.handle = FileHandle(forWritingAtPath: path)
        let menu = NSMenu(); let item = NSMenuItem(); menu.addItem(item)
        let sub = NSMenu(); sub.addItem(NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        item.submenu = sub
        NSApp.mainMenu = menu
        let w = NSWindow(contentRect: CGRect(x: 40, y: 1080 - 40 - 600 - 40, width: 900, height: 600),
                         styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = "RowClick Probe"
        w.contentView = NSHostingView(rootView: RootView())
        w.setFrameTopLeftPoint(CGPoint(x: 40, y: (NSScreen.screens.first?.frame.height ?? 1080) - 40))
        w.makeKeyAndOrderFront(nil)
        window = w
        NSApp.activate(ignoringOtherApps: true)
        lg.log("start: window \(NSStringFromRect(w.frame))")
        let secs = Double(env["ROWCLICK_QUIT_AFTER"] ?? "") ?? 900
        Timer.scheduledTimer(withTimeInterval: secs, repeats: false) { _ in lg.log("quit (timer)"); NSApp.terminate(nil) }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
}

@main struct RowClickApp {
    @MainActor static func main() {
        setvbuf(stdout, nil, _IOLBF, 0)
        let app = NSApplication.shared
        let d = Delegate()
        app.delegate = d
        app.setActivationPolicy(.regular)
        app.run()
    }
}

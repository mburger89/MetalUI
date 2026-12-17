// App of probe IOS-P9: a presentation holding a TextField, with the keyboard up. CASE: `sheet` (large), `sheetMedium`
// (.presentationDetents([.medium])), `popover` (.popover with .presentationCompactAdaptation(.popover)), `alert` (an
// .alert with a TextField), `sheetOver` (the keyboard is already up from a field behind when the sheet opens, and the sheet's
// own field takes the focus). Reports frames in global coordinates of the presented content's marker (bottom pinned) and its
// field, the presented view controllers' frames in the window, and the keyboard notifications' end frames.
import SwiftUI
import UIKit

@main struct P9App: App { var body: some Scene { WindowGroup { P9View() } } }

struct P9View: View {
    let mode = ProcessInfo.processInfo.environment["CASE"] ?? "sheet"
    @State var shown = false
    @State var text = "behind"
    @State var inner = "inside"
    @State var frames: [String: String] = [:]
    @FocusState var behind: Bool
    @FocusState var inside: Bool
    var body: some View {
        VStack(spacing: 12) {
            TextField("", text: $text).textFieldStyle(.roundedBorder).focused($behind).accessibilityIdentifier("behind")
            Button("Present") { shown = true }.accessibilityIdentifier("present")
            Spacer()
        }.padding(20)
        .modifier(Presenter(mode: mode, shown: $shown, inner: $inner, inside: $inside))
        .onPreferenceChange(ProbeReportKey.self) { frames = $0 }
        .onAppear {
            ProbeKeyboard.install { s in
                ProbeLog.write("P9 \(mode) kbnote \(s)")
                if s.hasPrefix("DidShow") { DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { dump("keyboard-up") } }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { dump("before") }
        }
    }
    func dump(_ moment: String) {
        for (k, v) in frames.sorted(by: { $0.key < $1.key }) { ProbeLog.write("P9 \(mode) \(moment) \(k): \(v)") }
        var vc = ProbeWindow.window?.rootViewController
        var depth = 0
        while let p = vc?.presentedViewController {
            let v = p.view!
            let pc = p.presentationController
            ProbeLog.write("P9 \(mode) \(moment) presented[\(depth)] \(type(of: p)) view=\(ProbeWindow.rect(v)) presentation=\(type(of: pc as Any)) frameOfPresentedView=\(pc?.frameOfPresentedViewInContainerView ?? .zero)")
            vc = p; depth += 1
        }
        for w in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).flatMap({ $0.windows }) {
            ProbeLog.write("P9 \(mode) \(moment) window \(type(of: w)) level=\(w.windowLevel.rawValue) frame=\(ProbeWindow.rect(w)) key=\(w.isKeyWindow)")
        }
        for a in ProbeWindow.window?.probeDescendants().filter({ String(describing: type(of: $0)).contains("Alert") || String(describing: type(of: $0)).contains("Popover") }) ?? [] where a.window != nil {
            ProbeLog.write("P9 \(mode) \(moment) uikit \(type(of: a)) frame=\(ProbeWindow.rect(a))")
        }
    }
}

struct Presenter: ViewModifier {
    let mode: String
    @Binding var shown: Bool
    @Binding var inner: String
    var inside: FocusState<Bool>.Binding
    func body(content: Content) -> some View {
        switch mode {
        case "popover":
            content.popover(isPresented: $shown) { panel.presentationCompactAdaptation(.popover) }
        case "alert":
            content.alert("Title", isPresented: $shown) {
                TextField("alert field", text: $inner).accessibilityIdentifier("inside")
                Button("OK") {}
                Button("Cancel", role: .cancel) {}
            }
        case "sheetMedium":
            content.sheet(isPresented: $shown) { panel.presentationDetents([.medium]) }
        default:
            content.sheet(isPresented: $shown) { panel }
        }
    }
    var panel: some View {
        VStack(spacing: 8) {
            TextField("", text: $inner).textFieldStyle(.roundedBorder).focused(inside).accessibilityIdentifier("inside").probeReport("innerField")
            Spacer()
            Text("panel marker").frame(maxWidth: .infinity).frame(height: 40).background(Color.orange.opacity(0.4)).probeReport("panelMarker", insets: true)
        }.padding(16).frame(minWidth: 280, minHeight: 300).probeReport("panel", insets: true)
    }
}

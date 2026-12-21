// SwiftUI probe: the point size of every text style at every Dynamic Type size on iOS, the default font, and what does
// not scale (iOS stage 3, 2026-12-17). Evidence for the `UC-` typography ruling
// (docs/superpowers/2026-12-17-ios-control-styles-decisions.md).
//
// HOW TO RUN (iOS Simulator; the harness compiles, wraps in an .app, installs, launches):
//
//   docs/probes/ios/run-probe.sh docs/probes/swiftui-ios-text-styles.swift "iPad (A16)"
//
// Needs iOS 26 (`Font.resolve(in:)`); on an older OS it prints one line and exits 1. `?` is a weight the probe cannot name
// (`Font.Resolved`'s semibold does not equal `.semibold`); IOS-F5 reads the headline as `.SFUI-Semibold`.
//
// FINDINGS:
// - IOS-F1. The table. At `.large` (the default): 34, 28, 22, 20, 17 semibold, 15, 17, 16, 13, 12, 11. `caption2` is regular.
// - IOS-F2. The default font is `.body`, so it scales; `.system(size:)` does not; `.custom(_:size:)` scales with body (13 to
//   11, 17 and 37), `relativeTo:` with its style, `fixedSize:` not. A switch does not scale; a bordered button keeps its 7
//   points of vertical padding (77.5 = 63.5 + 14 at accessibility5, its horizontal padding growing to 22); `padding()` stays 16.
// - IOS-F3. `controlSize` does not change the default font (17 at every size), unlike macOS's 9, 11, 13. A bordered button's
//   smaller label at `.mini` and `.small` (15 pt, probe swiftui-ios-controls IOS-B2, B3) is not in the environment's font.
// - IOS-F4. One line's height per style: 41, 33.5, 26.5, 24, 20.5, 18, 20.5, 19.5, 16, 14.5, 13.5.
//
// RECORDED 2026-12-17, iOS Simulator 27.3, iPad (A16), Xcode 27.3, two runs byte-identical.
//
// OUTPUT, verbatim:
//
//   device=iPad os=27.3
//   IOS-F1 xSmall: largeTitle=31/re title=25/re title2=19/re title3=17/re headline=14/? subheadline=12/re body=14/re callout=13/re footnote=12/re caption=11/re caption2=11/re
//   IOS-F1 small: largeTitle=32/re title=26/re title2=20/re title3=18/re headline=15/? subheadline=13/re body=15/re callout=14/re footnote=12/re caption=11/re caption2=11/re
//   IOS-F1 medium: largeTitle=33/re title=27/re title2=21/re title3=19/re headline=16/? subheadline=14/re body=16/re callout=15/re footnote=12/re caption=11/re caption2=11/re
//   IOS-F1 large: largeTitle=34/re title=28/re title2=22/re title3=20/re headline=17/? subheadline=15/re body=17/re callout=16/re footnote=13/re caption=12/re caption2=11/re
//   IOS-F1 xLarge: largeTitle=36/re title=30/re title2=24/re title3=22/re headline=19/? subheadline=17/re body=19/re callout=18/re footnote=15/re caption=14/re caption2=13/re
//   IOS-F1 xxLarge: largeTitle=38/re title=32/re title2=26/re title3=24/re headline=21/? subheadline=19/re body=21/re callout=20/re footnote=17/re caption=16/re caption2=15/re
//   IOS-F1 xxxLarge: largeTitle=40/re title=34/re title2=28/re title3=26/re headline=23/? subheadline=21/re body=23/re callout=22/re footnote=19/re caption=18/re caption2=17/re
//   IOS-F1 accessibility1: largeTitle=44/re title=38/re title2=34/re title3=31/re headline=28/? subheadline=25/re body=28/re callout=26/re footnote=23/re caption=22/re caption2=20/re
//   IOS-F1 accessibility2: largeTitle=48/re title=43/re title2=39/re title3=37/re headline=33/? subheadline=30/re body=33/re callout=32/re footnote=27/re caption=26/re caption2=24/re
//   IOS-F1 accessibility3: largeTitle=52/re title=48/re title2=44/re title3=43/re headline=40/? subheadline=36/re body=40/re callout=38/re footnote=33/re caption=32/re caption2=29/re
//   IOS-F1 accessibility4: largeTitle=56/re title=53/re title2=50/re title3=49/re headline=47/? subheadline=42/re body=47/re callout=44/re footnote=38/re caption=37/re caption2=34/re
//   IOS-F1 accessibility5: largeTitle=60/re title=58/re title2=56/re title3=55/re headline=53/? subheadline=49/re body=53/re callout=51/re footnote=44/re caption=43/re caption2=40/re
//   IOS-F2 xSmall: default=14/re system13=13/re custom13=11/re customFixed13=13/re customRelCaption13=11/re Text=35.5x17 Text13=33x16 ToggleSize=61x28 Bordered=59.5x31 padding()=67.5x49
//   IOS-F2 large: default=17/re system13=13/re custom13=13/re customFixed13=13/re customRelCaption13=13/re Text=41.5x20.5 Text13=33x16 ToggleSize=61x28 Bordered=65.5x34.5 padding()=73.5x52.5
//   IOS-F2 xxxLarge: default=23/re system13=13/re custom13=17/re customFixed13=13/re customRelCaption13=19/re Text=54.5x27.5 Text13=33x16 ToggleSize=61x28 Bordered=78.5x41.5 padding()=86.5x59.5
//   IOS-F2 accessibility5: default=53/re system13=13/re custom13=37/re customFixed13=13/re customRelCaption13=41/re Text=123.5x63.5 Text13=33x16 ToggleSize=61x28 Bordered=167.5x77.5 padding()=155.5x95.5
//   IOS-F3 mini: envFont=17/re bordered=17/re prominent=17/re toggleLabel=17/re
//   IOS-F3 small: envFont=17/re bordered=17/re prominent=17/re toggleLabel=17/re
//   IOS-F3 regular: envFont=17/re bordered=17/re prominent=17/re toggleLabel=17/re
//   IOS-F3 large: envFont=17/re bordered=17/re prominent=17/re toggleLabel=17/re
//   IOS-F3 extraLarge: envFont=17/re bordered=17/re prominent=17/re toggleLabel=17/re
//   IOS-F4 boxes: largeTitle=80x41 title=66.5x33.5 title2=52x26.5 title3=48x24 headline=43.5x20.5 subheadline=37.5x18 body=41.5x20.5 callout=39.5x19.5 footnote=33x16 caption=31x14.5 caption2=28.5x13.5
//   IOS-F5 headline: .SFUI-Semibold 17 lineHeight=20.29 leading=1.71
//   IOS-F5 body: .SFUI-Regular 17 lineHeight=20.29 leading=1.71
//   IOS-F5 caption2: .SFUI-Regular 11 lineHeight=13.13 leading=-0.13

import SwiftUI
import UIKit

@MainActor func p(_ s: String) { print(s); fflush(stdout) }
func n(_ v: CGFloat) -> String { let r = (v * 100).rounded() / 100; return r == r.rounded() ? String(Int(r)) : String(Double(r)) }

/// A body may be evaluated twice; a line keeps one answer.
func add(_ line: inout [String], _ s: String) { if !line.contains(s) { line.append(s) } }
@available(iOS 26.0, *)
struct Reader: View {
    let name: String; let font: Font?
    let out: (String) -> Void
    @Environment(\.fontResolutionContext) var ctx
    @Environment(\.font) var envFont
    var body: some View {
        let _ = {
            let f = font ?? envFont ?? .body
            let r = f.resolve(in: ctx)
            out("\(name)=\(n(r.pointSize))/\(wn(r.weight))")
        }()
        Color.clear
    }
    func wn(_ w: Font.Weight) -> String {
        for (k, v) in [("ul", Font.Weight.ultraLight), ("th", .thin), ("li", .light), ("re", .regular), ("me", .medium), ("sb", .semibold), ("bo", .bold), ("he", .heavy), ("bl", .black)] where v == w { return k }
        return "?"
    }
}

@main struct Probe: App {
    var body: some Scene { WindowGroup { Color.white.onAppear { Task { @MainActor in
        guard #available(iOS 26.0, *) else { p("needs iOS 26 (Font.resolve)"); exit(1) }
        try? await Task.sleep(nanoseconds: 800_000_000)
        let w = (UIApplication.shared.connectedScenes.first as! UIWindowScene).windows.first!
        p("device=\(UIDevice.current.model) os=\(UIDevice.current.systemVersion)")
        let styles: [(String, Font.TextStyle)] = [("largeTitle", .largeTitle), ("title", .title), ("title2", .title2), ("title3", .title3), ("headline", .headline), ("subheadline", .subheadline), ("body", .body), ("callout", .callout), ("footnote", .footnote), ("caption", .caption), ("caption2", .caption2)]
        @MainActor func show(_ v: some View) async { let h = UIHostingController(rootView: v); h.view.frame = CGRect(x: 0, y: 0, width: 50, height: 50); w.addSubview(h.view); h.view.layoutIfNeeded(); h.view.removeFromSuperview() }
        for size in DynamicTypeSize.allCases {
            var line: [String] = []
            for (nm, st) in styles { await show(Reader(name: nm, font: .system(st)) { add(&line, $0) }.dynamicTypeSize(size)) }
            p("IOS-F1 \(size): " + line.joined(separator: " "))
        }
        for size in [DynamicTypeSize.xSmall, .large, .xxxLarge, .accessibility5] {
            var line: [String] = []
            for (nm, f) in [("default", nil as Font?), ("system13", .system(size: 13)), ("custom13", .custom("Menlo", size: 13)), ("customFixed13", .custom("Menlo", fixedSize: 13)), ("customRelCaption13", .custom("Menlo", size: 13, relativeTo: .caption))] { await show(Reader(name: nm, font: f) { add(&line, $0) }.dynamicTypeSize(size)) }
            @MainActor func h(_ v: some View) -> String { let c = UIHostingController(rootView: v.dynamicTypeSize(size)); c.safeAreaRegions = []; let s = c.sizeThatFits(in: CGSize(width: 400, height: 2000)); return "\(n(s.width))x\(n(s.height))" }
            line.append("Text=" + h(Text("Label")))
            line.append("Text13=" + h(Text("Label").font(.system(size: 13))))
            line.append("ToggleSize=" + h(Toggle("Label", isOn: .constant(true)).labelsHidden()))
            line.append("Bordered=" + h(Button("Label") {}.buttonStyle(.bordered)))
            line.append("padding()=" + h(Text("Label").padding()))
            p("IOS-F2 \(size): " + line.joined(separator: " "))
        }
        for c in [ControlSize.mini, .small, .regular, .large, .extraLarge] {
            var line: [String] = []
            await show(Reader(name: "envFont", font: nil) { add(&line, $0) }.controlSize(c))
            for (nm, b) in [("bordered", AnyView(Button {} label: { Reader(name: "bordered", font: nil) { add(&line, $0) } }.buttonStyle(.bordered))), ("prominent", AnyView(Button {} label: { Reader(name: "prominent", font: nil) { add(&line, $0) } }.buttonStyle(.borderedProminent))), ("toggleLabel", AnyView(Toggle(isOn: .constant(true)) { Reader(name: "toggleLabel", font: nil) { add(&line, $0) } }))] { _ = nm; await show(b.controlSize(c)) }
            p("IOS-F3 \(c): " + line.joined(separator: " "))
        }
        var line: [String] = []
        for (nm, st) in styles { let h = UIHostingController(rootView: Text("Label").font(.system(st))); h.safeAreaRegions = []; let s = h.sizeThatFits(in: CGSize(width: 400, height: 400)); line.append("\(nm)=\(n(s.width))x\(n(s.height))") }
        p("IOS-F4 boxes: " + line.joined(separator: " "))
        for (nm, st) in [("headline", UIFont.TextStyle.headline), ("body", .body), ("caption2", .caption2)] { let f = UIFont.preferredFont(forTextStyle: st); p("IOS-F5 \(nm): \(f.fontName) \(n(f.pointSize)) lineHeight=\(n(f.lineHeight)) leading=\(n(f.leading))") }
        exit(0)
    } } } }
}

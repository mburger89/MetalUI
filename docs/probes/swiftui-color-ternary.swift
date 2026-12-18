// SwiftUI probe: a ternary of two `Color` values as a modifier argument (MetalFlow gap, record 506,
// ruling TE-AY item 4 in docs/superpowers/2026-09-28-text-semantics-decisions.md). Class A.
//
// HOW TO RUN (type check only, SA-O):
//
//   xcrun swiftc -typecheck docs/probes/swiftui-color-ternary.swift && echo OK
//
// RECORDED OUTPUT (two identical runs): `OK`, no diagnostics. A ternary of two `Color` values, plain and
// nested, compiles in `.foregroundColor`, `.foregroundStyle` and `.background`, so SwiftUI accepts what
// MetalFlow wrote; MetalUI's `Text.foregroundColor(_: Color?)` accepts the same chains (the
// `theChainsCompileAndBuild` guard).
import SwiftUI

enum Palette {
    static let text = Color(red: 0.9, green: 0.9, blue: 0.9)
    static let body = Color(red: 0.7, green: 0.7, blue: 0.7)
    static let ok = Color.green
    static let muted = Color.gray
    static let warn = Color.orange
}

struct Probe: View {
    let index = 0, selected = 0, outcome = 1
    var body: some View {
        HStack {
            Text(verbatim: "path").font(.system(size: 12))
                .foregroundColor(index == selected ? Palette.text : Palette.body)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("o").foregroundColor(outcome == 1 ? Palette.ok : outcome == 2 ? Palette.muted : Palette.warn)
            Text("p").foregroundStyle(index == selected ? Palette.text : Palette.body)
            Text("q").background(index == selected ? Palette.warn : Palette.muted, in: Capsule())
        }
    }
}

// SwiftUI probe: `EnvironmentValues.sidebarRowSize` (`SidebarRowSize`: .small, .medium, .large) on a hierarchical `List`, measured
// through the NSOutlineView SwiftUI builds on macOS. Evidence for ruling OG-R in
// docs/superpowers/2026-11-15-outline-disclosure-decisions.md. Companion to docs/probes/swiftui-outline.swift (same instrument).
//
// HOW TO RUN (ruling SA-O's two forms; an arm name restricts the run: `S` sidebar in a NavigationSplitView, `H` plain List in an
// HSplitView, `X` extras (defaultMinListRowHeight, listRowInsets, icon scaling); no argument runs all, about 40 s):
//
//   /usr/bin/swift docs/probes/swiftui-sidebar-row-size.swift
//   xcrun swiftc docs/probes/swiftui-sidebar-row-size.swift -o /tmp/sidebar-size-probe && /tmp/sidebar-size-probe
//
// THE INSTRUMENT. A `List(_:children:selection:)` in an ordered-in 800 x 400 borderless window (a key-window subclass, as the outline
// probe's) is a `SwiftUIOutlineListView`. Per case: `rect(ofRow:).height`, `indentationPerLevel`, the title's leading x relative to the
// outline view at depth 0/1/2 (`onGeometryChange` of a custom `LabelStyle`'s title), the outline cell of a group (the chevron slot),
// the chevron ink box (a 2x snapshot, alpha above 0.35), the selection highlight's left inset and corner radius (the outline probe's
// P-L4 scan of a 2x snapshot of the selected row), the title's height (a 13 pt system font is 16 tall; the ratio gives the font size)
// and the icon's frame (does an icon `Label` scale?). `NSTableView.rowSizeStyle` is printed as AppKit's own record of the choice.
// The tree is the outline probe's: A [ A/B [ A/B/D, A/B/E ], A/C ], Z, M [ M/N ], every group expanded.
//
// SYSTEM SETTING: run with `-NSTableViewDefaultSizeMode 1` (or 2, 3) before the arm names to put the value in the argument domain.
// `NSTableViewDefaultSizeMode` (System Settings > Appearance > Sidebar icon size) is read by AppKit at the global
// domain: this machine has none set (`defaults read -g NSTableViewDefaultSizeMode` finds no key), so "no override" is the system's
// default, which the table below shows is the `.medium` row. The probe does not write the system default.
//
// RECORDED 2026-12-05, macOS 27.2.1, Apple Swift 6.4.2, arm64, screen unlocked, one 1x display. Two identical runs (the compiled
// form and the script form); the output of the first, verbatim:
//
// RUN 1 (compiled form), all arms:
//   NSTableViewDefaultSizeMode (global domain) = unset
//   --- S: List(_:children:selection:) .listStyle(.sidebar) in a NavigationSplitView sidebar
//   sidebar env=none: rowH=32 indent/level=12 rowSizeStyle=2 style=3 titleX d0/d1/d2=25/37/49 (leaf Z 25, A/C 37) titleH=16 no icon chevronCell=13x32 at x 12 ink=8.5x5 firstRowY=10
//         highlight(A/C): left 10 right 10 top 0 bottom 0 corner2x=[13, 9, 7, 6, 5, 4, 3, 2, 2, 1, 1, 1, 1, 0] radius~7 rowRect=32
//   sidebar env=small: rowH=24 indent/level=12 rowSizeStyle=1 style=3 titleX d0/d1/d2=25/37/49 (leaf Z 25, A/C 37) titleH=14 no icon chevronCell=13x24 at x 12 ink=8.5x5 firstRowY=10
//         highlight(A/C): left 10 right 10 top 0 bottom 0 corner2x=[13, 9, 7, 6, 5, 4, 3, 2, 2, 1, 1, 1, 1, 0] radius~7 rowRect=24
//   sidebar env=medium: rowH=32 indent/level=12 rowSizeStyle=2 style=3 titleX d0/d1/d2=25/37/49 (leaf Z 25, A/C 37) titleH=16 no icon chevronCell=13x32 at x 12 ink=8.5x5 firstRowY=10
//         highlight(A/C): left 10 right 10 top 0 bottom 0 corner2x=[13, 9, 7, 6, 5, 4, 3, 2, 2, 1, 1, 1, 1, 0] radius~7 rowRect=32
//   sidebar env=large: rowH=40 indent/level=12 rowSizeStyle=3 style=3 titleX d0/d1/d2=25/37/49 (leaf Z 25, A/C 37) titleH=19 no icon chevronCell=13x40 at x 12 ink=8.5x5 firstRowY=10
//         highlight(A/C): left 10 right 10 top 0 bottom 0 corner2x=[13, 9, 7, 6, 5, 4, 3, 2, 2, 1, 1, 1, 1, 0] radius~7 rowRect=40
//   --- H: List(_:children:selection:) (automatic style) in an HSplitView
//   hsplit env=none: rowH=24 indent/level=13 rowSizeStyle=0 style=2 titleX d0/d1/d2=25/38/51 (leaf Z 25, A/C 38) titleH=16 no icon chevronCell=13x24 at x 12 ink=7x4 firstRowY=10
//         highlight(A/C): left 10 right 10 top 0 bottom 0 corner2x=[13, 9, 7, 6, 5, 4, 3, 2, 2, 1, 1, 1, 1, 0] radius~7 rowRect=24
//   hsplit env=small: rowH=24 indent/level=13 rowSizeStyle=0 style=2 titleX d0/d1/d2=25/38/51 (leaf Z 25, A/C 38) titleH=16 no icon chevronCell=13x24 at x 12 ink=7x4 firstRowY=10
//         highlight(A/C): left 10 right 10 top 0 bottom 0 corner2x=[13, 9, 7, 6, 5, 4, 3, 2, 2, 1, 1, 1, 1, 0] radius~7 rowRect=24
//   hsplit env=medium: rowH=24 indent/level=13 rowSizeStyle=0 style=2 titleX d0/d1/d2=25/38/51 (leaf Z 25, A/C 38) titleH=16 no icon chevronCell=13x24 at x 12 ink=7x4 firstRowY=10
//         highlight(A/C): left 10 right 10 top 0 bottom 0 corner2x=[13, 9, 7, 6, 5, 4, 3, 2, 2, 1, 1, 1, 1, 0] radius~7 rowRect=24
//   hsplit env=large: rowH=24 indent/level=13 rowSizeStyle=0 style=2 titleX d0/d1/d2=25/38/51 (leaf Z 25, A/C 38) titleH=16 no icon chevronCell=13x24 at x 12 ink=7x4 firstRowY=10
//         highlight(A/C): left 10 right 10 top 0 bottom 0 corner2x=[13, 9, 7, 6, 5, 4, 3, 2, 2, 1, 1, 1, 1, 0] radius~7 rowRect=24
//   --- X: icon Label scaling; defaultMinListRowHeight 28 and 60; listRowInsets; env written on the List itself
//   sidebar+icons env=none: rowH=32 indent/level=12 rowSizeStyle=2 style=3 titleX d0/d1/d2=44/56/68 (leaf Z 44, A/C 56) titleH=16 icon 15x16 chevronCell=13x32 at x 12 ink=8.5x5 firstRowY=10
//         highlight(A/C): left 10 right 10 top 0 bottom 0 corner2x=[13, 9, 7, 6, 5, 4, 3, 2, 2, 1, 1, 1, 1, 0] radius~7 rowRect=32
//   sidebar+icons env=small: rowH=24 indent/level=12 rowSizeStyle=1 style=3 titleX d0/d1/d2=41/53/65 (leaf Z 41, A/C 53) titleH=14 icon 12x14 chevronCell=13x24 at x 12 ink=8.5x5 firstRowY=10
//         highlight(A/C): left 10 right 10 top 0 bottom 0 corner2x=[13, 9, 7, 6, 5, 4, 3, 2, 2, 1, 1, 1, 1, 0] radius~7 rowRect=24
//   sidebar+icons env=medium: rowH=32 indent/level=12 rowSizeStyle=2 style=3 titleX d0/d1/d2=44/56/68 (leaf Z 44, A/C 56) titleH=16 icon 15x16 chevronCell=13x32 at x 12 ink=8.5x5 firstRowY=10
//         highlight(A/C): left 10 right 10 top 0 bottom 0 corner2x=[13, 9, 7, 6, 5, 4, 3, 2, 2, 1, 1, 1, 1, 0] radius~7 rowRect=32
//   sidebar+icons env=large: rowH=40 indent/level=12 rowSizeStyle=3 style=3 titleX d0/d1/d2=46/58/70 (leaf Z 46, A/C 58) titleH=19 icon 17x18 chevronCell=13x40 at x 12 ink=8.5x5 firstRowY=10
//         highlight(A/C): left 10 right 10 top 0 bottom 0 corner2x=[13, 9, 7, 6, 5, 4, 3, 2, 2, 1, 1, 1, 1, 0] radius~7 rowRect=40
//   sidebar env-on-list=none: rowH=32 indent/level=12 rowSizeStyle=2 style=3 titleX d0/d1/d2=25/37/49 (leaf Z 25, A/C 37) titleH=16 no icon chevronCell=13x32 at x 12 ink=8.5x5 firstRowY=10
//         highlight(A/C): left 10 right 10 top 0 bottom 0 corner2x=[13, 9, 7, 6, 5, 4, 3, 2, 2, 1, 1, 1, 1, 0] radius~7 rowRect=32
//   sidebar env-on-list=large: rowH=40 indent/level=12 rowSizeStyle=3 style=3 titleX d0/d1/d2=25/37/49 (leaf Z 25, A/C 37) titleH=19 no icon chevronCell=13x40 at x 12 ink=8.5x5 firstRowY=10
//         highlight(A/C): left 10 right 10 top 0 bottom 0 corner2x=[13, 9, 7, 6, 5, 4, 3, 2, 2, 1, 1, 1, 1, 0] radius~7 rowRect=40
//   sidebar minH=28 env=none: rowH=32 indent/level=12 rowSizeStyle=2 style=3 titleX d0/d1/d2=25/37/49 (leaf Z 25, A/C 37) titleH=16 no icon chevronCell=13x32 at x 12 ink=8.5x5 firstRowY=10
//         highlight(A/C): left 10 right 10 top 0 bottom 0 corner2x=[13, 9, 7, 6, 5, 4, 3, 2, 2, 1, 1, 1, 1, 0] radius~7 rowRect=32
//   sidebar minH=28 env=small: rowH=24 indent/level=12 rowSizeStyle=1 style=3 titleX d0/d1/d2=25/37/49 (leaf Z 25, A/C 37) titleH=14 no icon chevronCell=13x24 at x 12 ink=8.5x5 firstRowY=10
//         highlight(A/C): left 10 right 10 top 0 bottom 0 corner2x=[13, 9, 7, 6, 5, 4, 3, 2, 2, 1, 1, 1, 1, 0] radius~7 rowRect=24
//   sidebar minH=28 env=large: rowH=40 indent/level=12 rowSizeStyle=3 style=3 titleX d0/d1/d2=25/37/49 (leaf Z 25, A/C 37) titleH=19 no icon chevronCell=13x40 at x 12 ink=8.5x5 firstRowY=10
//         highlight(A/C): left 10 right 10 top 0 bottom 0 corner2x=[13, 9, 7, 6, 5, 4, 3, 2, 2, 1, 1, 1, 1, 0] radius~7 rowRect=40
//   sidebar minH=60 env=none: rowH=32 indent/level=12 rowSizeStyle=2 style=3 titleX d0/d1/d2=25/37/49 (leaf Z 25, A/C 37) titleH=16 no icon chevronCell=13x32 at x 12 ink=8.5x5 firstRowY=10
//         highlight(A/C): left 10 right 10 top 0 bottom 0 corner2x=[13, 9, 7, 6, 5, 4, 3, 2, 2, 1, 1, 1, 1, 0] radius~7 rowRect=32
//   sidebar minH=60 env=small: rowH=24 indent/level=12 rowSizeStyle=1 style=3 titleX d0/d1/d2=25/37/49 (leaf Z 25, A/C 37) titleH=14 no icon chevronCell=13x24 at x 12 ink=8.5x5 firstRowY=10
//         highlight(A/C): left 10 right 10 top 0 bottom 0 corner2x=[13, 9, 7, 6, 5, 4, 3, 2, 2, 1, 1, 1, 1, 0] radius~7 rowRect=24
//   sidebar minH=60 env=large: rowH=40 indent/level=12 rowSizeStyle=3 style=3 titleX d0/d1/d2=25/37/49 (leaf Z 25, A/C 37) titleH=19 no icon chevronCell=13x40 at x 12 ink=8.5x5 firstRowY=10
//         highlight(A/C): left 10 right 10 top 0 bottom 0 corner2x=[13, 9, 7, 6, 5, 4, 3, 2, 2, 1, 1, 1, 1, 0] radius~7 rowRect=40
//   sidebar minH=20 env=none: rowH=32 indent/level=12 rowSizeStyle=2 style=3 titleX d0/d1/d2=25/37/49 (leaf Z 25, A/C 37) titleH=16 no icon chevronCell=13x32 at x 12 ink=8.5x5 firstRowY=10
//         highlight(A/C): left 10 right 10 top 0 bottom 0 corner2x=[13, 9, 7, 6, 5, 4, 3, 2, 2, 1, 1, 1, 1, 0] radius~7 rowRect=32
//   sidebar minH=20 env=small: rowH=24 indent/level=12 rowSizeStyle=1 style=3 titleX d0/d1/d2=25/37/49 (leaf Z 25, A/C 37) titleH=14 no icon chevronCell=13x24 at x 12 ink=8.5x5 firstRowY=10
//         highlight(A/C): left 10 right 10 top 0 bottom 0 corner2x=[13, 9, 7, 6, 5, 4, 3, 2, 2, 1, 1, 1, 1, 0] radius~7 rowRect=24
//   sidebar minH=20 env=large: rowH=40 indent/level=12 rowSizeStyle=3 style=3 titleX d0/d1/d2=25/37/49 (leaf Z 25, A/C 37) titleH=19 no icon chevronCell=13x40 at x 12 ink=8.5x5 firstRowY=10
//         highlight(A/C): left 10 right 10 top 0 bottom 0 corner2x=[13, 9, 7, 6, 5, 4, 3, 2, 2, 1, 1, 1, 1, 0] radius~7 rowRect=40
//   hsplit minH=28 env=none: rowH=28 indent/level=13 rowSizeStyle=0 style=2 titleX d0/d1/d2=25/38/51 (leaf Z 25, A/C 38) titleH=16 no icon chevronCell=13x28 at x 12 ink=7x4 firstRowY=10
//         highlight(A/C): left 10 right 10 top 0 bottom 0 corner2x=[13, 9, 7, 6, 5, 4, 3, 2, 2, 1, 1, 1, 1, 0] radius~7 rowRect=28
//   hsplit minH=60 env=none: rowH=60 indent/level=13 rowSizeStyle=0 style=2 titleX d0/d1/d2=25/38/51 (leaf Z 25, A/C 38) titleH=16 no icon chevronCell=13x60 at x 12 ink=7x4 firstRowY=10
//         highlight(A/C): left 10 right 10 top 0 bottom 0 corner2x=[13, 9, 7, 6, 5, 4, 3, 2, 2, 1, 1, 1, 1, 0] radius~7 rowRect=60
//   sidebar listRowInsets(leading 30) env=none: rowH=32 indent/level=12 rowSizeStyle=2 style=3 titleX d0/d1/d2=55/67/79 (leaf Z 55, A/C 67) titleH=16 no icon chevronCell=13x32 at x 12 ink=8.5x5 firstRowY=10
//         highlight(A/C): left 10 right 10 top 0 bottom 0 corner2x=[13, 9, 7, 6, 5, 4, 3, 2, 2, 1, 1, 1, 1, 0] radius~7 rowRect=32
//   sidebar listRowInsets(leading 30) env=large: rowH=40 indent/level=12 rowSizeStyle=3 style=3 titleX d0/d1/d2=55/67/79 (leaf Z 55, A/C 67) titleH=19 no icon chevronCell=13x40 at x 12 ink=8.5x5 firstRowY=10
//         highlight(A/C): left 10 right 10 top 0 bottom 0 corner2x=[13, 9, 7, 6, 5, 4, 3, 2, 2, 1, 1, 1, 1, 0] radius~7 rowRect=40
//   hsplit listRowInsets(leading 30): rowH=24 indent/level=13 rowSizeStyle=0 style=2 titleX d0/d1/d2=55/68/81 (leaf Z 55, A/C 68) titleH=16 no icon chevronCell=13x24 at x 12 ink=7x4 firstRowY=10
//         highlight(A/C): left 10 right 10 top 0 bottom 0 corner2x=[13, 9, 7, 6, 5, 4, 3, 2, 2, 1, 1, 1, 1, 0] radius~7 rowRect=24
//
// RUN 2 (script form, /usr/bin/swift): `diff` against run 1 is empty, byte for byte, so it is not repeated.
//
// SYSTEM SETTING (arm S, run with the argument-domain value; only the `env=none` and `env=medium` lines):
//   NSTableViewDefaultSizeMode (global domain) = 1
//   sidebar env=none: rowH=24 indent/level=12 rowSizeStyle=1 style=3 titleX d0/d1/d2=25/37/49 (leaf Z 25, A/C 37) titleH=14 no icon chevronCell=13x24 at x 12 ink=8.5x5 firstRowY=10
//   sidebar env=medium: rowH=32 indent/level=12 rowSizeStyle=2 style=3 titleX d0/d1/d2=25/37/49 (leaf Z 25, A/C 37) titleH=16 no icon chevronCell=13x32 at x 12 ink=8.5x5 firstRowY=10
//   NSTableViewDefaultSizeMode (global domain) = 3
//   sidebar env=none: rowH=40 indent/level=12 rowSizeStyle=3 style=3 titleX d0/d1/d2=25/37/49 (leaf Z 25, A/C 37) titleH=19 no icon chevronCell=13x40 at x 12 ink=8.5x5 firstRowY=10
//   sidebar env=medium: rowH=32 indent/level=12 rowSizeStyle=2 style=3 titleX d0/d1/d2=25/37/49 (leaf Z 25, A/C 37) titleH=16 no icon chevronCell=13x32 at x 12 ink=8.5x5 firstRowY=10
//
// READ OF THE TABLE:
//   - `sidebarRowSize` is read by the SIDEBAR list style only. .small / .medium / .large give row heights 24 / 32 / 40 (rowSizeStyle
//     1 / 2 / 3), and nothing else moves: indent per level 12, title x 25 / 37 / 49 at depth 0 / 1 / 2, the chevron cell 13 wide (as tall
//     as the row) at x 12 with an 8.5 x 5 ink, the highlight inset 10 left and right and 0 above and below, the corner profile (radius 8)
//     are identical in all three. The title's line height is 14 / 16 / 19 (a 11 / 13 / 15 pt system font), and an icon `Label` scales
//     with it (icon 12x14 / 15x16 / 17x18, which also moves a titled label's x by the icon's width: 41 / 44 / 46 at depth 0).
//   - NO OVERRIDE FOLLOWS THE SYSTEM: with `NSTableViewDefaultSizeMode` unset it equals `.medium` (32 pt); an argument-domain value of 1 or 3
//     gives 24 or 40 for the unwritten environment, and an explicit `.medium` overrides it (32 under both). `SidebarRowSize` has no
//     `.default` case (it does not compile): the unwritten environment value is the system's.
//   - Written on the List itself or on an outer view (the NavigationSplitView) is the same.
//   - A plain `List` in an HSplitView (automatic style, an inset table: rowSizeStyle 0, style 2) ignores `sidebarRowSize` entirely: 24 pt rows,
//     indent 13, title x 25 / 38 / 51, chevron ink 7 x 4.
//   - `defaultMinListRowHeight` (28, 60 and 20) changes NOTHING on the sidebar (32 / 24 / 40 as without it) but sets the row height of the
//     non-sidebar list (28 and 60 measured; the chevron cell takes the row's height). `.listRowInsets(leading: 30)` ADDS 30 to the title x in
//     both lists (25 to 55 at depth 0, 12 per level kept) and moves neither the row height nor the highlight.
//   - So a sidebar list has exactly three heights, 24, 32 and 40, and 28 is reachable only from a non-sidebar list with
//     `defaultMinListRowHeight(28)` (indent 13, inset look).
import SwiftUI
import AppKit
import CoreGraphics

struct Node: Identifiable { let id: String; var children: [Node]? }
func leaf(_ id: String) -> Node { Node(id: id, children: nil) }
func grp(_ id: String, _ kids: [Node]) -> Node { Node(id: id, children: kids) }
let tree: [Node] = [grp("A", [grp("A/B", [leaf("A/B/D"), leaf("A/B/E")]), leaf("A/C")]), leaf("Z"), grp("M", [leaf("M/N")])]
func label(_ id: String) -> String { String(id.split(separator: "/").last ?? "") }

@MainActor var titleFrames: [String: CGRect] = [:]
@MainActor var iconFrames: [String: CGRect] = [:]

struct Capture: LabelStyle {
    let id: String
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon.onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { iconFrames[id] = $0 }
            configuration.title.onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { titleFrames[id] = $0 }
        }
    }
}

enum Host { case sidebar, hsplit }
enum Size: String { case none, small, medium, large }
struct Opts { var minHeight: CGFloat? = nil; var insets = false; var env: Size = .none; var icons = false; var envOnList = false }

struct Row: View {
    let id: String
    let opts: Opts
    var body: some View {
        Group {
            if opts.icons { Label(label(id), systemImage: "doc.text").labelStyle(Capture(id: id)) }
            else { Text(label(id)).onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { titleFrames[id] = $0 } }
        }
        .modifier(Insets(on: opts.insets))
    }
}
struct Insets: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on { content.listRowInsets(EdgeInsets(top: 0, leading: 30, bottom: 0, trailing: 0)) } else { content }
    }
}

@MainActor final class Sel: ObservableObject { @Published var sel: String? = nil }

struct Root: View {
    let host: Host
    let opts: Opts
    @ObservedObject var s: Sel
    var list: some View {
        List(tree, children: \.children, selection: $s.sel) { Row(id: $0.id, opts: opts) }
            .modifier(MinH(h: opts.minHeight))
            .modifier(SizeEnv(size: opts.env, on: opts.envOnList))
    }
    var body: some View {
        Group {
            switch host {
            case .sidebar:
                NavigationSplitView { list.listStyle(.sidebar) } detail: { Text("detail") }
            case .hsplit:
                HSplitView { list.frame(minWidth: 200); Color.clear.frame(minWidth: 100) }
            }
        }
        .modifier(SizeEnv(size: opts.env, on: !opts.envOnList))
    }
}
struct MinH: ViewModifier {
    let h: CGFloat?
    func body(content: Content) -> some View {
        if let h { content.environment(\.defaultMinListRowHeight, h) } else { content }
    }
}
struct SizeEnv: ViewModifier {
    let size: Size
    let on: Bool
    func body(content: Content) -> some View {
        if !on { content }
        else {
            switch size {
            case .none: content
            case .small: content.environment(\.sidebarRowSize, .small)
            case .medium: content.environment(\.sidebarRowSize, .medium)
            case .large: content.environment(\.sidebarRowSize, .large)
            }
        }
    }
}

final class KeyWin: NSWindow {
    override var canBecomeKey: Bool { true }
    override var isKeyWindow: Bool { true }
    override var canBecomeMain: Bool { true }
    override var isMainWindow: Bool { true }
}
func find<T: NSView>(_ type: T.Type, in v: NSView) -> T? {
    if let t = v as? T { return t }
    for c in v.subviews { if let f = find(type, in: c) { return f } }
    return nil
}
@MainActor func spin(_ n: Int = 8, _ dt: Double = 0.02) { for _ in 0..<n { RunLoop.main.run(until: Date(timeIntervalSinceNow: dt)) } }
func f(_ x: CGFloat) -> String { String(format: "%g", Double((x * 100).rounded() / 100)) }

@MainActor func snapshot(_ v: NSView) -> NSBitmapImageRep {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(v.bounds.width * 2), pixelsHigh: Int(v.bounds.height * 2),
                             bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                             colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    r.size = v.bounds.size
    v.cacheDisplay(in: v.bounds, to: r)
    return r
}
@MainActor func inkBox(_ rep: NSBitmapImageRep, _ r: CGRect) -> CGRect {
    var minX = Int.max, maxX = -1, minY = Int.max, maxY = -1
    for y in Int(r.minY * 2)..<Int(r.maxY * 2) {
        for x in Int(r.minX * 2)..<Int(r.maxX * 2) {
            guard x >= 0, y >= 0, x < rep.pixelsWide, y < rep.pixelsHigh, let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
            if c.alphaComponent > 0.35 { minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y) }
        }
    }
    if maxX < 0 { return .zero }
    return CGRect(x: CGFloat(minX) / 2, y: CGFloat(minY) / 2, width: CGFloat(maxX - minX + 1) / 2, height: CGFloat(maxY - minY + 1) / 2)
}

@MainActor func measure(_ name: String, host: Host, opts: Opts) {
    titleFrames = [:]; iconFrames = [:]
    let s = Sel()
    let h = NSHostingView(rootView: Root(host: host, opts: opts, s: s))
    let w = KeyWin(contentRect: CGRect(x: 100, y: 100, width: 800, height: 400), styleMask: [.borderless], backing: .buffered, defer: false)
    w.appearance = NSAppearance(named: .aqua)
    w.contentView = h
    w.makeKeyAndOrderFront(nil)
    spin(); h.layoutSubtreeIfNeeded(); spin()
    guard let o = find(NSOutlineView.self, in: h) else { print("\(name): NO OUTLINE VIEW"); w.orderOut(nil); w.close(); return }
    w.makeFirstResponder(o)
    for _ in 0..<6 {
        var changed = false
        for r in 0..<o.numberOfRows { if let it = o.item(atRow: r), o.isExpandable(it), !o.isItemExpanded(it) { o.expandItem(it); changed = true; break } }
        spin(3)
        if !changed { break }
    }
    spin(6); h.layoutSubtreeIfNeeded(); spin(4)
    let ox = o.convert(CGPoint.zero, to: nil).x
    let rows = (0..<o.numberOfRows).map { o.rect(ofRow: $0) }
    let heights = Set(rows.map { f($0.height) }).sorted().joined(separator: "/")
    func lx(_ id: String) -> String { titleFrames[id].map { f($0.minX - ox) } ?? "-" }
    let th = titleFrames["A"].map { f($0.height) } ?? "-"
    // A is row 0 (expanded): chevron cell and ink
    let cell = o.frameOfOutlineCell(atRow: 0)
    let rep0 = snapshot(o)
    let ink = inkBox(rep0, cell)
    // selection highlight on A/C (row 3)
    let selRow = 3
    o.selectRowIndexes([selRow], byExtendingSelection: false)
    spin(6)
    let rep = snapshot(o)
    let rc = o.rect(ofRow: selRow)
    func alpha(_ x: Int, _ y: Int) -> CGFloat { rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB)?.alphaComponent ?? -1 }
    let midY = Int(rc.midY * 2)
    var first = -1, last = -1
    for x in 0..<rep.pixelsWide { if alpha(x, midY) > 0.05 { if first < 0 { first = x }; last = x } }
    let mx = (first + last) / 2
    var top = -1, bottom = -1
    for y in max(0, Int(rc.minY * 2) - 6)..<min(rep.pixelsHigh, Int(rc.maxY * 2) + 6) { if alpha(mx, y) > 0.05 { if top < 0 { top = y }; bottom = y } }
    var corner: [Int] = []
    if first >= 0, top >= 0 {
        for k in 0..<14 { var fy = -1; for y in top..<bottom { if alpha(first + k, y) > 0.5 * alpha(mx, (top + bottom) / 2) { fy = y; break } }; corner.append(fy - top) }
    }
    let lit = corner.filter { $0 > 0 }.count
    let hl = first >= 0 ? "left \(f(CGFloat(first) / 2)) right \(f(o.bounds.width - CGFloat(last + 1) / 2)) top \(f(CGFloat(top) / 2 - rc.minY)) bottom \(f(rc.maxY - CGFloat(bottom + 1) / 2)) corner2x=\(corner) radius~\(f(CGFloat(lit) / 2 + 0.5))" : "none read"
    let ic = iconFrames["A"].map { "icon \(f($0.width))x\(f($0.height))" } ?? "no icon"
    print("\(name): rowH=\(heights) indent/level=\(f(o.indentationPerLevel)) rowSizeStyle=\(o.rowSizeStyle.rawValue) style=\(o.style.rawValue) titleX d0/d1/d2=\(lx("A"))/\(lx("A/B"))/\(lx("A/B/D")) (leaf Z \(lx("Z")), A/C \(lx("A/C"))) titleH=\(th) \(ic) chevronCell=\(f(cell.width))x\(f(cell.height)) at x \(f(cell.minX)) ink=\(f(ink.width))x\(f(ink.height)) firstRowY=\(f(rows.first?.minY ?? -1))")
    print("      highlight(A/C): \(hl) rowRect=\(f(rc.height))")
    w.orderOut(nil); w.close()
}

@MainActor func armS() {
    print("--- S: List(_:children:selection:) .listStyle(.sidebar) in a NavigationSplitView sidebar")
    for e in [Size.none, .small, .medium, .large] { var o = Opts(); o.env = e; measure("sidebar env=\(e.rawValue)", host: .sidebar, opts: o) }
}
@MainActor func armH() {
    print("--- H: List(_:children:selection:) (automatic style) in an HSplitView")
    for e in [Size.none, .small, .medium, .large] { var o = Opts(); o.env = e; measure("hsplit env=\(e.rawValue)", host: .hsplit, opts: o) }
}
@MainActor func armX() {
    print("--- X: icon Label scaling; defaultMinListRowHeight 28 and 60; listRowInsets; env written on the List itself")
    for e in [Size.none, .small, .medium, .large] { var o = Opts(); o.env = e; o.icons = true; measure("sidebar+icons env=\(e.rawValue)", host: .sidebar, opts: o) }
    for e in [Size.none, .large] { var o = Opts(); o.env = e; o.envOnList = true; measure("sidebar env-on-list=\(e.rawValue)", host: .sidebar, opts: o) }
    for mh in [CGFloat(28), 60, 20] {
        for e in [Size.none, .small, .large] { var o = Opts(); o.env = e; o.minHeight = mh; measure("sidebar minH=\(f(mh)) env=\(e.rawValue)", host: .sidebar, opts: o) }
    }
    var o = Opts(); o.minHeight = 28; measure("hsplit minH=28 env=none", host: .hsplit, opts: o)
    o = Opts(); o.minHeight = 60; measure("hsplit minH=60 env=none", host: .hsplit, opts: o)
    for e in [Size.none, .large] { var o = Opts(); o.env = e; o.insets = true; measure("sidebar listRowInsets(leading 30) env=\(e.rawValue)", host: .sidebar, opts: o) }
    var oh = Opts(); oh.insets = true; measure("hsplit listRowInsets(leading 30)", host: .hsplit, opts: oh)
}

struct Probe {
    @MainActor static func main() {
        setvbuf(stdout, nil, _IOLBF, 0)
        let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "probe")
        _ = activity
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.activate()
        print("NSTableViewDefaultSizeMode (global domain) = \(UserDefaults.standard.object(forKey: "NSTableViewDefaultSizeMode").map { "\($0)" } ?? "unset")")
        let want = Set(CommandLine.arguments.dropFirst())
        func on(_ k: String) -> Bool { want.isEmpty || want.contains(k) }
        let arms: [(String, @MainActor () -> Void)] = [("S", armS), ("H", armH), ("X", armX)]
        for (k, a) in arms where on(k) { a() }
        exit(0)
    }
}
MainActor.assumeIsolated { Probe.main() }

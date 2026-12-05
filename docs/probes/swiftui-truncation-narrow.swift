// SwiftUI probe: a middle-truncated path beside a layoutPriority(1) text in a
// narrow HStack (Alloy's repro), and a lone Text narrower than one glyph plus
// the token. Evidence for ruling TE-AX (record 462), cited by arm id.
//
// HOW TO RUN, from the repository root:
//
//   xcrun swiftc docs/probes/swiftui-truncation-narrow.swift -o /tmp/trunc-narrow && /tmp/trunc-narrow
//   /usr/bin/swift docs/probes/swiftui-truncation-narrow.swift
//
// INSTRUMENT. `ImageRenderer` at scale 2 on white. Each Text's laid-out width
// is read with a background `GeometryReader` and a preference key; what is
// drawn is read by pixel-comparing the path's own frame (the Text's bitmap
// alone, rendered at the width the HStack gave it) against candidate strings
// drawn `fixedSize()` and clipped to that width (`differing` = RGB mismatches).
// Positive control (N0): the candidate equal to an untruncated fitting text
// reads 0 px against itself and the other candidates do not.
//
//
// RECORDED 2026-12-04, macOS 27.2, Apple Swift 6.4, headless (no window ordered front). Compiled form run
// four times: three runs byte-identical (the 103 lines below); the very first run differed in one line (`N1 middle
// HStack 60`, w…/w…y/we…/full 0 px where the three others read 5, a clipped 9 pt frame whose candidates all differ by
// under 5 px of ink), so no ruling rests on a count below 10 px.
//
// READING.
// - N3 (a lone path): at widths 4, 8 and 10, in every mode, SwiftUI draws the cluster "w" (0 px against "w", clipped at
//   the frame, `w`=0px and `…`/`empty` far off), no token; at 11 the token "…" alone (11 pt is the token's width); at 14
//   to 24 in middle mode "…" alone; head and tail differ above that (tail keeps "we…" at 30). The cluster is clipped
//   at the frame: the 4 pt arm's `w` candidate is read in a 4 pt clip.
// - N6, N1, N4 (Alloy's repro, spacing 8, middle): SwiftUI gives the path 0 to 1 pt at HStack widths 20 to 60 and at 130,
//   7 to 11 pt (the token or a clipped cluster) at 70 to 110 and 140 to 150, and 28 pt and up from 160; the priority-1
//   text is wrapped to "Pyright not " at 75 pt (its measure counts the trailing space, N7: 51 below 75, 75 from 75).
// - So SwiftUI itself draws a bare cluster ("w") for the path at HStack widths 130 and under 70, and a token alone at
//   90..110: MetalUI's 130-pt frame of 1 pt is the same layout. What differs is the ink: SwiftUI's cluster is clipped
//   at the frame, MetalUI's was drawn whole over the neighbouring text (ruling TE-AX).
//
//   --- N1 Alloy's repro: HStack { Text(path).lineLimit(1).truncationMode(m); Text("Pyright not installed").layoutPriority(1) } at HStack widths
//     N1 middle HStack 60.0: path width 9.0, pyright width 51.0 — empty=161px …=190px w=0px w…=5px w…y=5px we…=5px we…py=5px …y=190px …py=190px full=5px
//     N1 middle HStack 90.0: path width 11.0, pyright width 75.0 — empty=54px …=0px w=202px w…=211px w…y=211px we…=221px we…py=221px …y=23px …py=0px full=221px
//     N1 middle HStack 120.0: path width 43.0, pyright width 75.0 — empty=519px …=552px w=350px w…=359px w…y=457px we…=465px we…py=623px …y=658px …py=780px full=756px
//     N1 middle HStack 150.0: path width 28.0, pyright width 122.0 — empty=342px …=375px w=173px w…=182px w…y=271px we…=317px we…py=317px …y=481px …py=597px full=422px
//     N1 middle HStack 200.0: path width 70.0, pyright width 122.0 — empty=973px …=1006px w=804px w…=819px w…y=861px we…=664px we…py=872px …y=1041px …py=1092px full=808px
//     N1 middle HStack 260.0: path width 111.0, pyright width 122.0 — empty=1164px …=1197px w=995px w…=1010px w…y=1052px we…=855px we…py=986px …y=1232px …py=1283px full=0px
//     N1 head HStack 60.0: path width 9.0, pyright width 51.0 — empty=161px …=190px w=0px w…=0px w…y=0px we…=0px we…py=0px …y=190px …py=190px full=0px
//     N1 head HStack 90.0: path width 11.0, pyright width 75.0 — empty=54px …=0px w=202px w…=211px w…y=211px we…=221px we…py=221px …y=23px …py=0px full=221px
//     N1 head HStack 120.0: path width 41.0, pyright width 75.0 — empty=575px …=521px w=723px w…=747px w…y=837px we…=753px we…py=897px …y=573px …py=625px full=973px
//     N1 head HStack 150.0: path width 25.0, pyright width 122.0 — empty=335px …=281px w=483px w…=504px w…y=521px we…=545px we…py=545px …y=328px …py=0px full=581px
//     N1 head HStack 200.0: path width 77.0, pyright width 122.0 — empty=929px …=875px w=1077px w…=1117px w…y=1173px we…=1171px we…py=1284px …y=958px …py=952px full=1549px
//     N1 head HStack 260.0: path width 111.0, pyright width 122.0 — empty=1164px …=1197px w=995px w…=1010px w…y=1052px we…=855px we…py=986px …y=1232px …py=1283px full=0px
//     N1 tail HStack 60.0: path width 9.0, pyright width 51.0 — empty=161px …=190px w=0px w…=0px w…y=0px we…=0px we…py=0px …y=190px …py=190px full=0px
//     N1 tail HStack 90.0: path width 11.0, pyright width 75.0 — empty=54px …=0px w=202px w…=211px w…y=211px we…=221px we…py=221px …y=23px …py=0px full=221px
//     N1 tail HStack 120.0: path width 40.0, pyright width 75.0 — empty=606px …=639px w=437px w…=452px w…y=494px we…=297px we…py=509px …y=674px …py=725px full=241px
//     N1 tail HStack 150.0: path width 28.0, pyright width 122.0 — empty=368px …=401px w=199px w…=217px w…y=320px we…=0px we…py=0px …y=436px …py=559px full=237px
//     N1 tail HStack 200.0: path width 75.0, pyright width 122.0 — empty=1164px …=1197px w=995px w…=1010px w…y=1052px we…=855px we…py=986px …y=1232px …py=1283px full=0px
//     N1 tail HStack 260.0: path width 111.0, pyright width 122.0 — empty=1164px …=1197px w=995px w…=1010px w…y=1052px we…=855px we…py=986px …y=1232px …py=1283px full=0px
//   --- N2 the same with spacing 8 (the HStack default) at 120
//     N2 middle: path width 35.0, pyright width 75.0 — empty=514px …=547px w=345px w…=354px w…y=399px we…=461px we…py=536px …y=653px …py=725px full=617px
//     N2 head: path width 34.0, pyright width 75.0 — empty=434px …=380px w=582px w…=607px w…y=645px we…=675px we…py=747px …y=458px …py=497px full=819px
//     N2 tail: path width 35.0, pyright width 75.0 — empty=510px …=543px w=341px w…=356px w…y=404px we…=197px we…py=318px …y=578px …py=632px full=252px
//   --- N3 a lone Text given a width: each mode
//     N3 middle width 4.0: empty=65px …=72px w=0px w…=0px w…y=0px we…=0px we…py=0px …y=72px …py=72px full=0px
//     N3 middle width 8.0: empty=139px …=161px w=0px w…=0px w…y=0px we…=0px we…py=0px …y=161px …py=161px full=0px
//     N3 middle width 10.0: empty=169px …=202px w=0px w…=0px w…y=0px we…=0px we…py=0px …y=203px …py=202px full=0px
//     N3 middle width 11.0: empty=54px …=0px w=202px w…=211px w…y=211px we…=221px we…py=221px …y=23px …py=0px full=221px
//     N3 middle width 14.0: empty=54px …=0px w=202px w…=227px w…y=227px we…=295px we…py=295px …y=94px …py=87px full=295px
//     N3 middle width 18.0: empty=54px …=0px w=202px w…=252px w…y=252px we…=347px we…py=347px …y=122px …py=159px full=355px
//     N3 middle width 20.0: empty=54px …=0px w=202px w…=256px w…y=279px we…=365px we…py=365px …y=122px …py=196px full=403px
//     N3 middle width 24.0: empty=54px …=0px w=202px w…=256px w…y=369px we…=383px we…py=383px …y=122px …py=278px full=489px
//     N3 middle width 30.0: empty=342px …=375px w=173px w…=182px w…y=271px we…=317px we…py=388px …y=481px …py=597px full=448px
//     N3 middle width 40.0: empty=519px …=552px w=350px w…=359px w…y=457px we…=465px we…py=600px …y=658px …py=780px full=691px
//     N3 head width 4.0: empty=65px …=72px w=0px w…=0px w…y=0px we…=0px we…py=0px …y=72px …py=72px full=0px
//     N3 head width 8.0: empty=139px …=161px w=0px w…=0px w…y=0px we…=0px we…py=0px …y=161px …py=161px full=0px
//     N3 head width 10.0: empty=169px …=202px w=0px w…=0px w…y=0px we…=0px we…py=0px …y=203px …py=202px full=0px
//     N3 head width 11.0: empty=54px …=0px w=202px w…=211px w…y=211px we…=221px we…py=221px …y=23px …py=0px full=221px
//     N3 head width 14.0: empty=54px …=0px w=202px w…=227px w…y=227px we…=295px we…py=295px …y=94px …py=87px full=295px
//     N3 head width 18.0: empty=176px …=122px w=324px w…=355px w…y=355px we…=387px we…py=387px …y=172px …py=194px full=395px
//     N3 head width 20.0: empty=176px …=122px w=324px w…=359px w…y=382px we…=405px we…py=405px …y=172px …py=231px full=443px
//     N3 head width 24.0: empty=176px …=122px w=324px w…=359px w…y=472px we…=423px we…py=423px …y=172px …py=313px full=529px
//     N3 head width 30.0: empty=366px …=312px w=514px w…=537px w…y=587px we…=604px we…py=672px …y=396px …py=446px full=728px
//     N3 head width 40.0: empty=434px …=380px w=582px w…=607px w…y=645px we…=675px we…py=855px …y=458px …py=497px full=942px
//     N3 tail width 4.0: empty=65px …=72px w=0px w…=0px w…y=0px we…=0px we…py=0px …y=72px …py=72px full=0px
//     N3 tail width 8.0: empty=139px …=161px w=0px w…=0px w…y=0px we…=0px we…py=0px …y=161px …py=161px full=0px
//     N3 tail width 10.0: empty=169px …=202px w=0px w…=0px w…y=0px we…=0px we…py=0px …y=203px …py=202px full=0px
//     N3 tail width 11.0: empty=54px …=0px w=202px w…=211px w…y=211px we…=221px we…py=221px …y=23px …py=0px full=221px
//     N3 tail width 14.0: empty=54px …=0px w=202px w…=227px w…y=227px we…=295px we…py=295px …y=94px …py=87px full=295px
//     N3 tail width 18.0: empty=54px …=0px w=202px w…=252px w…y=252px we…=347px we…py=347px …y=122px …py=159px full=355px
//     N3 tail width 20.0: empty=54px …=0px w=202px w…=256px w…y=279px we…=365px we…py=365px …y=122px …py=196px full=403px
//     N3 tail width 24.0: empty=223px …=256px w=54px w…=63px w…y=176px we…=191px we…py=191px …y=362px …py=497px full=293px
//     N3 tail width 30.0: empty=368px …=401px w=199px w…=217px w…y=320px we…=0px we…py=71px …y=436px …py=559px full=263px
//     N3 tail width 40.0: empty=606px …=639px w=437px w…=452px w…y=494px we…=297px we…py=509px …y=674px …py=725px full=241px
//   --- N4 minimum width SwiftUI gives the priority-0 text: its width when the HStack is narrower than the priority text
//     N4 middle HStack 20.0: path 0.0 pyright 20.0
//     N4 middle HStack 60.0: path 9.0 pyright 51.0
//     N4 middle HStack 100.0: path 11.0 pyright 75.0
//     N4 middle HStack 130.0: path 8.0 pyright 122.0
//     N4 head HStack 20.0: path 0.0 pyright 20.0
//     N4 head HStack 60.0: path 9.0 pyright 51.0
//     N4 head HStack 100.0: path 25.0 pyright 75.0
//     N4 head HStack 130.0: path 8.0 pyright 122.0
//     N4 tail HStack 20.0: path 0.0 pyright 20.0
//     N4 tail HStack 60.0: path 9.0 pyright 51.0
//     N4 tail HStack 100.0: path 21.0 pyright 75.0
//     N4 tail HStack 130.0: path 8.0 pyright 122.0
//   --- N6 sweep, default spacing, middle: HStack width -> path width / pyright width
//     N6 HStack 20.0: path 0.0 pyright 12.0
//     N6 HStack 30.0: path 0.0 pyright 22.0
//     N6 HStack 40.0: path 0.0 pyright 32.0
//     N6 HStack 50.0: path 1.0 pyright 41.0
//     N6 HStack 60.0: path 1.0 pyright 51.0
//     N6 HStack 70.0: path 11.0 pyright 51.0
//     N6 HStack 80.0: path 11.0 pyright 51.0
//     N6 HStack 90.0: path 7.0 pyright 75.0
//     N6 HStack 100.0: path 11.0 pyright 75.0
//     N6 HStack 110.0: path 11.0 pyright 75.0
//     N6 HStack 120.0: path 35.0 pyright 75.0
//     N6 HStack 130.0: path 0.0 pyright 122.0
//     N6 HStack 140.0: path 10.0 pyright 122.0
//     N6 HStack 150.0: path 11.0 pyright 122.0
//     N6 HStack 160.0: path 28.0 pyright 122.0
//     N6 HStack 170.0: path 39.0 pyright 122.0
//     N6 HStack 180.0: path 46.0 pyright 122.0
//     N6 HStack 190.0: path 58.0 pyright 122.0
//     N6 HStack 200.0: path 70.0 pyright 122.0
//   --- N7 a lone wrapping Text("Pyright not installed") proposed a width: its answered width
//     N7 proposal 40.0: text width 39.0
//     N7 proposal 50.0: text width 48.0
//     N7 proposal 60.0: text width 51.0
//     N7 proposal 70.0: text width 51.0
//     N7 proposal 71.0: text width 51.0
//     N7 proposal 73.0: text width 51.0
//     N7 proposal 75.0: text width 75.0
//     N7 proposal 80.0: text width 75.0
//     N7 proposal 90.0: text width 75.0
//     N7 proposal 100.0: text width 75.0
//     N7 proposal 110.0: text width 75.0
//     N7 proposal 121.0: text width 75.0
//     N7 proposal 122.0: text width 122.0
//   --- N5 intrinsic sizes: path ideal 111.0, pyright ideal 122.0, token alone 11.0
//     done

import AppKit
import SwiftUI

struct WKey: PreferenceKey {
    static let defaultValue: [String: CGFloat] = [:]
    static func reduce(value: inout [String: CGFloat], nextValue: () -> [String: CGFloat]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    func measured(_ name: String) -> some View {
        background(GeometryReader { Color.clear.preference(key: WKey.self, value: [name: $0.size.width]) })
    }
}

final class Box: @unchecked Sendable { var widths: [String: CGFloat] = [:] }

@MainActor
func bitmap(_ view: some View) -> (bytes: [UInt8], w: Int, h: Int) {
    let r = ImageRenderer(content: view.background(Color.white))
    r.scale = 2
    guard let cg = r.cgImage else { return ([], 0, 0) }
    let w = cg.width, h = cg.height
    var bytes = [UInt8](repeating: 0, count: w * h * 4)
    let ctx = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                        space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
    return (bytes, w, h)
}

func differing(_ a: (bytes: [UInt8], w: Int, h: Int), _ b: (bytes: [UInt8], w: Int, h: Int)) -> Int {
    guard a.w == b.w, a.h == b.h else { return Int.max }
    var n = 0
    for i in stride(from: 0, to: a.bytes.count, by: 4) where a.bytes[i] != b.bytes[i]
        || a.bytes[i + 1] != b.bytes[i + 1] || a.bytes[i + 2] != b.bytes[i + 2] { n += 1 }
    return n
}

@MainActor
func widths(_ view: some View) -> [String: CGFloat] {
    let box = Box()
    let r = ImageRenderer(content: view.onPreferenceChange(WKey.self) { box.widths = $0 })
    _ = r.cgImage
    return box.widths
}

@MainActor
func canvas(_ view: some View, width: CGFloat) -> some View {
    view.frame(width: max(width, 1), height: 20, alignment: .leading).clipped().frame(width: 60, height: 20, alignment: .leading)
}

@MainActor
func readings(_ target: some View, width: CGFloat, _ candidates: [(String, String)]) -> String {
    let t = bitmap(canvas(target, width: width))
    return candidates.map { name, text in
        "\(name)=\(differing(t, bitmap(canvas(Text(text).fixedSize(), width: width))))px"
    }.joined(separator: " ")
}

let path = "weather/format.py"
let cands: [(String, String)] = [("empty", ""), ("…", "\u{2026}"), ("w", "w"), ("w…", "w\u{2026}"),
                                 ("w…y", "w\u{2026}y"), ("we…", "we\u{2026}"), ("we…py", "we\u{2026}py"),
                                 ("…y", "\u{2026}y"), ("…py", "\u{2026}py"), ("full", path)]

MainActor.assumeIsolated {
    NSApplication.shared.setActivationPolicy(.accessory)
    let modes: [(String, Text.TruncationMode)] = [("middle", .middle), ("head", .head), ("tail", .tail)]
    print("--- N1 Alloy's repro: HStack { Text(path).lineLimit(1).truncationMode(m); Text(\"Pyright not installed\").layoutPriority(1) } at HStack widths")
    for (name, mode) in modes {
        for w in [60.0, 90, 120, 150, 200, 260] as [CGFloat] {
            func stack() -> some View {
                HStack(spacing: 0) {
                    Text(path).lineLimit(1).truncationMode(mode).measured("path")
                    Text("Pyright not installed").layoutPriority(1).measured("pyright")
                }.frame(width: w, alignment: .leading)
            }
            let m = widths(stack())
            let pw = m["path"] ?? -1
            print("  N1 \(name) HStack \(w): path width \(pw), pyright width \(m["pyright"] ?? -1) — " + readings(
                Text(path).lineLimit(1).truncationMode(mode), width: pw, cands))
        }
    }
    print("--- N2 the same with spacing 8 (the HStack default) at 120")
    for (name, mode) in modes {
        let m = widths(HStack {
            Text(path).lineLimit(1).truncationMode(mode).measured("path")
            Text("Pyright not installed").layoutPriority(1).measured("pyright")
        }.frame(width: 120, alignment: .leading))
        let pw = m["path"] ?? -1
        print("  N2 \(name): path width \(pw), pyright width \(m["pyright"] ?? -1) — " + readings(
            Text(path).lineLimit(1).truncationMode(mode), width: pw, cands))
    }
    print("--- N3 a lone Text given a width: each mode")
    for (name, mode) in modes {
        for w in [4.0, 8, 10, 11, 14, 18, 20, 24, 30, 40] as [CGFloat] {
            print("  N3 \(name) width \(w): " + readings(
                Text(path).lineLimit(1).truncationMode(mode).frame(width: w, alignment: .leading), width: w, cands))
        }
    }
    print("--- N4 minimum width SwiftUI gives the priority-0 text: its width when the HStack is narrower than the priority text")
    for (name, mode) in modes {
        for w in [20.0, 60, 100, 130] as [CGFloat] {
            let m = widths(HStack(spacing: 0) {
                Text(path).lineLimit(1).truncationMode(mode).measured("path")
                Text("Pyright not installed").layoutPriority(1).measured("pyright")
            }.frame(width: w, alignment: .leading))
            print("  N4 \(name) HStack \(w): path \(m["path"] ?? -1) pyright \(m["pyright"] ?? -1)")
        }
    }
    print("--- N6 sweep, default spacing, middle: HStack width -> path width / pyright width")
    for w in stride(from: 20.0, through: 200, by: 10) {
        let m = widths(HStack {
            Text(path).lineLimit(1).truncationMode(.middle).measured("path")
            Text("Pyright not installed").layoutPriority(1).measured("pyright")
        }.frame(width: w, alignment: .leading))
        print("  N6 HStack \(w): path \(m["path"] ?? -1) pyright \(m["pyright"] ?? -1)")
    }
    print("--- N7 a lone wrapping Text(\"Pyright not installed\") proposed a width: its answered width")
    for w in [40.0, 50, 60, 70, 71, 73, 75, 80, 90, 100, 110, 121, 122] as [CGFloat] {
        let m = widths(Text("Pyright not installed").frame(maxWidth: w, alignment: .leading).fixedSize().background(Color.clear).overlay(Color.clear.measured("frame")))
        let t = widths(Text("Pyright not installed").measured("text").frame(width: w, alignment: .leading))
        print("  N7 proposal \(w): text width \(t["text"] ?? -1)")
        _ = m
    }
    print("--- N5 intrinsic sizes: path ideal \(widths(Text(path).fixedSize().measured("a"))["a"] ?? -1), pyright ideal \(widths(Text("Pyright not installed").fixedSize().measured("a"))["a"] ?? -1), token alone \(widths(Text("\u{2026}").fixedSize().measured("a"))["a"] ?? -1)")
    print("  done")
}

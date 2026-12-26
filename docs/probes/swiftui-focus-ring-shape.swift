// SwiftUI probe: the SHAPE of the keyboard focus ring on a `.buttonStyle(.plain)` button (record 531).
//
// HOW TO RUN (compiled form; SwiftUI's ring shape is read from the ring view's own mask, so a LOCKED screen is fine):
//
//   xcrun swiftc -swift-version 6 -parse-as-library docs/probes/swiftui-focus-ring-shape.swift -o /tmp/ring-probe
//   mkdir -p /tmp/ring && /tmp/ring-probe /tmp/ring -AppleKeyboardUIMode 3 -tab
//
// INSTRUMENT. SwiftUI installs an AppKit `_FocusRingView` for each view that has a focus effect; the probe calls
// every view's `focusRingMaskBounds` / `drawFocusRingMask` into a bitmap and reads its size and corner profile
// (first covered column of each row from the top). K0 is the control: AppKit's own custom view with a radius-20
// mask reads rounded. In this process only, `isFullKeyboardAccessEnabled` is swizzled to true; no system setting
// is changed. A plain Button did not take focus from `@FocusState` here, so arms G* add `.focusable()`; its ring
// view exists either way (arms A*). The `focused=... no difference` lines are screen captures and show no ring in
// any arm because the screen was locked (no app active): they are NOT evidence, only the `mask` lines are.
// The `-activate -realkey -external` flags are for a run with the screen unlocked (not recorded).
//
// RECORDED 2026-12-25, macOS 27.3.1, screen locked, two runs byte-identical (mask lines, condensed; "a | b" =
// two ring views, the Button's and the `.focusable()` wrapper's):
//
//   A0-square                                    120x60 square
//   A1-cornerRadius20                            120x60 square
//   A10-roundedThenPadding                       120x60 square
//   A11-bordered                                 80x24 ROUNDED, profile 4,2,1,1,0,0,0,0
//   A12-strokeOverlay                            122x62 square
//   A1r-repro                                    21x28 square
//   A2-clipShape20                               120x60 square
//   A3-backgroundIn20                            120x60 square
//   A4-capsule                                   120x60 square
//   A5-contentShapeFocusEffect                   120x60 ROUNDED, profile 17,13,10,9,7,6,5,4
//   A5b-contentShapeFocusEffectOutside           120x60 square
//   A6-contentShapeInteraction                   120x60 ROUNDED, profile 17,13,10,9,7,6,5,4
//   A7-focusEffectDisabled                       no mask
//   A8-circle                                    60x60 square
//   A9-textOnly                                  119x28 square
//   F1-focusable-cornerRadius20                  120x60 square
//   F2-focusable-contentShapeFocusEffect         120x60 ROUNDED, profile 17,13,10,9,7,6,5,4
//   F3-focusable-capsule                         120x60 square
//   F4-focusable-clipShape20                     120x60 square
//   F5-focusable-square                          120x60 square
//   F6-focusable-contentShapeInteraction         120x60 ROUNDED, profile 17,13,10,9,7,6,5,4
//   G0-button-square                             120x60 square | 120x60 square
//   G1-button-cornerRadius20                     120x60 square | 120x60 square
//   G1r-button-repro                             21x28 square | 21x28 square
//   G2-button-clipShape20                        120x60 square | 120x60 square
//   G3-button-backgroundIn20                     120x60 square | 120x60 square
//   G4-button-capsule                            120x60 square | 120x60 square
//   G5-button-contentShapeFocusEffect            120x60 ROUNDED, profile 17,13,10,9,7,6,5,4 | 120x60 ROUNDED, profile 17,13,10,9,7,6,5,4
//   G5b-button-contentShapeFocusEffectOutside    120x60 square | 120x60 ROUNDED, profile 17,13,10,9,7,6,5,4
//   G6-button-contentShapeInteraction            120x60 ROUNDED, profile 17,13,10,9,7,6,5,4 | 120x60 ROUNDED, profile 17,13,10,9,7,6,5,4
//   G7-button-focusEffectDisabled                no mask
//   K0-appkitControl                             120x60 ROUNDED, profile 16,12,11,9,8,6,5,5
//
// RECORDED 2026-12-26, arm added later, same machine and state, two runs identical:
//   A6b-contentShapeExplicitInteraction          120x60 ROUNDED, profile 17,13,10,9,7,6,5,4

import AppKit
import SwiftUI

struct Arm { let id: String; let view: (FocusState<Bool>.Binding) -> AnyView }

struct Host: View {
    let arm: Arm
    let model: Model
    @FocusState var focused: Bool
    var body: some View {
        arm.view($focused)
            .environment(\.controlActiveState, .key)
            .frame(width: 220, height: 140)
            .background(Color.white)
            .onChange(of: model.wantsFocus) { _, v in focused = v }
            .onChange(of: focused) { _, v in model.focused = v }
    }
}

@Observable @MainActor final class Model { var wantsFocus = false; var focused = false }

final class KeyWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
    override var canBecomeKey: Bool { true }
}

let fill = Color(red: 0.6, green: 0.6, blue: 0.6)
@MainActor func box(_ w: CGFloat = 120, _ h: CGFloat = 60) -> some View { Color.clear.frame(width: w, height: h) }
@MainActor func button<L: View>(_ f: FocusState<Bool>.Binding, _ label: L) -> some View {
    Button {} label: { label }.buttonStyle(.plain).focused(f)
}

/// CONTROL for the instrument: AppKit's own ring round a custom view whose mask is a rounded rect.
final class RoundedRingView: NSView {
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }
    override func draw(_ r: NSRect) { NSColor.gray.setFill(); NSBezierPath(roundedRect: bounds, xRadius: 20, yRadius: 20).fill() }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { NSBezierPath(roundedRect: bounds, xRadius: 20, yRadius: 20).fill() }
}
struct RingControl: NSViewRepresentable {
    func makeNSView(context: Context) -> RoundedRingView {
        let v = RoundedRingView()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { v.window?.makeFirstResponder(v) }
        return v
    }
    func updateNSView(_ v: RoundedRingView, context: Context) {}
}

@MainActor let arms: [Arm] = [
    Arm(id: "K0-appkitControl") { _ in AnyView(RingControl().frame(width: 120, height: 60)) },
    Arm(id: "A0-square") { f in AnyView(button(f, box().background(fill))) },
    Arm(id: "A1-cornerRadius20") { f in AnyView(button(f, box().background(fill).cornerRadius(20))) },
    Arm(id: "A1r-repro") { f in AnyView(button(f, Text("A").padding(6).background(Color.accentColor).cornerRadius(7))) },
    Arm(id: "A2-clipShape20") { f in AnyView(button(f, box().background(fill).clipShape(RoundedRectangle(cornerRadius: 20)))) },
    Arm(id: "A3-backgroundIn20") { f in AnyView(button(f, box().background(fill, in: RoundedRectangle(cornerRadius: 20)))) },
    Arm(id: "A4-capsule") { f in AnyView(button(f, box().background(fill, in: Capsule()))) },
    Arm(id: "A5-contentShapeFocusEffect") { f in AnyView(button(f, box().background(fill).contentShape(.focusEffect, RoundedRectangle(cornerRadius: 20)))) },
    Arm(id: "A5b-contentShapeFocusEffectOutside") { f in AnyView(Button {} label: { box().background(fill) }.buttonStyle(.plain).contentShape(.focusEffect, RoundedRectangle(cornerRadius: 20)).focused(f)) },
    Arm(id: "A6-contentShapeInteraction") { f in AnyView(button(f, box().background(fill).contentShape(RoundedRectangle(cornerRadius: 20)))) },
    Arm(id: "A6b-contentShapeExplicitInteraction") { f in AnyView(button(f, box().background(fill).contentShape(.interaction, RoundedRectangle(cornerRadius: 20)))) },
    Arm(id: "A7-focusEffectDisabled") { f in AnyView(button(f, box().background(fill).cornerRadius(20)).focusEffectDisabled()) },
    Arm(id: "A8-circle") { f in AnyView(button(f, box(60, 60).background(fill, in: Circle()))) },
    Arm(id: "A9-textOnly") { f in AnyView(button(f, Text("Plain words").font(.system(size: 24)))) },
    Arm(id: "A10-roundedThenPadding") { f in AnyView(button(f, box().background(fill).cornerRadius(20).padding(12))) },
    Arm(id: "A11-bordered") { f in AnyView(Button("Bordered") {}.focused(f)) },
    Arm(id: "A12-strokeOverlay") { f in AnyView(button(f, box().overlay(RoundedRectangle(cornerRadius: 20).stroke(fill, lineWidth: 2)))) },
    Arm(id: "G0-button-square") { f in AnyView(Button {} label: { box().background(fill) }.buttonStyle(.plain).focusable().focused(f)) },
    Arm(id: "G1-button-cornerRadius20") { f in AnyView(Button {} label: { box().background(fill).cornerRadius(20) }.buttonStyle(.plain).focusable().focused(f)) },
    Arm(id: "G1r-button-repro") { f in AnyView(Button {} label: { Text("A").padding(6).background(Color.accentColor).cornerRadius(7) }.buttonStyle(.plain).focusable().focused(f)) },
    Arm(id: "G2-button-clipShape20") { f in AnyView(Button {} label: { box().background(fill).clipShape(RoundedRectangle(cornerRadius: 20)) }.buttonStyle(.plain).focusable().focused(f)) },
    Arm(id: "G3-button-backgroundIn20") { f in AnyView(Button {} label: { box().background(fill, in: RoundedRectangle(cornerRadius: 20)) }.buttonStyle(.plain).focusable().focused(f)) },
    Arm(id: "G4-button-capsule") { f in AnyView(Button {} label: { box().background(fill, in: Capsule()) }.buttonStyle(.plain).focusable().focused(f)) },
    Arm(id: "G5-button-contentShapeFocusEffect") { f in AnyView(Button {} label: { box().background(fill).contentShape(.focusEffect, RoundedRectangle(cornerRadius: 20)) }.buttonStyle(.plain).focusable().focused(f)) },
    Arm(id: "G5b-button-contentShapeFocusEffectOutside") { f in AnyView(Button {} label: { box().background(fill) }.buttonStyle(.plain).contentShape(.focusEffect, RoundedRectangle(cornerRadius: 20)).focusable().focused(f)) },
    Arm(id: "G6-button-contentShapeInteraction") { f in AnyView(Button {} label: { box().background(fill).contentShape(RoundedRectangle(cornerRadius: 20)) }.buttonStyle(.plain).focusable().focused(f)) },
    Arm(id: "G7-button-focusEffectDisabled") { f in AnyView(Button {} label: { box().background(fill).cornerRadius(20) }.buttonStyle(.plain).focusable().focused(f).focusEffectDisabled()) },
    Arm(id: "F3-focusable-capsule") { f in AnyView(box().background(fill, in: Capsule()).focusable().focused(f)) },
    Arm(id: "F4-focusable-clipShape20") { f in AnyView(box().background(fill).clipShape(RoundedRectangle(cornerRadius: 20)).focusable().focused(f)) },
    Arm(id: "F5-focusable-square") { f in AnyView(box().background(fill).focusable().focused(f)) },
    Arm(id: "F6-focusable-contentShapeInteraction") { f in AnyView(box().background(fill).contentShape(RoundedRectangle(cornerRadius: 20)).focusable().focused(f)) },
    Arm(id: "F1-focusable-cornerRadius20") { f in AnyView(box().background(fill).cornerRadius(20).focusable().focused(f)) },
    Arm(id: "F2-focusable-contentShapeFocusEffect") { f in AnyView(box().background(fill).contentShape(.focusEffect, RoundedRectangle(cornerRadius: 20)).focusable().focused(f)) },
]

/// What AppKit would draw the ring round: every view that answers a focus ring mask, with that mask drawn into a
/// bitmap (1 px per point) and read back as its size and the corner profile (the first covered column of each of
/// the first rows: 0,0,0 = square, falling = rounded). Needs no key window, so it reads with the screen locked.
@MainActor func masks(_ root: NSView) -> String {
    var found: [String] = []
    func walk(_ v: NSView) {
        let b = v.focusRingMaskBounds
        if b.width > 0, b.height > 0 {
            let wi = Int(b.width.rounded(.up)), he = Int(b.height.rounded(.up))
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: wi, pixelsHigh: he, bitsPerSample: 8,
                                       samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                       colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            NSGraphicsContext.saveGraphicsState()
            let g = NSGraphicsContext(bitmapImageRep: rep)!
            if v.isFlipped {
                g.cgContext.translateBy(x: 0, y: CGFloat(he)); g.cgContext.scaleBy(x: 1, y: -1)
                NSGraphicsContext.current = NSGraphicsContext(cgContext: g.cgContext, flipped: true)
            } else { NSGraphicsContext.current = g }
            NSGraphicsContext.current!.cgContext.translateBy(x: -b.minX, y: -b.minY)
            NSColor.black.setFill()
            v.drawFocusRingMask()
            NSGraphicsContext.restoreGraphicsState()
            func on(_ x: Int, _ y: Int) -> Bool { (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) >= 0.5 }
            let rows = (0..<min(he, 24)).map { y in (0..<wi).first { on($0, y) }.map(String.init) ?? "." }
            var covered = 0
            for y in 0..<he { for x in 0..<wi where on(x, y) { covered += 1 } }
            let origin = v.convert(b, to: nil)
            found.append("\(String(describing: type(of: v))) \(wi)x\(he) at (\(Int(origin.minX)),\(Int(origin.minY))) ringType=\(v.focusRingType.rawValue) covered=\(covered)/\(wi * he) leftProfile=\(rows.joined(separator: ","))")
        }
        v.subviews.forEach(walk)
    }
    walk(root)
    return found.isEmpty ? "no focus ring mask" : found.joined(separator: " | ")
}

struct Bitmap {
    let w: Int, h: Int
    var p: [UInt8]
    init?(_ path: String) {
        guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        w = img.width; h = img.height
        p = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = CGContext(data: &p, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
    }
}

func describe(_ a: Bitmap, _ b: Bitmap) -> String {
    var pts: [(Int, Int)] = []
    for y in 0..<a.h { for x in 0..<a.w {
        let i = (y * a.w + x) * 4
        let d = (0..<3).map { abs(Int(a.p[i + $0]) - Int(b.p[i + $0])) }.max()!
        if d > 24 { pts.append((x, y)) }
    } }
    // Ignore the title bar.
    let top = a.h - 140 * a.w / 220
    pts = pts.filter { $0.1 >= top }
    guard !pts.isEmpty else { return "no difference" }
    let xs = pts.map(\.0), ys = pts.map(\.1)
    let (x0, x1, y0, y1) = (xs.min()!, xs.max()!, ys.min()!, ys.max()!)
    let profile = (0..<24).map { r -> String in
        let row = pts.filter { $0.1 == y0 + r && $0.0 < (x0 + x1) / 2 }.map(\.0)
        return row.isEmpty ? "." : String(row.min()! - x0)
    }
    return "bbox x=\(x0)...\(x1) y=\(y0 - top)...\(y1 - top) scale=\(a.w / 220) leftProfile=\(profile.joined(separator: ","))"
}

@main @MainActor struct Probe {
    static func spin(_ s: Double) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }
    static func main() {
        let out = CommandLine.arguments[1]
        let app = NSApplication.shared
        app.setActivationPolicy(CommandLine.arguments.contains("-activate") ? .regular : .accessory)
        app.finishLaunching()
        // In this process only: make AppKit answer that Keyboard Navigation is on.
        let on: @convention(block) (AnyObject) -> Bool = { _ in true }
        method_setImplementation(class_getInstanceMethod(NSApplication.self,
            #selector(getter: NSApplication.isFullKeyboardAccessEnabled))!, imp_implementationWithBlock(on))
        print("fullKeyboardAccess=\(app.isFullKeyboardAccessEnabled)")
        for arm in arms {
            let model = Model()
            let kind: NSWindow.Type = CommandLine.arguments.contains("-realkey") ? NSWindow.self : KeyWindow.self
            let w = kind.init(contentRect: NSRect(x: 200, y: 300, width: 220, height: 140),
                              styleMask: [.titled], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: Host(arm: arm, model: model))
            w.layoutIfNeeded()
            if CommandLine.arguments.contains("-activate") {
                app.activate(ignoringOtherApps: true)
                w.makeKeyAndOrderFront(nil)
            }
            w.orderFrontRegardless()
            w.makeFirstResponder(nil)
            spin(0.6)
            // With `-external` the app (launched by `open`, so it can activate) asks the shell, which holds the
            // Screen Recording grant, to take the capture.
            func capture(_ suffix: String) -> String {
                let path = "\(out)/\(arm.id)-\(suffix).png"
                if CommandLine.arguments.contains("-external") {
                    try? FileManager.default.removeItem(atPath: path)
                    print("SHOT \(w.windowNumber) \(path)"); fflush(stdout)
                    for _ in 0..<100 where !FileManager.default.fileExists(atPath: path + ".done") { spin(0.1) }
                    try? FileManager.default.removeItem(atPath: path + ".done")
                } else {
                    let p = Process()
                    p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                    p.arguments = ["-x", "-o", "-l", "\(w.windowNumber)", path]
                    try! p.run(); p.waitUntilExit()
                }
                return path
            }
            let initially = model.focused
            let before = capture("before")
            model.wantsFocus = true
            spin(0.4)
            if CommandLine.arguments.contains("-tab") {
                for down in [true, false] {
                    w.sendEvent(NSEvent.keyEvent(with: down ? .keyDown : .keyUp, location: .zero, modifierFlags: [],
                        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil,
                        characters: "\t", charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48)!)
                }
            }
            spin(1.2)
            let after = capture("after")
            if let a = Bitmap(before), let b = Bitmap(after) {
                print("\(arm.id): focusedBefore=\(initially) focused=\(model.focused) key=\(w.isKeyWindow) active=\(app.isActive) responder=\(w.firstResponder.map { String(describing: type(of: $0)) } ?? "-") \(describe(a, b))")
            } else {
                print("\(arm.id): capture failed")
            }
            print("  mask \(arm.id): \(masks(w.contentView!))"); fflush(stdout)
            w.orderOut(nil)
            spin(0.2)
        }
    }
}

import Testing
@testable import MetalUI

private let warn = Color(Hsla.rgb(0xd0a030))
private let muted = Color(Hsla.rgb(0x808080))
private enum Palette2 { static let x = Color(Hsla.rgb(0x101010)) }

@MainActor
private struct ChainProbe {
    let selected = true
    @ElementBuilder var a: some ElementGroup { Text("a").padding(.horizontal, Pixels(6)).background(warn, in: Capsule()).accessibilityIdentifier("x") }
    @ElementBuilder var b: some ElementGroup { Text("b").padding(.horizontal, Pixels(6)).background(warn, in: Capsule()).onTapGesture { } }
    @ElementBuilder var c: some ElementGroup { Text("c").padding(.horizontal, Pixels(6)).background(warn, in: Capsule()).overlay { Box() } }
    @ElementBuilder var d: some ElementGroup { Text("d").padding(.horizontal, Pixels(6)).background(warn, in: Capsule()).padding(Pixels(2)) }
    @ElementBuilder var e: some ElementGroup { Text("e").padding(.horizontal, Pixels(6)).background(warn, in: Capsule()).frame(width: Pixels(40)) }
    @ElementBuilder var f: some ElementGroup { Text("f").padding(.horizontal, Pixels(6)).background(warn, in: Capsule()).opacity(0.5) }
    @ElementBuilder var g: some ElementGroup { Text("g").padding(.horizontal, Pixels(6)).background(warn, in: Capsule()).background(muted, in: Circle()) }
    @ElementBuilder var h: some ElementGroup { Text("h").background(warn, in: Capsule()).accessibilityIdentifier("x") }
    @ElementBuilder var j: some ElementGroup { Text("j").padding(Pixels(4)).background(warn, in: Capsule()).accessibilityLabel("l").help("h") }
    @ElementBuilder var k: some ElementGroup { Text("k").padding(Pixels(4)).background(warn, in: Capsule()).clipShape(Capsule()) }
    @ElementBuilder var l: some ElementGroup { Text("l").padding(Pixels(4)).background(warn, in: Capsule()).onHover { _ in } }
    @ElementBuilder var m: some ElementGroup { Box().background(warn, in: Capsule()).accessibilityIdentifier("x").onTapGesture { } }
    @ElementBuilder var n: some ElementGroup { Text("n").padding(Pixels(4)).background(Palette2.x, in: RoundedRectangle(cornerRadius: Pixels(4))).onTapGesture { }.id("q") }
    @ElementBuilder var t: some ElementGroup { Text("i").foregroundColor(selected ? warn : muted) }
}

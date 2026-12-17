# How do I draw shapes, gradients, shadows and my own GPU content?

MetalUI draws SwiftUI's shapes, paths, gradients, shadows and materials, and lets an app encode its
own GPU work into a surface that is composited like an `Image`. This guide is about the four
places the drawing model is not SwiftUI's: a path is rasterized on the CPU, a shadow belongs to a
leaf, a material blurs its backdrop only in some positions, and a GPU surface is not a `Canvas`.
The reference is [`api-overview.md`](../api-overview.md#shapes-and-images--a) and
[GPU surfaces](../api-overview.md#gpu-surfaces--m--d). The blocks are compiled and drawn into a
headless window, whose last scene a test reads ([`testing.md`](../testing.md);
[`README.md`](README.md#how-the-code-blocks-are-checked)); a headless window draws no pixels, so
nothing here claims what a shape looks like.

## How do I draw a custom shape with a gradient and a shadow?

Conform to `Shape` and write `path(in:)`, as in SwiftUI; the points are `Point<Pixels>` in the
rect's own space. `.fill` takes a colour or a `LinearGradient`, and `.shadow(color:radius:x:y:)`
follows. A path is rasterized on the CPU, in device pixels after every effect, and reaches the
renderer as an image, so it stays crisp under `scaleEffect` and a pan reuses its raster. A gradient is
rasterized the same way and interpolates in Oklab. `clipShape` of a path or an ellipse clips through a masked
group, and a rounded rectangle still clips per primitive.

```swift
import MetalUI

/// A diamond: four lines and a close.
struct DrawingDiamond: Shape {
    func path(in rect: Bounds<Pixels>) -> Path {
        Path { path in
            let width = rect.size.width.value, height = rect.size.height.value
            path.move(to: Point(x: Pixels(width / 2), y: Pixels(0)))
            path.addLine(to: Point(x: Pixels(width), y: Pixels(height / 2)))
            path.addLine(to: Point(x: Pixels(width / 2), y: Pixels(height)))
            path.addLine(to: Point(x: Pixels(0), y: Pixels(height / 2)))
            path.closeSubpath()
        }
    }
}

/// A gradient-filled diamond with a shadow below it.
@MainActor
func drawingBadgeRoot() -> some Element {
    VStack {
        DrawingDiamond()
            .fill(LinearGradient(colors: [.red, .blue], startPoint: .top, endPoint: .bottom))
            .frame(width: Pixels(60), height: Pixels(60))
            .shadow(color: .shadow, radius: Pixels(4), x: Pixels(0), y: Pixels(2))
    }
}
```

A test builds the root and finds the path drawn as an image in the scene (pin:
`theDrawingGuideAPathShapeDrawsAsOneImage`). A shadow's blur is sigma = radius, approximated by three
box blurs (divergence 105), and **a shadow belongs to each leaf it wraps** (divergence 104): a
`Text` is one leaf, a background and a border are two. To give a container one shadow, write
SwiftUI's own `.compositingGroup()` before it, so the group is one leaf:

```swift
/// Two squares that cast one shadow between them, not two.
@MainActor
func drawingGroupedRoot() -> some Element {
    VStack {
        HStack(spacing: Pixels(0)) {
            Rectangle().fill(Color.red).frame(width: Pixels(30), height: Pixels(30))
            Rectangle().fill(Color.blue).frame(width: Pixels(30), height: Pixels(30))
        }
        .compositingGroup()
        .shadow(radius: Pixels(4), x: Pixels(2), y: Pixels(2))
    }
}
```

`.compositingGroup()` alone changes nothing, and an opacity written outside it composites the
group: the content renders into an offscreen target and is drawn back at that opacity, so two
overlapping squares at `.opacity(0.5)` read the top colour over the backdrop, not one through the
other (a shadow or blur written outside it is cast by, or blurs, the unfaded composite and fades with it as one, and a group
holding a material, glass or GPU surface fades per primitive, 222; a view's `.opacity` written inside a shadow fades the shadow's source, divergence 223). SwiftUI's `drawingGroup()` and inner shadows are not offered. Under a
non-uniform scale both axes blur by one radius (divergence 105), and text under a rotation, skew or projection (text under a uniform scale is re-rasterized at the scale it is drawn at) and images under a transform
are resampled rather than re-rasterized (divergence 106).

## How do I put a blurred material behind a panel?

`.background(.regularMaterial)` (and `.thin`, `.thick`, `.ultraThin`, `.ultraThick` and `.bar`)
is one primitive: a Gaussian-blurred copy of what is behind the panel, with a tint over it
(divergence 166). It reads what has been drawn **before** the panel, so put it over the content
you want blurred, not under it.

```swift
/// A gradient with a material panel over it.
@MainActor
func drawingMaterialRoot() -> some Element {
    VStack {
        ZStack {
            Rectangle().fill(LinearGradient(colors: [.red, .blue], startPoint: .leading, endPoint: .trailing))
            Color.clear.frame(width: Pixels(120), height: Pixels(40)).background(.regularMaterial)
        }
        .frame(width: Pixels(200), height: Pixels(120))
    }
}

/// The same panel under a shadow: the material degrades to its flat tint.
@MainActor
func drawingFlatMaterialRoot() -> some Element {
    VStack {
        Color.clear.frame(width: Pixels(120), height: Pixels(40))
            .background(.regularMaterial)
            .shadow(radius: Pixels(3), x: Pixels(2), y: Pixels(2))
    }
}
```

The first root draws exactly one backdrop record; the second draws none, because a material
inside a CPU-rasterized `.shadow`, `.blur` or `.compositingGroup()` under one is drawn as its flat
tint, by name (divergence 248; pin: `theDrawingGuideAMaterialIsOneBackdropAndDegradesUnderAShadow`,
`aMaterialInsideBlurShadowOrCompositingGroupDrawsItsFlatTint`). A `Path` fill degrades the same
way. With Reduce Transparency on, a material is an opaque grey instead (divergence 315; the last section below). A GPU surface drawn under `.blur(radius:)`
is blurred with its siblings through an offscreen group (SwiftUI's side for platform views is unmeasured; human check GF3).

## How do I draw into my own GPU surface?

There is **no `Canvas`** in MetalUI at this checkout: draw with shapes and paths above, or hand a
surface your own GPU work. `GPUSurface` is a portable leaf sized like a `Canvas` (the proposal, 10
on a nil axis) whose closure draws into an offscreen target that MetalUI composites as an `Image`
(clip, corners, opacity and transitions all apply). The closure runs on the main actor inside the
renderer's frame, before MetalUI's own pass, and **must not commit, present or wait** on the command
buffer. `.onDemand` draws on a new or resized target or a changed `value:`; read whatever the draw
depends on as `value:`, because reads inside the closure are untracked, and a `Canvas` instead
re-runs whenever its view's body does (divergence 103). A hidden, zero-size or fully clipped surface
does no GPU work. `.continuous` draws every painted frame and keeps the display link awake.

```swift
/// A surface that redraws when `version` changes.
@MainActor
func drawingSurfaceRoot(version: Int) -> some Element {
    VStack {
        GPUSurface(redraw: .onDemand, value: version) { context in
            context.clear(red: 0.1, green: 0.2, blue: 0.4, alpha: 1)
        }
        .frame(width: Pixels(200), height: Pixels(120))
    }
}
```

The closure's context is `any GPUSurfaceContext`, with the portable `clear`; to encode real
commands downcast it to the backend's context, `MetalDrawContext` on the Metal renderer or the SDL
backend's `SDLGPUDrawContext`. `MetalView` is the Apple-only spelling whose closure takes the Metal
context directly, and traps if the renderer is not Metal's. A macOS-only block is wrapped in
`#if os(macOS)` so it still builds on Linux and Windows:

```swift
#if os(macOS)
import Metal

/// An app-owned Metal pass: clear the target, never commit.
@MainActor
func drawingMetalViewRoot() -> some Element {
    VStack {
        MetalView(redraw: .onDemand) { context in
            let pass = context.renderPassDescriptor(loadAction: .clear,
                                                    clearColor: MTLClearColor(red: 0, green: 0.4, blue: 0.2, alpha: 1))
            guard let encoder = context.commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
            encoder.endEncoding()
        }
        .frame(width: Pixels(200), height: Pixels(120))
    }
}
#endif
```

A headless window builds both roots but draws no GPU surface, because no renderer runs your closure
(`testing.md`). Both are checked by building them, not by their pixels; look at the real window
for those. Text drawn over a surface is an ordinary `Text` overlay in the same `ZStack`.

## How do I draw my own pipeline into a `GPUSurface` on SDL?

On the SDL backend `SDLGPUDrawContext` still hands out raw `SDL_GPU*` pointers; the product
`MetalUISDLGPU` (the same `import` that brings every raw `SDL_` symbol, see
[cross-platform](cross-platform.md#how-do-i-run-my-own-gpu-work-on-sdl)) adds a thin typed layer
named after SDL_GPU, so SDL's own documentation applies to every call. `ctx.view` is the draw's
`SDLGPUFrameView`: the **frame's own** command buffer (`view.commandBuffer`), the surface's target as an
`SDLGPUTexture` (`view.target`, `B8G8R8A8_UNORM`, premultiplied, which MetalUI creates and resizes), and the
window renderer's device borrowed (`view.device`). The view has no submit, wait or acquire: MetalUI submits
the buffer once, after its own pass. It is MetalUI-only and has no Metal twin, because `MetalView` already
hands a Metal app its own encoder. These snippets are `text` fences, since this guide's blocks are compiled
on every platform and the layer exists only under the `SDL` trait.

The shaders are your HLSL, built once with `swift package compile-shaders` (section 4a of
[`packaging.md`](../packaging.md)): `NAME.vert.hlsl` and `NAME.frag.hlsl` give one blob per driver
and a reflection file, and `SDLGPUShaderLibrary` loads the pair for the device's driver. A pipeline
description names the stages, the vertex layout if any, the colour format, the blend, the sample count
and an optional depth test; textures take `sampleCount`, `levelCount` and a usage set. Build all of
them from `view.device` on the first draw and keep them as long as the window.

```text
import MetalUISDLGPU

final class TriangleScene: @unchecked Sendable {            // your own state, made on the first draw
    var pipeline: SDLGPUGraphicsPipeline?
    var multisample: SDLGPUTexture?                          // 4x samples, resolved into the surface target
    var depth: SDLGPUTexture?
    var size = (width: 0, height: 0)

    @MainActor func draw(_ ctx: any GPUSurfaceContext, library: SDLGPUShaderLibrary) {
        guard let sdl = ctx as? SDLGPUDrawContext else { return }
        let view = sdl.view
        let device = view.device
        if pipeline == nil {
            pipeline = device.makeGraphicsPipeline(SDLGPUGraphicsPipelineDescription(
                vertex: try! library.vertex("tri", for: device), fragment: try! library.fragment("tri", for: device),
                colorFormat: .b8g8r8a8Unorm, sampleCount: .four, depth: SDLGPUDepthState()))
        }
        if multisample == nil || size != view.pixelSize {           // a new target is a new size
            size = view.pixelSize
            multisample = device.makeTexture(SDLGPUTextureDescription(width: size.width, height: size.height,
                format: .b8g8r8a8Unorm, usage: [.colorTarget], sampleCount: .four))
            depth = device.makeTexture(SDLGPUTextureDescription(width: size.width, height: size.height,
                format: .d32Float, usage: [.depthStencilTarget], sampleCount: .four))
        }
        guard let pipeline, let multisample, let depth,
              let pass = view.beginRenderPass(
                  color: SDLGPUColorAttachment(texture: multisample, clearColor: (0, 0, 0, 0),
                                               storeOp: .resolve, resolveTexture: view.target),
                  depth: SDLGPUDepthAttachment(texture: depth)) else { return }
        pass.bind(pipeline)
        pass.draw(vertexCount: 3, instanceCount: 3)                 // three instances, nearest wins by depth
        pass.end()                                                  // every pass is ended before the draw returns
    }
}
```

The render pass is SDL's own: a colour attachment with a load op, a clear colour (premultiplied, because the
target is composited as premultiplied source-over), a store op and an optional resolve texture, plus an
optional depth attachment. `pass.bindVertexBuffers`, `bindVertexStorageBuffers`, `bindFragmentSamplers`,
`pushVertexUniform`, `pushFragmentUniform` and `draw(vertexCount:instanceCount:firstVertex:firstInstance:)` map
one to one onto SDL's calls. `generateMipmaps(of:)` fills a texture's mip chain from level 0 and needs the
sampler and colour-target usages together; call it outside a pass. The instanced, depth-tested,
multisampled draw matches a CPU reference both in a texture and in a real surface target
(`anInstancedDepthTestedMSAAResolvedTriangleSetMatchesItsReference` and
`theSameTriangleSetDrawnIntoARealSurfaceTargetMatchesItsReference`, in `Backends/SDL`).

**Picking is a batch, not a frame.** An ID pass draws the same instances into an `R32_UINT` texture with a
fragment stage that writes the instance index, then `await device.download(texture)` reads the words back on
the CPU. It needs no frame view, so it runs on an owned device off the frame, and the word under a pixel is the
nearest instance there.

```text
let ids = device.makeTexture(SDLGPUTextureDescription(width: w, height: h, format: .r32Uint, usage: [.colorTarget, .sampler]))!
let fence = try await device.submitBatch { commandBuffer in
    guard let pass = commandBuffer.beginRenderPass(color: SDLGPUColorAttachment(texture: ids),
                                                   depth: SDLGPUDepthAttachment(texture: depthTexture)) else { return }
    pass.bind(idPipeline)
    pass.draw(vertexCount: 3, instanceCount: instanceCount)
    pass.end()
}
await fence.wait()
let words = await device.download(ids)!                      // the id under (x, y) is word y * w + x
```

**The contract is checked in a debug build.** A draw runs inside the frame's one command buffer. Through the
typed layer, a debug build traps when a draw calls `SDLGPUDevice.waitForIdle`, `SDLGPUDevice.submitBatch` or
`SDLGPUFence.wait` from inside it, and when a draw returns with a pass still open, each trap naming the
contract. A raw SDL call on `ctx.commandBuffer` is not checked: SDL3 has no command-buffer state query. A
release build checks nothing. (The tests are `aWaitInsideADrawTrapsInDebug` and
`anOpenPassAtTheEndOfADrawTrapsInDebug`, in `Backends/SDL`.)

## How do I put a label over a GPU surface?

Draw the label as an ordinary `Text` in a `ZStack` above the surface. This is the recipe for a label that
must be accessible, selectable, themed through the element tree or carry `.help`; a label that is part of
the surface's own picture is `drawText` ("How do I draw a label inside my GPU surface?", below). To size the surface from the label, ask for its size without laying it out:
`@Environment(\.textMeasurer)` is a get-only `TextMeasurer` whose `resolve(_:)` takes a `Text` (or a
`ProposalText`) and whose `ResolvedText.measure(in:)` answers the size the text would be laid out at
under a proposal. It resolves the font, weight and rich runs from the environment **at the point you
read it**, so a measure inside a `.font(.system(size: 26))` subtree is the larger text (pin:
`theMeasureReadsTheEnvironmentAtTheReadingPoint`), and a finite width wraps and a finite height caps
the lines (pin: `aNarrowProposalWrapsAndAShortHeightCapsTheLines`). The answer is the unrounded size
layout gives the text, so the frame a `Text` gets is it rounded to whole points, within one point (pin:
`aMeasuredTextIsTheFrameALaidOutTextGets`; divergence 296). An empty string measures 0 wide and one
line tall of the resolved font, where SwiftUI's `Text("")` is 0 wide and a constant 14 tall at every font (divergence 295, probe `swiftui-surface-text.swift` E8; pin:
`anEmptyStringMeasuresAsItLaysOut`). MetalUI has no `Canvas` or `GraphicsContext`, which is why the
measurer is an environment value; it has no public initialiser (pin:
`theMeasurerHasNoPublicInitialiserAndNoSetter`). Label the surface for accessibility, which also lets a test find it. The test below reads the surface's
accessibility frame 16 points wider and 8 taller than the label (pin:
`theDrawingGuideASurfaceIsSizedFromTheMeasuredLabel`).

```swift
/// A label over a surface, the surface sized from the label's measured width and height.
struct DrawingLabelled: Component {
    let title: String
    @Environment(\.textMeasurer) var measurer

    var content: some ElementGroup {
        let size = measurer.resolve(Text(title)).measure(in: Size(width: .infinity, height: .infinity))
        ZStack {
            GPUSurface(redraw: .onDemand, value: title) { context in
                context.clear(red: 0.1, green: 0.2, blue: 0.4, alpha: 1)
            }
            .frame(width: Pixels(size.width.value + 16), height: Pixels(size.height.value + 8))
            .accessibilityLabel("Chart")
            Text(title).id("label")
        }
    }
}

@MainActor
func drawingLabelledRoot(_ title: String) -> some Element {
    VStack { DrawingLabelled(title: title) }
}
```

## How do I make a material respect Reduce Transparency?

Read `@Environment(\.accessibilityReduceTransparency)`, SwiftUI's key; it is get-only outside the
module (pin: `aScopeCannotWriteReduceTransparency`). The window stamps it from the platform, and no
material needs your help: with it true **every** material site draws an opaque rect instead of a
backdrop, the scheme's tint grey at alpha 1, with no blur work (pin:
`everyMaterialSiteDrawsAnOpaqueRectUnderReduceTransparency`, `reduceTransparencyCostsNoBlurWork`). A
change repaints once and a repeat of the same value does not (pin:
`reduceTransparencyRedrawsOnceAndNotOnARepeat`). SDL answers `false` and never fires. The grey is
MetalUI's ruling, not a measured copy of SwiftUI's (divergence 315), and the key is read in the
environment so your own labels can follow it, as below (pin:
`theDrawingGuideAPanelFollowsReduceTransparency`); a test turns the setting on with
`TestWindow.setReduceTransparency(_:)` or the `accessibilityReduceTransparency` window option (pin:
`theWindowStampsReduceTransparencyFromItsPlatformWindow`).

`Material.tint(in:)` (MetalUI-only; SwiftUI exposes no such read) returns the grey-and-opacity a
material composites over its blur in a scheme, for a role that must hide a given share of the
backdrop: a panel colour of opacity `t` over a material of opacity `m` hides `1 - (1 - t)(1 - m)`,
so to hide `g` take `t = 1 - (1 - g) / (1 - m)`, valid for `g >= m` (pin:
`materialTintMatchesTheFillTableForEveryKindAndScheme`, `theGlassIdentityHoldsForTheSolvedTint`).
The values are the fitted table, so a retune moves them, not the signature (pin:
`theDrawingGuideATintOpacityIsTheTable`).

```swift
/// A panel that follows the system's Reduce Transparency setting.
struct DrawingPanel: Component {
    @Environment(\.accessibilityReduceTransparency) var reduceTransparency

    var content: some ElementGroup {
        Text(reduceTransparency ? "Opaque panel" : "Glass panel")
            .padding(Pixels(8))
            .background(.regularMaterial)
    }
}

@MainActor
func drawingPanelRoot() -> some Element {
    VStack { DrawingPanel() }
}

/// The opacity a material's tint draws at in a scheme.
func drawingTintOpacity(of material: Material, in scheme: ColorScheme) -> Float {
    material.tint(in: scheme).resolve(in: EnvironmentValues()).opacity
}
```

## How do I animate a view through a sequence of states?

Use `phaseAnimator`, SwiftUI's spelling, in both vocabularies. Without a `trigger` the view shows
its first phase, steps to the second at once and cycles for ever, one step each as long as the
animation of the phase just entered (pin: `aPhaseAnimatorWithNoTriggerCyclesForeverP1`); the window
keeps drawing while it runs and idles when it does not (pin:
`theCycleNotesAnActiveAnimationAndNeverRequestsAnotherFrameGSI`). With a `trigger` it sits on the
first phase until the trigger changes, then runs through the rest and back to the first once, and a
change mid-run restarts from the second at once (pin: `aTriggerRunsEveryPhaseOnceAndReturnsToTheFirstP2P3`,
`aTriggerChangeMidRunRestartsFromTheSecondPhaseP4`). Each phase's content is built under the
transaction `animation(phase)` makes, and a `nil` animation snaps its phase (pin:
`eachPhasesContentIsBuiltUnderItsAnimationGSJ`, `aNilAnimationSnapsAndTheNextStepFollowsAtOnceP5`).
The closure receives the view itself, so write further decoration inside it: one after
`phaseAnimator` does not compile (pin: `phaseAnimatorTypechecksWithSwiftUIsCallShape`). The guide
blocks below swing a bar once per change and pulse a badge for ever (pin:
`theDrawingGuideAPulseCyclesAndASwingRunsOncePerTrigger`).

```swift
/// A badge that pulses for ever, and a bar that swings once each time `taps` changes.
struct DrawingPulse: Component {
    var content: some ElementGroup {
        Rectangle().frame(width: Pixels(40), height: Pixels(20))
            .accessibilityIdentifier("pulse")
            .phaseAnimator([Pixels(0), Pixels(10)]) { content, shift in
                content.offset(x: shift)
            } animation: { _ in .linear(duration: 0.2) }
    }
}

struct DrawingSwing: Component {
    let taps: Int

    var content: some ElementGroup {
        Rectangle().frame(width: Pixels(40), height: Pixels(20))
            .accessibilityIdentifier("swing")
            .phaseAnimator([Pixels(0), Pixels(12), Pixels(-12)], trigger: taps) { content, shift in
                content.offset(x: shift)
            } animation: { _ in .linear(duration: 0.1) }
    }
}
```

## How do I draw a label inside my GPU surface?

`drawText` on the surface's context draws a resolved text into the surface's own target, so the label is
composited with the surface (its opacity, blur, clip and transitions apply) and an `.onDemand` surface keeps
it without redrawing. Resolve the text through `@Environment(\.textMeasurer)` at the point you build the
surface, which fixes its font, weight, italic and foreground colour exactly as a `Text` there would have,
and call `context.drawText(_:at:anchor:width:color:)` from the closure. `point` is in the surface's own
space, points from its top-left with y down; `anchor` says which part of the label's box sits at the point
(`.center` by default, as SwiftUI's `draw(_:at:)`); `width` wraps the label and `nil` keeps one line; `color`
replaces the resolved foreground. The call *records* the label: MetalUI draws it in one pass of its own once
your closure has returned, so **the text is on top of everything your closure drew** (pin:
`theDrawingGuideASurfaceDrawsItsOwnLabel`), in the order of the calls, and never inside an encoder you hold.
Text under your own later drawing is not offered (use a second surface above or below). Only plain text is
built: a rich `ResolvedText` traps naming its ruling. The closure's context is any `GPUSurfaceContext`, so the
same block runs on the Metal and SDL renderers; read what the label depends on as `value:`, because reads
inside the closure are untracked (divergence 103). A headless test never runs a surface's closure, so it
reads the request and runs the draw itself on a context of its own.

```swift
/// A gauge whose label is part of the surface: drawn into the target, over the app's own fill.
struct DrawingGauge: Component {
    let reading: Int
    @Environment(\.textMeasurer) var measurer

    var content: some ElementGroup {
        let label = measurer.resolve(Text("\(reading) mm"))
        GPUSurface(redraw: .onDemand, value: reading) { context in
            context.clear(red: 0.1, green: 0.2, blue: 0.4, alpha: 1)
            context.drawText(label, at: Point(x: Pixels(8), y: Pixels(6)), anchor: .topLeading)
        }
        .frame(width: Pixels(120), height: Pixels(40))
    }
}
```

## How do I draw Liquid Glass?

`.glassEffect(_:in:)` draws a glass behind a view in a shape (a capsule by default), as SwiftUI's does, with
`Glass.regular`, `.clear`, `.identity`, `tint(_:)` and `interactive()`. Glass is one backdrop record, so a
standalone glass costs one. Inside a `GlassEffectContainer(spacing:)` the members within the spacing of each
other draw as one merged blob, four members to a blob (divergences 825, 826; pin: `aContainerSubtreeRefusesRetentionByName`).
`glassEffectID` accepts an identity and does not morph yet.

```swift
/// Three glass circles that merge inside a container, and one capsule that stands alone.
@MainActor
func drawingGlassRoot() -> some Element {
    VStack(spacing: Pixels(8)) {
        GlassEffectContainer(spacing: Pixels(40)) {
            HStack(spacing: Pixels(10)) {
                Color.clear.frame(width: Pixels(60), height: Pixels(60)).glassEffect(in: Circle())
                Color.clear.frame(width: Pixels(60), height: Pixels(60)).glassEffect(in: Circle())
                Color.clear.frame(width: Pixels(60), height: Pixels(60)).glassEffect(in: Circle())
            }
        }
        Color.clear.frame(width: Pixels(80), height: Pixels(40)).glassEffect(.regular.tint(Color.blue.opacity(0.2)))
    }
}
```

The scene holds two backdrop records, the blob of three members and the standalone glass (pin:
`theDrawingGuideAContainerMergesItsMembersIntoOneBlob`).

## How do I host a native view, such as a web view?

On macOS, conform a struct to `NSViewRepresentable` as in SwiftUI: `makeNSView(context:)` returns the `NSView` (a `WKWebView`, say), `updateNSView(_:context:)` brings it up to date,
and the element is laid out, clipped and faded by MetalUI like any other. It is a real view above the Metal layer, so a popover, an alert or a tooltip that MetalUI
paints over it is drawn into a transparent layer above the view, only on the frames where it overlaps. Tab and `.focused` reach a view that can take key focus, and a ⌘ shortcut
reaches your `Button` before the view's own responder. With VoiceOver on, the view's own accessibility elements appear in place of the element's node.
Run `METALUI_NATIVE_VIEW_DEMO=1 swift run MetalUIDemo` for a chat pane beside a web view with a popover and an alert over it. The protocol does not exist on Linux and Windows.

## Divergences you will hit

Each row is in [`divergences.md`](../divergences.md); the list is checked against it.

- divergence 224: a clip around a material or glass, a group over 8192 and a rounded entry clip on a filtered group keep their bounding box.
- divergence 103: a GPU surface redraws on a new target or a changed `value:`, not on every body.
- divergence 104: a shadow is per drawn leaf.
- divergence 105: a shadow's blur is three box blurs approximating a Gaussian.
- divergence 106: text under a rotation, skew, non-uniform scale or projection, and images under a transform, are resampled; text under a uniform scale is re-rasterized, up to 256 pixels of em.
- divergence 107: an accessibility frame under a rotation off a right angle is the transformed bounding box (40.31 square at 45° for a 33 × 24 view, SwiftUI reports 35.36).
- divergence 108: a legacy element's render effects wrap the whole element.
- divergence 166: a material is a blurred backdrop with a tint.
- divergence 223: a view's `.opacity` written inside a `.shadow` fades the shadow's source, not the shadow.
- divergence 222: a group holding a material, glass or GPU surface is not composited.
- divergence 248: a material inside a CPU-rasterized shadow, blur or group draws its flat tint.
- divergence 295: an empty `Text` measures one line tall.
- divergence 296: a text measurer is an environment value; MetalUI has no `Canvas`.
- divergence 315: a material under Reduce Transparency is the scheme's tint grey at alpha 1.
- divergence 1137: only translation and opacity reach a hosted native view's pixels.
- divergence 1143: a material over a hosted view draws its flat tint.

Next: [cross-platform](cross-platform.md), and [`api-overview.md`](../api-overview.md) for every
declaration.

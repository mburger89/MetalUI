import MetalUICore
import MetalUILayout
import MetalUIPlatform
import MetalUIScene

// Native view hosting, the portable core (`NV-A`..`NV-C`, `NV-J`, record 488; design §3, §4.4, §4.8). The public API,
// `NSViewRepresentable`, is macOS-only and forwards here through a ``NativeViewDriver``; ``PlatformViewRepresentable`` is
// the same five hooks over `AnyObject` views, `package`, so the lifecycle, the placement and the registry are tested with
// no AppKit and on every platform.

/// One hosted view's hooks, type-erased: what a representable hands the core (a closure set per build, built only while a
/// hosted element exists).
@MainActor
package struct NativeViewDriver {
    /// The representable value itself, kept as the entry's `lastValue` once `update` ran with it.
    package var value: Any
    package var makeCoordinator: @MainActor () -> Any
    package var make: @MainActor (_ coordinator: Any, _ environment: EnvironmentValues, _ transaction: Transaction) -> AnyObject
    /// Updates the view and answers whether its subtree has a key view afterwards (`NV-H`): asked here, on the one hook that
    /// runs on make and on each real update, so no closure of its own is built per frame.
    package var update: @MainActor (_ view: AnyObject, _ coordinator: Any, _ environment: EnvironmentValues,
                                    _ transaction: Transaction) -> Bool
    package var dismantle: @MainActor (_ view: AnyObject, _ coordinator: Any) -> Void
    /// A representable's own answer for a proposal, or `nil` for the intrinsic-size rules (`NV-C`).
    package var sizeThatFits: @MainActor (_ proposal: ProposedSize, _ view: AnyObject, _ coordinator: Any,
                                          _ environment: EnvironmentValues, _ transaction: Transaction) -> SizeD?
    package var intrinsics: @MainActor (_ view: AnyObject) -> NativeViewIntrinsics
    /// Whether `previous` (the value `update` last ran with) equals this one: the skip rule of `NV-B`. `false` when the value
    /// is not `Equatable`.
    package var isUpToDate: @MainActor (_ previous: Any) -> Bool

    package init(value: Any,
                 makeCoordinator: @escaping @MainActor () -> Any,
                 make: @escaping @MainActor (Any, EnvironmentValues, Transaction) -> AnyObject,
                 update: @escaping @MainActor (AnyObject, Any, EnvironmentValues, Transaction) -> Bool,
                 dismantle: @escaping @MainActor (AnyObject, Any) -> Void,
                 sizeThatFits: @escaping @MainActor (ProposedSize, AnyObject, Any, EnvironmentValues, Transaction) -> SizeD?,
                 intrinsics: @escaping @MainActor (AnyObject) -> NativeViewIntrinsics,
                 isUpToDate: @escaping @MainActor (Any) -> Bool) {
        self.value = value
        self.makeCoordinator = makeCoordinator
        self.make = make
        self.update = update
        self.dismantle = dismantle
        self.sizeThatFits = sizeThatFits
        self.intrinsics = intrinsics
        self.isUpToDate = isUpToDate
    }
}

/// What a view says about its own size, per axis (`NV-C`): `nil` is "no intrinsic size" (`NSView.noIntrinsicMetric`).
/// Priorities are `NSLayoutConstraint.Priority` raw values (hugging 250 and compression 750 by default).
package struct NativeViewIntrinsics: Equatable, Sendable {
    package var width: Double?
    package var height: Double?
    package var huggingHorizontal: Float
    package var huggingVertical: Float
    package var compressionHorizontal: Float
    package var compressionVertical: Float

    package init(width: Double? = nil, height: Double? = nil,
                 huggingHorizontal: Float = 250, huggingVertical: Float = 250,
                 compressionHorizontal: Float = 750, compressionVertical: Float = 750) {
        self.width = width
        self.height = height
        self.huggingHorizontal = huggingHorizontal
        self.huggingVertical = huggingVertical
        self.compressionHorizontal = compressionHorizontal
        self.compressionVertical = compressionVertical
    }

    /// No intrinsic size, default priorities.
    package static let none = NativeViewIntrinsics()
}

/// The sizing rule for a hosted view with no `sizeThatFits` answer (`NV-C`, probe arm R2).
package enum NativeViewSizing {
    #if os(iOS)
    /// iOS (`UR-C`, probe arm `IR2`, iOS 27.3): a content-hugging priority below 750 fills the proposal (1 to 749 measured),
    /// 750 and above keeps the intrinsic size, so the threshold is 750 exactly.
    package static let huggingThreshold: Float = 750
    /// iOS (`UR-C`, probe arms `IR2`, `IR4`): a compression-resistance priority of 750 or more holds the intrinsic size under a
    /// smaller proposal, 745 and below shrinks to it. 746 to 749 was not measured; 748 splits that band.
    package static let compressionThreshold: Float = 748
    #else
    /// A content-hugging priority at or above this keeps the intrinsic size over a larger proposal (measured: 260 stretches,
    /// 265 keeps; 263 splits the unmeasured band).
    package static let huggingThreshold: Float = 263
    /// A compression-resistance priority at or above this keeps the intrinsic size under a smaller proposal (measured: 740
    /// shrinks, 745 keeps; 743 splits the unmeasured band).
    package static let compressionThreshold: Float = 743
    #endif

    /// One axis. `proposal` `nil` is the ideal size.
    ///
    /// - A view with no intrinsic size takes the proposal, 0 on a nil proposal (probe: `.fixedSize()` gave 0x0; a
    ///   `ScrollView` gave a 0 height). **Not `GPUSurface`'s 10** — SwiftUI's hosted `NSView` answers 0.
    /// - A view with an intrinsic size takes it on a nil proposal; a larger proposal stretches it unless it hugs; a smaller
    ///   proposal shrinks it unless it resists compression.
    package static func axis(proposal: Double?, intrinsic: Double?, hugging: Float, compression: Float) -> Double {
        guard let intrinsic else { return max(0, proposal ?? 0) }
        guard let proposal else { return intrinsic }
        if proposal >= intrinsic { return hugging >= huggingThreshold ? intrinsic : proposal }
        return compression >= compressionThreshold ? intrinsic : max(0, proposal)
    }

    package static func resolve(proposal: ProposedSize, intrinsics i: NativeViewIntrinsics) -> SizeD {
        SizeD(width: axis(proposal: proposal.width, intrinsic: i.width, hugging: i.huggingHorizontal,
                          compression: i.compressionHorizontal),
              height: axis(proposal: proposal.height, intrinsic: i.height, hugging: i.huggingVertical,
                           compression: i.compressionVertical))
    }
}

/// A value the `@Sendable` measure closure carries: the layout engine only calls it on the main actor.
private struct MainActorBox<T>: @unchecked Sendable {
    let value: T
}

/// The core's three phases for one hosted element.
@MainActor
package enum NativeViewCore {
    /// Makes or finds the view, updates it, registers it alive and answers its leaf (`NV-B`, `NV-C`).
    ///
    /// **Make and update run here, in layout, before measurement** (SwiftUI's order, probe R0: coordinator, make, one update,
    /// then `sizeThatFits`). `update` runs after the make always, then only when the value or the environment fields in
    /// ``NativeViewEnvironmentKey`` changed (probe R1: a parent's re-render, a sibling's state and a resize cause none). A
    /// value that is not `Equatable` counts as changed (SwiftUI compares fields it can; divergence 1135).
    package static func requestLayout(_ driver: NativeViewDriver, _ id: GlobalElementID,
                                      pass: inout LayoutPass) -> (ProposalNodeID, Int) {
        let frame = pass.frame
        frame.taintRetention("nativeView")   // no ancestor replays a hosted element away (`NV-B`)
        let registry = frame.surfaceRegistry.nativeViews()
        let occurrence = registry.occurrence(for: id)
        let key = NativeViewRegistry.Key(element: id, occurrence: occurrence)
        let environment = pass.environment
        let transaction = frame.transactionTop
        let environmentKey = NativeViewEnvironmentKey(environment)
        let entry: NativeViewRegistry.Entry
        if let existing = registry.entry(for: key) {
            entry = existing
        } else {
            let coordinator = driver.makeCoordinator()
            let view = driver.make(coordinator, environment, transaction)
            entry = registry.insert(key, view: view, coordinator: coordinator, dismantle: driver.dismantle)
        }
        registry.noteBuilt(key)
        let current: Bool
        if let last = entry.lastValue, let lastEnvironment = entry.lastEnvironment {
            current = lastEnvironment == environmentKey && driver.isUpToDate(last)
        } else {
            current = false
        }
        if !current {
            entry.acceptsKeyFocus = driver.update(entry.view, entry.coordinator, environment, transaction)
            entry.lastValue = driver.value
            entry.lastEnvironment = environmentKey
        }
        // The measure runs on the main actor, inside layout; the box tells the compiler what the engine guarantees.
        let captured = MainActorBox(value: (driver, entry, environment, transaction))
        let node = pass.requestNativeLeaf { proposal in
            MainActor.assumeIsolated {
                let (driver, entry, environment, transaction) = captured.value
                if let answer = driver.sizeThatFits(proposal, entry.view, entry.coordinator, environment, transaction) {
                    return LayoutMeasurement(size: SizeD(width: max(0, answer.width), height: max(0, answer.height)))
                }
                return LayoutMeasurement(size: NativeViewSizing.resolve(proposal: proposal, intrinsics: driver.intrinsics(entry.view)))
            }
        }
        return (node, occurrence)
    }

    /// Taints the prepaint recorders (a hosted element has no replayable prepaint record) and registers the **opaque native
    /// hitbox** (`NV-G`): MetalUI's own hitbox order then decides whether a popover, a scrim or a ZStack sibling over the view
    /// or the view itself gets a click and the wheel, and nothing beneath the view hovers or scrolls. A window that cannot host
    /// a view (`NV-J`) registers none.
    ///
    /// **Focus** (`NV-H`): the element registers as focusable — through the one gate every element passes, so `.disabled` and
    /// a hidden ancestor keep it out — when its view subtree has a key view, or while it holds the first responder. It takes
    /// its place in the tab order with no `FocusRegistry` change, and `.focused($state, equals:)` finds it as it finds a control.
    package static func prepaint(_ id: GlobalElementID, occurrence: Int, bounds: Bounds<Pixels>, pass: inout PrepaintPass) {
        pass.frame.prepaintLog?.taint("nativeView")
        guard let registry = pass.frame.surfaceRegistry.native else {
            pass.insertHitbox(bounds, id: id, opaque: true)
            return
        }
        guard registry.canHost() else { return }
        pass.insertHitbox(bounds, id: id, opaque: true)
        // **Accessibility** (`NV-I`): an ordinary group record at the element's own id while a client collects, so a modifier's
        // label, hint and identifier distribute onto it and `.accessibilityHidden(true)` drops it (probe R10.4, R10.5). The
        // window maps its node to the view's token when it builds the tree (`NativeViewRegistry.tokens(for:)`), and the AppKit
        // bridge vends the view in place of the node. One `Bool` read for a frame that does not collect.
        if pass.collectsAccessibility {
            pass.frame.recordAccessibility(text: nil, declared: AXNode(), at: bounds, id: id)
        }
        if let entry = registry.entry(for: NativeViewRegistry.Key(element: id, occurrence: occurrence)),
           entry.acceptsKeyFocus || entry.holdsFocus {
            var handlers = Handlers()
            handlers.isFocusable = true
            pass.registerHandlers(handlers, at: bounds, id: id)
        }
    }

    /// Records the placement (`NV-F`, `Frame.noteNativeViewPaint`). No primitive is emitted: the view is the pixels.
    package static func paint(_ id: GlobalElementID, occurrence: Int, bounds: Bounds<Pixels>, pass: inout PaintPass) {
        pass.frame.noteNativeViewPaint(id: id, occurrence: occurrence, bounds: bounds)
    }
}

extension Frame {
    /// Where this frame's flattening effects put `rect` (window points in, window points out): a translation with a uniform
    /// positive scale (`.offset`, `.scaleEffect`) moves the rect the way ``windowPosition(x:y:)`` moves a point; a rotation, a
    /// 3D or projective effect, a shadow, a blur or a compositing group does **not** touch a native view's pixels and stops
    /// the walk (a stage-2 divergence, design §9 item 4; probe arm R5 is unrun). Method only: no stored property.
    func windowRect(of rect: Bounds<Pixels>) -> Bounds<Pixels> {
        var device = MUIBounds(origin: MUIPoint(x: rect.origin.x.value * scaleFactor, y: rect.origin.y.value * scaleFactor),
                               size: MUISize(width: rect.size.width.value * scaleFactor, height: rect.size.height.value * scaleFactor))
        var index = paintScopes.count
        var pastBarrier = false
        while index > 0 {
            index -= 1
            let scope = paintScopes[index]
            if scope.suspended { continue }
            if scope.kind == .barrier { pastBarrier = true; continue }
            if pastBarrier, scope.kind == .effect || scope.kind == .shadow || scope.kind == .blur || scope.kind == .composite { continue }
            if scope.kind == .composite || scope.shadow != nil || scope.blur != nil { continue }
            guard !scope.effect.isIdentity else { continue }
            guard scope.flattens else { break }
            device = scope.effect.map(device)
        }
        return Bounds(origin: Point(x: Pixels(device.origin.x / scaleFactor), y: Pixels(device.origin.y / scaleFactor)),
                      size: Size(width: Pixels(device.size.width / scaleFactor), height: Pixels(device.size.height / scaleFactor)))
    }

    /// A hosted element painted (`NV-F`): translates `bounds` by the scroll offset in force, maps it and the active clip
    /// through the flattening effects, and notes the placement in paint order. Taints the retained recorders (a replayed
    /// record would make the view look removed) and emits nothing.
    func noteNativeViewPaint(id: GlobalElementID, occurrence: Int, bounds: Bounds<Pixels>) {
        taintRetention("nativeView")
        guard let registry = surfaceRegistry.native else { return }
        let key = NativeViewRegistry.Key(element: id, occurrence: occurrence)
        guard let entry = registry.entry(for: key) else { return }
        let translated = Bounds(origin: Point(x: Pixels(bounds.origin.x.value + activeOffset.x.value),
                                              y: Pixels(bounds.origin.y.value + activeOffset.y.value)),
                                size: bounds.size)
        let placed = windowRect(of: translated)
        let clip = windowRect(of: activeClip)
        let opacity = activeOpacity
        let overlapWidth = min(placed.origin.x.value + placed.size.width.value, clip.origin.x.value + clip.size.width.value)
            - max(placed.origin.x.value, clip.origin.x.value)
        let overlapHeight = min(placed.origin.y.value + placed.size.height.value, clip.origin.y.value + clip.size.height.value)
            - max(placed.origin.y.value, clip.origin.y.value)
        let visible = placed.size.width.value > 0 && placed.size.height.value > 0 && opacity > 0
            && overlapWidth > 0 && overlapHeight > 0
        registry.notePainted(key, placement: NativeViewPlacement(token: entry.token, frame: placed, clip: clip,
                                                                 clipRadii: activeClipRadii, opacity: opacity, isVisible: visible))
        noteOverlayCut(registry)
    }

    /// Marks where in the scene's draw order this hosted view painted (`NV-D`): everything emitted at or after that point may
    /// have to draw above the view. Inside a scope that collects its leaves (a compositing or opacity group, a mask scope)
    /// the primitives reach the scene when the **outermost** such scope closes (`paintWithCompositingGroup`,
    /// `closeMaskScope` call ``NativeViewRegistry/resolvePendingCuts(closedIndex:emission:)``), so the cut waits for it and
    /// falls after the group's quad. A `Deferred` barrier ends the search: the scopes outside it do not see its content.
    /// Pass-through scopes (`.offset`, shadow) insert at once and need nothing. Method only: no stored property.
    private func noteOverlayCut(_ registry: NativeViewRegistry) {
        var outermost: Int?
        var index = paintScopes.count
        while index > 0 {
            index -= 1
            let scope = paintScopes[index]
            if scope.suspended { continue }
            if scope.kind == .barrier { break }
            if scope.kind == .composite { outermost = index }
        }
        if let outermost {
            registry.notePendingCut(scopeIndex: outermost, layer: activeLayer)
        } else {
            registry.noteCut(SceneCut(layer: activeLayer, sequence: scene.emissionCount))
        }
    }
}

// MARK: - The portable representable

/// What a hosted view's hooks see (`NV-A`): the coordinator, the environment at the element, the transaction.
package struct NativeViewContext<Coordinator> {
    package let coordinator: Coordinator
    package var environment: EnvironmentValues
    package var transaction: Transaction

    package init(coordinator: Coordinator, environment: EnvironmentValues, transaction: Transaction) {
        self.coordinator = coordinator
        self.environment = environment
        self.transaction = transaction
    }
}

/// `NSViewRepresentable`'s five hooks over an `AnyObject` view (`NV-J`, design §3): the headless harness and every platform
/// without AppKit host through this; `NSViewRepresentable` forwards to the same core. **`package`**: SDL has no native view
/// system to host, so nothing public is offered there.
@MainActor
package protocol PlatformViewRepresentable: ProposalElement {
    associatedtype PlatformView: AnyObject
    associatedtype PlatformCoordinator

    func platformMakeCoordinator() -> PlatformCoordinator
    func platformMake(context: NativeViewContext<PlatformCoordinator>) -> PlatformView
    func platformUpdate(_ view: PlatformView, context: NativeViewContext<PlatformCoordinator>)
    static func platformDismantle(_ view: PlatformView, coordinator: PlatformCoordinator)
    func platformSizeThatFits(_ proposal: ProposedSize, view: PlatformView,
                              context: NativeViewContext<PlatformCoordinator>) -> SizeD?
    func platformIntrinsics(of view: PlatformView) -> NativeViewIntrinsics
    func platformAcceptsKeyFocus(_ view: PlatformView) -> Bool
}

extension PlatformViewRepresentable {
    package static func platformDismantle(_ view: PlatformView, coordinator: PlatformCoordinator) {}
    package func platformSizeThatFits(_ proposal: ProposedSize, view: PlatformView,
                                      context: NativeViewContext<PlatformCoordinator>) -> SizeD? { nil }
    package func platformIntrinsics(of view: PlatformView) -> NativeViewIntrinsics { .none }
    /// Whether the view subtree has a key view (`NV-H`): `false` unless a platform conformer says so.
    package func platformAcceptsKeyFocus(_ view: PlatformView) -> Bool { false }

    package var nativeViewDriver: NativeViewDriver {
        let element = self
        func context(_ coordinator: Any, _ environment: EnvironmentValues, _ transaction: Transaction) -> NativeViewContext<PlatformCoordinator> {
            NativeViewContext(coordinator: nativeViewCast(coordinator, as: PlatformCoordinator.self), environment: environment, transaction: transaction)
        }
        return NativeViewDriver(
            value: element,
            makeCoordinator: { element.platformMakeCoordinator() },
            make: { coordinator, environment, transaction in
                element.platformMake(context: context(coordinator, environment, transaction))
            },
            update: { view, coordinator, environment, transaction in
                let view = nativeViewCast(view, as: PlatformView.self)
                element.platformUpdate(view, context: context(coordinator, environment, transaction))
                return element.platformAcceptsKeyFocus(view)
            },
            dismantle: { view, coordinator in
                Self.platformDismantle(nativeViewCast(view, as: PlatformView.self), coordinator: nativeViewCast(coordinator, as: PlatformCoordinator.self))
            },
            sizeThatFits: { proposal, view, coordinator, environment, transaction in
                element.platformSizeThatFits(proposal, view: nativeViewCast(view, as: PlatformView.self),
                                             context: context(coordinator, environment, transaction))
            },
            intrinsics: { view in element.platformIntrinsics(of: nativeViewCast(view, as: PlatformView.self)) },
            isUpToDate: { previous in nativeViewValuesAreEqual(previous, element) })
    }

    package mutating func requestProposalLayout(_ id: GlobalElementID,
                                                pass: inout LayoutPass) -> (ProposalNodeID, Int) {
        NativeViewCore.requestLayout(nativeViewDriver, id, pass: &pass)
    }

    package mutating func prepaint(_ id: GlobalElementID, bounds: Bounds<Pixels>,
                                   layout: inout Int, pass: inout PrepaintPass) {
        NativeViewCore.prepaint(id, occurrence: layout, bounds: bounds, pass: &pass)
    }

    package mutating func paint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout Int,
                                prepaint: inout Void, pass: inout PaintPass) {
        NativeViewCore.paint(id, occurrence: layout, bounds: bounds, pass: &pass)
    }
}

/// `==` of two representable values when both are the same `Equatable` type, `false` otherwise (`NV-B`): the dynamic cast
/// runs on the main actor, where a `@MainActor`-isolated conformance can be found (`EE-C`).
@MainActor
package func nativeViewValuesAreEqual(_ previous: Any, _ current: Any) -> Bool {
    guard let previous = previous as? any Equatable else { return false }
    func open<A: Equatable>(_ a: A) -> Bool {
        guard let b = current as? A else { return false }
        return a == b
    }
    return open(previous)
}

/// `value` as a `T`, or a trap naming the mismatch: the entry's view and coordinator were made by this representable's own hooks,
/// so a mismatch is a bug in the registry (`NV-B`), never in an app.
@MainActor
package func nativeViewCast<T>(_ value: Any, as type: T.Type) -> T {
    guard let typed = value as? T else {
        preconditionFailure("native view hosting: a \(Swift.type(of: value)) is not a \(T.self) (NV-B)")
    }
    return typed
}

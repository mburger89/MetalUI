#if canImport(MetalUIAppKit)
import AppKit
import MetalUICore
import MetalUILayout
import MetalUIPlatform

/// SwiftUI's `NSViewRepresentable` (ruling `NV-A`, record 488): an `NSView` placed by MetalUI layout and kept per identity.
///
/// ```swift
/// struct Web: NSViewRepresentable {
///     func makeNSView(context: Context) -> WKWebView { WKWebView() }
///     func updateNSView(_ view: WKWebView, context: Context) {}
/// }
/// ```
///
/// **Lifecycle** (probe `swiftui-nsviewrepresentable-app.swift`, arms R0, R1 and R3): `makeCoordinator`, `makeNSView`, one
/// `updateNSView`, then `sizeThatFits`. After that `updateNSView` runs only when the value changed (an `Equatable`
/// representable skips it while it equals the last one; a value that is not `Equatable` counts as changed, divergence 1135) or
/// the environment fields `colorScheme`, `isEnabled`, `layoutDirection`, `locale`, `dynamicTypeSize`, `displayScale` or
/// `controlSize` changed — never for a window resize or a sibling's state. `dismantleNSView` runs with the view still in its
/// window, when the element is no longer built (an `if` removes it, a `.id` changes, a lazy row leaves the viewport) and when
/// the window closes; a changed `.id` makes the new view before it dismantles the old one.
///
/// **Sizing** (`NV-C`, probe R2): a non-`nil` `sizeThatFits` answer is the size; otherwise per axis a view with no
/// intrinsic size (`NSView.noIntrinsicMetric`, a `WKWebView`) takes the proposal and 0 on a `nil` proposal, and one with an
/// intrinsic size stretches to a larger proposal unless its content-hugging priority is above 260 (the default is 250) and shrinks to a
/// smaller one unless its compression-resistance priority is above 740 (the default is 750).
///
/// **Drawing:** in stage 1 of native view hosting (record 488) the platform window does not yet show the view: the element
/// lays out, makes, updates and dismantles as above and its placement is recorded for the test harness; AppKit hosting
/// follows (`NV-E`..`NV-G`). **macOS only:** the protocol does not exist on Linux and Windows (`NV-J`, divergence 1138).
@MainActor @preconcurrency
public protocol NSViewRepresentable: ProposalElement {
    /// The `NSView` subclass this representable hosts.
    associatedtype NSViewType: NSView
    /// Per-identity state shared by the hooks (`Void` by default).
    associatedtype Coordinator = Void
    /// What the hooks receive.
    typealias Context = NSViewRepresentableContext<Self>

    /// Creates the view, once per identity (before any `updateNSView`).
    func makeNSView(context: Context) -> NSViewType
    /// Brings the view up to date with this value and the context.
    func updateNSView(_ nsView: NSViewType, context: Context)
    /// Runs once when the element goes away, with the view still in its window.
    static func dismantleNSView(_ nsView: NSViewType, coordinator: Coordinator)
    /// Creates the coordinator, before `makeNSView`.
    func makeCoordinator() -> Coordinator
    /// SwiftUI's macOS 13 sizing hook: a size for `proposal`, or `nil` to use the view's intrinsic size (`NV-C`). Takes
    /// MetalUI's `ProposedSize` where SwiftUI's takes `ProposedViewSize` (divergence 1139).
    func sizeThatFits(_ proposal: ProposedSize, nsView: NSViewType, context: Context) -> CGSize?
}

extension NSViewRepresentable {
    /// Nothing to dismantle.
    public static func dismantleNSView(_ nsView: NSViewType, coordinator: Coordinator) {}
    /// The intrinsic-size rules.
    public func sizeThatFits(_ proposal: ProposedSize, nsView: NSViewType, context: Context) -> CGSize? { nil }
}

extension NSViewRepresentable where Coordinator == Void {
    /// A representable with no coordinator has none.
    public func makeCoordinator() -> Coordinator { () }
}

/// SwiftUI's `NSViewRepresentableContext` (`NV-A`): what the hooks of a representable receive.
@MainActor
public struct NSViewRepresentableContext<Representable: NSViewRepresentable> {
    /// The coordinator `makeCoordinator()` made for this identity.
    public let coordinator: Representable.Coordinator
    /// The environment at the element.
    public internal(set) var environment: EnvironmentValues
    /// The transaction in force when the hook runs: its `animation` is set in an update made inside `withAnimation`.
    public internal(set) var transaction: Transaction
}

extension NSViewRepresentable {
    /// The core's hooks over this representable (`NativeViewCore`).
    fileprivate var nativeViewDriver: NativeViewDriver {
        let element = self
        func context(_ coordinator: Any, _ environment: EnvironmentValues,
                     _ transaction: Transaction) -> NSViewRepresentableContext<Self> {
            NSViewRepresentableContext(coordinator: nativeViewCast(coordinator, as: Coordinator.self), environment: environment, transaction: transaction)
        }
        return NativeViewDriver(
            value: element,
            makeCoordinator: { element.makeCoordinator() },
            make: { coordinator, environment, transaction in
                element.makeNSView(context: context(coordinator, environment, transaction))
            },
            update: { view, coordinator, environment, transaction in
                let view = nativeViewCast(view, as: NSViewType.self)
                element.updateNSView(view, context: context(coordinator, environment, transaction))
                return nsViewHasKeyView(view)
            },
            dismantle: { view, coordinator in
                Self.dismantleNSView(nativeViewCast(view, as: NSViewType.self), coordinator: nativeViewCast(coordinator, as: Coordinator.self))
            },
            sizeThatFits: { proposal, view, coordinator, environment, transaction in
                element.sizeThatFits(proposal, nsView: nativeViewCast(view, as: NSViewType.self), context: context(coordinator, environment, transaction))
                    .map { SizeD(width: Double($0.width), height: Double($0.height)) }
            },
            intrinsics: { view in
                let view = nativeViewCast(view, as: NSViewType.self)
                let size = view.intrinsicContentSize
                func axis(_ value: CGFloat) -> Double? { value == NSView.noIntrinsicMetric ? nil : Double(value) }
                return NativeViewIntrinsics(
                    width: axis(size.width), height: axis(size.height),
                    huggingHorizontal: view.contentHuggingPriority(for: .horizontal).rawValue,
                    huggingVertical: view.contentHuggingPriority(for: .vertical).rawValue,
                    compressionHorizontal: view.contentCompressionResistancePriority(for: .horizontal).rawValue,
                    compressionVertical: view.contentCompressionResistancePriority(for: .vertical).rawValue)
            },
            isUpToDate: { previous in nativeViewValuesAreEqual(previous, element) })
    }

    /// The element's layout: makes or finds the view, updates it when needed and answers its leaf (`NV-B`, `NV-C`).
    public mutating func requestProposalLayout(_ id: GlobalElementID,
                                               pass: inout LayoutPass) -> (ProposalNodeID, Int) {
        NativeViewCore.requestLayout(nativeViewDriver, id, pass: &pass)
    }

    /// Registers the opaque native hitbox, so MetalUI's hitbox order decides who gets a click (`NV-G`).
    public mutating func prepaint(_ id: GlobalElementID, bounds: Bounds<Pixels>,
                                  layout: inout Int, pass: inout PrepaintPass) {
        NativeViewCore.prepaint(id, occurrence: layout, bounds: bounds, pass: &pass)
    }

    /// Notes the view's placement; no primitive is emitted (`NV-F`).
    public mutating func paint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout Int,
                               prepaint: inout Void, pass: inout PaintPass) {
        NativeViewCore.paint(id, occurrence: layout, bounds: bounds, pass: &pass)
    }
}

/// Whether `view` or a descendant can become a key view (`NV-H`): what makes a hosted element a Tab stop. `canBecomeKeyView` is
/// false for a view with a hidden ancestor, so while the view is not in a shown wrapper `acceptsFirstResponder` stands in for
/// it. Asked on make and on each update only.
@MainActor
func nsViewHasKeyView(_ view: NSView) -> Bool {
    if view.canBecomeKeyView || (view.isHiddenOrHasHiddenAncestor && view.acceptsFirstResponder) { return true }
    return view.subviews.contains { nsViewHasKeyView($0) }
}
#endif

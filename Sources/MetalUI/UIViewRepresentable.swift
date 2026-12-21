#if canImport(MetalUIUIKit) && canImport(UIKit)
import MetalUICore
import MetalUILayout
import MetalUIPlatform
import UIKit

/// SwiftUI's `UIViewRepresentable` (ruling `UR-A`, record 524): a `UIView` placed by MetalUI layout and kept per
/// identity, the iOS twin of `NSViewRepresentable`.
///
/// ```swift
/// struct Web: UIViewRepresentable {
///     func makeUIView(context: Context) -> WKWebView { WKWebView() }
///     func updateUIView(_ view: WKWebView, context: Context) {}
/// }
/// ```
///
/// **Lifecycle** (probe `swiftui-ios-uiviewrepresentable.swift`, arms `IR0` and `IR1`): `makeCoordinator`, `makeUIView`, one
/// `updateUIView`, then `sizeThatFits`. After that `updateUIView` runs only when the value changed (an `Equatable`
/// representable skips it while it equals the last one; a value that is not `Equatable` counts as changed) or the
/// environment fields `colorScheme`, `isEnabled`, `layoutDirection`, `locale`, `dynamicTypeSize`, `displayScale` or
/// `controlSize` changed. `dismantleUIView` runs when the element is no longer built (an `if` removes it, a `.id` changes, a
/// lazy row leaves the viewport) and when the window closes; a changed `.id` makes the new view before it dismantles the old
/// one. The rules are `NSViewRepresentable`'s (`NV-B`), measured to hold on iOS (`UR-B`).
///
/// **Sizing** (`NV-C`, `UR-C`): a non-`nil` `sizeThatFits` answer is the size; otherwise per axis a view with no intrinsic
/// size (`UIView.noIntrinsicMetric`) takes the proposal and 0 on a `nil` proposal, and one with an intrinsic size stretches to
/// a larger proposal unless its content-hugging priority is above 260 (the default is 250) and shrinks to a smaller one unless
/// its compression-resistance priority is above 740 (the default is 750).
///
/// **Where it exists:** on iOS and iPadOS only, as SwiftUI's is; the protocol does not exist on macOS, Linux or Windows. A
/// window whose platform does not host views draws nothing for the element, which still makes, updates, measures and
/// dismantles as above (`NV-J`).
@MainActor @preconcurrency
public protocol UIViewRepresentable: ProposalElement {
    /// The `UIView` subclass this representable hosts.
    associatedtype UIViewType: UIView
    /// Per-identity state shared by the hooks (`Void` by default).
    associatedtype Coordinator = Void
    /// What the hooks receive.
    typealias Context = UIViewRepresentableContext<Self>

    /// Creates the view, once per identity (before any `updateUIView`).
    func makeUIView(context: Context) -> UIViewType
    /// Brings the view up to date with this value and the context.
    func updateUIView(_ uiView: UIViewType, context: Context)
    /// Runs once when the element goes away, with the view still in its window.
    static func dismantleUIView(_ uiView: UIViewType, coordinator: Coordinator)
    /// Creates the coordinator, before `makeUIView`.
    func makeCoordinator() -> Coordinator
    /// SwiftUI's iOS 16 sizing hook: a size for `proposal`, or `nil` to use the view's intrinsic size (`NV-C`). Takes
    /// MetalUI's `ProposedSize` where SwiftUI's takes `ProposedViewSize` (divergence 1139).
    func sizeThatFits(_ proposal: ProposedSize, uiView: UIViewType, context: Context) -> CGSize?
}

extension UIViewRepresentable {
    /// Nothing to dismantle.
    public static func dismantleUIView(_ uiView: UIViewType, coordinator: Coordinator) {}
    /// The intrinsic-size rules.
    public func sizeThatFits(_ proposal: ProposedSize, uiView: UIViewType, context: Context) -> CGSize? { nil }
}

extension UIViewRepresentable where Coordinator == Void {
    /// A representable with no coordinator has none.
    public func makeCoordinator() -> Coordinator { () }
}

/// SwiftUI's `UIViewRepresentableContext` (`UR-A`): what the hooks of a representable receive.
@MainActor
public struct UIViewRepresentableContext<Representable: UIViewRepresentable> {
    /// The coordinator `makeCoordinator()` made for this identity.
    public let coordinator: Representable.Coordinator
    /// The environment at the element.
    public internal(set) var environment: EnvironmentValues
    /// The transaction in force when the hook runs: its `animation` is set in an update made inside `withAnimation`.
    public internal(set) var transaction: Transaction

    /// Runs `changes` as one animation when the transaction in force carries one, and at once when it does not.
    ///
    /// With `transaction.animation == nil` it calls `changes()` and then `completion` before returning, as SwiftUI's
    /// documentation says. Otherwise it runs `changes` inside `UIView.animate` with the animation's duration and the nearest
    /// UIKit curve (`linear` and the three eases map to their UIKit options, a spring to a spring with its damping ratio, any
    /// other curve to ease-in-out) and calls `completion` from UIKit's completion handler. The curve is the nearest UIKit
    /// one, not the animation's own (divergence 1209, probe arm `IR7b`: SwiftUI puts no `CAAnimation` on the view).
    public func animate(changes: () -> Void, completion: (() -> Void)? = nil) {
        guard let animation = transaction.animation else {
            changes()
            completion?()
            return
        }
        let mapped = UIViewAnimationMapping.uiKitAnimation(for: animation)
        // `UIView.animate` runs its animations block before returning, and its completion handler later on the main actor.
        // The parameters are not `Sendable`, so they are carried through nonisolated(unsafe) bindings.
        nonisolated(unsafe) let changes = changes
        nonisolated(unsafe) let completion = completion
        let done: @Sendable (Bool) -> Void = { _ in MainActor.assumeIsolated { completion?() } }
        switch mapped.curve {
        case let .spring(damping):
            UIView.animate(withDuration: mapped.duration, delay: 0, usingSpringWithDamping: damping,
                           initialSpringVelocity: 0, options: [], animations: { changes() }, completion: done)
        case .linear, .easeIn, .easeOut, .easeInOut:
            UIView.animate(withDuration: mapped.duration, delay: 0, options: [mapped.curve.option],
                           animations: { changes() }, completion: done)
        }
    }
}

/// The UIKit timing `UIViewRepresentableContext.animate` picks for a MetalUI `Animation` (`UR-A`).
enum UIViewAnimationMapping {
    /// One UIKit curve.
    enum Curve: Equatable {
        case linear, easeIn, easeOut, easeInOut
        /// A spring with this damping ratio, in `0...1` (UIKit's springs do not overshoot past critical damping).
        case spring(damping: Double)

        /// The option of the non-spring curves; a spring has none and takes ease-in-out as its base.
        var option: UIView.AnimationOptions {
            switch self {
            case .linear: .curveLinear
            case .easeIn: .curveEaseIn
            case .easeOut: .curveEaseOut
            case .easeInOut, .spring: .curveEaseInOut
            }
        }
    }

    /// The duration in seconds and the nearest UIKit curve of `animation`: `Animation.linear`, `easeIn`, `easeOut` and
    /// `easeInOut` to their UIKit twins, a spring to a spring with damping ratio `min(zeta, 1)` (the ratio `Animation`'s
    /// own spring uses), any other curve to ease-in-out.
    static func uiKitAnimation(for animation: Animation) -> (duration: TimeInterval, curve: Curve) {
        switch animation.kind {
        case let .duration(curve, seconds):
            let mapped: Curve
            switch curve {
            case .linear: mapped = .linear
            case let .bezier(x1, y1, x2, y2):
                switch (x1, y1, x2, y2) {
                case (0.42, 0, 1, 1): mapped = .easeIn
                case (0, 0, 0.58, 1): mapped = .easeOut
                case (0.42, 0, 0.58, 1): mapped = .easeInOut
                default: mapped = .easeInOut
                }
            }
            return (max(seconds, 0), mapped)
        case let .spring(duration, bounce):
            let zeta = Animation.springParameters(duration: duration, bounce: bounce).zeta
            return (animation.nominalDuration, .spring(damping: min(zeta, 1)))
        }
    }
}

extension UIViewRepresentable {
    /// The core's hooks over this representable (`NativeViewCore`).
    fileprivate var nativeViewDriver: NativeViewDriver {
        let element = self
        func context(_ coordinator: Any, _ environment: EnvironmentValues,
                     _ transaction: Transaction) -> UIViewRepresentableContext<Self> {
            UIViewRepresentableContext(coordinator: nativeViewCast(coordinator, as: Coordinator.self), environment: environment, transaction: transaction)
        }
        return NativeViewDriver(
            value: element,
            makeCoordinator: { element.makeCoordinator() },
            make: { coordinator, environment, transaction in
                element.makeUIView(context: context(coordinator, environment, transaction))
            },
            update: { view, coordinator, environment, transaction in
                let view = nativeViewCast(view, as: UIViewType.self)
                element.updateUIView(view, context: context(coordinator, environment, transaction))
                return uiViewHasResponder(view)
            },
            dismantle: { view, coordinator in
                Self.dismantleUIView(nativeViewCast(view, as: UIViewType.self), coordinator: nativeViewCast(coordinator, as: Coordinator.self))
            },
            sizeThatFits: { proposal, view, coordinator, environment, transaction in
                element.sizeThatFits(proposal, uiView: nativeViewCast(view, as: UIViewType.self), context: context(coordinator, environment, transaction))
                    .map { SizeD(width: Double($0.width), height: Double($0.height)) }
            },
            intrinsics: { view in
                let view = nativeViewCast(view, as: UIViewType.self)
                let size = view.intrinsicContentSize
                func axis(_ value: CGFloat) -> Double? { value == UIView.noIntrinsicMetric ? nil : Double(value) }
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

    /// Registers the opaque native hitbox, so MetalUI's hitbox order decides who gets a touch (`NV-G`).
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

/// Whether `view` or a descendant can become first responder (`UR-H`): what makes a hosted element focusable on iOS. Asked on
/// make and on each update only.
@MainActor
func uiViewHasResponder(_ view: UIView) -> Bool {
    view.canBecomeFirstResponder || view.subviews.contains { uiViewHasResponder($0) }
}
#endif

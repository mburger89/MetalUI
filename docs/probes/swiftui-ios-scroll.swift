// SwiftUI probe: the UIScrollView behind a SwiftUI ScrollView on iOS (iOS stage 1, 2026-12-05).
// Evidence for ruling UK-B in docs/superpowers/2026-12-05-ios-backend-decisions.md. Later tasks cite
// arms IOS-S1 (deceleration rate), IOS-S2 (press delay), IOS-S3 (bounce rule), IOS-S4 (insets),
// IOS-S5 (pan touches) and IOS-S6 (long press behind .contextMenu).
//
// HOW TO RUN (iOS Simulator; the harness compiles, wraps in an .app, installs, launches):
//
//   docs/probes/ios/run-probe.sh docs/probes/swiftui-ios-scroll.swift                       # iPhone 18 Pro
//   docs/probes/ios/run-probe.sh docs/probes/swiftui-ios-scroll.swift "iPad Pro 11-inch (M5)"
//
// One app shows each scene as the whole root view, waits 0.8 s, finds the UIScrollView(s) behind it by
// walking the key window's subviews, prints the properties named by each arm, and exits 0 after the
// last. Private properties are read through `read(_:_:)`, which checks that the property or ivar exists
// (a missing KVC key would raise). The S2 `_touchDelayForScrollDetection` read checks the method list;
// the S6 driver reads (`_allDrivers`, `primaryGestureRecognizer`) are unguarded, so an OS that renames
// them traps. Rates print as raw doubles (`UIScrollView.DecelerationRate`
// is per millisecond; `.normal` and `.fast` are printed for comparison). Not readable by program:
// touch slop (UIKit's 10 pt) and the rubber-band coefficient (0.55); UK-B records them as approximations.
//
// FINDINGS (read before resting a ruling on them):
// - IOS-S1. `decelerationRate` of a SwiftUI ScrollView's UIScrollView is 0.998, `.normal` (`.fast` is 0.99).
//   It is a per-millisecond factor: the velocity after t ms is v * 0.998^t (0.135 after one second).
//   iPhone and iPad agree.
// - IOS-S2. `delaysContentTouches` is true and `canCancelContentTouches` true. The delayed-touches recognizer
//   (`UIScrollViewDelayedTouchesBeganGestureRecognizer`, `delaysTouchesBegan` true) keeps its delay in the
//   private `_touchDelay` ivar, nil at rest; the scroll view's private method `_touchDelayForScrollDetection` (read by that underscore name) returns
//   0.15 (seconds), the press delay. Read by KVC on a method that the class declares; UIKit private API,
//   so the value is a measurement of this OS, not a contract.
// - IOS-S3. `bounces` is true in every arm. For the default scroll bounce behaviour (`.automatic`) the axis
//   a ScrollView scrolls has `alwaysBounce` true whether the content fits (3 rows, 3 columns) or overflows:
//   vertical -> alwaysBounceVertical true / Horizontal false; horizontal -> Horizontal true / Vertical false;
//   both axes -> both true. `.scrollBounceBehavior(.basedOnSize)` makes alwaysBounce false on both axes (a
//   fitting scroller then does not bounce, an overflowing one still does via `bounces`), `.always` makes
//   the scrolled axis true. So the rule is: bounce on the scrolled axes always, even when content fits;
//   `.basedOnSize` bounces only when the content overflows.
// - IOS-S4. `contentInsetAdjustmentBehavior` is 0 (.automatic); at the root `adjustedContentInset` equals the
//   window's safe-area insets (iPhone top 62 bottom 34; iPad 32 / 20), `contentInset` is zero,
//   `contentOffset.y` at rest is minus the top inset, and `automaticallyAdjustsScrollIndicatorInsets` is true.
// - IOS-S5. The pan recognizer is a `UIScrollViewPanGestureRecognizer` with `minimumNumberOfTouches` 1 and
//   `maximumNumberOfTouches` unbounded (4294967295); directional lock off, paging off.
// - IOS-S6. NOT READABLE. A `.contextMenu` is a `UIContextMenuInteraction` on the hosting view with a
//   `_UIClickPresentationInteraction` whose drivers are `_UILongPressTimeoutClickInteractionDriver` (two, with
//   allowable movement 10 and 3 pt), `_UIPressClickInteractionDriver` and `_UISecondaryClickClickInteractionDriver`.
//   The touch driver's recogniser is a `_UITouchDurationObservingGestureRecognizer`, not a
//   `UILongPressGestureRecognizer`, so no `minimumPressDuration` exists and the timeout is a private
//   constant in the driver. UK-B uses the `UILongPressGestureRecognizer` default, 0.5 s (printed in the arm),
//   as the approximation. The iPad adds focus-movement recognizers on the window and nothing else.
// - iPad Pro 11-inch (M5): output differs from the iPhone only in sizes and insets (bounds 834 wide, insets 32 / 20)
//   and in the window's extra interactions and focus recognizers (S6); the S1 to S5 lines are identical in value apart from those sizes and insets (diffed, not recorded verbatim).
// - Not readable by program: touch slop (UIKit's 10 pt) and the rubber-band coefficient (0.55); UK-B records
//   them as approximations.
//
// RECORDED 2026-12-05, iOS Simulator 27.2 (iPhone 18 Pro, iPad Pro 11-inch (M5)), Xcode 27 / Apple Swift 6.4,
// compiled by docs/probes/ios/run-probe.sh; the two iPhone runs byte-identical, exit 0 each.
//
// OUTPUT, iPhone 18 Pro, verbatim:
//
//   device=iPhone screen=402.0x874.0 scale=3.0
//   === IOS-S1 decelerationRate
//     rate=0.998 normal=0.998 fast=0.99
//     per-second equivalent of rate^1000 = 0.13506452244668338
//   === IOS-S2 delaysContentTouches and the delayed-touches recognizer
//     scroll view names containing 'delay': ["_hideScrollIndicator:afterDelay:animated:", "_horizontalScrollIndicatorHideDelayTimer", "_scrollViewTouchDelayGesture", "_sendDelayedTouchesIfNecessary", "_setKnobInteractionGestureDelayed:", "_touchDelayForScrollDetection", "_touchDelayGestureRecognizer", "_touchesDelayedGestureRecognizer", "_trackpadScrollInterruptionDelayedAction", "_verticalScrollIndicatorHideDelayTimer", "delayed:", "delaysContentTouches", "setDelaysContentTouches:", "touchDelayForScrollDetection"]
//     _touchDelayForScrollDetection = 0.15
//     delaysContentTouches=true canCancelContentTouches=true
//     recognizer UIScrollViewDelayedTouchesBeganGestureRecognizer enabled=true delaysTouchesBegan=true delaysTouchesEnded=true cancelsTouchesInView=true
//       own ivars=["_touchDelay", "_startSceneReferenceLocation", "_client"]
//       _touchDelay = nil
//       delay = <no delay>
//       minimumPressDuration = <no minimumPressDuration>
//       allowableMovement = <no allowableMovement>
//     recognizer UIScrollViewPanGestureRecognizer enabled=true delaysTouchesBegan=false delaysTouchesEnded=false cancelsTouchesInView=true
//     recognizer UIScrollViewKnobLongPressGestureRecognizer enabled=true delaysTouchesBegan=false delaysTouchesEnded=true cancelsTouchesInView=true
//     recognizer UIScrollViewKnobLongPressGestureRecognizer enabled=true delaysTouchesBegan=false delaysTouchesEnded=true cancelsTouchesInView=true
//     recognizer UIHoverGestureRecognizer enabled=true delaysTouchesBegan=false delaysTouchesEnded=true cancelsTouchesInView=true
//     recognizer _UIDragAutoScrollGestureRecognizer enabled=true delaysTouchesBegan=false delaysTouchesEnded=false cancelsTouchesInView=false
//     recognizer _UIPressGestureRecognizer enabled=true delaysTouchesBegan=false delaysTouchesEnded=true cancelsTouchesInView=true
//   === IOS-S3a bounces: fitting content (3 rows), default behaviour
//     scroll class=HostingScrollView content=402x132 bounds=402x874
//       bounces=true alwaysBounceVertical=true alwaysBounceHorizontal=false
//   === IOS-S3b bounces: overflowing content (40 rows), default behaviour
//     scroll class=HostingScrollView content=402x1760 bounds=402x874
//       bounces=true alwaysBounceVertical=true alwaysBounceHorizontal=false
//   === IOS-S3c horizontal ScrollView, fitting (3 cols)
//     scroll class=HostingScrollView content=180x44 bounds=402x44
//       bounces=true alwaysBounceVertical=false alwaysBounceHorizontal=true
//   === IOS-S3d horizontal ScrollView, overflowing (20 cols)
//     scroll class=HostingScrollView content=1200x44 bounds=402x44
//       bounces=true alwaysBounceVertical=false alwaysBounceHorizontal=true
//   === IOS-S3e both axes, overflowing in both
//     scroll class=HostingScrollView content=1200x1760 bounds=402x874
//       bounces=true alwaysBounceVertical=true alwaysBounceHorizontal=true
//   === IOS-S3f .scrollBounceBehavior(.basedOnSize), fitting
//     scroll class=HostingScrollView content=402x132 bounds=402x874
//       bounces=true alwaysBounceVertical=false alwaysBounceHorizontal=false
//   === IOS-S3g .scrollBounceBehavior(.always), fitting
//     scroll class=HostingScrollView content=402x132 bounds=402x874
//       bounces=true alwaysBounceVertical=true alwaysBounceHorizontal=false
//   === IOS-S3h .scrollBounceBehavior(.basedOnSize), overflowing
//     scroll class=HostingScrollView content=402x1760 bounds=402x874
//       bounces=true alwaysBounceVertical=false alwaysBounceHorizontal=false
//   === IOS-S4 contentInsetAdjustmentBehavior and adjustedContentInset at the root
//     window.safeAreaInsets top=62.00 left=0.00 bottom=34.00 right=0.00
//     HostingScrollView contentInsetAdjustmentBehavior=0 (0 automatic, 1 scrollableAxes, 2 never, 3 always)
//       contentInset top=0.00 left=0.00 bottom=0.00 right=0.00 adjustedContentInset top=62.00 left=0.00 bottom=34.00 right=0.00 contentOffset=0.0,-62.0
//       automaticallyAdjustsScrollIndicatorInsets=true verticalScrollIndicatorInsets top=0.00 left=0.00 bottom=0.00 right=0.00
//   === IOS-S5 pan recognizer touches
//     pan UIScrollViewPanGestureRecognizer minimumNumberOfTouches=1 maximumNumberOfTouches=4294967295
//     isDirectionalLockEnabled=false isPagingEnabled=false keyboardDismissMode=0
//     pinch=nil
//   === IOS-S6 long-press behind .contextMenu
//     view UIWindow interactions=["_UIScrollPocketCollectorInteraction", "_UIScrollPocketInteraction"]
//     view _UIHostingView<ModifiedContent<LazyView<Host>, RootModifier>> interactions=["UIContextMenuInteraction", "_UIClickPresentationInteraction", "_UIClickPresentationFeedbackGenerator"]
//       recognizer _UISimplePressGestureRecognizer
//         own ivars=["_delayedAction", "_activeTrigger", "_triggers"]
//       recognizer _UISecondaryClickDriverGestureRecognizer
//         own ivars=[]
//       recognizer _UISecondaryClickDriverGestureRecognizer
//         own ivars=[]
//       _UIClickPresentationInteraction own ivars=["_currentState", "_delegateImplements", "_statsPresentation", "_activatedFeedbackGeneratorForClick", "_shouldAllowFeedback", "_allowSimultaneousRecognition", "_unableToClick", "_gestureRecognizerForBeginningDragRelationships", "_activeEffectKey", "_delegate", "_view", "_latentAssociatedDragInteraction", "_activeDriver", "_allDrivers", "_exclusionRelationshipGestureRecognizer", "_failureRelationshipGestureRecognizer", "_presentationAssistant", "_pendingPresentation", "_feedbackGenerator", "_associatedDragInteraction", "_debugIdentifier", "_presentationTypeDebugString", "_fallbackDriverStyle", "_overrideDrivers", "_initialLocation"]
//       driver _UILongPressTimeoutClickInteractionDriver own ivars=[] props=[]
//         primaryGestureRecognizer _UITouchDurationObservingGestureRecognizer name=com.apple.UIKit.longPressClickDriverPrimary
//         methods=["clicksUpAutomaticallyAfterTimeout"]
//         allowableMovement = 10
//       driver _UILongPressTimeoutClickInteractionDriver own ivars=[] props=[]
//         primaryGestureRecognizer _UITouchDurationObservingGestureRecognizer name=com.apple.UIKit.longPressClickDriverPrimary
//         methods=["clicksUpAutomaticallyAfterTimeout"]
//         allowableMovement = 3
//       driver _UIPressClickInteractionDriver own ivars=["_cancelsTouchesInView", "_delegate", "_view", "_allowableMovement", "_triggers", "_pressGR"] props=["pressGR", "triggers", "hash", "superclass", "description", "debugDescription", "delegate", "view", "allowableMovement", "cancelsTouchesInView", "primaryGestureRecognizer", "touchDuration", "hasExceededAllowableMovement", "isCurrentlyAcceleratedByForce", "clicksUpAutomaticallyAfterTimeout", "maximumEffectProgress", "inputPrecision", "driverStyle", "allowsFeedback", "behavior"]
//         primaryGestureRecognizer _UISimplePressGestureRecognizer name=com.apple.UIKit.keyPressClickDriverPrimary
//         allowableMovement = 10
//       driver _UISecondaryClickClickInteractionDriver own ivars=["_currentState", "_cancelsTouchesInView", "_clicksUpAutomaticallyAfterTimeout", "_delegate", "_view", "_allowableMovement", "behavior", "_gestureRecognizer"] props=["gestureRecognizer", "behavior", "hash", "superclass", "description", "debugDescription", "delegate", "view", "allowableMovement", "cancelsTouchesInView", "primaryGestureRecognizer", "touchDuration", "hasExceededAllowableMovement", "isCurrentlyAcceleratedByForce", "clicksUpAutomaticallyAfterTimeout", "maximumEffectProgress", "inputPrecision", "driverStyle", "allowsFeedback"]
//         primaryGestureRecognizer _UISecondaryClickDriverGestureRecognizer name=nil
//         allowableMovement = 10
//       driver _UISecondaryClickClickInteractionDriver own ivars=["_currentState", "_cancelsTouchesInView", "_clicksUpAutomaticallyAfterTimeout", "_delegate", "_view", "_allowableMovement", "behavior", "_gestureRecognizer"] props=["gestureRecognizer", "behavior", "hash", "superclass", "description", "debugDescription", "delegate", "view", "allowableMovement", "cancelsTouchesInView", "primaryGestureRecognizer", "touchDuration", "hasExceededAllowableMovement", "isCurrentlyAcceleratedByForce", "clicksUpAutomaticallyAfterTimeout", "maximumEffectProgress", "inputPrecision", "driverStyle", "allowsFeedback"]
//         primaryGestureRecognizer _UISecondaryClickDriverGestureRecognizer name=nil
//         allowableMovement = 3
//       UIContextMenuInteraction own ivars=["_delegateImplements", "__requiresTouchAuthentication", "__useSenderAsResponderSender", "__ignorePreviewForDismissingDelegate", "_view", "_presentationInteraction", "_delegate", "_pendingConfiguration", "_configurationsByIdentifier", "_presentationsByIdentifier", "_outgoingPresentation", "_pendingCommitAnimator", "__proxySender", "__selectedMenuLeaf", "_pendingMenuSourceLocation"]
//     views with an interaction or a press-like recognizer: 2
//     UILongPressGestureRecognizer() default minimumPressDuration=0.5 allowableMovement=10.0
//

import SwiftUI
import UIKit
import ObjectiveC

func ins(_ i: UIEdgeInsets) -> String {
    String(format: "top=%.2f left=%.2f bottom=%.2f right=%.2f", i.top, i.left, i.bottom, i.right)
}

@MainActor func theWindow() -> UIWindow? {
    (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.windows.first
}

@MainActor func scrollViews(in v: UIView) -> [UIScrollView] {
    var out: [UIScrollView] = []
    if let s = v as? UIScrollView { out.append(s) }
    for c in v.subviews { out += scrollViews(in: c) }
    return out
}

@MainActor func allViews(in v: UIView) -> [UIView] {
    [v] + v.subviews.flatMap { allViews(in: $0) }
}

func methods(_ cls: AnyClass) -> [String] {
    var n: UInt32 = 0
    guard let l = class_copyMethodList(cls, &n) else { return [] }
    defer { free(l) }
    return (0..<Int(n)).map { NSStringFromSelector(method_getName(l[$0])) }
}

func names(_ cls: AnyClass, ivars: Bool, ownOnly: Bool = false) -> [String] {
    var n: UInt32 = 0
    var out: [String] = []
    var c: AnyClass? = cls
    while let k = c {
        defer { if ownOnly { c = nil } }
        if ivars, let l = class_copyIvarList(k, &n) {
            for i in 0..<Int(n) { out.append(String(cString: ivar_getName(l[i])!)) }
            free(l)
        } else if !ivars, let l = class_copyPropertyList(k, &n) {
            for i in 0..<Int(n) { out.append(String(cString: property_getName(l[i]))) }
            free(l)
        }
        if !ownOnly { c = class_getSuperclass(k) }
    }
    return out
}

/// Reads `key` by KVC only when the class declares it as a property or an ivar.
func read(_ o: NSObject, _ key: String) -> String {
    let cls: AnyClass = type(of: o)
    guard names(cls, ivars: false).contains(key) || names(cls, ivars: true).contains(key)
            || names(cls, ivars: true).contains("_" + key) else { return "<no \(key)>" }
    return "\(o.value(forKey: key) ?? "nil" as Any)"
}

@MainActor func dumpScroll(_ s: UIScrollView, flags: Bool = true) {
    print("  scroll class=\(type(of: s)) content=\(Int(s.contentSize.width))x\(Int(s.contentSize.height)) bounds=\(Int(s.bounds.width))x\(Int(s.bounds.height))")
    print("    bounces=\(s.bounces) alwaysBounceVertical=\(s.alwaysBounceVertical) alwaysBounceHorizontal=\(s.alwaysBounceHorizontal)")
}

struct Rows: View {
    let n: Int
    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<n, id: \.self) { i in Text("Row \(i)").frame(maxWidth: .infinity).frame(height: 44) }
        }
    }
}
struct Cols: View {
    let n: Int
    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<n, id: \.self) { i in Text("C\(i)").frame(width: 60, height: 44) }
        }
    }
}

struct Arm {
    let id: String
    let title: String
    let view: AnyView
    let dump: @MainActor ([UIScrollView], UIWindow) -> Void
}

@MainActor func arms() -> [Arm] {
    func first(_ ss: [UIScrollView]) -> UIScrollView? { ss.first }
    return [
        Arm(id: "IOS-S1", title: "decelerationRate", view: AnyView(ScrollView { Rows(n: 40) })) { ss, _ in
            guard let s = first(ss) else { print("  none"); return }
            print("  rate=\(s.decelerationRate.rawValue) normal=\(UIScrollView.DecelerationRate.normal.rawValue) fast=\(UIScrollView.DecelerationRate.fast.rawValue)")
            print("  per-second equivalent of rate^1000 = \(pow(s.decelerationRate.rawValue, 1000))")
        },
        Arm(id: "IOS-S2", title: "delaysContentTouches and the delayed-touches recognizer",
            view: AnyView(ScrollView { Rows(n: 40) })) { ss, _ in
            guard let s = first(ss) else { print("  none"); return }
            let cands = (names(type(of: s), ivars: false) + names(type(of: s), ivars: true) + methods(UIScrollView.self)).filter { $0.lowercased().contains("delay") }
            print("  scroll view names containing 'delay': \(Set(cands).sorted())")
            for k in ["touchDelayForScrollDetection", "_touchDelayForScrollDetection"] where methods(UIScrollView.self).contains(k) {
                print("  \(k) = \(s.value(forKey: k) ?? "nil" as Any)")
            }
            print("  delaysContentTouches=\(s.delaysContentTouches) canCancelContentTouches=\(s.canCancelContentTouches)")
            for g in s.gestureRecognizers ?? [] {
                let n = "\(type(of: g))"
                print("  recognizer \(n) enabled=\(g.isEnabled) delaysTouchesBegan=\(g.delaysTouchesBegan) delaysTouchesEnded=\(g.delaysTouchesEnded) cancelsTouchesInView=\(g.cancelsTouchesInView)")
                if n.contains("DelayedTouches") {
                    print("    own ivars=\(names(type(of: g), ivars: true, ownOnly: true))")
                    for k in ["_touchDelay", "delay", "minimumPressDuration", "allowableMovement"] {
                        print("    \(k) = \(read(g, k))")
                    }
                }
            }
        },
        Arm(id: "IOS-S3a", title: "bounces: fitting content (3 rows), default behaviour",
            view: AnyView(ScrollView { Rows(n: 3) })) { ss, _ in ss.forEach { dumpScroll($0) } },
        Arm(id: "IOS-S3b", title: "bounces: overflowing content (40 rows), default behaviour",
            view: AnyView(ScrollView { Rows(n: 40) })) { ss, _ in ss.forEach { dumpScroll($0) } },
        Arm(id: "IOS-S3c", title: "horizontal ScrollView, fitting (3 cols)",
            view: AnyView(ScrollView(.horizontal) { Cols(n: 3) })) { ss, _ in ss.forEach { dumpScroll($0) } },
        Arm(id: "IOS-S3d", title: "horizontal ScrollView, overflowing (20 cols)",
            view: AnyView(ScrollView(.horizontal) { Cols(n: 20) })) { ss, _ in ss.forEach { dumpScroll($0) } },
        Arm(id: "IOS-S3e", title: "both axes, overflowing in both",
            view: AnyView(ScrollView([.horizontal, .vertical]) {
                VStack(spacing: 0) { ForEach(0..<40, id: \.self) { _ in Cols(n: 20) } } })) { ss, _ in
            ss.forEach { dumpScroll($0) } },
        Arm(id: "IOS-S3f", title: ".scrollBounceBehavior(.basedOnSize), fitting",
            view: AnyView(ScrollView { Rows(n: 3) }.scrollBounceBehavior(.basedOnSize))) { ss, _ in
            ss.forEach { dumpScroll($0) } },
        Arm(id: "IOS-S3g", title: ".scrollBounceBehavior(.always), fitting",
            view: AnyView(ScrollView { Rows(n: 3) }.scrollBounceBehavior(.always))) { ss, _ in
            ss.forEach { dumpScroll($0) } },
        Arm(id: "IOS-S3h", title: ".scrollBounceBehavior(.basedOnSize), overflowing",
            view: AnyView(ScrollView { Rows(n: 40) }.scrollBounceBehavior(.basedOnSize))) { ss, _ in
            ss.forEach { dumpScroll($0) } },
        Arm(id: "IOS-S4", title: "contentInsetAdjustmentBehavior and adjustedContentInset at the root",
            view: AnyView(ScrollView { Rows(n: 40) })) { ss, w in
            print("  window.safeAreaInsets \(ins(w.safeAreaInsets))")
            for s in ss {
                print("  \(type(of: s)) contentInsetAdjustmentBehavior=\(s.contentInsetAdjustmentBehavior.rawValue) (0 automatic, 1 scrollableAxes, 2 never, 3 always)")
                print("    contentInset \(ins(s.contentInset)) adjustedContentInset \(ins(s.adjustedContentInset)) contentOffset=\(s.contentOffset.x),\(s.contentOffset.y)")
                print("    automaticallyAdjustsScrollIndicatorInsets=\(s.automaticallyAdjustsScrollIndicatorInsets) verticalScrollIndicatorInsets \(ins(s.verticalScrollIndicatorInsets))")
            }
        },
        Arm(id: "IOS-S5", title: "pan recognizer touches", view: AnyView(ScrollView { Rows(n: 40) })) { ss, _ in
            guard let s = first(ss) else { print("  none"); return }
            let p = s.panGestureRecognizer
            print("  pan \(type(of: p)) minimumNumberOfTouches=\(p.minimumNumberOfTouches) maximumNumberOfTouches=\(p.maximumNumberOfTouches)")
            print("  isDirectionalLockEnabled=\(s.isDirectionalLockEnabled) isPagingEnabled=\(s.isPagingEnabled) keyboardDismissMode=\(s.keyboardDismissMode.rawValue)")
            print("  pinch=\(s.pinchGestureRecognizer.map { "\($0)" } == nil ? "nil" : "present")")
        },
        Arm(id: "IOS-S6", title: "long-press behind .contextMenu",
            view: AnyView(VStack {
                Text("Hold me").padding(40).contextMenu { Button("One") {}; Button("Two") {} }
                Text("Plain").padding(40)
            })) { _, w in
            var seen = 0
            for v in allViews(in: w) {
                let hasInteraction = !v.interactions.isEmpty
                let recs = (v.gestureRecognizers ?? []).filter { $0 is UILongPressGestureRecognizer || "\(type(of: $0))".contains("Press") || "\(type(of: $0))".contains("Click") }
                if !hasInteraction && recs.isEmpty { continue }
                seen += 1
                print("  view \(type(of: v)) interactions=\(v.interactions.map { "\(type(of: $0))" })")
                for g in recs {
                    var line = "    recognizer \(type(of: g))"
                    if let l = g as? UILongPressGestureRecognizer {
                        line += " minimumPressDuration=\(l.minimumPressDuration) allowableMovement=\(l.allowableMovement) numberOfTapsRequired=\(l.numberOfTapsRequired)"
                    }
                    print(line)
                    print("      own ivars=\(names(type(of: g), ivars: true, ownOnly: true))")
                }
                for i in v.interactions where "\(type(of: i))" == "_UIClickPresentationInteraction" {
                    print("    \(type(of: i)) own ivars=\(names(type(of: i), ivars: true, ownOnly: true))")
                    if let o = i as? NSObject, let ds = o.value(forKey: "_allDrivers") as? [NSObject] {
                        for d in ds {
                            print("    driver \(type(of: d)) own ivars=\(names(type(of: d), ivars: true, ownOnly: true)) props=\(names(type(of: d), ivars: false, ownOnly: true))")
                            if let g = d.value(forKey: "primaryGestureRecognizer") as? UIGestureRecognizer {
                                var l = "      primaryGestureRecognizer \(type(of: g)) name=\(g.name ?? "nil")"
                                if let lp = g as? UILongPressGestureRecognizer {
                                    l += " minimumPressDuration=\(lp.minimumPressDuration) allowableMovement=\(lp.allowableMovement)"
                                }
                                print(l)
                            }
                            if "\(type(of: d))".contains("LongPressTimeout") {
                                print("      methods=\(methods(type(of: d)).sorted())")
                            }
                            for k in ["minimumPressDuration", "_minimumPressDuration", "delay", "_delay", "duration", "_duration", "allowableMovement"] {
                                let r = read(d, k)
                                if !r.hasPrefix("<no") { print("      \(k) = \(r)") }
                            }
                        }
                    }
                }
                for i in v.interactions where i is UIContextMenuInteraction {
                    print("    UIContextMenuInteraction own ivars=\(names(type(of: i), ivars: true, ownOnly: true))")
                }
            }
            print("  views with an interaction or a press-like recognizer: \(seen)")
            print("  UILongPressGestureRecognizer() default minimumPressDuration=\(UILongPressGestureRecognizer().minimumPressDuration) allowableMovement=\(UILongPressGestureRecognizer().allowableMovement)")
        },
    ]
}

@MainActor func report(_ arm: Arm) {
    print("=== \(arm.id) \(arm.title)")
    guard let w = theWindow() else { print("  no window"); return }
    arm.dump(scrollViews(in: w), w)
}

@main
struct ScrollProbe: App {
    var body: some Scene { WindowGroup { Host() } }
}

struct Host: View {
    @State private var index = -1
    private let list = arms()
    var body: some View {
        Group {
            if index >= 0 && index < list.count { list[index].view.id(index) } else { Color.white }
        }
        .task(id: index) {
            try? await Task.sleep(nanoseconds: 800_000_000)
            if index < 0 {
                print("device=\(UIDevice.current.model) screen=\(UIScreen.main.bounds.width)x\(UIScreen.main.bounds.height) scale=\(UIScreen.main.scale)")
                index = 0
                return
            }
            report(list[index])
            if index + 1 < list.count { index += 1 } else { fflush(stdout); exit(0) }
        }
    }
}

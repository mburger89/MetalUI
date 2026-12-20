// SwiftUI probe: UIViewRepresentable on iOS and iPadOS (iOS stage 5, Task L0, 2026-12-20). Evidence for the rulings UR-A..UR-G and the divergences 1135-1137, 1141-1144, 1209, 1210 and 1212 of docs/superpowers/specs/2026-12-20-ios-stage5-native-views.md (section 12, arms IR0..IR7, IR9, IR13; the real-touch arms are docs/probes/ios/ui/p13, p14, p15).
//
// HOW TO RUN (iOS Simulator; the harness compiles, wraps in an .app, installs, launches; give a device name, or the name of a simulator you made):
//
//   PROBE_ORIENTATIONS=all docs/probes/ios/run-probe.sh docs/probes/swiftui-ios-uiviewrepresentable.swift "iPhone 17e"
//   PROBE_ORIENTATIONS=all docs/probes/ios/run-probe.sh docs/probes/swiftui-ios-uiviewrepresentable.swift "iPad (A16)"
//
// PROBE_ORIENTATIONS=all lets the app rotate (arm IR13); the other arms run in portrait. One app shows the arms in turn as the whole root view, waits 0.8 s, prints one block, and exits 0 at the end. Light appearance, no keyboard. Lines are prefixed with the arm or with the representable's tag; a line after "=== IRn" can belong to the previous arm's dismantling.
//
// FINDINGS (arms IR0..IR13 of spec section 12; "FLAG" marks a finding that differs from the spec's default). The output is identical in two runs on each device.
// - IR0 (UR-B). Order: makeCoordinator, makeUIView (no superview, no window), the view is moved into UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<..>> (didMoveToSuperview), ONE updateUIView (superview, no window), sizeThatFits (390 x inf, then 390 x the remaining height; a fixed frame proposes its own size), then didMoveToWindow. A bare UIView (hugging 250) takes the whole proposal. Same as Q1 and macOS NV-B.
// - IR1 (UR-B, 1135). FLAG, differs from the spec's reading of Q1: SwiftUI compares the representable's stored fields whether or not it is Equatable. A plain-old-data, String, Equatable or non-Equatable (CGSize, enum) value updates the view exactly once when one of its own fields changes and never on a parent re-render, a sibling's state or a resize. A class-reference field holding the same instance is skipped; a new instance each build (Q1's UIColor) updates the view on EVERY evaluation of the parent, also after an unrelated environment change. A closure field is ignored (a new closure each build changes nothing). A declared @Environment(\.colorScheme) updates on that value's change only; dynamic type, which nothing reads, updates nothing. A resize or a dynamic type change re-asks sizeThatFits (3 and 1 calls) without updating.
// - IR2 (UR-C). FLAG, thresholds: a view with content hugging below 750 (tested 1, 249, 250, 251, 260, 265, 300, 500, 749) fills the proposal (300 x 60) whatever its intrinsic size (100 x 40, none, or a label's 158 x 20); at 750, 751 and 1000 it keeps its intrinsic size (UISwitch 63 x 28 and UIActivityIndicatorView 20 x 20 are 750 by default). Under a 50 x 20 proposal compression resistance 750, 751 and 1000 keeps the intrinsic 100 x 40, 745, 740 and 250 shrinks to the proposal. .fixedSize() gives the intrinsic size (100 x 40, a label 158.67 x 20.33, a button 46 x 30), 0 x 0 for a view with no intrinsic size and 0 x 34 for a UISlider. UILabel, UIButton, UITextField, UITextView, UIScrollView and UIImageView fill 300 x 60; UISlider fills 300 wide at its 34 height. The 59.67 and 60.33 heights on the phone are one-pixel rounding of the centring (the iPad shows none).
// - IR3 (UR-B, 1136). A branch replaced by `if`/`else` and a changed .id: the new view is made and updated, THEN the old one is dismantled with its superview and window, then it leaves the window (NV-B). A view removed with nothing replacing it is dismantled with its window. A second window hidden and dropped (IR3d): didMoveToWindow false first, then dismantle with window=false. A LazyVStack row scrolled out is NOT dismantled and nothing is made again on scrolling back (rows 0 to 7 stay, 8 to 30 were never made; 2 s later still nothing).
// - IR4 (UR-B). .hidden(): made and updated, never in a window, dismantled with no window. .opacity(0) and .opacity(0.5): in the window, the alpha on the UIKitPlatformViewHost wrapper (0 and 0.5), the view's own alpha 1. FLAG: .frame(width: 0) does not zero the view: it is laid out 120 wide (its intrinsic width, compression 750) and overflows.
// - IR5 (UR-D, 1137, 1141). The clip is one `_UIInheritedView` wrapper between the host and the hosting view (or the scroll container): clipsToBounds true, cornerRadius 12, cornerCurve continuous (RoundedRectangle's default and .continuous alike), no mask; .clipped() is the same wrapper with radius 0 (circular); Circle() is a wrapper the size of the shape (100 x 100 inside the 200 x 100 view) with radius 50. .offset moves the host's frame (no transform). .scaleEffect(0.5) and .rotationEffect(30 degrees) add a SECOND `_UIInheritedView` outside the clip wrapper carrying the affine transform (view and layer; the view's own bounds stay 200 x 100); .shadow sets the shadow on that outer wrapper. In a scrolled ScrollView the wrappers sit in PlatformGroupContainer inside HostingScrollView (clipsToBounds) and move with the offset; no transform.
// - IR6 (UR-E, 1212). Inside the safe area the hosted view's safeAreaInsets are 0. Inside a ScrollView at offsets 0, 40 and 120, where the view reaches y -73 (iPad -88) under the status bar, they are STILL 0 (the SwiftUI scroller spans the window, adjusted insets 47/34, iPad 32/20). With .ignoresSafeArea() the view fills the window and gets the window's insets (47, 0, 34, 0) with contentOffset -47 (UIKit's own propagation, as Q3b). Inside .safeAreaInset(edge: .bottom) a plain scroller stops above the bar (iPhone 705 high, 47 to 752) with insets 0; with ignoresSafeArea it fills the window and gets the full insets.
// - IR7a (UR-A). colorScheme, isEnabled, layoutDirection and dynamicTypeSize are in context.environment in make and update, and each change calls updateUIView once (the representable reads context.environment). The view's traits follow: userInterfaceStyle 1 to 2, effectiveUserInterfaceLayoutDirection 0 to 1, preferredContentSizeCategory L to XXXL. FLAG: .disabled(true) does NOT disable the view: isUserInteractionEnabled stays true. (Compare IR1: a representable that reads no environment is not updated by one.)
// - IR7b (UR-A, 1209). FLAG, the answer to "what does context.animate do". Under withAnimation (easeInOut 0.5, linear 0.7, spring 0.5, default) context.transaction.animation is set (BezierAnimation or FluidSpringAnimation); context.animate { alpha, transform } then animates (the layer's presentation opacity takes intermediate values), but NO CAAnimation appears on the view's layer or its host wrapper's (animationKeys is empty on every tick), so there is no CAAnimation duration or timing function to read: the interpolation follows the transaction's Animation. With no animation, with disablesAnimations (transaction.disablesAnimations true) and for a PLAIN write inside updateUIView under withAnimation (no context.animate) the change jumps with no intermediate value.
// - IR9 (UR-G, 1142 to 1144). Every SwiftUI layer composites normally with the hosted view in window.drawHierarchy: a ZStack sibling and an .overlay at 0.5 opacity blend over the red view (#804480 at the overlap), a hosted view above a SwiftUI colour covers it. A popover (the iPhone adapts it to a sheet; the iPad shows a 160 x 160 bubble over the view, #34c759 inside it, its shadow darkens the red around it), a sheet (iPad form sheet 580 x 660) and an alert (a dimming scrim, the alert panel #ff7575 over the view) are all above it. All are in the key window's hierarchy (presented view controllers), the iPad adds a UITextEffectsWindow.
// - IR13 (UR-D, 1210). iPhone: on a rotation request (landscapeRight and back, the app allowing all orientations through PROBE_ORIENTATIONS=all) the window's bounds and the hosted view's frame take their final value at the first sampled tick, and the UIKitPlatformViewHost wrapper gets a CABasicAnimation on `position` (0.3 s, ease in-out 0.42/0/0.58/1) while the hosting view animates bounds.size and position the same way: UIKit's rotation transition animates the wrapper, not the view. There is no separate backing view for a SwiftUI Color (it draws into the hosting view), so nothing to compare. iPad (A16): NOT RUN, requestGeometryUpdate fails ("The current windowing mode does not allow for programmatic changes to interface orientation", UISceneErrorDomain 101, in both runs).
//
// RECORDED 2026-12-20, iOS Simulator 27.3 (iPhone 17e 390 x 844 at 3x, iPad (A16) 820 x 1180 at 2x), Xcode 27.3 (27C47) / Apple Swift 6.4, compiled by docs/probes/ios/run-probe.sh; two runs per device, byte-identical, exit 0 each (the arms print no timing).
//
// OUTPUT, iPhone 17e, verbatim:
//
// device=iPhone model=iPhone
// === IR0
// IR0 makeCoordinator
// IR0 makeUIView super=false window=false
// IR0 didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR0 updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR0b makeCoordinator
// IR0b makeUIView super=false window=false
// IR0b didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR0b updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR0 sizeThatFits 390xinf
// IR0b sizeThatFits 200x100
// IR0 sizeThatFits 390x628.23
// IR0 didMoveToWindow window=true
// IR0b didMoveToWindow window=true
// window=(0,0,390,844) insets=UIEdgeInsets(top: 47.0, left: 0.0, bottom: 34.0, right: 0.0) scale=3.0
// IR0 after bump
//   IR0 chain:
//     PV f=(0,47,390,628.33) b=390x628.33 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> f=(0,47,390,628.33) b=390x628.33 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIHostingView<ModifiedContent<LazyView<Root>, RootModifier>> f=(0,0,390,844) b=390x844 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//   IR0 chain:
//     PV f=(95,683.33,200,100) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> f=(95,683.33,200,100) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIHostingView<ModifiedContent<LazyView<Root>, RootModifier>> f=(0,0,390,844) b=390x844 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
// === IR1
// IR0 updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true anim=false
// IR0b updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true anim=false
// IR0 sizeThatFits 390xinf
// IR0b sizeThatFits 200x100
// IR0 sizeThatFits 390x628.23
// IR0b dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true
// IR0 dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true
// IR0b didMoveToWindow window=false
// IR0 didMoveToWindow window=false
// IR0 didMoveToSuperview super=nil window=false
// IR0b didMoveToSuperview super=nil window=false
// window=(0,0,390,844) insets=UIEdgeInsets(top: 47.0, left: 0.0, bottom: 34.0, right: 0.0) scale=3.0
// IR1 phase=initial Pod[make=1 update=1 fits=3] Str[make=1 update=1 fits=3] Eq[make=1 update=1 fits=3] EqW[make=1 update=1 fits=3] NonEq[make=1 update=1 fits=3] Ref[make=1 update=1 fits=3] RefNew[make=1 update=1 fits=3] Closure[make=1 update=1 fits=3] Env[make=1 update=1 fits=3] None[make=1 update=1 fits=3]
// IR1 phase=parentRerender Pod[make=0 update=0 fits=0] Str[make=0 update=0 fits=0] Eq[make=0 update=0 fits=0] EqW[make=0 update=0 fits=0] NonEq[make=0 update=0 fits=0] Ref[make=0 update=0 fits=0] RefNew[make=0 update=1 fits=3] Closure[make=0 update=0 fits=0] Env[make=0 update=0 fits=0] None[make=0 update=0 fits=0]
// IR1 phase=siblingState Pod[make=0 update=0 fits=0] Str[make=0 update=0 fits=0] Eq[make=0 update=0 fits=0] EqW[make=0 update=0 fits=0] NonEq[make=0 update=0 fits=0] Ref[make=0 update=0 fits=0] RefNew[make=0 update=0 fits=0] Closure[make=0 update=0 fits=0] Env[make=0 update=0 fits=0] None[make=0 update=0 fits=0]
// IR1 phase=resize200to300 Pod[make=0 update=0 fits=3] Str[make=0 update=0 fits=3] Eq[make=0 update=0 fits=3] EqW[make=0 update=0 fits=3] NonEq[make=0 update=0 fits=3] Ref[make=0 update=0 fits=3] RefNew[make=0 update=1 fits=3] Closure[make=0 update=0 fits=3] Env[make=0 update=0 fits=3] None[make=0 update=0 fits=3]
// IR1 phase=changePodField Pod[make=0 update=1 fits=3] Str[make=0 update=0 fits=0] Eq[make=0 update=0 fits=0] EqW[make=0 update=0 fits=0] NonEq[make=0 update=0 fits=0] Ref[make=0 update=0 fits=0] RefNew[make=0 update=1 fits=3] Closure[make=0 update=0 fits=0] Env[make=0 update=0 fits=0] None[make=0 update=0 fits=0]
// IR1 phase=changeStringField Pod[make=0 update=0 fits=0] Str[make=0 update=1 fits=3] Eq[make=0 update=0 fits=0] EqW[make=0 update=0 fits=0] NonEq[make=0 update=0 fits=0] Ref[make=0 update=0 fits=0] RefNew[make=0 update=1 fits=3] Closure[make=0 update=0 fits=0] Env[make=0 update=0 fits=0] None[make=0 update=0 fits=0]
// IR1 phase=changeEquatableField Pod[make=0 update=0 fits=0] Str[make=0 update=0 fits=0] Eq[make=0 update=1 fits=3] EqW[make=0 update=0 fits=0] NonEq[make=0 update=0 fits=0] Ref[make=0 update=0 fits=0] RefNew[make=0 update=1 fits=3] Closure[make=0 update=0 fits=0] Env[make=0 update=0 fits=0] None[make=0 update=0 fits=0]
// IR1 phase=changeEquatableWrappedField Pod[make=0 update=0 fits=0] Str[make=0 update=0 fits=0] Eq[make=0 update=0 fits=0] EqW[make=0 update=1 fits=3] NonEq[make=0 update=0 fits=0] Ref[make=0 update=0 fits=0] RefNew[make=0 update=1 fits=3] Closure[make=0 update=0 fits=0] Env[make=0 update=0 fits=0] None[make=0 update=0 fits=0]
// IR1 phase=changeNonEquatableField Pod[make=0 update=0 fits=0] Str[make=0 update=0 fits=0] Eq[make=0 update=0 fits=0] EqW[make=0 update=0 fits=0] NonEq[make=0 update=1 fits=3] Ref[make=0 update=0 fits=0] RefNew[make=0 update=1 fits=3] Closure[make=0 update=0 fits=0] Env[make=0 update=0 fits=0] None[make=0 update=0 fits=0]
// IR1 phase=colorSchemeDark Pod[make=0 update=0 fits=0] Str[make=0 update=0 fits=0] Eq[make=0 update=0 fits=0] EqW[make=0 update=0 fits=0] NonEq[make=0 update=0 fits=0] Ref[make=0 update=0 fits=0] RefNew[make=0 update=1 fits=3] Closure[make=0 update=0 fits=0] Env[make=0 update=1 fits=3] None[make=0 update=0 fits=0]
// IR1 phase=dynamicTypeXXXL Pod[make=0 update=0 fits=1] Str[make=0 update=0 fits=1] Eq[make=0 update=0 fits=1] EqW[make=0 update=0 fits=1] NonEq[make=0 update=0 fits=1] Ref[make=0 update=0 fits=1] RefNew[make=0 update=1 fits=3] Closure[make=0 update=0 fits=1] Env[make=0 update=0 fits=1] None[make=0 update=0 fits=1]
// IR1 phase=parentRerenderAfterAll Pod[make=0 update=0 fits=2] Str[make=0 update=0 fits=2] Eq[make=0 update=0 fits=2] EqW[make=0 update=0 fits=2] NonEq[make=0 update=0 fits=2] Ref[make=0 update=0 fits=2] RefNew[make=0 update=1 fits=3] Closure[make=0 update=0 fits=2] Env[make=0 update=0 fits=2] None[make=0 update=0 fits=2]
// === IR2
// window=(0,0,390,844) insets=UIEdgeInsets(top: 47.0, left: 0.0, bottom: 34.0, right: 0.0) scale=3.0
// IR2 [default 100x40 in 300x60] proposal=300x60 intrinsic=100x40 hug=250.0/250.0 comp=750.0/750.0 fixedSize=false -> view=300x60
// IR2 [hug249] proposal=300x60 intrinsic=100x40 hug=249.0/249.0 comp=750.0/750.0 fixedSize=false -> view=300x60.33
// IR2 [hug250] proposal=300x60 intrinsic=100x40 hug=250.0/250.0 comp=750.0/750.0 fixedSize=false -> view=300x60
// IR2 [hug251] proposal=300x60 intrinsic=100x40 hug=251.0/251.0 comp=750.0/750.0 fixedSize=false -> view=300x60
// IR2 [hug260] proposal=300x60 intrinsic=100x40 hug=260.0/260.0 comp=750.0/750.0 fixedSize=false -> view=300x60
// IR2 [hug265] proposal=300x60 intrinsic=100x40 hug=265.0/265.0 comp=750.0/750.0 fixedSize=false -> view=300x59.67
// IR2 [hug1] proposal=300x60 intrinsic=100x40 hug=1.0/1.0 comp=750.0/750.0 fixedSize=false -> view=300x60
// IR2 [hug300] proposal=300x60 intrinsic=100x40 hug=300.0/300.0 comp=750.0/750.0 fixedSize=false -> view=300x60.33
// IR2 [hug500] proposal=300x60 intrinsic=100x40 hug=500.0/500.0 comp=750.0/750.0 fixedSize=false -> view=300x59.67
// IR2 [hug749] proposal=300x60 intrinsic=100x40 hug=749.0/749.0 comp=750.0/750.0 fixedSize=false -> view=300x60.33
// IR2 [hug750] proposal=300x60 intrinsic=100x40 hug=750.0/750.0 comp=750.0/750.0 fixedSize=false -> view=100x40
// IR2 [hug751] proposal=300x60 intrinsic=100x40 hug=751.0/751.0 comp=750.0/750.0 fixedSize=false -> view=100x40
// IR2 [hug1000] proposal=300x60 intrinsic=100x40 hug=1000.0/1000.0 comp=750.0/750.0 fixedSize=false -> view=100x40
// IR2 [noIntrinsic both] proposal=300x60 intrinsic=-1x-1 hug=250.0/250.0 comp=750.0/750.0 fixedSize=false -> view=300x60
// IR2 [noIntrinsic width] proposal=300x60 intrinsic=-1x40 hug=250.0/250.0 comp=750.0/750.0 fixedSize=false -> view=300x60
// IR2 [noIntrinsic height] proposal=300x60 intrinsic=100x-1 hug=250.0/250.0 comp=750.0/750.0 fixedSize=false -> view=300x60
// IR2 [fixedSize default] proposal=300x60 intrinsic=100x40 hug=250.0/250.0 comp=750.0/750.0 fixedSize=true -> view=100x40
// IR2 [fixedSize noIntrinsic] proposal=300x60 intrinsic=-1x-1 hug=250.0/250.0 comp=750.0/750.0 fixedSize=true -> view=0x0
// IR2 [fixedSize hug1] proposal=300x60 intrinsic=100x40 hug=1.0/1.0 comp=750.0/750.0 fixedSize=true -> view=100x40
// IR2 [squeeze 50x20 comp740] proposal=50x20 intrinsic=100x40 hug=250.0/250.0 comp=740.0/740.0 fixedSize=false -> view=50x20
// IR2 [squeeze 50x20 comp745] proposal=50x20 intrinsic=100x40 hug=250.0/250.0 comp=745.0/745.0 fixedSize=false -> view=50x20
// IR2 [squeeze 50x20 comp750] proposal=50x20 intrinsic=100x40 hug=250.0/250.0 comp=750.0/750.0 fixedSize=false -> view=100x40
// IR2 [squeeze 50x20 comp751] proposal=50x20 intrinsic=100x40 hug=250.0/250.0 comp=751.0/751.0 fixedSize=false -> view=100x40
// IR2 [squeeze 50x20 comp1000] proposal=50x20 intrinsic=100x40 hug=250.0/250.0 comp=1000.0/1000.0 fixedSize=false -> view=100x40
// IR2 [squeeze 50x20 comp250] proposal=50x20 intrinsic=100x40 hug=250.0/250.0 comp=250.0/250.0 fixedSize=false -> view=50x20
// IR2 [squeeze 50x20 fixedSize comp740] proposal=50x20 intrinsic=100x40 hug=250.0/250.0 comp=740.0/740.0 fixedSize=true -> view=100x40
// IR2 [control label] proposal=300x60 intrinsic=158.67x20.33 hug=250.0/250.0 comp=750.0/750.0 fixedSize=false -> view=300x60
// IR2 [control button] proposal=300x60 intrinsic=46x30 hug=250.0/250.0 comp=750.0/750.0 fixedSize=false -> view=300x60
// IR2 [control field] proposal=300x60 intrinsic=64.67x34 hug=250.0/250.0 comp=750.0/750.0 fixedSize=false -> view=300x60
// IR2 [control switch] proposal=300x60 intrinsic=61x28 hug=750.0/750.0 comp=750.0/750.0 fixedSize=false -> view=63x28
// IR2 [control slider] proposal=300x60 intrinsic=-1x34 hug=250.0/750.0 comp=750.0/750.0 fixedSize=false -> view=300x34
// IR2 [control spinner] proposal=300x60 intrinsic=20x20 hug=750.0/750.0 comp=750.0/750.0 fixedSize=false -> view=20x20
// IR2 [control image] proposal=300x60 intrinsic=22x20.33 hug=250.0/250.0 comp=750.0/750.0 fixedSize=false -> view=300x60.33
// IR2 [control textview] proposal=300x60 intrinsic=-1x-1 hug=250.0/250.0 comp=750.0/750.0 fixedSize=false -> view=300x60
// IR2 [control scrollview] proposal=300x60 intrinsic=-1x-1 hug=250.0/250.0 comp=750.0/750.0 fixedSize=false -> view=300x60
// IR2 [control label squeeze 50x20] proposal=50x20 intrinsic=158.67x20.33 hug=250.0/250.0 comp=750.0/750.0 fixedSize=false -> view=158.67x20.33
// IR2 [control label fixedSize] proposal=300x60 intrinsic=158.67x20.33 hug=250.0/250.0 comp=750.0/750.0 fixedSize=true -> view=158.67x20.33
// IR2 [control button fixedSize] proposal=300x60 intrinsic=46x30 hug=250.0/250.0 comp=750.0/750.0 fixedSize=true -> view=46x30
// IR2 [control slider fixedSize] proposal=300x60 intrinsic=-1x34 hug=250.0/750.0 comp=750.0/750.0 fixedSize=true -> view=0x34
// === IR3A
// IR3a-A makeCoordinator
// IR3a-A makeUIView super=false window=false
// IR3a-A didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR3a-A updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR3a-C makeCoordinator
// IR3a-C makeUIView super=false window=false
// IR3a-C didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR3a-C updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR3a-A sizeThatFits 390xinf
// IR3a-C sizeThatFits 390xinf
// IR3a-C sizeThatFits 390x0
// IR3a-A sizeThatFits 390x0
// IR3a-A sizeThatFits 390x377.5
// IR3a-C sizeThatFits 390x377.5
// IR3a-A didMoveToWindow window=true
// IR3a-C didMoveToWindow window=true
// window=(0,0,390,844) insets=UIEdgeInsets(top: 47.0, left: 0.0, bottom: 34.0, right: 0.0) scale=3.0
// IR3a-A updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true anim=false
// IR3a-B makeCoordinator
// IR3a-B makeUIView super=false window=false
// IR3a-B didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR3a-B updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR3a-B sizeThatFits 390xinf
// IR3a-B sizeThatFits 390x0
// IR3a-B sizeThatFits 390x377.5
// IR3a-A dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true
// IR3a-B didMoveToWindow window=true
// IR3a-A didMoveToWindow window=false
// IR3a-A didMoveToSuperview super=nil window=false
// IR3a --- now removing C
// IR3a-C updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true anim=false
// IR3a-B sizeThatFits 390x763
// IR3a-C dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true
// IR3a-C didMoveToWindow window=false
// IR3a-C didMoveToSuperview super=nil window=false
// === IR3B
// IR3a-B updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true anim=false
// IR3b makeCoordinator
// IR3b makeUIView super=false window=false
// IR3b didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR3b updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR3b sizeThatFits 390x763
// IR3a-B dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true
// IR3b didMoveToWindow window=true
// IR3a-B didMoveToWindow window=false
// IR3a-B didMoveToSuperview super=nil window=false
// window=(0,0,390,844) insets=UIEdgeInsets(top: 47.0, left: 0.0, bottom: 34.0, right: 0.0) scale=3.0
// IR3b updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true anim=false
// IR3b makeCoordinator
// IR3b makeUIView super=false window=false
// IR3b didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR3b updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR3b sizeThatFits 390x763
// IR3b dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true
// IR3b didMoveToWindow window=true
// IR3b didMoveToWindow window=false
// IR3b didMoveToSuperview super=nil window=false
// === IR3C
// IR3b updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true anim=false
// IR3b dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true
// IR3b didMoveToWindow window=false
// IR3b didMoveToSuperview super=nil window=false
// window=(0,0,390,844) insets=UIEdgeInsets(top: 47.0, left: 0.0, bottom: 34.0, right: 0.0) scale=3.0
// IR3c top: make:IR3c-0 make:IR3c-1 make:IR3c-2 make:IR3c-3 make:IR3c-4 make:IR3c-5 make:IR3c-6 make:IR3c-7
// IR3c scrolledToBottom: make:IR3c-31 make:IR3c-32 make:IR3c-33 make:IR3c-34 make:IR3c-35 make:IR3c-36 make:IR3c-37 make:IR3c-38 make:IR3c-39
// IR3c backToTop:
// IR3c twoSecondsLater:
// === IR3D
// window=(0,0,390,844) insets=UIEdgeInsets(top: 47.0, left: 0.0, bottom: 34.0, right: 0.0) scale=3.0
// IR3d makeCoordinator
// IR3d makeUIView super=false window=false
// IR3d didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR3d updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR3d sizeThatFits 390x763
// IR3d didMoveToWindow window=true
// IR3d --- hiding the second window and dropping it
// IR3d didMoveToWindow window=false
// IR3d dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR3d didMoveToSuperview super=nil window=false
// === IR4
// IR4-hidden makeCoordinator
// IR4-hidden makeUIView super=false window=false
// IR4-hidden didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR4-hidden updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR4-op0 makeCoordinator
// IR4-op0 makeUIView super=false window=false
// IR4-op0 didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR4-op0 updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR4-op05 makeCoordinator
// IR4-op05 makeUIView super=false window=false
// IR4-op05 didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR4-op05 updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR4-w0 makeCoordinator
// IR4-w0 makeUIView super=false window=false
// IR4-w0 didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR4-w0 updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR4-hidden sizeThatFits 390xinf
// IR4-op0 sizeThatFits 390xinf
// IR4-op0 sizeThatFits 390x0
// IR4-hidden sizeThatFits 390x0
// IR4-op05 sizeThatFits 390xinf
// IR4-op05 sizeThatFits 390x0
// IR4-w0 sizeThatFits 0xinf
// IR4-w0 sizeThatFits 0x0
// IR4-hidden sizeThatFits 390x184.75
// IR4-op0 sizeThatFits 390x184.75
// IR4-op05 sizeThatFits 390x184.75
// IR4-w0 sizeThatFits 0x184.75
// IR4-op0 didMoveToWindow window=true
// IR4-op05 didMoveToWindow window=true
// IR4-w0 didMoveToWindow window=true
// window=(0,0,390,844) insets=UIEdgeInsets(top: 47.0, left: 0.0, bottom: 34.0, right: 0.0) scale=3.0
// IR4 probe views in a window: 3
//   IR4-op0 chain:
//     PV f=(0,239.67,390,185) b=390x185 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> f=(0,239.67,390,185) b=390x185 clips=false r=0 curve=continuous mask=false a=0 hidden=false ui=true
//     _UIHostingView<ModifiedContent<LazyView<Root>, RootModifier>> f=(0,0,390,844) b=390x844 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//   IR4-op05 chain:
//     PV f=(0,432.67,390,184.67) b=390x184.67 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> f=(0,432.67,390,184.67) b=390x184.67 clips=false r=0 curve=continuous mask=false a=0.5 hidden=false ui=true
//     _UIHostingView<ModifiedContent<LazyView<Root>, RootModifier>> f=(0,0,390,844) b=390x844 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//   IR4-w0 chain:
//     PV f=(135,625.33,120,184.67) b=120x184.67 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> f=(135,625.33,120,184.67) b=120x184.67 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIHostingView<ModifiedContent<LazyView<Root>, RootModifier>> f=(0,0,390,844) b=390x844 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
// === IR5A
// IR4-hidden updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR4-op0 updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true anim=false
// IR4-op05 updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true anim=false
// IR4-w0 updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true anim=false
// IR5a makeCoordinator
// IR5a makeUIView super=false window=false
// IR5a didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR5a updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR5a sizeThatFits 200x100
// IR4-w0 dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true
// IR4-op05 dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true
// IR4-op0 dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true
// IR4-hidden dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR4-hidden didMoveToSuperview super=nil window=false
// IR5a didMoveToWindow window=true
// IR4-w0 didMoveToWindow window=false
// IR4-op05 didMoveToWindow window=false
// IR4-op0 didMoveToWindow window=false
// IR4-op0 didMoveToSuperview super=nil window=false
// IR4-op05 didMoveToSuperview super=nil window=false
// IR4-w0 didMoveToSuperview super=nil window=false
// window=(0,0,390,844) insets=UIEdgeInsets(top: 47.0, left: 0.0, bottom: 34.0, right: 0.0) scale=3.0
//   IR5a chain:
//     PV f=(95,378.67,200,100) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> f=(95,378.67,200,100) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIInheritedView f=(95,378.67,200,100) b=200x100 clips=true r=12 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIHostingView<ModifiedContent<LazyView<Root>, RootModifier>> f=(0,0,390,844) b=390x844 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
// === IR5B
// IR5a updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true anim=false
// IR5b makeCoordinator
// IR5b makeUIView super=false window=false
// IR5b didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR5b updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR5b sizeThatFits 200x100
// IR5a dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true
// IR5b didMoveToWindow window=true
// IR5a didMoveToWindow window=false
// IR5a didMoveToSuperview super=nil window=false
// window=(0,0,390,844) insets=UIEdgeInsets(top: 47.0, left: 0.0, bottom: 34.0, right: 0.0) scale=3.0
//   IR5b chain:
//     PV f=(95,378.67,200,100) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> f=(95,378.67,200,100) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIInheritedView f=(95,378.67,200,100) b=200x100 clips=true r=12 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIHostingView<ModifiedContent<LazyView<Root>, RootModifier>> f=(0,0,390,844) b=390x844 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
// === IR5C
// IR5b updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true anim=false
// IR5c makeCoordinator
// IR5c makeUIView super=false window=false
// IR5c didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR5c updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR5c sizeThatFits 200x100
// IR5b dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true
// IR5c didMoveToWindow window=true
// IR5b didMoveToWindow window=false
// IR5b didMoveToSuperview super=nil window=false
// window=(0,0,390,844) insets=UIEdgeInsets(top: 47.0, left: 0.0, bottom: 34.0, right: 0.0) scale=3.0
//   IR5c chain:
//     PV f=(95,378.67,200,100) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> f=(95,378.67,200,100) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIInheritedView f=(95,378.67,200,100) b=200x100 clips=true r=0 curve=circular mask=false a=1 hidden=false ui=true
//     _UIHostingView<ModifiedContent<LazyView<Root>, RootModifier>> f=(0,0,390,844) b=390x844 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
// === IR5D
// IR5c updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true anim=false
// IR5d makeCoordinator
// IR5d makeUIView super=false window=false
// IR5d didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR5d updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR5d sizeThatFits 200x100
// IR5c dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true
// IR5d didMoveToWindow window=true
// IR5c didMoveToWindow window=false
// IR5c didMoveToSuperview super=nil window=false
// window=(0,0,390,844) insets=UIEdgeInsets(top: 47.0, left: 0.0, bottom: 34.0, right: 0.0) scale=3.0
//   IR5d chain:
//     PV f=(105,398.67,200,100) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> f=(105,398.67,200,100) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIInheritedView f=(105,398.67,200,100) b=200x100 clips=true r=12 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIHostingView<ModifiedContent<LazyView<Root>, RootModifier>> f=(0,0,390,844) b=390x844 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
// === IR5E
// IR5d updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true anim=false
// IR5e makeCoordinator
// IR5e makeUIView super=false window=false
// IR5e didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR5e updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR5e sizeThatFits 200x100
// IR5d dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true
// IR5e didMoveToWindow window=true
// IR5d didMoveToWindow window=false
// IR5d didMoveToSuperview super=nil window=false
// window=(0,0,390,844) insets=UIEdgeInsets(top: 47.0, left: 0.0, bottom: 34.0, right: 0.0) scale=3.0
//   IR5e chain:
//     PV f=(145,403.67,100,50) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> f=(145,403.67,100,50) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIInheritedView f=(145,403.67,100,50) b=200x100 clips=true r=12 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIInheritedView f=(145,403.67,100,50) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true T=(0.5,0,0,0.5,0,0) L3=(0.5,0,0,0.5,0,0)
//     _UIHostingView<ModifiedContent<LazyView<Root>, RootModifier>> f=(0,0,390,844) b=390x844 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
// === IR5F
// IR5e updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true anim=false
// IR5f makeCoordinator
// IR5f makeUIView super=false window=false
// IR5f didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR5f updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR5f sizeThatFits 200x100
// IR5e dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true
// IR5f didMoveToWindow window=true
// IR5e didMoveToWindow window=false
// IR5e didMoveToSuperview super=nil window=false
// window=(0,0,390,844) insets=UIEdgeInsets(top: 47.0, left: 0.0, bottom: 34.0, right: 0.0) scale=3.0
//   IR5f chain:
//     PV f=(83.4,335.37,223.21,186.6) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> f=(83.4,335.37,223.21,186.6) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIInheritedView f=(83.4,335.37,223.21,186.6) b=200x100 clips=true r=12 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIInheritedView f=(83.4,335.37,223.21,186.6) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true T=(0.87,0.5,-0.5,0.87,0,0) L3=(0.87,0.5,-0.5,0.87,0,0)
//     _UIHostingView<ModifiedContent<LazyView<Root>, RootModifier>> f=(0,0,390,844) b=390x844 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
// === IR5G
// IR5f updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true anim=false
// IR5g makeCoordinator
// IR5g makeUIView super=false window=false
// IR5g didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR5g updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR5g sizeThatFits 200x100
// IR5f dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true
// IR5g didMoveToWindow window=true
// IR5f didMoveToWindow window=false
// IR5f didMoveToSuperview super=nil window=false
// window=(0,0,390,844) insets=UIEdgeInsets(top: 47.0, left: 0.0, bottom: 34.0, right: 0.0) scale=3.0
//   IR5g chain:
//     PV f=(95,378.67,200,100) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> f=(95,378.67,200,100) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIInheritedView f=(95,378.67,200,100) b=200x100 clips=true r=12 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIInheritedView f=(95,378.67,200,100) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true shadow=1,r8
//     _UIHostingView<ModifiedContent<LazyView<Root>, RootModifier>> f=(0,0,390,844) b=390x844 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
// === IR5H
// IR5g updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true anim=false
// IR5h makeCoordinator
// IR5h makeUIView super=false window=false
// IR5h didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR5h updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR5h sizeThatFits 390x200
// IR5g dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true
// IR5h didMoveToWindow window=true
// IR5g didMoveToWindow window=false
// IR5g didMoveToSuperview super=nil window=false
// window=(0,0,390,844) insets=UIEdgeInsets(top: 47.0, left: 0.0, bottom: 34.0, right: 0.0) scale=3.0
// IR5h offset=0
//   IR5h chain:
//     PV f=(0,347,390,200) b=390x200 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> f=(0,347,390,200) b=390x200 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIInheritedView f=(0,347,390,200) b=390x200 clips=true r=12 curve=continuous mask=false a=1 hidden=false ui=true
//     PlatformGroupContainer f=(0,47,390,2000) b=390x2000 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     HostingScrollView f=(0,0,390,844) b=390x844 clips=true r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     PlatformContainer f=(0,0,390,844) b=390x844 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIHostingView<ModifiedContent<LazyView<Root>, RootModifier>> f=(0,0,390,844) b=390x844 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
// IR5h offset=150
//   IR5h chain:
//     PV f=(0,197,390,200) b=390x200 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> f=(0,197,390,200) b=390x200 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIInheritedView f=(0,197,390,200) b=390x200 clips=true r=12 curve=continuous mask=false a=1 hidden=false ui=true
//     PlatformGroupContainer f=(0,-103,390,2000) b=390x2000 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     HostingScrollView f=(0,0,390,844) b=390x844 clips=true r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     PlatformContainer f=(0,0,390,844) b=390x844 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIHostingView<ModifiedContent<LazyView<Root>, RootModifier>> f=(0,0,390,844) b=390x844 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
// IR5h offset=380
//   IR5h chain:
//     PV f=(0,-33,390,200) b=390x200 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> f=(0,-33,390,200) b=390x200 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIInheritedView f=(0,-33,390,200) b=390x200 clips=true r=12 curve=continuous mask=false a=1 hidden=false ui=true
//     PlatformGroupContainer f=(0,-333,390,2000) b=390x2000 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     HostingScrollView f=(0,0,390,844) b=390x844 clips=true r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     PlatformContainer f=(0,0,390,844) b=390x844 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIHostingView<ModifiedContent<LazyView<Root>, RootModifier>> f=(0,0,390,844) b=390x844 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
// === IR5I
// IR5h updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true anim=false
// IR5i makeCoordinator
// IR5i makeUIView super=false window=false
// IR5i didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR5i updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR5i sizeThatFits 200x100
// IR5h dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true
// IR5i didMoveToWindow window=true
// IR5h didMoveToWindow window=false
// IR5h didMoveToSuperview super=nil window=false
// window=(0,0,390,844) insets=UIEdgeInsets(top: 47.0, left: 0.0, bottom: 34.0, right: 0.0) scale=3.0
//   IR5i chain:
//     PV f=(95,378.67,200,100) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> f=(95,378.67,200,100) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIInheritedView f=(145,378.67,100,100) b=100x100 clips=true r=50 curve=circular mask=false a=1 hidden=false ui=true
//     _UIHostingView<ModifiedContent<LazyView<Root>, RootModifier>> f=(0,0,390,844) b=390x844 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
// === IR6A
// IR5i updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true anim=false
// IR5i dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true
// IR5i didMoveToWindow window=false
// IR5i didMoveToSuperview super=nil window=false
// window=(0,0,390,844) insets=UIEdgeInsets(top: 47.0, left: 0.0, bottom: 34.0, right: 0.0) scale=3.0
// IR6A scroller frame=(95,328.67,200,200) safe=UIEdgeInsets(top: 0.0, left: 0.0, bottom: 0.0, right: 0.0) adjusted=UIEdgeInsets(top: 0.0, left: 0.0, bottom: 0.0, right: 0.0) offset=(0.0, 0.0) behavior=0
// === IR6B
// window=(0,0,390,844) insets=UIEdgeInsets(top: 47.0, left: 0.0, bottom: 34.0, right: 0.0) scale=3.0
// IR6B scroller frame=(0,0,390,844) safe=UIEdgeInsets(top: 47.0, left: 0.0, bottom: 34.0, right: 0.0) adjusted=UIEdgeInsets(top: 47.0, left: 0.0, bottom: 34.0, right: 0.0) offset=(0.0, -47.0) behavior=0
// === IR6C
// window=(0,0,390,844) insets=UIEdgeInsets(top: 47.0, left: 0.0, bottom: 34.0, right: 0.0) scale=3.0
// IR6c offset=0 scroller frame=(0,47,390,200) safe=UIEdgeInsets(top: 0.0, left: 0.0, bottom: 0.0, right: 0.0) adjusted=UIEdgeInsets(top: 0.0, left: 0.0, bottom: 0.0, right: 0.0) offset=(0.0, 0.0) behavior=0
// IR6c offset=0 swiftuiScroller frame=(0,0,390,844) safe=UIEdgeInsets(top: 47.0, left: 0.0, bottom: 34.0, right: 0.0) adjusted=UIEdgeInsets(top: 47.0, left: 0.0, bottom: 34.0, right: 0.0) offset=(0.0, -47.0) behavior=0
// IR6c offset=40 scroller frame=(0,7,390,200) safe=UIEdgeInsets(top: 0.0, left: 0.0, bottom: 0.0, right: 0.0) adjusted=UIEdgeInsets(top: 0.0, left: 0.0, bottom: 0.0, right: 0.0) offset=(0.0, 0.0) behavior=0
// IR6c offset=40 swiftuiScroller frame=(0,0,390,844) safe=UIEdgeInsets(top: 47.0, left: 0.0, bottom: 34.0, right: 0.0) adjusted=UIEdgeInsets(top: 47.0, left: 0.0, bottom: 34.0, right: 0.0) offset=(0.0, -7.0) behavior=0
// IR6c offset=120 scroller frame=(0,-73,390,200) safe=UIEdgeInsets(top: 0.0, left: 0.0, bottom: 0.0, right: 0.0) adjusted=UIEdgeInsets(top: 0.0, left: 0.0, bottom: 0.0, right: 0.0) offset=(0.0, 0.0) behavior=0
// IR6c offset=120 swiftuiScroller frame=(0,0,390,844) safe=UIEdgeInsets(top: 47.0, left: 0.0, bottom: 34.0, right: 0.0) adjusted=UIEdgeInsets(top: 47.0, left: 0.0, bottom: 34.0, right: 0.0) offset=(0.0, 73.0) behavior=0
// === IR6D
// window=(0,0,390,844) insets=UIEdgeInsets(top: 47.0, left: 0.0, bottom: 34.0, right: 0.0) scale=3.0
// IR6D scroller frame=(0,47,390,705) safe=UIEdgeInsets(top: 0.0, left: 0.0, bottom: 0.0, right: 0.0) adjusted=UIEdgeInsets(top: 0.0, left: 0.0, bottom: 0.0, right: 0.0) offset=(0.0, 0.0) behavior=0
// === IR6E
// window=(0,0,390,844) insets=UIEdgeInsets(top: 47.0, left: 0.0, bottom: 34.0, right: 0.0) scale=3.0
// IR6E scroller frame=(0,0,390,844) safe=UIEdgeInsets(top: 47.0, left: 0.0, bottom: 34.0, right: 0.0) adjusted=UIEdgeInsets(top: 47.0, left: 0.0, bottom: 34.0, right: 0.0) offset=(0.0, -47.0) behavior=0
// === IR7A
// IR7 initial make scheme=light enabled=true dir=ltr dts=large txAnim=false | trait style=1 effDir=0 cat=UICTContentSizeCategoryL uiEnabled=true
// IR7 initial update scheme=light enabled=true dir=ltr dts=large txAnim=false | trait style=1 effDir=0 cat=UICTContentSizeCategoryL uiEnabled=true
// window=(0,0,390,844) insets=UIEdgeInsets(top: 47.0, left: 0.0, bottom: 34.0, right: 0.0) scale=3.0
// IR7 --- phase=initial (make above)
// IR7 dark update scheme=dark enabled=true dir=ltr dts=large txAnim=false | trait style=2 effDir=0 cat=UICTContentSizeCategoryL uiEnabled=true
// IR7 disabled update scheme=dark enabled=false dir=ltr dts=large txAnim=false | trait style=2 effDir=0 cat=UICTContentSizeCategoryL uiEnabled=true
// IR7 rtl update scheme=dark enabled=false dir=rtl dts=large txAnim=false | trait style=2 effDir=1 cat=UICTContentSizeCategoryL uiEnabled=true
// IR7 bigType update scheme=dark enabled=false dir=rtl dts=xxxLarge txAnim=false | trait style=2 effDir=1 cat=UICTContentSizeCategoryXXXL uiEnabled=true
// IR7 valueBump update scheme=dark enabled=false dir=rtl dts=xxxLarge txAnim=false | trait style=2 effDir=1 cat=UICTContentSizeCategoryXXXL uiEnabled=true
// === IR7B
// IR7 valueBump update scheme=dark enabled=false dir=rtl dts=xxxLarge txAnim=false | trait style=2 effDir=1 cat=UICTContentSizeCategoryXXXL uiEnabled=true
// IR7b valueBump update value=0 useAnimate=true txAnim=nil disables=true sync keys=[]
// window=(0,0,390,844) insets=UIEdgeInsets(top: 47.0, left: 0.0, bottom: 34.0, right: 0.0) scale=3.0
// IR7b withAnimation(easeInOut 0.5)+animate update value=1 useAnimate=true txAnim=BezierAnimation(duration: 0.5, curve: (extension in SwiftUI):SwiftUI.UnitCurve.CubicSolver(ax: 0.52, bx: -0.78, cx: 1.26, ay: -2.0, by: 3.0, cy: 0.0)) disables=false sync keys=[]
// IR7b easeInOut0.5+animate sampled=[] intermediateOpacitySeen=true
// IR7b withAnimation(linear 0.7)+animate update value=2 useAnimate=true txAnim=BezierAnimation(duration: 0.7, curve: (extension in SwiftUI):SwiftUI.UnitCurve.CubicSolver(ax: -2.0, bx: 3.0, cx: 0.0, ay: -2.0, by: 3.0, cy: 0.0)) disables=false sync keys=[]
// IR7b linear0.7+animate sampled=[] intermediateOpacitySeen=true
// IR7b withAnimation(spring 0.5)+animate update value=3 useAnimate=true txAnim=FluidSpringAnimation(response: 0.5, dampingFraction: 1.0, blendDuration: 0.0, delay: 0.0) disables=false sync keys=[]
// IR7b spring0.5+animate sampled=[] intermediateOpacitySeen=true
// IR7b withAnimation(default)+animate update value=4 useAnimate=true txAnim=DefaultAnimation() disables=false sync keys=[]
// IR7b default+animate sampled=[] intermediateOpacitySeen=true
// IR7b noAnimation+animate update value=5 useAnimate=true txAnim=nil disables=false sync keys=[]
// IR7b none+animate sampled=[] intermediateOpacitySeen=false
// IR7b disablesAnimations+animate update value=6 useAnimate=true txAnim=nil disables=true sync keys=[]
// IR7b disablesAnimations+animate sampled=[] intermediateOpacitySeen=false
// IR7b disablesAnimations+animate update value=6 useAnimate=false txAnim=nil disables=false sync keys=[]
// IR7b withAnimation(easeInOut 0.5)+plainWrite update value=7 useAnimate=false txAnim=BezierAnimation(duration: 0.5, curve: (extension in SwiftUI):SwiftUI.UnitCurve.CubicSolver(ax: 0.52, bx: -0.78, cx: 1.26, ay: -2.0, by: 3.0, cy: 0.0)) disables=false sync keys=[]
// IR7b easeInOut0.5+plain sampled=[] intermediateOpacitySeen=false
// IR7b noAnimation+plainWrite update value=8 useAnimate=false txAnim=nil disables=false sync keys=[]
// IR7b none+plain sampled=[] intermediateOpacitySeen=false
// === IR9A
// IR7b noAnimation+plainWrite update value=8 useAnimate=false txAnim=nil disables=false sync keys=[]
// window=(0,0,390,844) insets=UIEdgeInsets(top: 47.0, left: 0.0, bottom: 34.0, right: 0.0) scale=3.0
// IR9 red view frame=(95,328.67,200,200)
// IR9 windows=["UIWindow"] topPresented=nil
// IR9 ir9a y=0.1 #ff0000ff #ff0000ff #ff0000ff
// IR9 ir9a y=0.5 #ff0000ff #804480ff #ff0000ff
// IR9 ir9a y=0.9 #ff0000ff #ff0000ff #ff0000ff
// IR9 ir9a outside(window 5,5)=#ffffffff
// === IR9B
// window=(0,0,390,844) insets=UIEdgeInsets(top: 47.0, left: 0.0, bottom: 34.0, right: 0.0) scale=3.0
// IR9 red view frame=(95,328.67,200,200)
// IR9 windows=["UIWindow"] topPresented=nil
// IR9 ir9b y=0.1 #ff0000ff #ff0000ff #ff0000ff
// IR9 ir9b y=0.5 #ff0000ff #804480ff #ff0000ff
// IR9 ir9b y=0.9 #ff0000ff #ff0000ff #ff0000ff
// IR9 ir9b outside(window 5,5)=#ffffffff
// === IR9C
// window=(0,0,390,844) insets=UIEdgeInsets(top: 47.0, left: 0.0, bottom: 34.0, right: 0.0) scale=3.0
// IR9 red view frame=(95,328.67,200,200)
// IR9 windows=["UIWindow"] topPresented=PresentationHostingController<AnyView>
// IR9 presented view frame in window=(0,47,390,797) modalPresentationStyle=7
// IR9 ir9c pixel at presented view centre=#34c759ff
// IR9 ir9c y=0.1 #34c759ff #34c759ff #ffffffff
// IR9 ir9c y=0.5 #34c759ff #34c759ff #ffffffff
// IR9 ir9c y=0.9 #ffffffff #ffffffff #ffffffff
// IR9 ir9c outside(window 5,5)=#ccccccff
// === IR9D
// window=(0,0,390,844) insets=UIEdgeInsets(top: 47.0, left: 0.0, bottom: 34.0, right: 0.0) scale=3.0
// IR9 red view frame=(95,328.67,200,200)
// IR9 windows=["UIWindow"] topPresented=PresentationHostingController<AnyView>
// IR9 presented view frame in window=(0,47,390,797) modalPresentationStyle=2
// IR9 ir9d pixel at presented view centre=#34c759ff
// IR9 ir9d y=0.1 #34c759ff #34c759ff #34c759ff
// IR9 ir9d y=0.5 #34c759ff #34c759ff #34c759ff
// IR9 ir9d y=0.9 #34c759ff #34c759ff #34c759ff
// IR9 ir9d outside(window 5,5)=#ccccccff
// === IR9E
// window=(0,0,390,844) insets=UIEdgeInsets(top: 47.0, left: 0.0, bottom: 34.0, right: 0.0) scale=3.0
// IR9 red view frame=(95,328.67,200,200)
// IR9 windows=["UIWindow"] topPresented=PlatformAlertController
// IR9 presented view frame in window=(35,352.33,320,152.33) modalPresentationStyle=4
// IR9 ir9e pixel at presented view centre=#ff7675ff
// IR9 ir9e y=0.1 #c70000ff #c70000ff #c70000ff
// IR9 ir9e y=0.5 #ff7576ff #ff7576ff #ff7576ff
// IR9 ir9e y=0.9 #be0000ff #be0000ff #be0000ff
// IR9 ir9e outside(window 5,5)=#ccccccff
// === IR9F
// window=(0,0,390,844) insets=UIEdgeInsets(top: 47.0, left: 0.0, bottom: 34.0, right: 0.0) scale=3.0
// IR9 red view frame=(95,328.67,200,200)
// IR9 windows=["UIWindow"] topPresented=nil
// IR9 ir9f y=0.1 #ff0000ff #ff0000ff #ff0000ff
// IR9 ir9f y=0.5 #ff0000ff #ff0000ff #ff0000ff
// IR9 ir9f y=0.9 #ff0000ff #ff0000ff #ff0000ff
// IR9 ir9f outside(window 5,5)=#ffffffff
// === IR13
// window=(0,0,390,844) insets=UIEdgeInsets(top: 47.0, left: 0.0, bottom: 34.0, right: 0.0) scale=3.0
// IR13 before: window=(0,0,390,844) rep=(35,378.67,200,100) chainAnim=[] otherAnim=[]
// IR13 landscapeRight: 3 distinct states
// IR13 landscapeRight s1: window=(0,0,390,844) rep=(35,378.67,200,100) chainAnim=[] otherAnim=[]
// IR13 landscapeRight s2: window=(0,0,844,390) rep=(262,135,200,100) chainAnim=["UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>>:position CABasicAnimation dur=0.3 tf=(0.42,0,0.58,1)", "_UIHostingView<ModifiedContent<LazyView<Root>, RootModifier>>:bounds.size CABasicAnimation dur=0.3 tf=(0.42,0,0.58,1)", "_UIHostingView<ModifiedContent<LazyView<Root>, RootModifier>>:position CABasicAnimation dur=0.3 tf=(0.42,0,0.58,1)"] otherAnim=[]
// IR13 landscapeRight s3: window=(0,0,844,390) rep=(262,135,200,100) chainAnim=[] otherAnim=[]
// IR13 portrait: 3 distinct states
// IR13 portrait s1: window=(0,0,844,390) rep=(262,135,200,100) chainAnim=[] otherAnim=[]
// IR13 portrait s2: window=(0,0,390,844) rep=(35,378.67,200,100) chainAnim=["UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>>:position CABasicAnimation dur=0.3 tf=(0.42,0,0.58,1)", "_UIHostingView<ModifiedContent<LazyView<Root>, RootModifier>>:bounds.size CABasicAnimation dur=0.3 tf=(0.42,0,0.58,1)", "_UIHostingView<ModifiedContent<LazyView<Root>, RootModifier>>:position CABasicAnimation dur=0.3 tf=(0.42,0,0.58,1)"] otherAnim=[]
// IR13 portrait s3: window=(0,0,390,844) rep=(35,378.67,200,100) chainAnim=[] otherAnim=[]
// == done
//
// OUTPUT, iPad (A16), verbatim:
// device=iPad model=iPad
// === IR0
// IR0 makeCoordinator
// IR0 makeUIView super=false window=false
// IR0 didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR0 updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR0b makeCoordinator
// IR0b makeUIView super=false window=false
// IR0b didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR0b updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR0 sizeThatFits 820xinf
// IR0b sizeThatFits 200x100
// IR0 sizeThatFits 820x992.9
// IR0 didMoveToWindow window=true
// IR0b didMoveToWindow window=true
// window=(0,0,820,1180) insets=UIEdgeInsets(top: 32.0, left: 0.0, bottom: 20.0, right: 0.0) scale=2.0
// IR0 after bump
//   IR0 chain:
//     PV f=(0,32,820,993) b=820x993 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> f=(0,32,820,993) b=820x993 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIHostingView<ModifiedContent<LazyView<Root>, RootModifier>> f=(0,0,820,1180) b=820x1180 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//   IR0 chain:
//     PV f=(310,1033,200,100) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> f=(310,1033,200,100) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIHostingView<ModifiedContent<LazyView<Root>, RootModifier>> f=(0,0,820,1180) b=820x1180 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
// === IR1
// IR0 updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true anim=false
// IR0b updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true anim=false
// IR0 sizeThatFits 820xinf
// IR0b sizeThatFits 200x100
// IR0 sizeThatFits 820x992.9
// IR0b dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true
// IR0 dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true
// IR0b didMoveToWindow window=false
// IR0 didMoveToWindow window=false
// IR0 didMoveToSuperview super=nil window=false
// IR0b didMoveToSuperview super=nil window=false
// window=(0,0,820,1180) insets=UIEdgeInsets(top: 32.0, left: 0.0, bottom: 20.0, right: 0.0) scale=2.0
// IR1 phase=initial Pod[make=1 update=1 fits=3] Str[make=1 update=1 fits=3] Eq[make=1 update=1 fits=3] EqW[make=1 update=1 fits=3] NonEq[make=1 update=1 fits=3] Ref[make=1 update=1 fits=3] RefNew[make=1 update=1 fits=3] Closure[make=1 update=1 fits=3] Env[make=1 update=1 fits=3] None[make=1 update=1 fits=3]
// IR1 phase=parentRerender Pod[make=0 update=0 fits=0] Str[make=0 update=0 fits=0] Eq[make=0 update=0 fits=0] EqW[make=0 update=0 fits=0] NonEq[make=0 update=0 fits=0] Ref[make=0 update=0 fits=0] RefNew[make=0 update=1 fits=3] Closure[make=0 update=0 fits=0] Env[make=0 update=0 fits=0] None[make=0 update=0 fits=0]
// IR1 phase=siblingState Pod[make=0 update=0 fits=0] Str[make=0 update=0 fits=0] Eq[make=0 update=0 fits=0] EqW[make=0 update=0 fits=0] NonEq[make=0 update=0 fits=0] Ref[make=0 update=0 fits=0] RefNew[make=0 update=0 fits=0] Closure[make=0 update=0 fits=0] Env[make=0 update=0 fits=0] None[make=0 update=0 fits=0]
// IR1 phase=resize200to300 Pod[make=0 update=0 fits=3] Str[make=0 update=0 fits=3] Eq[make=0 update=0 fits=3] EqW[make=0 update=0 fits=3] NonEq[make=0 update=0 fits=3] Ref[make=0 update=0 fits=3] RefNew[make=0 update=1 fits=3] Closure[make=0 update=0 fits=3] Env[make=0 update=0 fits=3] None[make=0 update=0 fits=3]
// IR1 phase=changePodField Pod[make=0 update=1 fits=3] Str[make=0 update=0 fits=0] Eq[make=0 update=0 fits=0] EqW[make=0 update=0 fits=0] NonEq[make=0 update=0 fits=0] Ref[make=0 update=0 fits=0] RefNew[make=0 update=1 fits=3] Closure[make=0 update=0 fits=0] Env[make=0 update=0 fits=0] None[make=0 update=0 fits=0]
// IR1 phase=changeStringField Pod[make=0 update=0 fits=0] Str[make=0 update=1 fits=3] Eq[make=0 update=0 fits=0] EqW[make=0 update=0 fits=0] NonEq[make=0 update=0 fits=0] Ref[make=0 update=0 fits=0] RefNew[make=0 update=1 fits=3] Closure[make=0 update=0 fits=0] Env[make=0 update=0 fits=0] None[make=0 update=0 fits=0]
// IR1 phase=changeEquatableField Pod[make=0 update=0 fits=0] Str[make=0 update=0 fits=0] Eq[make=0 update=1 fits=3] EqW[make=0 update=0 fits=0] NonEq[make=0 update=0 fits=0] Ref[make=0 update=0 fits=0] RefNew[make=0 update=1 fits=3] Closure[make=0 update=0 fits=0] Env[make=0 update=0 fits=0] None[make=0 update=0 fits=0]
// IR1 phase=changeEquatableWrappedField Pod[make=0 update=0 fits=0] Str[make=0 update=0 fits=0] Eq[make=0 update=0 fits=0] EqW[make=0 update=1 fits=3] NonEq[make=0 update=0 fits=0] Ref[make=0 update=0 fits=0] RefNew[make=0 update=1 fits=3] Closure[make=0 update=0 fits=0] Env[make=0 update=0 fits=0] None[make=0 update=0 fits=0]
// IR1 phase=changeNonEquatableField Pod[make=0 update=0 fits=0] Str[make=0 update=0 fits=0] Eq[make=0 update=0 fits=0] EqW[make=0 update=0 fits=0] NonEq[make=0 update=1 fits=3] Ref[make=0 update=0 fits=0] RefNew[make=0 update=1 fits=3] Closure[make=0 update=0 fits=0] Env[make=0 update=0 fits=0] None[make=0 update=0 fits=0]
// IR1 phase=colorSchemeDark Pod[make=0 update=0 fits=0] Str[make=0 update=0 fits=0] Eq[make=0 update=0 fits=0] EqW[make=0 update=0 fits=0] NonEq[make=0 update=0 fits=0] Ref[make=0 update=0 fits=0] RefNew[make=0 update=1 fits=3] Closure[make=0 update=0 fits=0] Env[make=0 update=1 fits=3] None[make=0 update=0 fits=0]
// IR1 phase=dynamicTypeXXXL Pod[make=0 update=0 fits=1] Str[make=0 update=0 fits=1] Eq[make=0 update=0 fits=1] EqW[make=0 update=0 fits=1] NonEq[make=0 update=0 fits=1] Ref[make=0 update=0 fits=1] RefNew[make=0 update=1 fits=3] Closure[make=0 update=0 fits=1] Env[make=0 update=0 fits=1] None[make=0 update=0 fits=1]
// IR1 phase=parentRerenderAfterAll Pod[make=0 update=0 fits=2] Str[make=0 update=0 fits=2] Eq[make=0 update=0 fits=2] EqW[make=0 update=0 fits=2] NonEq[make=0 update=0 fits=2] Ref[make=0 update=0 fits=2] RefNew[make=0 update=1 fits=3] Closure[make=0 update=0 fits=2] Env[make=0 update=0 fits=2] None[make=0 update=0 fits=2]
// === IR2
// window=(0,0,820,1180) insets=UIEdgeInsets(top: 32.0, left: 0.0, bottom: 20.0, right: 0.0) scale=2.0
// IR2 [default 100x40 in 300x60] proposal=300x60 intrinsic=100x40 hug=250.0/250.0 comp=750.0/750.0 fixedSize=false -> view=300x60
// IR2 [hug249] proposal=300x60 intrinsic=100x40 hug=249.0/249.0 comp=750.0/750.0 fixedSize=false -> view=300x60
// IR2 [hug250] proposal=300x60 intrinsic=100x40 hug=250.0/250.0 comp=750.0/750.0 fixedSize=false -> view=300x60
// IR2 [hug251] proposal=300x60 intrinsic=100x40 hug=251.0/251.0 comp=750.0/750.0 fixedSize=false -> view=300x60
// IR2 [hug260] proposal=300x60 intrinsic=100x40 hug=260.0/260.0 comp=750.0/750.0 fixedSize=false -> view=300x60
// IR2 [hug265] proposal=300x60 intrinsic=100x40 hug=265.0/265.0 comp=750.0/750.0 fixedSize=false -> view=300x60
// IR2 [hug1] proposal=300x60 intrinsic=100x40 hug=1.0/1.0 comp=750.0/750.0 fixedSize=false -> view=300x60
// IR2 [hug300] proposal=300x60 intrinsic=100x40 hug=300.0/300.0 comp=750.0/750.0 fixedSize=false -> view=300x60
// IR2 [hug500] proposal=300x60 intrinsic=100x40 hug=500.0/500.0 comp=750.0/750.0 fixedSize=false -> view=300x60
// IR2 [hug749] proposal=300x60 intrinsic=100x40 hug=749.0/749.0 comp=750.0/750.0 fixedSize=false -> view=300x60
// IR2 [hug750] proposal=300x60 intrinsic=100x40 hug=750.0/750.0 comp=750.0/750.0 fixedSize=false -> view=100x40
// IR2 [hug751] proposal=300x60 intrinsic=100x40 hug=751.0/751.0 comp=750.0/750.0 fixedSize=false -> view=100x40
// IR2 [hug1000] proposal=300x60 intrinsic=100x40 hug=1000.0/1000.0 comp=750.0/750.0 fixedSize=false -> view=100x40
// IR2 [noIntrinsic both] proposal=300x60 intrinsic=-1x-1 hug=250.0/250.0 comp=750.0/750.0 fixedSize=false -> view=300x60
// IR2 [noIntrinsic width] proposal=300x60 intrinsic=-1x40 hug=250.0/250.0 comp=750.0/750.0 fixedSize=false -> view=300x60
// IR2 [noIntrinsic height] proposal=300x60 intrinsic=100x-1 hug=250.0/250.0 comp=750.0/750.0 fixedSize=false -> view=300x60
// IR2 [fixedSize default] proposal=300x60 intrinsic=100x40 hug=250.0/250.0 comp=750.0/750.0 fixedSize=true -> view=100x40
// IR2 [fixedSize noIntrinsic] proposal=300x60 intrinsic=-1x-1 hug=250.0/250.0 comp=750.0/750.0 fixedSize=true -> view=0x0
// IR2 [fixedSize hug1] proposal=300x60 intrinsic=100x40 hug=1.0/1.0 comp=750.0/750.0 fixedSize=true -> view=100x40
// IR2 [squeeze 50x20 comp740] proposal=50x20 intrinsic=100x40 hug=250.0/250.0 comp=740.0/740.0 fixedSize=false -> view=50x20
// IR2 [squeeze 50x20 comp745] proposal=50x20 intrinsic=100x40 hug=250.0/250.0 comp=745.0/745.0 fixedSize=false -> view=50x20
// IR2 [squeeze 50x20 comp750] proposal=50x20 intrinsic=100x40 hug=250.0/250.0 comp=750.0/750.0 fixedSize=false -> view=100x40
// IR2 [squeeze 50x20 comp751] proposal=50x20 intrinsic=100x40 hug=250.0/250.0 comp=751.0/751.0 fixedSize=false -> view=100x40
// IR2 [squeeze 50x20 comp1000] proposal=50x20 intrinsic=100x40 hug=250.0/250.0 comp=1000.0/1000.0 fixedSize=false -> view=100x40
// IR2 [squeeze 50x20 comp250] proposal=50x20 intrinsic=100x40 hug=250.0/250.0 comp=250.0/250.0 fixedSize=false -> view=50x20
// IR2 [squeeze 50x20 fixedSize comp740] proposal=50x20 intrinsic=100x40 hug=250.0/250.0 comp=740.0/740.0 fixedSize=true -> view=100x40
// IR2 [control label] proposal=300x60 intrinsic=159x20.5 hug=250.0/250.0 comp=750.0/750.0 fixedSize=false -> view=300x60
// IR2 [control button] proposal=300x60 intrinsic=46x30 hug=250.0/250.0 comp=750.0/750.0 fixedSize=false -> view=300x60
// IR2 [control field] proposal=300x60 intrinsic=64.5x34 hug=250.0/250.0 comp=750.0/750.0 fixedSize=false -> view=300x60
// IR2 [control switch] proposal=300x60 intrinsic=61x28 hug=750.0/750.0 comp=750.0/750.0 fixedSize=false -> view=63x28
// IR2 [control slider] proposal=300x60 intrinsic=-1x34 hug=250.0/750.0 comp=750.0/750.0 fixedSize=false -> view=300x34
// IR2 [control spinner] proposal=300x60 intrinsic=20x20 hug=750.0/750.0 comp=750.0/750.0 fixedSize=false -> view=20x20
// IR2 [control image] proposal=300x60 intrinsic=22x20 hug=250.0/250.0 comp=750.0/750.0 fixedSize=false -> view=300x61
// IR2 [control textview] proposal=300x60 intrinsic=-1x-1 hug=250.0/250.0 comp=750.0/750.0 fixedSize=false -> view=300x60
// IR2 [control scrollview] proposal=300x60 intrinsic=-1x-1 hug=250.0/250.0 comp=750.0/750.0 fixedSize=false -> view=300x60
// IR2 [control label squeeze 50x20] proposal=50x20 intrinsic=159x20.5 hug=250.0/250.0 comp=750.0/750.0 fixedSize=false -> view=159x20.5
// IR2 [control label fixedSize] proposal=300x60 intrinsic=159x20.5 hug=250.0/250.0 comp=750.0/750.0 fixedSize=true -> view=159x20.5
// IR2 [control button fixedSize] proposal=300x60 intrinsic=46x30 hug=250.0/250.0 comp=750.0/750.0 fixedSize=true -> view=46x30
// IR2 [control slider fixedSize] proposal=300x60 intrinsic=-1x34 hug=250.0/750.0 comp=750.0/750.0 fixedSize=true -> view=0x34
// === IR3A
// IR3a-A makeCoordinator
// IR3a-A makeUIView super=false window=false
// IR3a-A didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR3a-A updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR3a-C makeCoordinator
// IR3a-C makeUIView super=false window=false
// IR3a-C didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR3a-C updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR3a-A sizeThatFits 820xinf
// IR3a-C sizeThatFits 820xinf
// IR3a-C sizeThatFits 820x0
// IR3a-A sizeThatFits 820x0
// IR3a-A sizeThatFits 820x560
// IR3a-C sizeThatFits 820x560
// IR3a-A didMoveToWindow window=true
// IR3a-C didMoveToWindow window=true
// window=(0,0,820,1180) insets=UIEdgeInsets(top: 32.0, left: 0.0, bottom: 20.0, right: 0.0) scale=2.0
// IR3a-A updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true anim=false
// IR3a-B makeCoordinator
// IR3a-B makeUIView super=false window=false
// IR3a-B didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR3a-B updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR3a-B sizeThatFits 820xinf
// IR3a-B sizeThatFits 820x0
// IR3a-B sizeThatFits 820x560
// IR3a-A dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true
// IR3a-B didMoveToWindow window=true
// IR3a-A didMoveToWindow window=false
// IR3a-A didMoveToSuperview super=nil window=false
// IR3a --- now removing C
// IR3a-C updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true anim=false
// IR3a-B sizeThatFits 820x1128
// IR3a-C dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true
// IR3a-C didMoveToWindow window=false
// IR3a-C didMoveToSuperview super=nil window=false
// === IR3B
// IR3a-B updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true anim=false
// IR3b makeCoordinator
// IR3b makeUIView super=false window=false
// IR3b didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR3b updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR3b sizeThatFits 820x1128
// IR3a-B dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true
// IR3b didMoveToWindow window=true
// IR3a-B didMoveToWindow window=false
// IR3a-B didMoveToSuperview super=nil window=false
// window=(0,0,820,1180) insets=UIEdgeInsets(top: 32.0, left: 0.0, bottom: 20.0, right: 0.0) scale=2.0
// IR3b updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true anim=false
// IR3b makeCoordinator
// IR3b makeUIView super=false window=false
// IR3b didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR3b updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR3b sizeThatFits 820x1128
// IR3b dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true
// IR3b didMoveToWindow window=true
// IR3b didMoveToWindow window=false
// IR3b didMoveToSuperview super=nil window=false
// === IR3C
// IR3b updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true anim=false
// IR3b dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true
// IR3b didMoveToWindow window=false
// IR3b didMoveToSuperview super=nil window=false
// window=(0,0,820,1180) insets=UIEdgeInsets(top: 32.0, left: 0.0, bottom: 20.0, right: 0.0) scale=2.0
// IR3c top: make:IR3c-0 make:IR3c-1 make:IR3c-10 make:IR3c-2 make:IR3c-3 make:IR3c-4 make:IR3c-5 make:IR3c-6 make:IR3c-7 make:IR3c-8 make:IR3c-9
// IR3c scrolledToBottom: make:IR3c-11 make:IR3c-12 make:IR3c-13 make:IR3c-14 make:IR3c-15 make:IR3c-16 make:IR3c-17 make:IR3c-18 make:IR3c-19 make:IR3c-20 make:IR3c-21 make:IR3c-22 make:IR3c-23 make:IR3c-24 make:IR3c-25 make:IR3c-26 make:IR3c-27 make:IR3c-28 make:IR3c-29 make:IR3c-30 make:IR3c-31 make:IR3c-32 make:IR3c-33 make:IR3c-34 make:IR3c-35 make:IR3c-36 make:IR3c-37 make:IR3c-38 make:IR3c-39
// IR3c backToTop:
// IR3c twoSecondsLater:
// === IR3D
// window=(0,0,820,1180) insets=UIEdgeInsets(top: 32.0, left: 0.0, bottom: 20.0, right: 0.0) scale=2.0
// IR3d makeCoordinator
// IR3d makeUIView super=false window=false
// IR3d didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR3d updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR3d sizeThatFits 820x1128
// IR3d didMoveToWindow window=true
// IR3d --- hiding the second window and dropping it
// IR3d didMoveToWindow window=false
// IR3d dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR3d didMoveToSuperview super=nil window=false
// === IR4
// IR4-hidden makeCoordinator
// IR4-hidden makeUIView super=false window=false
// IR4-hidden didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR4-hidden updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR4-op0 makeCoordinator
// IR4-op0 makeUIView super=false window=false
// IR4-op0 didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR4-op0 updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR4-op05 makeCoordinator
// IR4-op05 makeUIView super=false window=false
// IR4-op05 didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR4-op05 updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR4-w0 makeCoordinator
// IR4-w0 makeUIView super=false window=false
// IR4-w0 didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR4-w0 updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR4-hidden sizeThatFits 820xinf
// IR4-op0 sizeThatFits 820xinf
// IR4-op0 sizeThatFits 820x0
// IR4-hidden sizeThatFits 820x0
// IR4-op05 sizeThatFits 820xinf
// IR4-op05 sizeThatFits 820x0
// IR4-w0 sizeThatFits 0xinf
// IR4-w0 sizeThatFits 0x0
// IR4-hidden sizeThatFits 820x276
// IR4-op0 sizeThatFits 820x276
// IR4-op05 sizeThatFits 820x276
// IR4-w0 sizeThatFits 0x276
// IR4-op0 didMoveToWindow window=true
// IR4-op05 didMoveToWindow window=true
// IR4-w0 didMoveToWindow window=true
// window=(0,0,820,1180) insets=UIEdgeInsets(top: 32.0, left: 0.0, bottom: 20.0, right: 0.0) scale=2.0
// IR4 probe views in a window: 3
//   IR4-op0 chain:
//     PV f=(0,316,820,276) b=820x276 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> f=(0,316,820,276) b=820x276 clips=false r=0 curve=continuous mask=false a=0 hidden=false ui=true
//     _UIHostingView<ModifiedContent<LazyView<Root>, RootModifier>> f=(0,0,820,1180) b=820x1180 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//   IR4-op05 chain:
//     PV f=(0,600,820,276) b=820x276 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> f=(0,600,820,276) b=820x276 clips=false r=0 curve=continuous mask=false a=0.5 hidden=false ui=true
//     _UIHostingView<ModifiedContent<LazyView<Root>, RootModifier>> f=(0,0,820,1180) b=820x1180 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//   IR4-w0 chain:
//     PV f=(350,884,120,276) b=120x276 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> f=(350,884,120,276) b=120x276 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIHostingView<ModifiedContent<LazyView<Root>, RootModifier>> f=(0,0,820,1180) b=820x1180 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
// === IR5A
// IR4-hidden updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR4-op0 updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true anim=false
// IR4-op05 updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true anim=false
// IR4-w0 updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true anim=false
// IR5a makeCoordinator
// IR5a makeUIView super=false window=false
// IR5a didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR5a updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR5a sizeThatFits 200x100
// IR4-w0 dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true
// IR4-op05 dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true
// IR4-op0 dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true
// IR4-hidden dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR4-hidden didMoveToSuperview super=nil window=false
// IR5a didMoveToWindow window=true
// IR4-w0 didMoveToWindow window=false
// IR4-op05 didMoveToWindow window=false
// IR4-op0 didMoveToWindow window=false
// IR4-op0 didMoveToSuperview super=nil window=false
// IR4-op05 didMoveToSuperview super=nil window=false
// IR4-w0 didMoveToSuperview super=nil window=false
// window=(0,0,820,1180) insets=UIEdgeInsets(top: 32.0, left: 0.0, bottom: 20.0, right: 0.0) scale=2.0
//   IR5a chain:
//     PV f=(310,546,200,100) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> f=(310,546,200,100) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIInheritedView f=(310,546,200,100) b=200x100 clips=true r=12 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIHostingView<ModifiedContent<LazyView<Root>, RootModifier>> f=(0,0,820,1180) b=820x1180 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
// === IR5B
// IR5a updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true anim=false
// IR5b makeCoordinator
// IR5b makeUIView super=false window=false
// IR5b didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR5b updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR5b sizeThatFits 200x100
// IR5a dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true
// IR5b didMoveToWindow window=true
// IR5a didMoveToWindow window=false
// IR5a didMoveToSuperview super=nil window=false
// window=(0,0,820,1180) insets=UIEdgeInsets(top: 32.0, left: 0.0, bottom: 20.0, right: 0.0) scale=2.0
//   IR5b chain:
//     PV f=(310,546,200,100) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> f=(310,546,200,100) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIInheritedView f=(310,546,200,100) b=200x100 clips=true r=12 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIHostingView<ModifiedContent<LazyView<Root>, RootModifier>> f=(0,0,820,1180) b=820x1180 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
// === IR5C
// IR5b updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true anim=false
// IR5c makeCoordinator
// IR5c makeUIView super=false window=false
// IR5c didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR5c updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR5c sizeThatFits 200x100
// IR5b dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true
// IR5c didMoveToWindow window=true
// IR5b didMoveToWindow window=false
// IR5b didMoveToSuperview super=nil window=false
// window=(0,0,820,1180) insets=UIEdgeInsets(top: 32.0, left: 0.0, bottom: 20.0, right: 0.0) scale=2.0
//   IR5c chain:
//     PV f=(310,546,200,100) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> f=(310,546,200,100) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIInheritedView f=(310,546,200,100) b=200x100 clips=true r=0 curve=circular mask=false a=1 hidden=false ui=true
//     _UIHostingView<ModifiedContent<LazyView<Root>, RootModifier>> f=(0,0,820,1180) b=820x1180 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
// === IR5D
// IR5c updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true anim=false
// IR5d makeCoordinator
// IR5d makeUIView super=false window=false
// IR5d didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR5d updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR5d sizeThatFits 200x100
// IR5c dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true
// IR5d didMoveToWindow window=true
// IR5c didMoveToWindow window=false
// IR5c didMoveToSuperview super=nil window=false
// window=(0,0,820,1180) insets=UIEdgeInsets(top: 32.0, left: 0.0, bottom: 20.0, right: 0.0) scale=2.0
//   IR5d chain:
//     PV f=(320,566,200,100) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> f=(320,566,200,100) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIInheritedView f=(320,566,200,100) b=200x100 clips=true r=12 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIHostingView<ModifiedContent<LazyView<Root>, RootModifier>> f=(0,0,820,1180) b=820x1180 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
// === IR5E
// IR5d updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true anim=false
// IR5e makeCoordinator
// IR5e makeUIView super=false window=false
// IR5e didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR5e updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR5e sizeThatFits 200x100
// IR5d dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true
// IR5e didMoveToWindow window=true
// IR5d didMoveToWindow window=false
// IR5d didMoveToSuperview super=nil window=false
// window=(0,0,820,1180) insets=UIEdgeInsets(top: 32.0, left: 0.0, bottom: 20.0, right: 0.0) scale=2.0
//   IR5e chain:
//     PV f=(360,571,100,50) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> f=(360,571,100,50) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIInheritedView f=(360,571,100,50) b=200x100 clips=true r=12 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIInheritedView f=(360,571,100,50) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true T=(0.5,0,0,0.5,0,0) L3=(0.5,0,0,0.5,0,0)
//     _UIHostingView<ModifiedContent<LazyView<Root>, RootModifier>> f=(0,0,820,1180) b=820x1180 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
// === IR5F
// IR5e updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true anim=false
// IR5f makeCoordinator
// IR5f makeUIView super=false window=false
// IR5f didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR5f updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR5f sizeThatFits 200x100
// IR5e dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true
// IR5f didMoveToWindow window=true
// IR5e didMoveToWindow window=false
// IR5e didMoveToSuperview super=nil window=false
// window=(0,0,820,1180) insets=UIEdgeInsets(top: 32.0, left: 0.0, bottom: 20.0, right: 0.0) scale=2.0
//   IR5f chain:
//     PV f=(298.4,502.7,223.21,186.6) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> f=(298.4,502.7,223.21,186.6) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIInheritedView f=(298.4,502.7,223.21,186.6) b=200x100 clips=true r=12 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIInheritedView f=(298.4,502.7,223.21,186.6) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true T=(0.87,0.5,-0.5,0.87,0,0) L3=(0.87,0.5,-0.5,0.87,0,0)
//     _UIHostingView<ModifiedContent<LazyView<Root>, RootModifier>> f=(0,0,820,1180) b=820x1180 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
// === IR5G
// IR5f updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true anim=false
// IR5g makeCoordinator
// IR5g makeUIView super=false window=false
// IR5g didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR5g updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR5g sizeThatFits 200x100
// IR5f dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true
// IR5g didMoveToWindow window=true
// IR5f didMoveToWindow window=false
// IR5f didMoveToSuperview super=nil window=false
// window=(0,0,820,1180) insets=UIEdgeInsets(top: 32.0, left: 0.0, bottom: 20.0, right: 0.0) scale=2.0
//   IR5g chain:
//     PV f=(310,546,200,100) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> f=(310,546,200,100) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIInheritedView f=(310,546,200,100) b=200x100 clips=true r=12 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIInheritedView f=(310,546,200,100) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true shadow=1,r8
//     _UIHostingView<ModifiedContent<LazyView<Root>, RootModifier>> f=(0,0,820,1180) b=820x1180 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
// === IR5H
// IR5g updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true anim=false
// IR5h makeCoordinator
// IR5h makeUIView super=false window=false
// IR5h didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR5h updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR5h sizeThatFits 820x200
// IR5g dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true
// IR5h didMoveToWindow window=true
// IR5g didMoveToWindow window=false
// IR5g didMoveToSuperview super=nil window=false
// window=(0,0,820,1180) insets=UIEdgeInsets(top: 32.0, left: 0.0, bottom: 20.0, right: 0.0) scale=2.0
// IR5h offset=0
//   IR5h chain:
//     PV f=(0,332,820,200) b=820x200 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> f=(0,332,820,200) b=820x200 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIInheritedView f=(0,332,820,200) b=820x200 clips=true r=12 curve=continuous mask=false a=1 hidden=false ui=true
//     PlatformGroupContainer f=(0,32,820,2000) b=820x2000 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     HostingScrollView f=(0,0,820,1180) b=820x1180 clips=true r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     PlatformContainer f=(0,0,820,1180) b=820x1180 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIHostingView<ModifiedContent<LazyView<Root>, RootModifier>> f=(0,0,820,1180) b=820x1180 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
// IR5h offset=150
//   IR5h chain:
//     PV f=(0,182,820,200) b=820x200 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> f=(0,182,820,200) b=820x200 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIInheritedView f=(0,182,820,200) b=820x200 clips=true r=12 curve=continuous mask=false a=1 hidden=false ui=true
//     PlatformGroupContainer f=(0,-118,820,2000) b=820x2000 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     HostingScrollView f=(0,0,820,1180) b=820x1180 clips=true r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     PlatformContainer f=(0,0,820,1180) b=820x1180 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIHostingView<ModifiedContent<LazyView<Root>, RootModifier>> f=(0,0,820,1180) b=820x1180 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
// IR5h offset=380
//   IR5h chain:
//     PV f=(0,-48,820,200) b=820x200 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> f=(0,-48,820,200) b=820x200 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIInheritedView f=(0,-48,820,200) b=820x200 clips=true r=12 curve=continuous mask=false a=1 hidden=false ui=true
//     PlatformGroupContainer f=(0,-348,820,2000) b=820x2000 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     HostingScrollView f=(0,0,820,1180) b=820x1180 clips=true r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     PlatformContainer f=(0,0,820,1180) b=820x1180 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIHostingView<ModifiedContent<LazyView<Root>, RootModifier>> f=(0,0,820,1180) b=820x1180 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
// === IR5I
// IR5h updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true anim=false
// IR5i makeCoordinator
// IR5i makeUIView super=false window=false
// IR5i didMoveToSuperview super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false
// IR5i updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=false anim=false
// IR5i sizeThatFits 200x100
// IR5h dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true
// IR5i didMoveToWindow window=true
// IR5h didMoveToWindow window=false
// IR5h didMoveToSuperview super=nil window=false
// window=(0,0,820,1180) insets=UIEdgeInsets(top: 32.0, left: 0.0, bottom: 20.0, right: 0.0) scale=2.0
//   IR5i chain:
//     PV f=(310,546,200,100) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> f=(310,546,200,100) b=200x100 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
//     _UIInheritedView f=(360,546,100,100) b=100x100 clips=true r=50 curve=circular mask=false a=1 hidden=false ui=true
//     _UIHostingView<ModifiedContent<LazyView<Root>, RootModifier>> f=(0,0,820,1180) b=820x1180 clips=false r=0 curve=continuous mask=false a=1 hidden=false ui=true
// === IR6A
// IR5i updateUIView value=0 super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true anim=false
// IR5i dismantleUIView super=UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>> window=true
// IR5i didMoveToWindow window=false
// IR5i didMoveToSuperview super=nil window=false
// window=(0,0,820,1180) insets=UIEdgeInsets(top: 32.0, left: 0.0, bottom: 20.0, right: 0.0) scale=2.0
// IR6A scroller frame=(310,496,200,200) safe=UIEdgeInsets(top: 0.0, left: 0.0, bottom: 0.0, right: 0.0) adjusted=UIEdgeInsets(top: 0.0, left: 0.0, bottom: 0.0, right: 0.0) offset=(0.0, 0.0) behavior=0
// === IR6B
// window=(0,0,820,1180) insets=UIEdgeInsets(top: 32.0, left: 0.0, bottom: 20.0, right: 0.0) scale=2.0
// IR6B scroller frame=(0,0,820,1180) safe=UIEdgeInsets(top: 32.0, left: 0.0, bottom: 20.0, right: 0.0) adjusted=UIEdgeInsets(top: 32.0, left: 0.0, bottom: 20.0, right: 0.0) offset=(0.0, -32.0) behavior=0
// === IR6C
// window=(0,0,820,1180) insets=UIEdgeInsets(top: 32.0, left: 0.0, bottom: 20.0, right: 0.0) scale=2.0
// IR6c offset=0 scroller frame=(0,32,820,200) safe=UIEdgeInsets(top: 0.0, left: 0.0, bottom: 0.0, right: 0.0) adjusted=UIEdgeInsets(top: 0.0, left: 0.0, bottom: 0.0, right: 0.0) offset=(0.0, 0.0) behavior=0
// IR6c offset=0 swiftuiScroller frame=(0,0,820,1180) safe=UIEdgeInsets(top: 32.0, left: 0.0, bottom: 20.0, right: 0.0) adjusted=UIEdgeInsets(top: 32.0, left: 0.0, bottom: 20.0, right: 0.0) offset=(0.0, -32.0) behavior=0
// IR6c offset=40 scroller frame=(0,-8,820,200) safe=UIEdgeInsets(top: 0.0, left: 0.0, bottom: 0.0, right: 0.0) adjusted=UIEdgeInsets(top: 0.0, left: 0.0, bottom: 0.0, right: 0.0) offset=(0.0, 0.0) behavior=0
// IR6c offset=40 swiftuiScroller frame=(0,0,820,1180) safe=UIEdgeInsets(top: 32.0, left: 0.0, bottom: 20.0, right: 0.0) adjusted=UIEdgeInsets(top: 32.0, left: 0.0, bottom: 20.0, right: 0.0) offset=(0.0, 8.0) behavior=0
// IR6c offset=120 scroller frame=(0,-88,820,200) safe=UIEdgeInsets(top: 0.0, left: 0.0, bottom: 0.0, right: 0.0) adjusted=UIEdgeInsets(top: 0.0, left: 0.0, bottom: 0.0, right: 0.0) offset=(0.0, 0.0) behavior=0
// IR6c offset=120 swiftuiScroller frame=(0,0,820,1180) safe=UIEdgeInsets(top: 32.0, left: 0.0, bottom: 20.0, right: 0.0) adjusted=UIEdgeInsets(top: 32.0, left: 0.0, bottom: 20.0, right: 0.0) offset=(0.0, 88.0) behavior=0
// === IR6D
// window=(0,0,820,1180) insets=UIEdgeInsets(top: 32.0, left: 0.0, bottom: 20.0, right: 0.0) scale=2.0
// IR6D scroller frame=(0,32,820,1070) safe=UIEdgeInsets(top: 0.0, left: 0.0, bottom: 0.0, right: 0.0) adjusted=UIEdgeInsets(top: 0.0, left: 0.0, bottom: 0.0, right: 0.0) offset=(0.0, 0.0) behavior=0
// === IR6E
// window=(0,0,820,1180) insets=UIEdgeInsets(top: 32.0, left: 0.0, bottom: 20.0, right: 0.0) scale=2.0
// IR6E scroller frame=(0,0,820,1180) safe=UIEdgeInsets(top: 32.0, left: 0.0, bottom: 20.0, right: 0.0) adjusted=UIEdgeInsets(top: 32.0, left: 0.0, bottom: 20.0, right: 0.0) offset=(0.0, -32.0) behavior=0
// === IR7A
// IR7 initial make scheme=light enabled=true dir=ltr dts=large txAnim=false | trait style=1 effDir=0 cat=UICTContentSizeCategoryL uiEnabled=true
// IR7 initial update scheme=light enabled=true dir=ltr dts=large txAnim=false | trait style=1 effDir=0 cat=UICTContentSizeCategoryL uiEnabled=true
// window=(0,0,820,1180) insets=UIEdgeInsets(top: 32.0, left: 0.0, bottom: 20.0, right: 0.0) scale=2.0
// IR7 --- phase=initial (make above)
// IR7 dark update scheme=dark enabled=true dir=ltr dts=large txAnim=false | trait style=2 effDir=0 cat=UICTContentSizeCategoryL uiEnabled=true
// IR7 disabled update scheme=dark enabled=false dir=ltr dts=large txAnim=false | trait style=2 effDir=0 cat=UICTContentSizeCategoryL uiEnabled=true
// IR7 rtl update scheme=dark enabled=false dir=rtl dts=large txAnim=false | trait style=2 effDir=1 cat=UICTContentSizeCategoryL uiEnabled=true
// IR7 bigType update scheme=dark enabled=false dir=rtl dts=xxxLarge txAnim=false | trait style=2 effDir=1 cat=UICTContentSizeCategoryXXXL uiEnabled=true
// IR7 valueBump update scheme=dark enabled=false dir=rtl dts=xxxLarge txAnim=false | trait style=2 effDir=1 cat=UICTContentSizeCategoryXXXL uiEnabled=true
// === IR7B
// IR7 valueBump update scheme=dark enabled=false dir=rtl dts=xxxLarge txAnim=false | trait style=2 effDir=1 cat=UICTContentSizeCategoryXXXL uiEnabled=true
// IR7b valueBump update value=0 useAnimate=true txAnim=nil disables=true sync keys=[]
// window=(0,0,820,1180) insets=UIEdgeInsets(top: 32.0, left: 0.0, bottom: 20.0, right: 0.0) scale=2.0
// IR7b withAnimation(easeInOut 0.5)+animate update value=1 useAnimate=true txAnim=BezierAnimation(duration: 0.5, curve: (extension in SwiftUI):SwiftUI.UnitCurve.CubicSolver(ax: 0.52, bx: -0.78, cx: 1.26, ay: -2.0, by: 3.0, cy: 0.0)) disables=false sync keys=[]
// IR7b easeInOut0.5+animate sampled=[] intermediateOpacitySeen=true
// IR7b withAnimation(linear 0.7)+animate update value=2 useAnimate=true txAnim=BezierAnimation(duration: 0.7, curve: (extension in SwiftUI):SwiftUI.UnitCurve.CubicSolver(ax: -2.0, bx: 3.0, cx: 0.0, ay: -2.0, by: 3.0, cy: 0.0)) disables=false sync keys=[]
// IR7b linear0.7+animate sampled=[] intermediateOpacitySeen=true
// IR7b withAnimation(spring 0.5)+animate update value=3 useAnimate=true txAnim=FluidSpringAnimation(response: 0.5, dampingFraction: 1.0, blendDuration: 0.0, delay: 0.0) disables=false sync keys=[]
// IR7b spring0.5+animate sampled=[] intermediateOpacitySeen=true
// IR7b withAnimation(default)+animate update value=4 useAnimate=true txAnim=DefaultAnimation() disables=false sync keys=[]
// IR7b default+animate sampled=[] intermediateOpacitySeen=true
// IR7b noAnimation+animate update value=5 useAnimate=true txAnim=nil disables=false sync keys=[]
// IR7b none+animate sampled=[] intermediateOpacitySeen=false
// IR7b disablesAnimations+animate update value=6 useAnimate=true txAnim=nil disables=true sync keys=[]
// IR7b disablesAnimations+animate sampled=[] intermediateOpacitySeen=false
// IR7b disablesAnimations+animate update value=6 useAnimate=false txAnim=nil disables=false sync keys=[]
// IR7b withAnimation(easeInOut 0.5)+plainWrite update value=7 useAnimate=false txAnim=BezierAnimation(duration: 0.5, curve: (extension in SwiftUI):SwiftUI.UnitCurve.CubicSolver(ax: 0.52, bx: -0.78, cx: 1.26, ay: -2.0, by: 3.0, cy: 0.0)) disables=false sync keys=[]
// IR7b easeInOut0.5+plain sampled=[] intermediateOpacitySeen=false
// IR7b noAnimation+plainWrite update value=8 useAnimate=false txAnim=nil disables=false sync keys=[]
// IR7b none+plain sampled=[] intermediateOpacitySeen=false
// === IR9A
// IR7b noAnimation+plainWrite update value=8 useAnimate=false txAnim=nil disables=false sync keys=[]
// window=(0,0,820,1180) insets=UIEdgeInsets(top: 32.0, left: 0.0, bottom: 20.0, right: 0.0) scale=2.0
// IR9 red view frame=(310,496,200,200)
// IR9 windows=["UIWindow", "UITextEffectsWindow"] topPresented=nil
// IR9 ir9a y=0.1 #ff0000ff #ff0000ff #ff0000ff
// IR9 ir9a y=0.5 #ff0000ff #804480ff #ff0000ff
// IR9 ir9a y=0.9 #ff0000ff #ff0000ff #ff0000ff
// IR9 ir9a outside(window 5,5)=#ffffffff
// === IR9B
// window=(0,0,820,1180) insets=UIEdgeInsets(top: 32.0, left: 0.0, bottom: 20.0, right: 0.0) scale=2.0
// IR9 red view frame=(310,496,200,200)
// IR9 windows=["UIWindow", "UITextEffectsWindow"] topPresented=nil
// IR9 ir9b y=0.1 #ff0000ff #ff0000ff #ff0000ff
// IR9 ir9b y=0.5 #ff0000ff #804480ff #ff0000ff
// IR9 ir9b y=0.9 #ff0000ff #ff0000ff #ff0000ff
// IR9 ir9b outside(window 5,5)=#ffffffff
// === IR9C
// window=(0,0,820,1180) insets=UIEdgeInsets(top: 32.0, left: 0.0, bottom: 20.0, right: 0.0) scale=2.0
// IR9 red view frame=(310,496,200,200)
// IOSurfaceClientSetSurfaceNotify failed e00002c7
// IR9 windows=["UIWindow", "UITextEffectsWindow"] topPresented=PresentationHostingController<AnyView>
// IR9 presented view frame in window=(330,418,160,160) modalPresentationStyle=7
// IR9 ir9c pixel at presented view centre=#34c759ff
// IR9 ir9c y=0.1 #34c759ff #34c759ff #ad0000ff
// IR9 ir9c y=0.5 #fc0000ff #ee0000ff #fc0000ff
// IR9 ir9c y=0.9 #ff0000ff #ff0000ff #ff0000ff
// IR9 ir9c outside(window 5,5)=#ffffffff
// === IR9D
// window=(0,0,820,1180) insets=UIEdgeInsets(top: 32.0, left: 0.0, bottom: 20.0, right: 0.0) scale=2.0
// IR9 red view frame=(310,496,200,200)
// IR9 windows=["UIWindow", "UITextEffectsWindow"] topPresented=PresentationHostingController<AnyView>
// IR9 presented view frame in window=(120,260,580,660) modalPresentationStyle=2
// IR9 ir9d pixel at presented view centre=#34c759ff
// IR9 ir9d y=0.1 #34c759ff #34c759ff #34c759ff
// IR9 ir9d y=0.5 #34c759ff #34c759ff #34c759ff
// IR9 ir9d y=0.9 #34c759ff #34c759ff #34c759ff
// IR9 ir9d outside(window 5,5)=#ccccccff
// === IR9E
// window=(0,0,820,1180) insets=UIEdgeInsets(top: 32.0, left: 0.0, bottom: 20.0, right: 0.0) scale=2.0
// IR9 red view frame=(310,496,200,200)
// IR9 windows=["UIWindow", "UITextEffectsWindow"] topPresented=PlatformAlertController
// IR9 presented view frame in window=(250,520,320,152) modalPresentationStyle=4
// IR9 ir9e pixel at presented view centre=#ff7575ff
// IR9 ir9e y=0.1 #c70000ff #c70000ff #c70000ff
// IR9 ir9e y=0.5 #ff7575ff #ff7575ff #ff7575ff
// IR9 ir9e y=0.9 #bf0000ff #bf0000ff #bf0000ff
// IR9 ir9e outside(window 5,5)=#ccccccff
// === IR9F
// window=(0,0,820,1180) insets=UIEdgeInsets(top: 32.0, left: 0.0, bottom: 20.0, right: 0.0) scale=2.0
// IR9 red view frame=(310,496,200,200)
// IR9 windows=["UIWindow", "UITextEffectsWindow"] topPresented=nil
// IR9 ir9f y=0.1 #ff0000ff #ff0000ff #ff0000ff
// IR9 ir9f y=0.5 #ff0000ff #ff0000ff #ff0000ff
// IR9 ir9f y=0.9 #ff0000ff #ff0000ff #ff0000ff
// IR9 ir9f outside(window 5,5)=#ffffffff
// === IR13
// window=(0,0,820,1180) insets=UIEdgeInsets(top: 32.0, left: 0.0, bottom: 20.0, right: 0.0) scale=2.0
// IR13 before: window=(0,0,820,1180) rep=(250,546,200,100) chainAnim=[] otherAnim=[]
// IR13 landscapeRight geometry request error: Error Domain=UISceneErrorDomain Code=101 "The current windowing mode does not allow for programmatic changes to interface orientation." UserInfo={NSLocalizedDescription=The current windowing mode does not allow for programmatic changes to interface orientation.}
// IR13 landscapeRight: 1 distinct states
// IR13 landscapeRight s1: window=(0,0,820,1180) rep=(250,546,200,100) chainAnim=[] otherAnim=[]
// IR13 portrait geometry request error: Error Domain=UISceneErrorDomain Code=101 "The current windowing mode does not allow for programmatic changes to interface orientation." UserInfo={NSLocalizedDescription=The current windowing mode does not allow for programmatic changes to interface orientation.}
// IR13 portrait: 1 distinct states
// IR13 portrait s1: window=(0,0,820,1180) rep=(250,546,200,100) chainAnim=[] otherAnim=[]
// == done

import SwiftUI
import UIKit

// ---------------------------------------------------------------------------------------------------------------
// helpers

nonisolated(unsafe) var quietLog: [String] = []
nonisolated(unsafe) var phaseName = "initial"
func say(_ s: String) { print(s); fflush(stdout) }
func desc(_ v: AnyObject?) -> String { v.map { String(describing: type(of: $0)) } ?? "nil" }
func n(_ x: CGFloat) -> String { if !x.isFinite { return x.isNaN ? "nan" : (x > 0 ? "inf" : "-inf") }; let r = (Double(x) * 100).rounded() / 100; return r == r.rounded() ? "\(Int(r))" : "\(r)" }
func rect(_ r: CGRect) -> String { "(\(n(r.minX)),\(n(r.minY)),\(n(r.width)),\(n(r.height)))" }
func drainQuiet(_ label: String) {
    say("\(label) \(quietLog.sorted().joined(separator: " "))"); quietLog = []
}

class PV: UIView {
    let name: String
    var intrinsic: CGSize
    let verbose: Bool
    init(name: String, size: CGSize, color: UIColor, verbose: Bool) {
        self.name = name; intrinsic = size; self.verbose = verbose
        super.init(frame: .zero); backgroundColor = color
    }
    required init?(coder: NSCoder) { fatalError() }
    override var intrinsicContentSize: CGSize { intrinsic }
    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        if verbose { say("\(name) didMoveToSuperview super=\(desc(superview)) window=\(window != nil)") }
    }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if verbose { say("\(name) didMoveToWindow window=\(window != nil)") }
    }
}

struct Rep: UIViewRepresentable {
    let tag: String
    var value = 0
    var color: UIColor = .systemTeal
    var size = CGSize(width: 120, height: 40)
    var verbose = true
    final class Coord {
        let tag: String; let verbose: Bool
        init(_ t: String, _ v: Bool) { tag = t; verbose = v; if v { say("\(t) makeCoordinator") } }
    }
    func makeCoordinator() -> Coord { Coord(tag, verbose) }
    func makeUIView(context: Context) -> PV {
        let v = PV(name: tag, size: size, color: color, verbose: verbose)
        if verbose { say("\(tag) makeUIView super=\(v.superview != nil) window=\(v.window != nil)") } else { quietLog.append("make:\(tag)") }
        return v
    }
    func updateUIView(_ v: PV, context: Context) {
        if verbose { say("\(tag) updateUIView value=\(value) super=\(desc(v.superview)) window=\(v.window != nil) anim=\(context.transaction.animation != nil)") }
    }
    static func dismantleUIView(_ v: PV, coordinator: Coord) {
        if coordinator.verbose { say("\(v.name) dismantleUIView super=\(desc(v.superview)) window=\(v.window != nil)") } else { quietLog.append("gone:\(v.name)") }
    }
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: PV, context: Context) -> CGSize? {
        if verbose { say("\(tag) sizeThatFits \(proposal.width.map { n($0) } ?? "nil")x\(proposal.height.map { n($0) } ?? "nil")") }
        return nil
    }
}

func chain(_ v: UIView) -> String {
    var out: [String] = []
    var cur: UIView? = v
    while let c = cur, !(c is UIWindow) {
        let f = c.convert(c.bounds, to: nil)
        var s = "\(type(of: c)) f=\(rect(f)) b=\(n(c.bounds.width))x\(n(c.bounds.height)) clips=\(c.clipsToBounds) r=\(n(c.layer.cornerRadius)) curve=\(c.layer.cornerCurve.rawValue) mask=\(c.layer.mask != nil) a=\(n(c.alpha)) hidden=\(c.isHidden) ui=\(c.isUserInteractionEnabled)"
        if !c.transform.isIdentity { s += " T=(\(n(c.transform.a)),\(n(c.transform.b)),\(n(c.transform.c)),\(n(c.transform.d)),\(n(c.transform.tx)),\(n(c.transform.ty)))" }
        let t3 = c.layer.transform
        if !CATransform3DIsIdentity(t3) { s += " L3=(\(n(t3.m11)),\(n(t3.m12)),\(n(t3.m21)),\(n(t3.m22)),\(n(t3.m41)),\(n(t3.m42)))" }
        if c.layer.shadowOpacity > 0 { s += " shadow=\(n(CGFloat(c.layer.shadowOpacity))),r\(n(c.layer.shadowRadius))" }
        out.append(s)
        if String(describing: type(of: c)).contains("HostingView") { break }
        cur = c.superview
    }
    return out.joined(separator: "\n    ")
}

func find(_ root: UIView, _ pred: (UIView) -> Bool) -> [UIView] {
    var r: [UIView] = []
    if pred(root) { r.append(root) }
    for s in root.subviews { r += find(s, pred) }
    return r
}

@MainActor func keyWindow() -> UIWindow? {
    UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first
}
func sleep(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1_000_000_000)) }

/// A display-link sampler: calls `body` every frame until `seconds` passed, then `done`.
@MainActor final class Ticker: NSObject {
    var link: CADisplayLink?
    var start = CACurrentMediaTime()
    var seconds: Double
    var body: () -> Void
    var done: () -> Void
    init(seconds: Double, body: @escaping () -> Void, done: @escaping () -> Void) {
        self.seconds = seconds; self.body = body; self.done = done
        super.init()
        link = CADisplayLink(target: self, selector: #selector(tick))
        link?.add(to: .main, forMode: .common)
    }
    @objc func tick() {
        body()
        if CACurrentMediaTime() - start > seconds { link?.invalidate(); link = nil; done() }
    }
}

func animRecords(_ l: CALayer) -> [String] {
    var out: [String] = []
    for k in (l.animationKeys() ?? []).sorted() {
        guard let a = l.animation(forKey: k) else { out.append("\(k) nil"); continue }
        var s = "\(k) \(type(of: a)) dur=\(n(CGFloat(a.duration)))"
        if let tf = a.timingFunction {
            var c1 = [Float](repeating: 0, count: 2), c2 = [Float](repeating: 0, count: 2)
            tf.getControlPoint(at: 1, values: &c1); tf.getControlPoint(at: 2, values: &c2)
            s += " tf=(\(n(CGFloat(c1[0]))),\(n(CGFloat(c1[1]))),\(n(CGFloat(c2[0]))),\(n(CGFloat(c2[1]))))"
        }
        if let sp = a as? CASpringAnimation { s += " spring m=\(n(sp.mass)) k=\(n(sp.stiffness)) c=\(n(sp.damping))" }
        out.append(s)
    }
    return out
}

// ---------------------------------------------------------------------------------------------------------------
// the model (an @Observable so a sibling's state is isolated from the parent's body)

@MainActor @Observable final class Model {
    static let shared = Model()
    var n = 0
    var tick = 0
    var sib = 0
    var wide = false
    var show = true
    var show2 = true
    var idv = 0
    var dark = false
    var disabled = false
    var rtl = false
    var big = false
    var v0 = 0
    var v1 = 0
    var v2 = 0
    var v3 = 0
    var v4 = 0
    var lazyTick = 0
    var animateMode = true
    var pop = false
    var sheet = false
    var alert = false
}

struct SibView: View {
    let m = Model.shared
    var body: some View { Text("sib \(m.sib)") }
}

// IR1: six representables, each counting its calls.
@MainActor func countFn(_ k: String) { counts[k, default: 0] += 1 }
nonisolated(unsafe) var counts: [String: Int] = [:]

final class CountView: UIView {
    override var intrinsicContentSize: CGSize { CGSize(width: 20, height: 10) }
}
struct Pod: UIViewRepresentable {
    var a = 1; var b = 2.5
    func makeUIView(context: Context) -> CountView { counts["Pod.make", default: 0] += 1; return CountView() }
    func updateUIView(_ v: CountView, context: Context) { counts["Pod.update", default: 0] += 1 }
    func sizeThatFits(_ p: ProposedViewSize, uiView: CountView, context: Context) -> CGSize? { counts["Pod.fits", default: 0] += 1; return nil }
}
struct Str: UIViewRepresentable {
    var s = "x"
    func makeUIView(context: Context) -> CountView { counts["Str.make", default: 0] += 1; return CountView() }
    func updateUIView(_ v: CountView, context: Context) { counts["Str.update", default: 0] += 1 }
    func sizeThatFits(_ p: ProposedViewSize, uiView: CountView, context: Context) -> CGSize? { counts["Str.fits", default: 0] += 1; return nil }
}
struct Eq: UIViewRepresentable, Equatable {
    var a = 1
    func makeUIView(context: Context) -> CountView { counts["Eq.make", default: 0] += 1; return CountView() }
    func updateUIView(_ v: CountView, context: Context) { counts["Eq.update", default: 0] += 1 }
    func sizeThatFits(_ p: ProposedViewSize, uiView: CountView, context: Context) -> CGSize? { counts["Eq.fits", default: 0] += 1; return nil }
}
struct EqW: UIViewRepresentable, Equatable {   // used with .equatable()
    var a = 1
    func makeUIView(context: Context) -> CountView { counts["EqW.make", default: 0] += 1; return CountView() }
    func updateUIView(_ v: CountView, context: Context) { counts["EqW.update", default: 0] += 1 }
    func sizeThatFits(_ p: ProposedViewSize, uiView: CountView, context: Context) -> CGSize? { counts["EqW.fits", default: 0] += 1; return nil }
}
enum Mode { case one, two }
struct NonEq: UIViewRepresentable {
    var size = CGSize(width: 10, height: 10); var mode = Mode.one
    func makeUIView(context: Context) -> CountView { counts["NonEq.make", default: 0] += 1; return CountView() }
    func updateUIView(_ v: CountView, context: Context) { counts["NonEq.update", default: 0] += 1 }
    func sizeThatFits(_ p: ProposedViewSize, uiView: CountView, context: Context) -> CGSize? { counts["NonEq.fits", default: 0] += 1; return nil }
}
struct EnvRep: UIViewRepresentable {
    @Environment(\.colorScheme) var scheme
    func makeUIView(context: Context) -> CountView { counts["Env.make", default: 0] += 1; return CountView() }
    func updateUIView(_ v: CountView, context: Context) { counts["Env.update", default: 0] += 1 }
    func sizeThatFits(_ p: ProposedViewSize, uiView: CountView, context: Context) -> CGSize? { counts["Env.fits", default: 0] += 1; return nil }
}
struct NoneRep: UIViewRepresentable {
    func makeUIView(context: Context) -> CountView { counts["None.make", default: 0] += 1; return CountView() }
    func updateUIView(_ v: CountView, context: Context) { counts["None.update", default: 0] += 1 }
    func sizeThatFits(_ p: ProposedViewSize, uiView: CountView, context: Context) -> CGSize? { counts["None.fits", default: 0] += 1; return nil }
}
final class Box { let id = 1 }
nonisolated(unsafe) let sharedBox = Box()
struct RefRep: UIViewRepresentable {   // a class reference field, the same instance every build
    var box: Box
    func makeUIView(context: Context) -> CountView { counts["Ref.make", default: 0] += 1; return CountView() }
    func updateUIView(_ v: CountView, context: Context) { counts["Ref.update", default: 0] += 1 }
    func sizeThatFits(_ p: ProposedViewSize, uiView: CountView, context: Context) -> CGSize? { counts["Ref.fits", default: 0] += 1; return nil }
}
struct RefNewRep: UIViewRepresentable {   // a class reference field, a new instance every build
    var box: Box
    func makeUIView(context: Context) -> CountView { counts["RefNew.make", default: 0] += 1; return CountView() }
    func updateUIView(_ v: CountView, context: Context) { counts["RefNew.update", default: 0] += 1 }
    func sizeThatFits(_ p: ProposedViewSize, uiView: CountView, context: Context) -> CGSize? { counts["RefNew.fits", default: 0] += 1; return nil }
}
struct ClosureRep: UIViewRepresentable {   // a closure field
    var f: () -> Void
    func makeUIView(context: Context) -> CountView { counts["Closure.make", default: 0] += 1; return CountView() }
    func updateUIView(_ v: CountView, context: Context) { counts["Closure.update", default: 0] += 1 }
    func sizeThatFits(_ p: ProposedViewSize, uiView: CountView, context: Context) -> CGSize? { counts["Closure.fits", default: 0] += 1; return nil }
}
func countsLine() -> String {
    let order = ["Pod", "Str", "Eq", "EqW", "NonEq", "Ref", "RefNew", "Closure", "Env", "None"]
    var parts: [String] = []
    for o in order {
        parts.append("\(o)[make=\(counts["\(o).make", default: 0]) update=\(counts["\(o).update", default: 0]) fits=\(counts["\(o).fits", default: 0])]")
    }
    counts = [:]
    return parts.joined(separator: " ")
}

// IR2: the sizing table
struct SizeCase: Identifiable {
    let id: Int
    let name: String
    var kind = "pv"
    var intrinsic = CGSize(width: 100, height: 40)
    var hug: Float = 250
    var comp: Float = 750
    var proposal = CGSize(width: 300, height: 60)
    var fixed = false
}
let none = UIView.noIntrinsicMetric
let sizeCases: [SizeCase] = {
    var a: [SizeCase] = []
    func add(_ name: String, _ f: (inout SizeCase) -> Void = { _ in }) { var c = SizeCase(id: a.count, name: name); f(&c); a.append(c) }
    add("default 100x40 in 300x60")
    add("hug249") { $0.hug = 249 }
    add("hug250") { $0.hug = 250 }
    add("hug251") { $0.hug = 251 }
    add("hug260") { $0.hug = 260 }
    add("hug265") { $0.hug = 265 }
    add("hug1") { $0.hug = 1 }
    add("hug300") { $0.hug = 300 }
    add("hug500") { $0.hug = 500 }
    add("hug749") { $0.hug = 749 }
    add("hug750") { $0.hug = 750 }
    add("hug751") { $0.hug = 751 }
    add("hug1000") { $0.hug = 1000 }
    add("noIntrinsic both") { $0.intrinsic = CGSize(width: none, height: none) }
    add("noIntrinsic width") { $0.intrinsic = CGSize(width: none, height: 40) }
    add("noIntrinsic height") { $0.intrinsic = CGSize(width: 100, height: none) }
    add("fixedSize default") { $0.fixed = true }
    add("fixedSize noIntrinsic") { $0.fixed = true; $0.intrinsic = CGSize(width: none, height: none) }
    add("fixedSize hug1") { $0.fixed = true; $0.hug = 1 }
    add("squeeze 50x20 comp740") { $0.comp = 740; $0.proposal = CGSize(width: 50, height: 20) }
    add("squeeze 50x20 comp745") { $0.comp = 745; $0.proposal = CGSize(width: 50, height: 20) }
    add("squeeze 50x20 comp750") { $0.comp = 750; $0.proposal = CGSize(width: 50, height: 20) }
    add("squeeze 50x20 comp751") { $0.comp = 751; $0.proposal = CGSize(width: 50, height: 20) }
    add("squeeze 50x20 comp1000") { $0.comp = 1000; $0.proposal = CGSize(width: 50, height: 20) }
    add("squeeze 50x20 comp250") { $0.comp = 250; $0.proposal = CGSize(width: 50, height: 20) }
    add("squeeze 50x20 fixedSize comp740") { $0.comp = 740; $0.fixed = true; $0.proposal = CGSize(width: 50, height: 20) }
    for k in ["label", "button", "field", "switch", "slider", "spinner", "image", "textview", "scrollview"] {
        add("control \(k)") { $0.kind = k }
    }
    add("control label squeeze 50x20") { $0.kind = "label"; $0.proposal = CGSize(width: 50, height: 20) }
    add("control label fixedSize") { $0.kind = "label"; $0.fixed = true }
    add("control button fixedSize") { $0.kind = "button"; $0.fixed = true }
    add("control slider fixedSize") { $0.kind = "slider"; $0.fixed = true }
    return a
}()
struct SizeRep: UIViewRepresentable {
    let c: SizeCase
    func makeUIView(context: Context) -> UIView {
        let v: UIView
        switch c.kind {
        case "label": let l = UILabel(); l.text = "Hello world label text"; v = l
        case "button": let b = UIButton(type: .system); b.setTitle("Button", for: .normal); v = b
        case "field": let f = UITextField(); f.placeholder = "Field"; f.borderStyle = .roundedRect; v = f
        case "switch": v = UISwitch()
        case "slider": v = UISlider()
        case "spinner": let s = UIActivityIndicatorView(style: .medium); s.startAnimating(); v = s
        case "image": v = UIImageView(image: UIImage(systemName: "star"))
        case "textview": let t = UITextView(); t.text = "Hello text view"; v = t
        case "scrollview": let s = UIScrollView(); s.contentSize = CGSize(width: 500, height: 500); v = s
        default:
            let p = PV(name: c.name, size: c.intrinsic, color: .systemTeal, verbose: false)
            p.setContentHuggingPriority(UILayoutPriority(c.hug), for: .horizontal)
            p.setContentHuggingPriority(UILayoutPriority(c.hug), for: .vertical)
            p.setContentCompressionResistancePriority(UILayoutPriority(c.comp), for: .horizontal)
            p.setContentCompressionResistancePriority(UILayoutPriority(c.comp), for: .vertical)
            v = p
        }
        v.tag = 1000 + c.id
        return v
    }
    func updateUIView(_ v: UIView, context: Context) {}
}
struct SizeRow: View {
    let c: SizeCase
    var body: some View {
        Group {
            if c.fixed { SizeRep(c: c).fixedSize() } else { SizeRep(c: c) }
        }
        .frame(width: c.proposal.width, height: c.proposal.height)
    }
}

// IR7: context
nonisolated(unsafe) weak var lastCtxView: UIView?
struct CtxRep: UIViewRepresentable {
    var value = 0
    func report(_ w: String, _ v: UIView, _ context: Context) {
        let e = context.environment
        say("IR7 \(phaseName) \(w) scheme=\(e.colorScheme == .dark ? "dark" : "light") enabled=\(e.isEnabled) dir=\(e.layoutDirection == .rightToLeft ? "rtl" : "ltr") dts=\(e.dynamicTypeSize) txAnim=\(context.transaction.animation != nil) | trait style=\(v.traitCollection.userInterfaceStyle.rawValue) effDir=\(v.effectiveUserInterfaceLayoutDirection.rawValue) cat=\(v.traitCollection.preferredContentSizeCategory.rawValue) uiEnabled=\(v.isUserInteractionEnabled)")
    }
    func makeUIView(context: Context) -> PV {
        let v = PV(name: "IR7", size: CGSize(width: 120, height: 40), color: .systemTeal, verbose: false)
        report("make", v, context); lastCtxView = v; return v
    }
    func updateUIView(_ v: PV, context: Context) { report("update", v, context) }
}
struct AnimRep: UIViewRepresentable {
    var value = 0
    var useAnimate: Bool
    func makeUIView(context: Context) -> PV { let v = PV(name: "IR7b", size: CGSize(width: 120, height: 40), color: .systemTeal, verbose: false); lastCtxView = v; return v }
    func updateUIView(_ v: PV, context: Context) {
        let target: CGFloat = value % 2 == 0 ? 1 : 0.3
        let tr = context.transaction
        if useAnimate { context.animate { v.alpha = target; v.transform = CGAffineTransform(scaleX: 1 + CGFloat(value % 2) * 0.5, y: 1) } }
        else { v.alpha = target; v.transform = CGAffineTransform(scaleX: 1 + CGFloat(value % 2) * 0.5, y: 1) }
        say("IR7b \(phaseName) update value=\(value) useAnimate=\(useAnimate) txAnim=\(tr.animation.map { "\($0)" } ?? "nil") disables=\(tr.disablesAnimations) sync keys=\(animRecords(v.layer))")
    }
}

// IR9: pixels
@MainActor func grab(_ window: UIWindow) -> (data: [UInt8], w: Int, h: Int, scale: CGFloat)? {
    let fmt = UIGraphicsImageRendererFormat.preferred()
    let r = UIGraphicsImageRenderer(bounds: window.bounds, format: fmt)
    let img = r.image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
    guard let cg = img.cgImage else { return nil }
    let w = cg.width, h = cg.height
    var data = [UInt8](repeating: 0, count: w * h * 4)
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let ctx = CGContext(data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
    return (data, w, h, fmt.scale)
}
func px(_ g: (data: [UInt8], w: Int, h: Int, scale: CGFloat), _ x: CGFloat, _ y: CGFloat) -> String {
    let ix = min(max(Int(x * g.scale), 0), g.w - 1), iy = min(max(Int(y * g.scale), 0), g.h - 1)
    let o = (iy * g.w + ix) * 4
    return String(format: "#%02x%02x%02x%02x", g.data[o], g.data[o + 1], g.data[o + 2], g.data[o + 3])
}

// ---------------------------------------------------------------------------------------------------------------

enum Arm: String, CaseIterable {
    case ir0, ir1, ir2, ir3a, ir3b, ir3c, ir3d, ir4
    case ir5a, ir5b, ir5c, ir5d, ir5e, ir5f, ir5g, ir5h, ir5i
    case ir6a, ir6b, ir6c, ir6d, ir6e
    case ir7a, ir7b
    case ir9a, ir9b, ir9c, ir9d, ir9e, ir9f
    case ir13
}

struct Scroller: UIViewRepresentable {
    func makeUIView(context: Context) -> UIScrollView {
        let s = UIScrollView(); s.backgroundColor = .systemYellow
        s.contentSize = CGSize(width: 100, height: 3000); s.tag = 77; return s
    }
    func updateUIView(_ v: UIScrollView, context: Context) {}
}
struct Red: UIViewRepresentable {
    func makeUIView(context: Context) -> PV { PV(name: "red", size: CGSize(width: 200, height: 200), color: UIColor(red: 1, green: 0, blue: 0, alpha: 1), verbose: false) }
    func updateUIView(_ v: PV, context: Context) {}
}

struct Root: View {
    @State var arm = Arm.ir0
    @State var pos = ScrollPosition(edge: .top)
    let m = Model.shared

    @ViewBuilder var content: some View {
        switch arm {
        case .ir0:
            VStack { Rep(tag: "IR0"); Rep(tag: "IR0b").frame(width: 200, height: 100); Text("bump \(m.n)") }
        case .ir1:
            VStack {
                Text("tick \(m.tick)")
                Pod(a: m.v0); Str(s: "v\(m.v1)"); Eq(a: m.v2); EqW(a: m.v3).equatable(); NonEq(mode: m.v4 % 2 == 0 ? .one : .two)
                RefRep(box: sharedBox); RefNewRep(box: Box()); ClosureRep(f: {}); EnvRep(); NoneRep(); SibView()
            }
            .frame(width: m.wide ? 300 : 200)
            .environment(\.colorScheme, m.dark ? .dark : .light)
            .environment(\.dynamicTypeSize, m.big ? .xxxLarge : .large)
        case .ir2:
            VStack(spacing: 0) { ForEach(sizeCases) { SizeRow(c: $0) } }
        case .ir3a:
            VStack {
                if m.show { Rep(tag: "IR3a-A") } else { Rep(tag: "IR3a-B") }
                if m.show2 { Rep(tag: "IR3a-C") }
            }
        case .ir3b:
            Rep(tag: "IR3b").id(m.idv)
        case .ir3c:
            ScrollView { LazyVStack { ForEach(0..<40, id: \.self) { i in Rep(tag: "IR3c-\(i)", verbose: false).frame(height: 100) } } }
                .scrollPosition($pos)
        case .ir3d:
            Text("IR3d host")
        case .ir4:
            VStack {
                Rep(tag: "IR4-hidden").hidden()
                Rep(tag: "IR4-op0").opacity(0)
                Rep(tag: "IR4-op05").opacity(0.5)
                Rep(tag: "IR4-w0").frame(width: 0)
            }
        case .ir5a: Rep(tag: "IR5a").frame(width: 200, height: 100).clipShape(RoundedRectangle(cornerRadius: 12))
        case .ir5b: Rep(tag: "IR5b").frame(width: 200, height: 100).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        case .ir5c: Rep(tag: "IR5c").frame(width: 200, height: 100).clipped()
        case .ir5d: Rep(tag: "IR5d").frame(width: 200, height: 100).clipShape(RoundedRectangle(cornerRadius: 12)).offset(x: 10, y: 20)
        case .ir5e: Rep(tag: "IR5e").frame(width: 200, height: 100).clipShape(RoundedRectangle(cornerRadius: 12)).scaleEffect(0.5)
        case .ir5f: Rep(tag: "IR5f").frame(width: 200, height: 100).clipShape(RoundedRectangle(cornerRadius: 12)).rotationEffect(.degrees(30))
        case .ir5g: Rep(tag: "IR5g").frame(width: 200, height: 100).clipShape(RoundedRectangle(cornerRadius: 12)).shadow(radius: 8)
        case .ir5h:
            ScrollView { VStack(spacing: 0) { Color.gray.frame(height: 300); Rep(tag: "IR5h").frame(height: 200).clipShape(RoundedRectangle(cornerRadius: 12)); Color.gray.frame(height: 1500) } }
                .scrollPosition($pos)
        case .ir5i: Rep(tag: "IR5i").frame(width: 200, height: 100).clipShape(Circle())
        case .ir6a: Scroller().frame(width: 200, height: 200)
        case .ir6b: Scroller().ignoresSafeArea()
        case .ir6c:
            ScrollView { VStack(spacing: 0) { Scroller().frame(height: 200); Color.gray.frame(height: 1500) } }.scrollPosition($pos)
        case .ir6d:
            Scroller().frame(maxWidth: .infinity, maxHeight: .infinity).safeAreaInset(edge: .bottom) { Color.blue.frame(height: 50) }
        case .ir6e:
            Scroller().ignoresSafeArea().safeAreaInset(edge: .bottom) { Color.blue.frame(height: 50) }
        case .ir7a:
            CtxRep(value: m.n)
                .environment(\.colorScheme, m.dark ? .dark : .light)
                .disabled(m.disabled)
                .environment(\.layoutDirection, m.rtl ? .rightToLeft : .leftToRight)
                .environment(\.dynamicTypeSize, m.big ? .xxxLarge : .large)
        case .ir7b:
            VStack { AnimRep(value: m.n, useAnimate: m.animateMode) }
        case .ir9a: ZStack { Red().frame(width: 200, height: 200); Color.blue.opacity(0.5).frame(width: 100, height: 100) }
        case .ir9b: Red().frame(width: 200, height: 200).overlay { Color.blue.opacity(0.5).frame(width: 100, height: 100) }
        case .ir9c: Red().frame(width: 200, height: 200).overlay { Color.clear.frame(width: 10, height: 10).popover(isPresented: Bindable(m).pop) { Color.green.frame(width: 160, height: 160) } }
        case .ir9d: Red().frame(width: 200, height: 200).sheet(isPresented: Bindable(m).sheet) { Color.green.ignoresSafeArea() }
        case .ir9e: Red().frame(width: 200, height: 200).alert("Alert title", isPresented: Bindable(m).alert) { Button("OK") {} } message: { Text("message") }
        case .ir9f: ZStack { Color.blue.frame(width: 100, height: 100); Red().frame(width: 200, height: 200) }
        case .ir13:
            HStack(spacing: 20) { Rep(tag: "IR13", size: CGSize(width: 200, height: 100), verbose: false).frame(width: 150, height: 100); Color.blue.frame(width: 100, height: 100) }
        }
    }

    var body: some View {
        content.task(id: arm) { await run() }
    }

    func chainsOf(_ w: UIWindow, prefix: String) {
        for v in find(w, { ($0 as? PV)?.name.hasPrefix(prefix) == true }) { say("  \(prefix) chain:\n    " + chain(v)) }
    }
    func scrollerLine(_ s: UIScrollView) -> String {
        "frame=\(rect(s.convert(s.bounds, to: nil))) safe=\(s.safeAreaInsets) adjusted=\(s.adjustedContentInset) offset=\(s.contentOffset) behavior=\(s.contentInsetAdjustmentBehavior.rawValue)"
    }

    @MainActor func run() async {
        await sleep(0.8)
        guard let window = keyWindow() else { return }
        say("window=\(rect(window.bounds)) insets=\(window.safeAreaInsets) scale=\(window.screen.scale)")
        var finished = false
        switch arm {
        case .ir0:
            m.n += 1
            await sleep(0.4)
            say("IR0 after bump")
            chainsOf(window, prefix: "IR0")
        case .ir1:
            say("IR1 phase=initial \(countsLine())")
            m.tick += 1; await sleep(0.5); say("IR1 phase=parentRerender \(countsLine())")
            m.sib += 1; await sleep(0.5); say("IR1 phase=siblingState \(countsLine())")
            m.wide.toggle(); await sleep(0.5); say("IR1 phase=resize200to300 \(countsLine())")
            m.v0 += 1; await sleep(0.5); say("IR1 phase=changePodField \(countsLine())")
            m.v1 += 1; await sleep(0.5); say("IR1 phase=changeStringField \(countsLine())")
            m.v2 += 1; await sleep(0.5); say("IR1 phase=changeEquatableField \(countsLine())")
            m.v3 += 1; await sleep(0.5); say("IR1 phase=changeEquatableWrappedField \(countsLine())")
            m.v4 += 1; await sleep(0.5); say("IR1 phase=changeNonEquatableField \(countsLine())")
            m.dark = true; await sleep(0.5); say("IR1 phase=colorSchemeDark \(countsLine())")
            m.big = true; await sleep(0.5); say("IR1 phase=dynamicTypeXXXL \(countsLine())")
            m.tick += 1; await sleep(0.5); say("IR1 phase=parentRerenderAfterAll \(countsLine())")
        case .ir2:
            for c in sizeCases {
                guard let v = find(window, { $0.tag == 1000 + c.id }).first else { say("IR2 [\(c.name)] missing"); continue }
                let intr = (v as? PV)?.intrinsic ?? v.intrinsicContentSize
                say("IR2 [\(c.name)] proposal=\(n(c.proposal.width))x\(n(c.proposal.height)) intrinsic=\(n(intr.width))x\(n(intr.height)) hug=\(v.contentHuggingPriority(for: .horizontal).rawValue)/\(v.contentHuggingPriority(for: .vertical).rawValue) comp=\(v.contentCompressionResistancePriority(for: .horizontal).rawValue)/\(v.contentCompressionResistancePriority(for: .vertical).rawValue) fixedSize=\(c.fixed) -> view=\(n(v.bounds.width))x\(n(v.bounds.height))")
            }
        case .ir3a:
            m.show.toggle(); await sleep(0.5)
            say("IR3a --- now removing C")
            m.show2.toggle(); await sleep(0.5)
        case .ir3b:
            m.idv += 1; await sleep(0.5)
        case .ir3c:
            drainQuiet("IR3c top:")
            pos.scrollTo(edge: .bottom); await sleep(0.8)
            drainQuiet("IR3c scrolledToBottom:")
            pos.scrollTo(edge: .top); await sleep(0.8)
            drainQuiet("IR3c backToTop:")
            await sleep(2.0)
            drainQuiet("IR3c twoSecondsLater:")
        case .ir3d:
            if let scene = window.windowScene {
                var w: UIWindow? = UIWindow(windowScene: scene)
                w?.rootViewController = UIHostingController(rootView: Rep(tag: "IR3d"))
                w?.isHidden = false
                await sleep(0.6)
                say("IR3d --- hiding the second window and dropping it")
                w?.isHidden = true
                w?.rootViewController = nil
                w = nil
                await sleep(0.6)
            }
        case .ir4:
            let all = find(window, { $0 is PV })
            say("IR4 probe views in a window: \(all.count)")
            for v in all { say("  \((v as! PV).name) chain:\n    " + chain(v)) }
        case .ir5a, .ir5b, .ir5c, .ir5d, .ir5e, .ir5f, .ir5g, .ir5i:
            chainsOf(window, prefix: "IR" + arm.rawValue.dropFirst(2))
        case .ir5h:
            for off in [0.0, 150, 380] {
                pos.scrollTo(y: off); await sleep(0.5)
                say("IR5h offset=\(n(off))")
                chainsOf(window, prefix: "IR5h")
            }
        case .ir6a, .ir6b, .ir6d, .ir6e:
            for case let s as UIScrollView in find(window, { $0.tag == 77 }) { say("\(arm.rawValue.uppercased()) scroller \(scrollerLine(s))") }
        case .ir6c:
            for off in [0.0, 40, 120] {
                pos.scrollTo(y: off); await sleep(0.6)
                for case let s as UIScrollView in find(window, { $0.tag == 77 }) { say("IR6c offset=\(n(off)) scroller \(scrollerLine(s))") }
                for case let s as UIScrollView in find(window, { $0 is UIScrollView && $0.tag != 77 && $0.bounds.height > 500 }) { say("IR6c offset=\(n(off)) swiftuiScroller \(scrollerLine(s))") }
            }
        case .ir7a:
            phaseName = "initial"; say("IR7 --- phase=initial (make above)")
            phaseName = "dark"; m.dark = true; await sleep(0.5)
            phaseName = "disabled"; m.disabled = true; await sleep(0.5)
            phaseName = "rtl"; m.rtl = true; await sleep(0.5)
            phaseName = "bigType"; m.big = true; await sleep(0.5)
            phaseName = "valueBump"; m.n += 1; await sleep(0.5)
        case .ir7b:
            func watch(_ label: String) async {
                var seen: [String] = []
                var vals: [Float] = []
                let t = Ticker(seconds: 0.5, body: {
                    guard let v = lastCtxView else { return }
                    for r in animRecords(v.layer) where !seen.contains("pv:" + r) { seen.append("pv:" + r) }
                    if let h = v.superview { for r in animRecords(h.layer) where !seen.contains("host:" + r) { seen.append("host:" + r) } }
                    if let p = v.layer.presentation() { vals.append(p.opacity) }
                }, done: {})
                await sleep(0.9); _ = t
                let lo = vals.min() ?? 0, hi = vals.max() ?? 0
                let mid = vals.contains { $0 > lo + 0.02 && $0 < hi - 0.02 }
                say("IR7b \(label) sampled=\(seen) intermediateOpacitySeen=\(mid)")
            }
            m.animateMode = true
            phaseName = "withAnimation(easeInOut 0.5)+animate"; withAnimation(.easeInOut(duration: 0.5)) { m.n += 1 }; await watch("easeInOut0.5+animate")
            phaseName = "withAnimation(linear 0.7)+animate"; withAnimation(.linear(duration: 0.7)) { m.n += 1 }; await watch("linear0.7+animate")
            phaseName = "withAnimation(spring 0.5)+animate"; withAnimation(.spring(duration: 0.5)) { m.n += 1 }; await watch("spring0.5+animate")
            phaseName = "withAnimation(default)+animate"; withAnimation { m.n += 1 }; await watch("default+animate")
            phaseName = "noAnimation+animate"; m.n += 1; await watch("none+animate")
            phaseName = "disablesAnimations+animate"; var tx = Transaction(); tx.disablesAnimations = true; withTransaction(tx) { m.n += 1 }; await watch("disablesAnimations+animate")
            m.animateMode = false; await sleep(0.3)
            phaseName = "withAnimation(easeInOut 0.5)+plainWrite"; withAnimation(.easeInOut(duration: 0.5)) { m.n += 1 }; await watch("easeInOut0.5+plain")
            phaseName = "noAnimation+plainWrite"; m.n += 1; await watch("none+plain")
        case .ir9a, .ir9b, .ir9c, .ir9d, .ir9e, .ir9f:
            guard let red = find(window, { ($0 as? PV)?.name == "red" }).first else { say("IR9 no red view"); break }
            let rf = red.convert(red.bounds, to: nil)
            say("IR9 red view frame=\(rect(rf))")
            switch arm {
            case .ir9c: m.pop = true
            case .ir9d: m.sheet = true
            case .ir9e: m.alert = true
            default: break
            }
            await sleep(1.4)
            if let scene = window.windowScene { say("IR9 windows=\(scene.windows.map { desc($0) }) topPresented=\(desc(window.rootViewController?.presentedViewController))") }
            if let pv = window.rootViewController?.presentedViewController {
                say("IR9 presented view frame in window=\(rect(pv.view.convert(pv.view.bounds, to: window))) modalPresentationStyle=\(pv.modalPresentationStyle.rawValue)")
            }
            if let g = grab(window) {
                if let pv = window.rootViewController?.presentedViewController {
                    let f = pv.view.convert(pv.view.bounds, to: window)
                    say("IR9 \(arm.rawValue) pixel at presented view centre=\(px(g, f.midX, f.midY))")
                }
                for fy in [0.1, 0.5, 0.9] {
                    var row: [String] = []
                    for fx in [0.1, 0.5, 0.9] { row.append(px(g, rf.minX + rf.width * fx, rf.minY + rf.height * fy)) }
                    say("IR9 \(arm.rawValue) y=\(n(CGFloat(fy))) \(row.joined(separator: " "))")
                }
                say("IR9 \(arm.rawValue) outside(window 5,5)=\(px(g, 5, 5))")
            }
            m.pop = false; m.sheet = false; m.alert = false
            await sleep(1.0)
        case .ir13:
            guard let scene = window.windowScene else { break }
            func snapshot() -> String {
                let reps = find(window, { ($0 as? PV)?.name == "IR13" })
                guard let r = reps.first else { return "no rep" }
                var chainViews = Set<ObjectIdentifier>()
                var keys: [String] = []
                var cur: UIView? = r
                while let c = cur, !(c is UIWindow) {
                    chainViews.insert(ObjectIdentifier(c))
                    for a in animRecords(c.layer) { keys.append("\(desc(c)):\(a)") }
                    if String(describing: type(of: c)).contains("HostingView") { break }
                    cur = c.superview
                }
                var other: [String] = []
                if let host = find(window, { String(describing: type(of: $0)).contains("HostingView") }).first {
                    for v in find(host, { _ in true }) where !chainViews.contains(ObjectIdentifier(v)) {
                        for a in animRecords(v.layer) { other.append("\(desc(v)):\(a)") }
                    }
                }
                return "window=\(rect(window.bounds)) rep=\(rect(r.convert(r.bounds, to: nil))) chainAnim=\(keys) otherAnim=\(other)"
            }
            say("IR13 before: \(snapshot())")
            for (label, o) in [("landscapeRight", UIInterfaceOrientationMask.landscapeRight), ("portrait", UIInterfaceOrientationMask.portrait)] {
                var states: [String] = [snapshot()]
                let t = Ticker(seconds: 1.2, body: {
                    let s = snapshot()
                    if states.last != s { states.append(s) }
                }, done: {})
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: o)) { say("IR13 \(label) geometry request error: \($0)") }
                await sleep(1.6); _ = t
                say("IR13 \(label): \(states.count) distinct states")
                for (i, s) in states.enumerated() { say("IR13 \(label) s\(i + 1): \(s)") }
            }
            finished = true
        }
        if finished { say("== done"); exit(0) }
        m.dark = false; m.big = false; m.disabled = false; m.rtl = false; m.n = 0   // each arm starts from the same model
        let all = Arm.allCases
        if let i = all.firstIndex(of: arm), i + 1 < all.count {
            say("=== \(all[i + 1].rawValue.uppercased())")
            arm = all[i + 1]
        } else { say("== done"); exit(0) }
    }
}

@main
struct UIVRProbe: App {
    init() { say("device=\(UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone") model=\(UIDevice.current.model)"); say("=== IR0") }
    var body: some Scene { WindowGroup { Root() } }
}

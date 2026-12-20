// SwiftUI probe P13: real touches on UIViewRepresentable views (iOS stage 5, Task L0, 2026-12-20). Evidence for the rulings the spec's section 12 names.
//
// HOW TO RUN: docs/probes/ios/run-ui-probe.sh docs/probes/ios/ui/p13-representable-touch <UDID>
//
// FINDINGS:
// - UT1 (UR-F 8.2). A UIButton representable inside a ScrollView: a quick tap reaches touchesBegan only at release (delay 0.068 to 0.088 s = the tap's own duration); a held press reaches it 0.151 to 0.155 s after touch-down, on both devices, and isHighlighted turns true at that same instant (no earlier highlight). Outside a ScrollView (UT1b) touchesBegan and the highlight come at once (0.001 to 0.006 s). Matches the spec: 0.15 s inside a scroller, no delay outside.
// - UT2. A quick drag (0.05 s hold) starting on a plain UIView inside the ScrollView: the view receives NO touch at all (no touchesBegan, no touchesCancelled) and the page scrolls (offset -47 to about 368). A drag after a 0.5 s hold: touchesBegan at 0.155 to 0.160 s, up to two touchesMoved, then touchesCancelled, and the page scrolls. Matches the spec.
// - UT3 (UR-F, 1207, 1147). A vertical UIScrollView representable (content 1200 in 300) in a vertical ScrollView: a drag along its axis scrolls the inner view (to its end at 900, bounce to 917 to 920) and the page does not move, and a drag that runs into the inner end does not hand the rest to the page within the same gesture; a NEW drag started while the inner view is at its end scrolls the page (offset -47 to about 370). A horizontal UIScrollView: a horizontal drag scrolls it (page unmoved), a vertical drag starting on it scrolls the page. So "chaining" happens only from the next gesture, never within one.
// - UT4 (UR-F, 1207). An MKMapView in the ScrollView: a vertical and a horizontal drag on it pan the map (latitude 37.1 to 7.4 on the phone) and the page never moves. The map wins its drag over the page, in both axes.
// - UT5 (1206). SwiftUI gestures DO see the hosted view's touches when it is not a control: .onTapGesture on a plain UIView representable fires, and the view gets touchesBegan then touchesCancelled at the moment the tap is recognized; the ancestor's onTapGesture does not fire for that tap (the innermost wins). On a UIButton representable with .onTapGesture the button's action runs and NEITHER the representable's nor the ancestor's tap fires; the ancestor's tap fires on empty space. .contextMenu on a plain representable: a 1.2 s long press opens the menu (the item is on screen) and the view's touches are cancelled. Divergence 1206 stands (MetalUI's gesture arena never sees a hosted touch); the button case shows SwiftUI itself lets a control keep its tap.
// - UT6 (UR-F 8.1). A ZStack overlay with hit testing on takes the tap and the view gets no touch; with allowsHitTesting(false) the view takes it (touchesBegan and Ended). Matches the spec.
// - UT7 (UR-F 8.2). A UISlider dragged from its thumb moves (0 to 0.78 and 0.8) and the page does not scroll. FLAG, differs from the spec's UIControl rule: a vertical drag that starts on a UISwitch scrolls the page (offset -47 to 364 / -32 to 375) and the switch does not change. A vertical drag starting on the slider was not measured.
//
// RECORDED 2026-12-20, iOS Simulator 27.3 (iPhone 17e and iPad (A16), both made for this run), Xcode 27.3 (27C47) / Apple Swift 6.4, by docs/probes/ios/run-ui-probe.sh;
// the machine was loaded (load average 80 to 550), which moves the millisecond figures below, not the structure.
// Run 2 (both devices) differs from run 1 only in the millisecond delays, the final scroll offsets (a few points) and, once, in the count of touchesMoved before the cancel (UT2 after the hold: 1 or 0 moves on the phone, 2 or 1 on the iPad). Interleaved "outer scroll offset" lines are throttled to every 100 points.
//
// OUTPUT, run 1, verbatim (log lines the app and the test wrote, in order; t= is CACurrentMediaTime in seconds).
// ---- iPhone 17e ----
// P13 t=941420.173 outer scroll offset=0
// P13 ===== case ut1a
// P13 TEST t=941422.104 send tap btn inside ScrollView #1
// P13 t=941422.568 btn touchesBegan delay=0.080
// P13 t=941422.568 btn isHighlighted=true
// P13 t=941422.568 btn touchesEnded
// P13 t=941422.571 btn ACTION
// P13 t=941422.571 btn isHighlighted=false
// P13 TEST t=941423.573 send tap btn inside ScrollView #2
// P13 t=941423.801 btn touchesBegan delay=0.083
// P13 t=941423.801 btn isHighlighted=true
// P13 t=941423.801 btn touchesEnded
// P13 t=941423.801 btn ACTION
// P13 t=941423.801 btn isHighlighted=false
// P13 TEST t=941424.801 send tap btn inside ScrollView #3
// P13 t=941424.951 btn touchesBegan delay=0.068
// P13 t=941424.951 btn isHighlighted=true
// P13 t=941424.951 btn touchesEnded
// P13 t=941424.951 btn ACTION
// P13 t=941424.951 btn isHighlighted=false
// P13 TEST t=941425.966 press btn for 0.5 s inside ScrollView
// P13 t=941426.169 btn touchesBegan delay=0.151
// P13 t=941426.169 btn isHighlighted=true
// P13 t=941426.534 btn touchesEnded
// P13 t=941426.534 btn ACTION
// P13 t=941426.535 btn isHighlighted=false
// P13 TEST t=941427.822 press btn for 1.0 s inside ScrollView
// P13 t=941428.069 btn touchesBegan delay=0.155
// P13 t=941428.070 btn isHighlighted=true
// P13 t=941428.934 btn touchesEnded
// P13 t=941428.935 btn ACTION
// P13 t=941428.935 btn isHighlighted=false
// P13 ===== case ut1b
// P13 TEST t=941434.556 send tap btn outside ScrollView #1
// P13 t=941434.620 btn touchesBegan delay=0.004
// P13 t=941434.620 btn isHighlighted=true
// P13 t=941434.701 btn touchesEnded
// P13 t=941434.701 btn ACTION
// P13 t=941434.701 btn isHighlighted=false
// P13 TEST t=941435.979 send tap btn outside ScrollView #2
// P13 t=941436.030 btn touchesBegan delay=0.001
// P13 t=941436.030 btn isHighlighted=true
// P13 t=941436.101 btn touchesEnded
// P13 t=941436.101 btn ACTION
// P13 t=941436.101 btn isHighlighted=false
// P13 TEST t=941437.386 send tap btn outside ScrollView #3
// P13 t=941437.425 btn touchesBegan delay=0.001
// P13 t=941437.425 btn isHighlighted=true
// P13 t=941437.501 btn touchesEnded
// P13 t=941437.502 btn ACTION
// P13 t=941437.502 btn isHighlighted=false
// P13 TEST t=941438.787 press btn for 0.5 s outside ScrollView
// P13 t=941438.832 btn touchesBegan delay=0.001
// P13 t=941438.832 btn isHighlighted=true
// P13 t=941439.351 btn touchesEnded
// P13 t=941439.352 btn ACTION
// P13 t=941439.352 btn isHighlighted=false
// P13 TEST t=941440.627 press btn for 1.0 s outside ScrollView
// P13 t=941440.685 btn touchesBegan delay=0.003
// P13 t=941440.685 btn isHighlighted=true
// P13 t=941441.684 btn touchesEnded
// P13 t=941441.684 btn ACTION
// P13 t=941441.685 btn isHighlighted=false
// P13 t=941447.156 outer scroll offset=0
// P13 ===== case ut2
// P13 TEST t=941449.008 drag plain view in ScrollView, quick drag (hold 0.05) from (195,277) by (0,-250) hold=0.05 outerBefore=off -47
// P13 t=941449.584 outer scroll offset=100
// P13 t=941449.817 outer scroll offset=204
// P13 t=941450.267 outer scroll offset=304
// P13 TEST drag done outerAfter=off 368
// P13 t=941455.797 outer scroll offset=0
// P13 ===== case ut2h
// P13 TEST t=941457.684 drag plain view in ScrollView, drag after a 0.5 s hold from (195,277) by (0,-250) hold=0.5 outerBefore=off -47
// P13 t=941458.141 rep touchesBegan delay=0.160
// P13 t=941458.503 rep touchesMoved #1
// P13 t=941458.525 rep touchesCancelled moves=1
// P13 t=941458.784 outer scroll offset=100
// P13 t=941459.034 outer scroll offset=204
// P13 t=941459.467 outer scroll offset=305
// P13 TEST drag done outerAfter=off 374
// P13 t=941465.688 rep inner offset=(0,0)
// P13 t=941465.699 outer scroll offset=0
// P13 ===== case ut3h
// P13 TEST t=941467.482 drag horizontal inner scroller, along its axis from (195,347) by (-200,0) hold=0.05 outerBefore=off -47
// P13 t=941467.884 rep inner offset=(103,0)
// P13 t=941468.117 rep inner offset=(205,0)
// P13 t=941468.484 rep inner offset=(307,0)
// P13 TEST drag done outerAfter=off -47
// P13 TEST t=941471.223 drag horizontal inner scroller, across its axis (vertical drag) from (194,347) by (0,-200) hold=0.05 outerBefore=off -47
// P13 t=941471.734 outer scroll offset=101
// P13 t=941472.034 outer scroll offset=205
// P13 t=941472.817 outer scroll offset=306
// P13 TEST drag done outerAfter=off 327
// P13 t=941477.769 rep inner offset=(0,0)
// P13 t=941477.783 outer scroll offset=0
// P13 ===== case ut3v
// P13 TEST t=941479.567 drag vertical inner scroller, inside range from (195,347) by (0,-150) hold=0.05 outerBefore=off -47
// P13 t=941479.968 rep inner offset=(0,104)
// P13 t=941480.251 rep inner offset=(0,207)
// P13 t=941480.917 rep inner offset=(0,308)
// P13 TEST drag done outerAfter=off -47
// P13 TEST t=941483.145 drag again from (195,347) by (0,-250) hold=0.05 outerBefore=off -47
// P13 t=941483.484 rep inner offset=(0,412)
// P13 t=941483.668 rep inner offset=(0,515)
// P13 t=941483.934 rep inner offset=(0,617)
// P13 t=941484.534 rep inner offset=(0,717)
// P13 TEST drag done outerAfter=off -47
// P13 TEST t=941486.844 drag again (runs into the inner end at 900?) from (195,347) by (0,-250) hold=0.05 outerBefore=off -47
// P13 t=941487.168 rep inner offset=(0,817)
// P13 t=941487.384 rep inner offset=(0,920)
// P13 TEST drag done outerAfter=off -47
// P13 TEST t=941489.336 drag again (past the inner end: chaining?) from (195,347) by (0,-250) hold=0.05 outerBefore=off -47
// P13 t=941489.801 outer scroll offset=100
// P13 t=941490.034 outer scroll offset=204
// P13 t=941490.484 outer scroll offset=305
// P13 TEST drag done outerAfter=off 369
// P13 TEST t=941493.060 drag back down from (195,-69) by (0,250) hold=0.05 outerBefore=off 369
// P13 TEST drag done outerAfter=off 369
// P13 t=941498.604 outer scroll offset=0
// P13 t=941498.685 map center lat=37.13284 lon=-95.78558
// P13 ===== case ut4
// P13 TEST t=941501.154 drag map vertical drag from (195,347) by (0,-150) hold=0.05 outerBefore=off -47
// P13 t=941501.801 map center lat=12.43704 lon=-95.78558
// P13 t=941502.217 map center lat=7.37280 lon=-95.78558
// P13 TEST drag done outerAfter=off -47
// P13 TEST t=941503.193 drag map horizontal drag from (195,347) by (-100,0) hold=0.05 outerBefore=off -47
// P13 t=941503.684 map center lat=6.93917 lon=-78.91197
// P13 t=941504.134 map center lat=6.93917 lon=-70.16276
// P13 TEST drag done outerAfter=off -47
// P13 ===== case ut5
// P13 TEST t=941510.667 send tap plain rep (onTapGesture on it and on the ancestor)
// P13 t=941510.808 rep touchesBegan delay=0.053
// P13 t=941510.837 SwiftUI onTapGesture on rep
// P13 t=941510.837 rep touchesCancelled moves=0
// P13 TEST t=941511.846 send tap button rep (onTapGesture on it and on the ancestor)
// P13 t=941512.110 btn touchesBegan delay=0.002
// P13 t=941512.113 btn isHighlighted=true
// P13 t=941512.185 btn touchesEnded
// P13 t=941512.187 btn ACTION
// P13 t=941512.187 btn isHighlighted=false
// P13 t=941513.634 SwiftUI onTapGesture on ancestor
// P13 TEST tapped empty ancestor area
// P13 TEST long press on rep (contextMenu on it)
// P13 t=941514.771 rep touchesBegan delay=0.001
// P13 t=941515.191 rep touchesCancelled moves=0
// P13 TEST menu item visible after long press: true
// P13 ===== case ut6
// P13 TEST t=941522.490 send tap rep under a hit-testing overlay
// P13 t=941522.653 overlay tap (hit testing on)
// P13 TEST t=941523.665 send tap rep2 under an allowsHitTesting(false) overlay
// P13 t=941523.712 rep2 touchesBegan delay=0.001
// P13 t=941523.784 rep2 touchesEnded moves=0
// P13 t=941527.437 outer scroll offset=0
// P13 ===== case ut7
// P13 TEST slider frame (0.0, 210.0, 390.0, 34.0)
// P13 t=941529.418 slider value=0.03 event#1
// P13 t=941529.568 slider value=0.23 event#10
// P13 t=941529.735 slider value=0.47 event#20
// P13 t=941529.902 slider value=0.68 event#30
// P13 t=941530.085 slider value=0.78 event#40
// P13 t=941530.251 slider value=0.79 event#50
// P13 TEST after horizontal slider drag outer=off -47 slider=Optional(80%)
// P13 TEST t=941532.298 drag vertical drag starting on the switch from (195,287) by (0,-250) hold=0.05 outerBefore=off -47
// P13 t=941532.735 outer scroll offset=100
// P13 t=941532.984 outer scroll offset=204
// P13 t=941533.451 outer scroll offset=304
// P13 TEST drag done outerAfter=off 364
// P13 TEST switch value=Optional(0)
// ---- iPad (A16) ----
// P13 t=941838.071 outer scroll offset=0
// P13 ===== case ut1a
// P13 TEST t=941840.166 send tap btn inside ScrollView #1
// P13 t=941840.704 btn touchesBegan delay=0.086
// P13 t=941840.704 btn isHighlighted=true
// P13 t=941840.704 btn touchesEnded
// P13 t=941840.706 btn ACTION
// P13 t=941840.706 btn isHighlighted=false
// P13 TEST t=941841.695 send tap btn inside ScrollView #2
// P13 t=941841.918 btn touchesBegan delay=0.072
// P13 t=941841.918 btn isHighlighted=true
// P13 t=941841.918 btn touchesEnded
// P13 t=941841.918 btn ACTION
// P13 t=941841.918 btn isHighlighted=false
// P13 TEST t=941842.931 send tap btn inside ScrollView #3
// P13 t=941843.184 btn touchesBegan delay=0.086
// P13 t=941843.185 btn isHighlighted=true
// P13 t=941843.185 btn touchesEnded
// P13 t=941843.185 btn ACTION
// P13 t=941843.185 btn isHighlighted=false
// P13 TEST t=941844.182 press btn for 0.5 s inside ScrollView
// P13 t=941844.718 btn touchesBegan delay=0.153
// P13 t=941844.719 btn isHighlighted=true
// P13 t=941845.084 btn touchesEnded
// P13 t=941845.084 btn ACTION
// P13 t=941845.084 btn isHighlighted=false
// P13 TEST t=941846.359 press btn for 1.0 s inside ScrollView
// P13 t=941846.702 btn touchesBegan delay=0.155
// P13 t=941846.703 btn isHighlighted=true
// P13 t=941847.551 btn touchesEnded
// P13 t=941847.551 btn ACTION
// P13 t=941847.551 btn isHighlighted=false
// P13 ===== case ut1b
// P13 TEST t=941854.460 send tap btn outside ScrollView #1
// P13 t=941854.567 btn touchesBegan delay=0.006
// P13 t=941854.568 btn isHighlighted=true
// P13 t=941854.634 btn touchesEnded
// P13 t=941854.634 btn ACTION
// P13 t=941854.634 btn isHighlighted=false
// P13 TEST t=941855.919 send tap btn outside ScrollView #2
// P13 t=941855.976 btn touchesBegan delay=0.001
// P13 t=941855.976 btn isHighlighted=true
// P13 t=941856.051 btn touchesEnded
// P13 t=941856.051 btn ACTION
// P13 t=941856.051 btn isHighlighted=false
// P13 TEST t=941857.335 send tap btn outside ScrollView #3
// P13 t=941857.398 btn touchesBegan delay=0.001
// P13 t=941857.398 btn isHighlighted=true
// P13 t=941857.467 btn touchesEnded
// P13 t=941857.468 btn ACTION
// P13 t=941857.468 btn isHighlighted=false
// P13 TEST t=941858.748 press btn for 0.5 s outside ScrollView
// P13 t=941858.853 btn touchesBegan delay=0.001
// P13 t=941858.853 btn isHighlighted=true
// P13 t=941859.367 btn touchesEnded
// P13 t=941859.368 btn ACTION
// P13 t=941859.368 btn isHighlighted=false
// P13 TEST t=941860.647 press btn for 1.0 s outside ScrollView
// P13 t=941860.771 btn touchesBegan delay=0.003
// P13 t=941860.771 btn isHighlighted=true
// P13 t=941861.784 btn touchesEnded
// P13 t=941861.784 btn ACTION
// P13 t=941861.785 btn isHighlighted=false
// P13 t=941871.478 outer scroll offset=0
// P13 ===== case ut2
// P13 TEST t=941873.458 drag plain view in ScrollView, quick drag (hold 0.05) from (410,262) by (0,-250) hold=0.05 outerBefore=off -32
// P13 t=941873.968 outer scroll offset=105
// P13 t=941874.202 outer scroll offset=209
// P13 t=941874.634 outer scroll offset=309
// P13 TEST drag done outerAfter=off 377
// P13 t=941879.655 outer scroll offset=0
// P13 ===== case ut2h
// P13 TEST t=941881.561 drag plain view in ScrollView, drag after a 0.5 s hold from (410,262) by (0,-250) hold=0.5 outerBefore=off -32
// P13 t=941881.867 rep touchesBegan delay=0.155
// P13 t=941882.234 rep touchesMoved #1
// P13 t=941882.268 rep touchesCancelled moves=2
// P13 t=941882.501 outer scroll offset=103
// P13 t=941882.718 outer scroll offset=205
// P13 t=941883.134 outer scroll offset=307
// P13 TEST drag done outerAfter=off 381
// P13 t=941888.175 rep inner offset=(0,0)
// P13 t=941888.186 outer scroll offset=0
// P13 ===== case ut3h
// P13 TEST t=941890.201 drag horizontal inner scroller, along its axis from (410,332) by (-200,0) hold=0.05 outerBefore=off -32
// P13 t=941890.784 rep inner offset=(101,0)
// P13 t=941891.017 rep inner offset=(203,0)
// P13 t=941891.467 rep inner offset=(305,0)
// P13 TEST drag done outerAfter=off -32
// P13 TEST t=941894.634 drag horizontal inner scroller, across its axis (vertical drag) from (410,332) by (0,-200) hold=0.05 outerBefore=off -32
// P13 t=941895.502 outer scroll offset=105
// P13 t=941895.801 outer scroll offset=212
// P13 t=941896.501 outer scroll offset=313
// P13 TEST drag done outerAfter=off 341
// P13 t=941902.108 rep inner offset=(0,0)
// P13 t=941902.119 outer scroll offset=0
// P13 ===== case ut3v
// P13 TEST t=941904.341 drag vertical inner scroller, inside range from (410,332) by (0,-150) hold=0.05 outerBefore=off -32
// P13 t=941905.220 rep inner offset=(0,100)
// P13 t=941905.517 rep inner offset=(0,203)
// P13 t=941906.167 rep inner offset=(0,303)
// P13 TEST drag done outerAfter=off -32
// P13 TEST t=941908.499 drag again from (410,332) by (0,-250) hold=0.05 outerBefore=off -32
// P13 t=941908.984 rep inner offset=(0,407)
// P13 t=941909.168 rep inner offset=(0,509)
// P13 t=941909.467 rep inner offset=(0,612)
// P13 t=941910.151 rep inner offset=(0,712)
// P13 TEST drag done outerAfter=off -32
// P13 TEST t=941912.461 drag again (runs into the inner end at 900?) from (410,332) by (0,-250) hold=0.05 outerBefore=off -32
// P13 t=941912.988 rep inner offset=(0,813)
// P13 t=941913.206 rep inner offset=(0,917)
// P13 TEST drag done outerAfter=off -32
// P13 TEST t=941915.368 drag again (past the inner end: chaining?) from (410,332) by (0,-250) hold=0.05 outerBefore=off -32
// P13 t=941916.034 outer scroll offset=105
// P13 t=941916.267 outer scroll offset=209
// P13 t=941916.701 outer scroll offset=310
// P13 TEST drag done outerAfter=off 378
// P13 TEST t=941919.362 drag back down from (410,-78) by (0,250) hold=0.05 outerBefore=off 378
// P13 TEST drag done outerAfter=off 378
// P13 t=941924.729 outer scroll offset=0
// P13 t=941924.780 map center lat=37.13284 lon=-95.78558
// P13 ===== case ut4
// P13 TEST t=941927.102 drag map vertical drag from (410,332) by (0,-150) hold=0.05 outerBefore=off -32
// P13 t=941927.801 map center lat=22.96598 lon=-95.78558
// P13 t=941928.217 map center lat=20.39722 lon=-95.78558
// P13 TEST drag done outerAfter=off -32
// P13 TEST t=941929.076 drag map horizontal drag from (410,332) by (-100,0) hold=0.05 outerBefore=off -32
// P13 t=941929.651 map center lat=20.21852 lon=-84.00386
// P13 t=941930.067 map center lat=20.21852 lon=-80.25089
// P13 TEST drag done outerAfter=off -32
// P13 ===== case ut5
// P13 TEST t=941935.717 send tap plain rep (onTapGesture on it and on the ancestor)
// P13 t=941935.858 rep touchesBegan delay=0.056
// P13 t=941935.887 SwiftUI onTapGesture on rep
// P13 t=941935.888 rep touchesCancelled moves=0
// P13 TEST t=941936.885 send tap button rep (onTapGesture on it and on the ancestor)
// P13 t=941937.134 btn touchesBegan delay=0.006
// P13 t=941937.134 btn isHighlighted=true
// P13 t=941937.203 btn touchesEnded
// P13 t=941937.206 btn ACTION
// P13 t=941937.206 btn isHighlighted=false
// P13 t=941938.634 SwiftUI onTapGesture on ancestor
// P13 TEST tapped empty ancestor area
// P13 TEST long press on rep (contextMenu on it)
// P13 t=941939.724 rep touchesBegan delay=0.001
// P13 t=941940.054 rep touchesCancelled moves=0
// P13 TEST menu item visible after long press: true
// P13 ===== case ut6
// P13 TEST t=941949.191 send tap rep under a hit-testing overlay
// P13 t=941949.336 overlay tap (hit testing on)
// P13 TEST t=941950.342 send tap rep2 under an allowsHitTesting(false) overlay
// P13 t=941950.398 rep2 touchesBegan delay=0.001
// P13 t=941950.484 rep2 touchesEnded moves=0
// P13 t=941954.497 outer scroll offset=0
// P13 ===== case ut7
// P13 TEST slider frame (0.0, 195.0, 820.0, 34.0)
// P13 t=941956.770 slider value=0.01 event#1
// P13 t=941956.918 slider value=0.09 event#10
// P13 t=941957.085 slider value=0.20 event#20
// P13 t=941957.251 slider value=0.32 event#30
// P13 t=941957.418 slider value=0.43 event#40
// P13 t=941957.585 slider value=0.55 event#50
// P13 t=941957.751 slider value=0.65 event#60
// P13 t=941957.918 slider value=0.74 event#70
// P13 t=941958.101 slider value=0.78 event#80
// P13 t=941958.268 slider value=0.78 event#90
// P13 TEST after horizontal slider drag outer=off -32 slider=Optional(78%)
// P13 TEST t=941960.300 drag vertical drag starting on the switch from (410,272) by (0,-250) hold=0.05 outerBefore=off -32
// P13 t=941960.784 outer scroll offset=105
// P13 t=941961.017 outer scroll offset=209
// P13 t=941961.467 outer scroll offset=310
// P13 TEST drag done outerAfter=off 375
// P13 TEST switch value=Optional(0)
import MapKit
import SwiftUI
import UIKit

func p13t() -> String { String(format: "%.3f", CACurrentMediaTime()) }
func plog(_ s: String) { ProbeLog.write("P13 t=\(p13t()) \(s)") }
nonisolated(unsafe) var sliderEvents = 0
nonisolated(unsafe) var lastLoggedOffset: [String: CGFloat] = [:]
func throttled(_ key: String, _ v: CGFloat, step: CGFloat = 25) -> Bool {
    if let l = lastLoggedOffset[key], abs(l - v) < step { return false }
    lastLoggedOffset[key] = v; return true
}

/// A plain view that logs every touch phase with its delay (now minus the touch's own timestamp).
final class TouchView: UIView {
    let name: String
    var moves = 0
    init(_ n: String, color: UIColor = .systemTeal) {
        name = n; super.init(frame: .zero); backgroundColor = color
        isAccessibilityElement = true; accessibilityIdentifier = n
    }
    required init?(coder: NSCoder) { fatalError() }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        let d = touches.first.map { CACurrentMediaTime() - $0.timestamp } ?? 0
        plog("\(name) touchesBegan delay=\(String(format: "%.3f", d))"); moves = 0; super.touchesBegan(touches, with: event)
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        moves += 1; if moves == 1 || moves % 10 == 0 { plog("\(name) touchesMoved #\(moves)") }
        super.touchesMoved(touches, with: event)
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { plog("\(name) touchesEnded moves=\(moves)"); super.touchesEnded(touches, with: event) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { plog("\(name) touchesCancelled moves=\(moves)"); super.touchesCancelled(touches, with: event) }
}

final class LoggingButton: UIButton {
    override init(frame: CGRect) { super.init(frame: frame) }
    required init?(coder: NSCoder) { fatalError() }
    override var isHighlighted: Bool { didSet { if oldValue != isHighlighted { plog("btn isHighlighted=\(isHighlighted)") } } }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        let d = touches.first.map { CACurrentMediaTime() - $0.timestamp } ?? 0
        plog("btn touchesBegan delay=\(String(format: "%.3f", d))"); super.touchesBegan(touches, with: event)
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { plog("btn touchesCancelled"); super.touchesCancelled(touches, with: event) }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { plog("btn touchesEnded"); super.touchesEnded(touches, with: event) }
}
func makeButton() -> UIView {
    let b = LoggingButton(type: .system)
    b.setTitle("Rep button", for: .normal); b.backgroundColor = .systemYellow; b.accessibilityIdentifier = "btn"
    b.addAction(UIAction { _ in plog("btn ACTION") }, for: .touchUpInside)
    return b
}

final class LoggingScroll: UIScrollView {
    let name: String
    init(_ n: String, content: CGSize) {
        name = n; super.init(frame: .zero); contentSize = content; backgroundColor = .systemOrange
        isAccessibilityElement = true; accessibilityIdentifier = n
    }
    required init?(coder: NSCoder) { fatalError() }
    override var contentOffset: CGPoint { didSet { if throttled(name, contentOffset.x + contentOffset.y, step: 100) { plog("\(name) inner offset=(\(Int(contentOffset.x)),\(Int(contentOffset.y)))") } } }
}

final class MapDelegate: NSObject, MKMapViewDelegate {
    var calls = 0
    func mapViewDidChangeVisibleRegion(_ m: MKMapView) { calls += 1; if calls == 1 || calls % 25 == 0 { plog(String(format: "map center lat=%.5f lon=%.5f", m.centerCoordinate.latitude, m.centerCoordinate.longitude)) } }
}
@MainActor let mapDelegate = MapDelegate()

struct Host: UIViewRepresentable {
    let build: @MainActor () -> UIView
    func makeUIView(context: Context) -> UIView { build() }
    func updateUIView(_ v: UIView, context: Context) {}
}

struct Page<C: View>: View {
    @State var offset = 0
    let content: C
    init(@ViewBuilder _ c: () -> C) { content = c() }
    var body: some View {
        ScrollView { VStack(spacing: 0) { Color.gray.opacity(0.3).frame(height: 150); content; Color.gray.opacity(0.3).frame(height: 1800) } }
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, new in
                offset = Int(new); if throttled("outer", new, step: 100) { plog("outer scroll offset=\(Int(new))") }
            }
            .overlay(alignment: .topLeading) { Text("off \(offset)").font(.caption2).accessibilityIdentifier("offset") }
    }
}

struct Root: View {
    let which = ProcessInfo.processInfo.environment["CASE"] ?? "ut1a"
    @State var sliderValue = 0.0
    var body: some View {
        switch which {
        case "ut1a": Page { Host { makeButton() }.frame(height: 60) }
        case "ut1b": Host { makeButton() }.frame(width: 240, height: 60)
        case "ut2", "ut2h": Page { Host { TouchView("rep") }.frame(height: 160) }
        case "ut3v": Page { Host { LoggingScroll("rep", content: CGSize(width: 100, height: 1200)) }.frame(height: 300) }
        case "ut3h": Page { Host { LoggingScroll("rep", content: CGSize(width: 1500, height: 100)) }.frame(height: 300) }
        case "ut4": Page { Host { let m = MKMapView(); m.delegate = mapDelegate; m.accessibilityIdentifier = "rep"; return m }.frame(height: 300) }
        case "ut5":
            VStack(spacing: 20) {
                Host { TouchView("rep") }.frame(width: 240, height: 120)
                    .onTapGesture { plog("SwiftUI onTapGesture on rep") }
                    .contextMenu { Button("Menu item") { plog("menu item chosen") } }
                Host { makeButton() }.frame(width: 240, height: 60)
                    .onTapGesture { plog("SwiftUI onTapGesture on button rep") }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onTapGesture { plog("SwiftUI onTapGesture on ancestor") }
        case "ut6":
            VStack(spacing: 20) {
                ZStack { Host { TouchView("rep") }; Color.red.opacity(0.15).contentShape(Rectangle()).onTapGesture { plog("overlay tap (hit testing on)") } }.frame(width: 240, height: 120)
                ZStack { Host { TouchView("rep2") }; Color.red.opacity(0.15).contentShape(Rectangle()).onTapGesture { plog("overlay2 tap (hit testing OFF)") }.allowsHitTesting(false) }.frame(width: 240, height: 120)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        case "ut7":
            Page {
                Host { let s = UISlider(); s.accessibilityIdentifier = "slider"; s.addAction(UIAction { a in sliderEvents += 1; if sliderEvents == 1 || sliderEvents % 10 == 0 { plog("slider value=\(String(format: "%.2f", (a.sender as! UISlider).value)) event#\(sliderEvents)") } }, for: .valueChanged); return s }.frame(height: 60)
                Host { let s = UISwitch(); s.accessibilityIdentifier = "sw"; s.addAction(UIAction { a in plog("switch on=\((a.sender as! UISwitch).isOn)") }, for: .valueChanged); return s }.frame(width: 80, height: 60)
            }
        default: Text("unknown case")
        }
    }
}

@main struct P13App: App { var body: some Scene { WindowGroup { Root() } } }

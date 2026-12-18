// SwiftUI probe: what iOS exposes for SwiftUI's own views, and how SwiftUI scrolls for VoiceOver (iOS stage 4, 2026-12-17).
// Evidence for the map (Task 3, spec section 2.3), the scroll constants (Task 4, spec section 7) and the slider value rule (Task 7,
// divergence 1196). Arms IOS-A1 (every row of spec 2.3), IOS-A5 and IOS-A6 (three-finger scroll and reveal), IOS-A7 (slider value text).
//
// HOW TO RUN (always by UDID: two devices are called "iPhone Air"; the UDID below is the iOS 27.2 one):
//   A1, A7  docs/probes/ios/voiceover/run-app-probe.sh A2187CE7-2DB7-48DE-99F3-536B698B0440 docs/probes/swiftui-ios-accessibility.swift 150
//           The app turns accessibility on in its own process (`_AXSSetAutomationEnabled(1)` through dlsym, off again before exit), hosts each arm
//           in a UIHostingController, waits 350 ms and prints, per element: class, isAccessibilityElement, traits by name (private bits
//           as `private:<bit>`), label, value, hint, container type, modal, identifier, custom actions, rotor count, expanded status and
//           frame, recursing through accessibilityElements, then accessibilityElementCount/`at`, then subviews. Exits 0 after the last arm.
//   A5, A6  CLIENTS=VoiceOverTouch docs/probes/ios/voiceover/run.sh <UDID> docs/probes/swiftui-ios-accessibility.swift testScroll MODE=scroll \
//             KIND=scroll|list VIEWPORT=400 SWIPES=3 NEXTS=0 [TALL=1] [INSIDE=1]
//           (the real VoiceOver of the simulator, switched on by docs/probes/ios/voiceover/client.swift; see the header of run.sh).
//
// FINDINGS (iPhone Air, iOS 27.2, 2026-12-17; every arm run twice, the two runs agreeing unless said):
//
// IOS-A1 (spec 2.3, every row): all rows reproduce; no contradiction. Additions the spec's table lacks:
//   - Slider: label, value "40%" with 0...1 or 0...100 and the plain number otherwise (A7), traits adjustable; Stepper: two buttons
//     "<label>, Decrement" / "<label>, Increment" and the value on both; DatePicker: a static text of the label and a button "Date Picker"
//     (the compact view); ProgressView(value:) value "40%", a spinner "1"; ColorPicker value is a colour name ("red");
//     .menu Picker label "Flavor, Choc"; .segmented a container (type 11) of its segments; Menu = button + private bit 40.
//   - TextField: no label of its own, value the text or the placeholder, trait bit 18; SecureField 18+24; TextEditor 18+47 with 8 rotors;
//     Toggle value "1" / "0" and traits button + toggleButton; List: content elements separate with swipe actions as custom actions on
//     each, selected = selected trait; outline row button + header + expanded; ScrollView container (type 12) holding a
//     "Vertical scroll bar, N pages" adjustable (a lazy list says 60 pages).
//
// IOS-A7 (Task 7, divergence 1196): the percent is decided by the RANGE, not the step. A Slider's value is "N%" only when its range is
//   exactly 0...1 or 0...100 ("0%", "40%", "100%"); any other range gives the plain number ("4" for 0...10, 0.8 for 0...2, 40 for
//   0...99 and 0...101, -3 for -10...10 at -3, 2.5 for 0...10 step 0.5, 400 for 0...1000). The step argument changes nothing: step 5 in 0...100
//   says "40%", step 1 in 0...100 "40%", step 0.1 in 0...1 "40%", step 1 in 0...10 "4", no step in 0...10 "4". The spec 2.3 sentence
//   "with step 1 the number 4" is the 0...10 range, not the step.
//
// IOS-A5 (Task 4 pageStep; MODE=scroll, real VoiceOver, three-finger swipe up = accessibilityScroll(.down), see the UIKit probe's V12):
//   ScrollView and List alike: ONE swipe moves the offset by exactly the viewport's height, animated (about 200 at +0.1 s, settled by
//   +0.6 s): VIEWPORT=400 -68 -> 332 -> 732 -> 1132 (+400 each); VIEWPORT=600 -68 -> 532 -> 1132 -> 1732 (+600 each); List 400 the same
//   332, 732, 1132. (-68 is the status bar inset: the view's frame is 468 high in the window, its content area 400.) No overlap: pageStep =
//   the viewport height (the scroll view's frame less its top inset), not the viewport less a margin. The offset does NOT move inside the
//   call: UIScrollView.accessibilityScroll(_:) returns false on SwiftUI's HostingScrollView / UpdateCoalescingCollectionView and the offset is
//   unchanged on return, so SwiftUI scrolls afterwards through another path: a MetalUI bridge can answer true and scroll itself. The first
//   object asked is SwiftUI's accessibility node, then up through the superviews (node, container, scroll view, ..., window); each returns false.
//   The scroll view carries swiftUI_accessibilityScrollStatus (a block, nil on the List's collection view): the page announcement is built
//   from it; its text could not be read from here (a block), and what VoiceOver says ("Page 2 of 8") was not captured: UNSETTLED.
//   Focus after a swipe (the element VoiceOver lands on): ScrollView row 8k+1 after swipe k at VIEWPORT 400 (R1, R9, R17), 12k+1 at 600
//   (R1, R13, R25); List 400 R6, R11, R16 (rows 5k+1, cells are lazy). Two swipes with INSIDE=1 give the same offsets. The probe cannot say
//   which row is the first of the new page at the moment of the focus callback, so "which row VoiceOver lands on" is UNSETTLED beyond
//   these numbers; the offsets are settled.
//   Did a swipe arrive as accessibilityScroll or as a pan? As accessibilityScroll: the wrapped selector fires once per swipe with
//   direction 4 (down); no pan.
//
// IOS-A6 (Task 4; the next-element walk, ctrl+opt+right, the focus row at each step):
//   - Nothing scrolls while the next element is wholly inside the viewport, or while it only touches the edge (VIEWPORT 400: R7, 350-400,
//     focused with no scroll). The scroll starts when the focus moves to the first element that is wholly BELOW the edge (R8, 400-450).
//   - It scrolls MORE than the least distance (50): VIEWPORT 400: -68 -> 87.17 (+155.17) leaving three rows visible below R7 (the next
//     element R8's bottom lies 105.17 above the edge); the next trigger (R11) scrolls +150 -> 237.17, the next +150. VIEWPORT 600
//     (trigger R12): +155.17, then +150 -> 237.17. VIEWPORT 300 (trigger R6): +155.17, then +150. So the distance does not depend on the
//     viewport: the first step is 155.17, the later ones 150 (3 rows of 50); the first is 5.17 more, which this probe does not explain
//     (UNSETTLED: a safe-area or content-inset rounding). After a scroll the focused (new) element's top is 155.17 above the bottom edge.
//   - A 500-point row (row 8, VIEWPORT 400, TALL=1): moving to it scrolls twice, +380.17 (-68 -> 312.17: its top appears 19.8 below
//     the top edge) then +275 (-> 587.17: its bottom 155.17 above the bottom edge); the later rows then follow with +150 (-> 737.17).
//   - List, VIEWPORT 400: the walk through the List stopped after R4 in both runs (VoiceOver took longer than the test's step), so the
//     List's next-element scroll is UNMEASURED; the three-finger page (A5) is measured for it.
//   Rule for Task 4: scroll only when the target is wholly beyond the edge; then offset += 150 (first time 155.17 here, 150 after)
//   in the reading direction, or for a row taller than the viewport reveal its far edge 155 inside the edge.
//
// Output of IOS-A1 and IOS-A7 follows (two identical runs; the build's objc[] noise removed). Each node's line: class, el=isAccessibilityElement,
// label, value, traits, hint, id, actions, rotors, container, frame. The A5/A6 logs are 20 to 40 lines each and are summarised above.
// app accessibility: false enabled=true
// == text
// AccessibilityNode el=true label="Hello" value=- traits=[staticText] (190,463,39,20)
// == heading
// AccessibilityNode el=true label="Title" value=- traits=[header,staticText] (194,463,33,20)
// == button
// AccessibilityNode el=true label="Go" value=- traits=[button] (199,463,22,20)
// == buttonDisabled
// AccessibilityNode el=true label="Go" value=- traits=[button,notEnabled] (199,463,22,20)
// == buttonSelected
// AccessibilityNode el=true label="Go" value=- traits=[button,selected] (199,463,22,20)
// == buttonImageText
// AccessibilityNode el=true label="Star" value=- traits=[button] (179,463,61,21)
// == tap
// AccessibilityNode el=true label="Tap" value=- traits=[staticText] (196,463,28,20)
// == toggle
// AccessibilityNode el=true label="Wi-Fi" value="1" traits=[button,toggleButton] (30,459,360,28)
// == toggleOff
// AccessibilityNode el=true label="Wi-Fi" value="0" traits=[button,toggleButton] (30,459,360,28)
// == toggleButton
// AccessibilityNode el=true label="Bold" value="1" traits=[button,toggleButton] (181,456,58,34)
// == toggleDisabled
// AccessibilityNode el=true label="Wi-Fi" value="1" traits=[button,notEnabled,toggleButton] (30,459,360,28)
// == slider
// UISlider el=true label=- value="40%" traits=[adjustable] (30,458,360,31)
// == sliderLabel
// UISlider el=true label="Volume" value="4" traits=[adjustable] (30,458,360,31)
// == sliderDisabled
// UISlider el=true label=- value="40%" traits=[notEnabled,adjustable] (30,458,360,31)
// == A7-step1-0to10
// UISlider el=true label=- value="4" traits=[adjustable] (30,458,360,31)
// == A7-step5-0to100
// UISlider el=true label=- value="40%" traits=[adjustable] (30,458,360,31)
// == A7-step1-0to100
// UISlider el=true label=- value="40%" traits=[adjustable] (30,458,360,31)
// == A7-step0.1-0to1
// UISlider el=true label=- value="40%" traits=[adjustable] (30,458,360,31)
// == A7-nostep-0to10
// UISlider el=true label=- value="4" traits=[adjustable] (30,458,360,31)
// == A7-nostep-0to100
// UISlider el=true label=- value="40%" traits=[adjustable] (30,458,360,31)
// == A7-step2-0to10
// UISlider el=true label=- value="4" traits=[adjustable] (30,458,360,31)
// == A7-step1-neg
// UISlider el=true label=- value="-3" traits=[adjustable] (30,458,360,31)
// == A7-step1-fraction
// UISlider el=true label=- value="2.5" traits=[adjustable] (30,458,360,31)
// == A7r-0to1-v0.4
// UISlider el=true label=- value="40%" traits=[adjustable] (30,458,360,31)
// == A7r-0to2-v0.8
// UISlider el=true label=- value="0.8" traits=[adjustable] (30,458,360,31)
// == A7r-0to5-v2
// UISlider el=true label=- value="2" traits=[adjustable] (30,458,360,31)
// == A7r-0to9-v3.6
// UISlider el=true label=- value="3.6" traits=[adjustable] (30,458,360,31)
// == A7r-0to11-v4.4
// UISlider el=true label=- value="4.4" traits=[adjustable] (30,458,360,31)
// == A7r-0to20-v8
// UISlider el=true label=- value="8" traits=[adjustable] (30,458,360,31)
// == A7r-0to50-v20
// UISlider el=true label=- value="20" traits=[adjustable] (30,458,360,31)
// == A7r-0to99-v40
// UISlider el=true label=- value="40" traits=[adjustable] (30,458,360,31)
// == A7r-0to101-v40
// UISlider el=true label=- value="40" traits=[adjustable] (30,458,360,31)
// == A7r-0to200-v80
// UISlider el=true label=- value="80" traits=[adjustable] (30,458,360,31)
// == A7r-0to1000-v400
// UISlider el=true label=- value="400" traits=[adjustable] (30,458,360,31)
// == A7r-1to5-v2
// UISlider el=true label=- value="2" traits=[adjustable] (30,458,360,31)
// == A7r-1to10-v4
// UISlider el=true label=- value="4" traits=[adjustable] (30,458,360,31)
// == A7r-10to20-v14
// UISlider el=true label=- value="14" traits=[adjustable] (30,458,360,31)
// == A7r-0to100-v0
// UISlider el=true label=- value="0%" traits=[adjustable] (30,458,360,31)
// == A7r-0to100-v100
// UISlider el=true label=- value="100%" traits=[adjustable] (30,458,360,31)
// == A7r-0to10-v10
// UISlider el=true label=- value="10" traits=[adjustable] (30,458,360,31)
// == A7r-0to10-v0
// UISlider el=true label=- value="0" traits=[adjustable] (30,458,360,31)
// == stepper
// UIStepper el=false label="Quantity 2" value="2" traits=[]
//   UIAccessibilityElement el=true label="Quantity 2, Decrement" value="2" traits=[button] id=Decrement (296,457,47,32)
//   UIAccessibilityElement el=true label="Quantity 2, Increment" value="2" traits=[button] id=Increment (343,457,47,32)
// == pickerMenu
// UIKitIconPreferringButton el=true label="Flavor, Choc" value=- traits=[button] (170,456,81,34)
// == pickerSeg
// UISegmentedControl el=false container=11
//   UISegment el=true label="Van" value="" traits=[button] (30,458,180,32)
//   UISegment el=true label="Choc" value="" traits=[button,selected] (210,458,180,32)
// == pickerWheel
// UIKitPickerView el=false label="Flavor" value=- traits=[]
//   UIAccessibilityPickerComponent el=true label=- value="Choc" traits=[adjustable,private:19] (30,365,360,216)
// == pickerInline
// UpdateCoalescingCollectionView el=false container=4
//   _UICollectionViewListLayoutSectionBackgr el=false
//   ListCollectionViewCell el=false
//     _UICollectionViewListCellContentView el=false
//       AccessibilityNode el=true label="Van" value=- traits=[button] (38,108,344,52)
//   ListCollectionViewCell el=false
//     _UICollectionViewListCellContentView el=false
//       AccessibilityNode el=true label="Choc" value=- traits=[button,selected] (38,160,344,52)
//   _UICollectionViewListSeparatorView el=false
//   ListCollectionViewHeaderFooter el=false
//     _UICollectionViewListCellContentView el=false
//       AccessibilityNode el=true label="Flavor" value=- traits=[header,staticText] (38,68,344,40)
//   ScrollEdgeEffectView el=false
//   _UIScrollViewScrollIndicator el=false label="Vertical scroll bar, 1 page" value="0%" traits=[adjustable]
// == textField
// UIKitTextField el=true label=- value="Name" traits=[private:18] (30,462,360,22)
// == textFieldValue
// UIKitTextField el=true label=- value="Max" traits=[private:18] (30,462,360,22)
// == textFieldVertical
// VerticalTextView el=true label=- value="Max" traits=[private:18] rotors=8 (30,462,360,22)
// == secure
// UIKitTextField el=true label=- value="•••" traits=[private:18+24] (30,463,360,20)
// == textEditor
// TextEditorTextView el=true label=- value="Body" traits=[private:18+47] rotors=8 (30,433,360,80)
// == image
// AccessibilityNode el=true label="Favorite" value=- traits=[image] (201,464,19,18)
// == imageLabel
// AccessibilityNode el=true label="Fav" value=- traits=[image] (201,464,19,18)
// == imageDecor
// == label
// AccessibilityNode el=true label="Inbox" value=- traits=[staticText] (176,463,71,20)
// == link
// AccessibilityNode el=true label="Site" value=- traits=[link] (195,463,29,20)
// == textLink
// AccessibilityNode el=true label="See docs now" value=- traits=[staticText] rotors=1 (157,463,106,20)
// == progress
// AccessibilityNode el=true label=- value="40%" traits=[updatesFrequently] (30,471,360,4)
// == progressLabel
// AccessibilityNode el=true label="Loading" value="40%" traits=[updatesFrequently] (30,459,360,28)
// == busy
// AccessibilityNode el=true label=- value="1" traits=[updatesFrequently] (200,463,20,20)
// == busyLabel
// AccessibilityNode el=true label="Loading" value="1" traits=[updatesFrequently] (180,450,61,47)
// == disclosureOpen
// AccessibilityNode el=true label="More" value=- traits=[button] expanded=true (30,449,360,28)
// AccessibilityNode el=true label="Inside" value=- traits=[staticText] (187,477,45,20)
// == disclosureClosed
// AccessibilityNode el=true label="More" value=- traits=[button] expanded=false (30,459,360,28)
// == menu
// AccessibilityNode el=true label="Options" value=- traits=[button,private:40] (180,463,60,20)
// == contextMenu
// AccessibilityNode el=true label="Ctx" value=- traits=[staticText] (197,463,26,20)
// == color
// UIColorWell el=true label="Color" value="red" traits=[button] (30,459,360,28)
// == date
// AccessibilityNode el=true label="When" value=- traits=[staticText] (30,463,45,20)
// _UIDatePickerIOSCompactView el=true label="Date Picker" value="12/31/69" traits=[button] (267,456,123,34)
// == named
// AccessibilityNode el=true label="Msg" value=- traits=[staticText] actions=["Flag", "Archive"] (194,463,33,20)
// == defaultAction
// AccessibilityNode el=true label="Act" value=- traits=[button,staticText] (197,463,26,20)
// == adjustable
// AccessibilityNode el=true label="Rate" value="3" traits=[staticText,adjustable] (193,463,35,20)
// == hint
// AccessibilityNode el=true label="Go" value=- traits=[button] hint="Does it" (199,463,22,20)
// == contain
// AccessibilityNode el=false container=4 (204,452,11,43)
//   AccessibilityNode el=true label="A" value=- traits=[staticText] (204,452,11,20)
//   AccessibilityNode el=true label="B" value=- traits=[staticText] (204,474,11,20)
// == containLabel
// AccessibilityNode el=false label="Box" value=- traits=[] container=4 (204,452,11,43)
//   AccessibilityNode el=true label="A" value=- traits=[staticText] (204,452,11,20)
//   AccessibilityNode el=true label="B" value=- traits=[staticText] (204,474,11,20)
// == combine
// AccessibilityNode el=true label="A, B" value=- traits=[staticText] (204,452,11,43)
// == ignore
// AccessibilityNode el=true label="Ig" value=- traits=[] (204,463,11,20)
// == plainStack
// AccessibilityNode el=true label="A" value=- traits=[staticText] (204,452,11,20)
// AccessibilityNode el=true label="B" value=- traits=[staticText] (204,474,11,20)
// == hidden
// == modal
// AccessibilityNode el=false container=4 modal (204,463,11,20)
//   AccessibilityNode el=true label="A" value=- traits=[staticText] (204,463,11,20)
// == selectable
// AccessibilityNode el=true label="Sel me" value=- traits=[staticText] (184,463,52,20)
// == updates
// AccessibilityNode el=true label="12:00" value=- traits=[staticText,updatesFrequently] (189,463,43,20)
// == scroll
// HostingScrollView el=false container=12
//   AccessibilityNode el=true label="R0" value=- traits=[staticText] (199,443,21,20)
//   AccessibilityNode el=true label="R1" value=- traits=[staticText] (201,491,18,20)
//   AccessibilityNode el=true label="R2" value=- traits=[staticText] (200,539,21,20)
//   AccessibilityNode el=true label="R3" value=- traits=[staticText] (199,587,21,20)
//   AccessibilityNode el=true label="R4" value=- traits=[staticText] (199,635,21,20)
//   AccessibilityNode el=true label="R5" value=- traits=[staticText] (199,683,21,20)
//   _UIScrollViewScrollIndicator el=false label="Vertical scroll bar, 4 pages" value="0%" traits=[adjustable]
// == lazy
// HostingScrollView el=false container=12
//   AccessibilityLazyLayoutNode el=false container=4 (200,443,20,325)
//     AccessibilityNode el=true label="L0" value=- traits=[staticText] (200,443,19,20)
//     AccessibilityNode el=true label="L1" value=- traits=[staticText] (202,491,16,20)
//     AccessibilityNode el=true label="L3" value=- traits=[staticText] (200,748,20,20)
//     AccessibilityNode el=true label="L2" value=- traits=[staticText] (200,748,19,20)
//   _UIScrollViewScrollIndicator el=false label="Vertical scroll bar, 60 pages" value="0%" traits=[adjustable]
// == list
// UpdateCoalescingCollectionView el=false container=4
//   _UICollectionViewListLayoutSectionBackgr el=false
//   ListCollectionViewCell el=false
//     _UICollectionViewListCellContentView el=false
//       AccessibilityNode el=true label="One" value=- traits=[staticText] (38,388,344,52)
//   ListCollectionViewCell el=false
//     _UICollectionViewListCellContentView el=false
//       AccessibilityNode el=true label="Two" value=- traits=[button] (38,440,344,52)
//   _UICollectionViewListSeparatorView el=false
//   ListCollectionViewHeaderFooter el=false
//     _UICollectionViewListCellContentView el=false
//       AccessibilityNode el=true label="Head" value=- traits=[header,staticText] (38,348,344,40)
//   _UIScrollViewScrollIndicator el=false label="Vertical scroll bar, 1 page" value="0%" traits=[adjustable]
// == listSel
// UpdateCoalescingCollectionView el=false container=4
//   _UICollectionViewListLayoutSectionBackgr el=false
//   ListCollectionViewCell el=false
//     _UICollectionViewListCellContentView el=false
//       AccessibilityNode el=true label="a" value=- traits=[staticText] (38,408,344,52)
//   ListCollectionViewCell el=false
//     _UICollectionViewListCellContentView el=false
//       AccessibilityNode el=true label="b" value=- traits=[selected,staticText] (38,460,344,52)
//   _UICollectionViewListSeparatorView el=false
//   _UIScrollViewScrollIndicator el=false label="Vertical scroll bar, 1 page" value="0%" traits=[adjustable]
// == listSwipe
// UpdateCoalescingCollectionView el=false container=4
//   _UICollectionViewListLayoutSectionBackgr el=false
//   ListCollectionViewCell el=false
//     _UICollectionViewListCellContentView el=false
//       AccessibilityNode el=true label="Mail" value=- traits=[staticText] actions=["Trash"] (58,464,31,20)
//       AccessibilityNode el=true label="Now" value=- traits=[staticText] actions=["Trash"] (97,464,34,20)
//   _UIScrollViewScrollIndicator el=false label="Vertical scroll bar, 1 page" value="0%" traits=[adjustable]
// == outline
// UpdateCoalescingCollectionView el=false container=4
//   _UICollectionViewListLayoutSectionBackgr el=false
//   ListCollectionViewCell el=false
//     _UICollectionViewListCellContentView el=false
//       AccessibilityNode el=true label="P" value=- traits=[button,header] expanded=false (38,433,344,52)
//   _UIScrollViewScrollIndicator el=false label="Vertical scroll bar, 1 page" value="0%" traits=[adjustable]
// == nav
// AccessibilityNode el=true label="Body" value=- traits=[staticText] (190,521,39,20)
// UIKitNavigationBar el=false container=4
//   AccessibilityNode el=true label="Edit" value=- traits=[button] (316,362,54,36)
//   UILabel el=true label="Title" value=- traits=[header] (46,416,69,41)
// _UIFloatingBarContainerView el=false label="Toolbar" value=- traits=[]
// == tab
// AccessibilityNode el=false container=4 (193,421,33,20)
//   AccessibilityNode el=true label="First" value=- traits=[staticText] (193,421,33,20)
// UITabBar el=false label="Tab Bar" value=- traits=[] container=4
//   _UITabButton el=true label="F" value=- traits=[button,selected,private:28] (120,544,94,54)
//   _UITabButton el=true label="S" value=- traits=[button,private:28] (206,544,94,54)
//   _UITabButton el=true label="F" value=- traits=[button,selected,private:28] (120,544,94,54)
//   _UITabButton el=true label="S" value=- traits=[button,private:28] (206,544,94,54)
//
import SwiftUI
import UIKit
import Accessibility
import ObjectiveC

let names: [(UInt64, String)] = [(UIAccessibilityTraits.button.rawValue,"button"),(UIAccessibilityTraits.link.rawValue,"link"),(UIAccessibilityTraits.header.rawValue,"header"),(UIAccessibilityTraits.searchField.rawValue,"search"),(UIAccessibilityTraits.image.rawValue,"image"),(UIAccessibilityTraits.selected.rawValue,"selected"),(UIAccessibilityTraits.keyboardKey.rawValue,"key"),(UIAccessibilityTraits.staticText.rawValue,"staticText"),(UIAccessibilityTraits.summaryElement.rawValue,"summary"),(UIAccessibilityTraits.notEnabled.rawValue,"notEnabled"),(UIAccessibilityTraits.updatesFrequently.rawValue,"updatesFrequently"),(UIAccessibilityTraits.adjustable.rawValue,"adjustable"),(UIAccessibilityTraits.allowsDirectInteraction.rawValue,"direct"),(UIAccessibilityTraits.causesPageTurn.rawValue,"pageTurn"),(UIAccessibilityTraits.tabBar.rawValue,"tabBar"),(UIAccessibilityTraits.toggleButton.rawValue,"toggleButton"),(UIAccessibilityTraits.supportsZoom.rawValue,"zoom")]
func T(_ t: UIAccessibilityTraits) -> String { var r = t.rawValue; var o: [String] = []; for (b,n) in names where b != 0 && r & b == b { o.append(n); r &= ~b }; if r != 0 { o.append("private:" + (0..<64).filter { r >> UInt64($0) & 1 == 1 }.map(String.init).joined(separator: "+")) }; return o.joined(separator: ",") }
@MainActor func dump(_ o: NSObject, _ d: Int, _ budget: inout Int) {
    guard budget > 0 else { return }; budget -= 1
    let pad = String(repeating: "  ", count: d)
    let cls = String(describing: type(of: o)).prefix(40)
    let els = o.accessibilityElements as? [NSObject]
    let n = o.accessibilityElementCount()
    let isEl = o.isAccessibilityElement
    let ct = o.accessibilityContainerType.rawValue
    var line = "\(pad)\(cls) el=\(isEl)"
    if isEl || o.accessibilityLabel != nil { line += " label=\(o.accessibilityLabel.map { "\"\($0)\"" } ?? "-") value=\(o.accessibilityValue.map { "\"\($0)\"" } ?? "-") traits=[\(T(o.accessibilityTraits))]" }
    if let h = o.accessibilityHint { line += " hint=\"\(h)\"" }
    if ct != 0 { line += " container=\(ct)" }
    if o.accessibilityViewIsModal { line += " modal" }
    if let i = (o as? UIAccessibilityIdentification)?.accessibilityIdentifier, !i.isEmpty { line += " id=\(i)" }
    if let a = o.accessibilityCustomActions, !a.isEmpty { line += " actions=\(a.map(\.name))" }
    if let r = o.accessibilityCustomRotors, !r.isEmpty { line += " rotors=\(r.count)" }
    let ex = o.accessibilityExpandedStatus; if ex != .unsupported { line += " expanded=\(ex == .expanded)" }
    if !(o is UIView) || isEl { let f = o.accessibilityFrame; line += String(format: " (%.0f,%.0f,%.0f,%.0f)", f.minX, f.minY, f.width, f.height) }
    let interesting = isEl || ct != 0 || !(o is UIView) || (o.accessibilityLabel != nil) || String(cls).contains("Scroll") || String(cls).contains("Collection")
    if interesting { print(line) }
    if isEl { return }
    var kids: [NSObject] = els ?? []
    if kids.isEmpty, n > 0, n != NSNotFound { kids = (0..<min(n, 60)).compactMap { o.accessibilityElement(at: $0) as? NSObject } }
    if kids.isEmpty, let v = o as? UIView { kids = v.subviews }
    for k in kids { dump(k, interesting ? d + 1 : d, &budget) }
}
struct Arm: Identifiable { let id: String; let v: AnyView; init<V: View>(_ i: String, @ViewBuilder _ v: () -> V) { id = i; self.v = AnyView(v()) } }
struct Node: Identifiable { let id: String; var kids: [Node]? }
@MainActor let arms: [Arm] = [
 Arm("text") { Text("Hello") }, Arm("heading") { Text("Title").accessibilityAddTraits(.isHeader) },
 Arm("button") { Button("Go") {} }, Arm("buttonDisabled") { Button("Go") {}.disabled(true) }, Arm("buttonSelected") { Button("Go") {}.accessibilityAddTraits(.isSelected) },
 Arm("buttonImageText") { Button { } label: { Image(systemName: "star"); Text("Star") } },
 Arm("tap") { Text("Tap").onTapGesture {} },
 Arm("toggle") { Toggle("Wi-Fi", isOn: .constant(true)) }, Arm("toggleOff") { Toggle("Wi-Fi", isOn: .constant(false)) }, Arm("toggleButton") { Toggle("Bold", isOn: .constant(true)).toggleStyle(.button) }, Arm("toggleDisabled") { Toggle("Wi-Fi", isOn: .constant(true)).disabled(true) },
 Arm("slider") { Slider(value: .constant(0.4)) }, Arm("sliderLabel") { Slider(value: .constant(4), in: 0...10, step: 1) { Text("Volume") } }, Arm("sliderDisabled") { Slider(value: .constant(0.4)).disabled(true) },
 Arm("A7-step1-0to10") { Slider(value: .constant(4), in: 0...10, step: 1) },
 Arm("A7-step5-0to100") { Slider(value: .constant(40), in: 0...100, step: 5) },
 Arm("A7-step1-0to100") { Slider(value: .constant(40), in: 0...100, step: 1) },
 Arm("A7-step0.1-0to1") { Slider(value: .constant(0.4), in: 0...1, step: 0.1) },
 Arm("A7-nostep-0to10") { Slider(value: .constant(4), in: 0...10) },
 Arm("A7-nostep-0to100") { Slider(value: .constant(40), in: 0...100) },
 Arm("A7-step2-0to10") { Slider(value: .constant(4), in: 0...10, step: 2) },
 Arm("A7-step1-neg") { Slider(value: .constant(-3), in: -10...10, step: 1) },
 Arm("A7-step1-fraction") { Slider(value: .constant(2.5), in: 0...10, step: 0.5) },
 Arm("A7r-0to1-v0.4") { Slider(value: .constant(0.4), in: 0...1) },
 Arm("A7r-0to2-v0.8") { Slider(value: .constant(0.8), in: 0...2) },
 Arm("A7r-0to5-v2") { Slider(value: .constant(2), in: 0...5) },
 Arm("A7r-0to9-v3.6") { Slider(value: .constant(3.6), in: 0...9) },
 Arm("A7r-0to11-v4.4") { Slider(value: .constant(4.4), in: 0...11) },
 Arm("A7r-0to20-v8") { Slider(value: .constant(8), in: 0...20) },
 Arm("A7r-0to50-v20") { Slider(value: .constant(20), in: 0...50) },
 Arm("A7r-0to99-v40") { Slider(value: .constant(40), in: 0...99) },
 Arm("A7r-0to101-v40") { Slider(value: .constant(40), in: 0...101) },
 Arm("A7r-0to200-v80") { Slider(value: .constant(80), in: 0...200) },
 Arm("A7r-0to1000-v400") { Slider(value: .constant(400), in: 0...1000) },
 Arm("A7r-1to5-v2") { Slider(value: .constant(2), in: 1...5) },
 Arm("A7r-1to10-v4") { Slider(value: .constant(4), in: 1...10) },
 Arm("A7r-10to20-v14") { Slider(value: .constant(14), in: 10...20) },
 Arm("A7r-0to100-v0") { Slider(value: .constant(0), in: 0...100) },
 Arm("A7r-0to100-v100") { Slider(value: .constant(100), in: 0...100) },
 Arm("A7r-0to10-v10") { Slider(value: .constant(10), in: 0...10) },
 Arm("A7r-0to10-v0") { Slider(value: .constant(0), in: 0...10) },
 Arm("stepper") { Stepper("Quantity 2", value: .constant(2)) },
 Arm("pickerMenu") { Picker("Flavor", selection: .constant(1)) { Text("Van").tag(0); Text("Choc").tag(1) }.pickerStyle(.menu) },
 Arm("pickerSeg") { Picker("Flavor", selection: .constant(1)) { Text("Van").tag(0); Text("Choc").tag(1) }.pickerStyle(.segmented) },
 Arm("pickerWheel") { Picker("Flavor", selection: .constant(1)) { Text("Van").tag(0); Text("Choc").tag(1) }.pickerStyle(.wheel) },
 Arm("pickerInline") { List { Picker("Flavor", selection: .constant(1)) { Text("Van").tag(0); Text("Choc").tag(1) }.pickerStyle(.inline) } },
 Arm("textField") { TextField("Name", text: .constant("")) }, Arm("textFieldValue") { TextField("Name", text: .constant("Max")) }, Arm("textFieldVertical") { TextField("Name", text: .constant("Max"), axis: .vertical) },
 Arm("secure") { SecureField("Pass", text: .constant("abc")) }, Arm("textEditor") { TextEditor(text: .constant("Body")).frame(height: 80) },
 Arm("image") { Image(systemName: "star.fill") }, Arm("imageLabel") { Image(systemName: "star").accessibilityLabel("Fav") }, Arm("imageDecor") { Image(decorative: "x") }, Arm("label") { Label("Inbox", systemImage: "tray") },
 Arm("link") { Link("Site", destination: URL(string: "https://example.com")!) }, Arm("textLink") { Text("See [docs](https://example.com) now") },
 Arm("progress") { ProgressView(value: 0.4) }, Arm("progressLabel") { ProgressView("Loading", value: 0.4) }, Arm("busy") { ProgressView() }, Arm("busyLabel") { ProgressView("Loading") },
 Arm("disclosureOpen") { DisclosureGroup("More", isExpanded: .constant(true)) { Text("Inside") } }, Arm("disclosureClosed") { DisclosureGroup("More", isExpanded: .constant(false)) { Text("Inside") } },
 Arm("menu") { Menu("Options") { Button("A") {} } }, Arm("contextMenu") { Text("Ctx").contextMenu { Button("Copy") {} } },
 Arm("color") { ColorPicker("Tint", selection: .constant(.red)) }, Arm("date") { DatePicker("When", selection: .constant(Date(timeIntervalSince1970: 0)), displayedComponents: .date) },
 Arm("named") { Text("Msg").accessibilityAction(named: "Archive") {}.accessibilityAction(named: "Flag") {} },
 Arm("defaultAction") { Text("Act").accessibilityAction {} },
 Arm("adjustable") { Text("Rate").accessibilityValue("3").accessibilityAdjustableAction { _ in } },
 Arm("hint") { Button("Go") {}.accessibilityHint("Does it").accessibilityIdentifier("go") },
 Arm("contain") { VStack { Text("A"); Text("B") }.accessibilityElement(children: .contain) }, Arm("containLabel") { VStack { Text("A"); Text("B") }.accessibilityElement(children: .contain).accessibilityLabel("Box") },
 Arm("combine") { VStack { Text("A"); Text("B") }.accessibilityElement(children: .combine) }, Arm("ignore") { VStack { Text("A") }.accessibilityElement(children: .ignore).accessibilityLabel("Ig") },
 Arm("plainStack") { VStack { Text("A"); Text("B") } }, Arm("hidden") { Text("H").accessibilityHidden(true) },
 Arm("modal") { VStack { Text("A") }.accessibilityElement(children: .contain).accessibilityAddTraits(.isModal) },
 Arm("selectable") { Text("Sel me").textSelection(.enabled) }, Arm("updates") { Text("12:00").accessibilityAddTraits(.updatesFrequently) },
 Arm("scroll") { ScrollView { VStack { ForEach(0..<6) { Text("R\($0)").frame(height: 40) } } }.frame(height: 80) }, Arm("lazy") { ScrollView { LazyVStack { ForEach(0..<100) { Text("L\($0)").frame(height: 40) } } }.frame(height: 80) },
 Arm("list") { List { Section("Head") { Text("One"); Button("Two") {} } }.frame(height: 250) },
 Arm("listSel") { List(selection: .constant(Set(["b"]))) { Text("a").tag("a"); Text("b").tag("b") }.frame(height: 200) },
 Arm("listSwipe") { List { HStack { Text("Mail"); Text("Now") }.swipeActions { Button("Trash") {} } }.frame(height: 120) },
 Arm("outline") { List([Node(id: "P", kids: [Node(id: "C")])], children: \.kids) { Text($0.id) }.frame(height: 150) },
 Arm("nav") { NavigationStack { Text("Body").navigationTitle("Title").toolbar { Button("Edit") {} } }.frame(height: 250) },
 Arm("tab") { TabView { Text("First").tabItem { Label("F", systemImage: "1.circle") }; Text("Second").tabItem { Label("S", systemImage: "2.circle") } }.frame(height: 300) },
]
struct Root: View { let arm: Arm; var body: some View { arm.v.frame(width: 360) } }
// ---- MODE=scroll (IOS-A5, IOS-A6): drive it with docs/probes/ios/voiceover/run.sh and the UI test `testScroll` ----
// A SwiftUI ScrollView (KIND=scroll) or List (KIND=list) of 60 rows 50 pt high at the top of the screen, VIEWPORT points high
// (default 400); TALL=1 makes row 8 500 points high. Logs the settled contentOffset 0.5 s after the last change, every VoiceOver
// focus change (`@AccessibilityFocusState`), and every `accessibilityScroll(_:)` on any UIScrollView (the method is wrapped, so
// a VoiceOver scroll is told from a pan) with the offset 0.1, 0.6 and 1.5 s later.
let t0 = ProcessInfo.processInfo.systemUptime
func log(_ s: String) { print(String(format: "%.2f ", ProcessInfo.processInfo.systemUptime - t0) + s); fflush(stdout) }
@MainActor var lastOffset: CGFloat = 0, settleTask: Task<Void, Never>?
@MainActor func offsetChanged(_ y: CGFloat) {
    lastOffset = y; settleTask?.cancel()
    settleTask = Task { try? await Task.sleep(for: .milliseconds(500)); if !Task.isCancelled { log("offset settled \(y)") } }
}
struct ScrollRoot: View {
    let kind: String, viewport: CGFloat, tall: Bool
    @AccessibilityFocusState var f: Int?
    func h(_ i: Int) -> CGFloat { tall && i == 8 ? 500 : 50 }
    func row(_ i: Int) -> some View { Text("R\(i)").frame(maxWidth: .infinity, minHeight: h(i), maxHeight: h(i), alignment: .leading).accessibilityFocused($f, equals: i) }
    var body: some View {
        VStack(spacing: 0) {
            Group {
                if kind == "list" { List(0..<60, id: \.self) { i in row(i) }.listStyle(.plain) }
                else { ScrollView { VStack(spacing: 0) { ForEach(0..<60) { i in row(i) } } } }
            }.frame(height: viewport)
                .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, y in offsetChanged(y) }
            Spacer()
        }.onChange(of: f) { _, b in log("focus \(b.map { "R\($0)" } ?? "nil") at offset \(lastOffset) (row top \(CGFloat(b ?? 0) * 50) bottom \(CGFloat(b ?? 0) * 50 + 50))") }
    }
}
@MainActor func scrollStatus(_ sv: UIScrollView) -> String {
    let k = "swiftUI_accessibilityScrollStatus"
    return sv.responds(to: NSSelectorFromString(k)) ? String(describing: sv.value(forKey: k) ?? "nil") : "(no \(k))"
}
@MainActor func describeScrollViews(_ v: UIView, _ w: UIWindow) {
    if let sv = v as? UIScrollView, sv.bounds.height > 100 { log("scroll view \(type(of: sv)) frame in window \(sv.convert(sv.bounds, to: w)) adjustedContentInset \(sv.adjustedContentInset) contentInset \(sv.contentInset) contentSize \(sv.contentSize) offset \(sv.contentOffset) status=\(scrollStatus(sv))") }
    for c in v.subviews { describeScrollViews(c, w) }
}
@MainActor func hookAccessibilityScroll() {
    let sel = #selector(UIView.accessibilityScroll(_:))
    guard let m = class_getInstanceMethod(UIScrollView.self, sel) else { log("no accessibilityScroll on UIScrollView"); return }
    typealias F = @convention(c) (AnyObject, Selector, Int) -> Bool
    let orig = unsafeBitCast(method_getImplementation(m), to: F.self)
    let blk: @convention(block) (AnyObject, Int) -> Bool = { o, d in
        let sv = o as? UIScrollView; let before = sv?.contentOffset.y ?? -1
        let r = orig(o, sel, d); log("accessibilityScroll(dir \(d)) on \(type(of: o)) -> \(r), offset \(before) -> \(sv?.contentOffset.y ?? -1)")
        if let sv, sv is UIScrollView, !(type(of: sv) == UIScrollView.self && false) { for t in [0.1, 0.6, 1.5] { DispatchQueue.main.asyncAfter(deadline: .now() + t) { log("  +\(t) s \(type(of: sv)) offset \(sv.contentOffset.y)" + (t == 1.5 ? " status=\(scrollStatus(sv))" : "")) } } }
        return r }
    method_setImplementation(m, imp_implementationWithBlock(blk))
    var names: [String] = []; var c: AnyClass? = UIScrollView.self
    while let k = c { var n: UInt32 = 0; if let l = class_copyMethodList(k, &n) { for i in 0..<Int(n) { let nm = NSStringFromSelector(method_getName(l[i])); if nm.lowercased().contains("scrollstatus") { names.append("\(k).\(nm)") } }; free(l) }; c = class_getSuperclass(k) }
    log("selectors with 'scrollstatus': \(names)")
}

@main final class D: UIResponder, UIApplicationDelegate, UIWindowSceneDelegate {
    var window: UIWindow?
    func application(_ a: UIApplication, configurationForConnecting s: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration { let c = UISceneConfiguration(name: nil, sessionRole: s.role); c.delegateClass = D.self; return c }
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        let env = ProcessInfo.processInfo.environment
        if env["MODE"] == "scroll" {
            let w = UIWindow(windowScene: scene as! UIWindowScene); window = w
            let vc = UIHostingController(rootView: ScrollRoot(kind: env["KIND"] ?? "scroll", viewport: CGFloat(Double(env["VIEWPORT"] ?? "400") ?? 400), tall: env["TALL"] == "1"))
            w.rootViewController = vc; w.makeKeyAndVisible(); hookAccessibilityScroll()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { describeScrollViews(w, w) }
            log("START scroll kind=\(env["KIND"] ?? "scroll") viewport=\(env["VIEWPORT"] ?? "400") vo=\(UIAccessibility.isVoiceOverRunning) window=\(w.bounds) safeTop=\(w.safeAreaInsets.top)")
            return
        }
        let h = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW)
        if let s = dlsym(h, "_AXSSetAutomationEnabled") { unsafeBitCast(s, to: (@convention(c) (Int32) -> Void).self)(1) }
        let w = UIWindow(windowScene: scene as! UIWindowScene); window = w; w.rootViewController = UIViewController(); w.makeKeyAndVisible()
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            print("app accessibility: \(UIAccessibility.isVoiceOverRunning) enabled=\({ if #available(iOS 27, *) { return AccessibilitySettings.isApplicationAccessibilityEnabled }; return false }())")
            for a in arms {
                let vc = UIHostingController(rootView: Root(arm: a)); w.rootViewController = vc; w.layoutIfNeeded()
                try? await Task.sleep(for: .milliseconds(350))
                print("== \(a.id)"); var b = 60; dump(vc.view, 0, &b)
            }
            if let s = dlsym(h, "_AXSSetAutomationEnabled") { unsafeBitCast(s, to: (@convention(c) (Int32) -> Void).self)(0) }
            fflush(stdout); exit(0)
        }
    }
}

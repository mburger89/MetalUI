// SwiftUI probe P15: XCUITest accessibility tree around a representable (iOS stage 5, Task L0, 2026-12-20). Evidence for the rulings the spec's section 12 names.
//
// HOW TO RUN: docs/probes/ios/run-ui-probe.sh docs/probes/ios/ui/p15-representable-ax <UDID>
//
// FINDINGS:
// - UA1. The representable's UIButton is one Button element in tree order between the SwiftUI Texts "Before" and "After" ("Before" at y 367, the button at 403, "After" at 469 on the phone), with the button's title as its StaticText child; it is found by its title and a tap runs its action.
// - UA2a. .accessibilityLabel("Custom label") on the representable relabels that Button (found as "Custom label", no longer as "RepButton"); its inner StaticText keeps "RepButton".
// - UA2b. FLAG, differs from the spec (11) and from macOS NV-I: .accessibilityHidden(true) on the representable does NOT remove the UIButton from XCUITest's tree (Button "RepButton" still present, button count 1). Measured through XCUITest only; VoiceOver itself is human check IOSNV8.
// - UA2c. .accessibilityIdentifier("repId") lands on the Button.
// - UA3. A non-element UIView holding two UIButtons: Sub1 and Sub2 are Buttons (each with a StaticText title) inside two nested "Other" elements the size of the container, in place between "Before" and "After"; Sub2 is tappable and runs its action. So an element container's children are the representable's children in place.
//
// RECORDED 2026-12-20, iOS Simulator 27.3 (iPhone 17e and iPad (A16), both made for this run), Xcode 27.3 (27C47) / Apple Swift 6.4, by docs/probes/ios/run-ui-probe.sh;
// the machine was loaded (load average 80 to 550), which moves the millisecond figures below, not the structure.
// Run 2 equals run 1 on both devices once the hexadecimal element addresses in the "dbg" lines are ignored (they differ per run).
//
// OUTPUT, run 1, verbatim (log lines the app and the test wrote, in order; t= is CACurrentMediaTime in seconds).
// ---- iPhone 17e ----
// P15 ===== case ua1
// P15 el type=4 id="" label="" frame=0,0,390,844
// P15 el type=1 id="" label="" frame=0,0,390,844
// P15 el type=1 id="" label="" frame=0,0,390,844
// P15 el type=1 id="" label="" frame=0,0,390,844
// P15 el type=1 id="" label="" frame=0,0,390,844
// P15 el type=48 id="before" label="Before" frame=169,367,50,20
// P15 el type=9 id="" label="RepButton" frame=0,403,390,50
// P15 el type=48 id="after" label="After" frame=176,469,37,20
// P15 el type=48 id="" label="RepButton" frame=158,419,73,18
// P15 dbg Other, 0x10ac2ea80, {{0.0, 0.0}, {390.0, 844.0}}
// P15 dbg Other, 0x10ac2ebc0, {{0.0, 0.0}, {390.0, 844.0}}
// P15 dbg Other, 0x10ac2e1c0, {{0.0, 0.0}, {390.0, 844.0}}
// P15 dbg Other, 0x10ac2e300, {{0.0, 0.0}, {390.0, 844.0}}
// P15 dbg StaticText, 0x10ac2e440, {{169.8, 367.2}, {50.3, 20.3}}, identifier: 'before', label: 'Before'
// P15 dbg Button, 0x10ac2e6c0, {{0.0, 403.7}, {390.0, 50.0}}, label: 'RepButton'
// P15 dbg StaticText, 0x10ac2e800, {{158.7, 419.7}, {73.0, 18.0}}, label: 'RepButton'
// P15 dbg StaticText, 0x10ac2e580, {{176.2, 469.5}, {37.7, 20.3}}, identifier: 'after', label: 'After'
// P15 buttons[RepButton] exists=true
// P15 t=942449.234 RepButton ACTION
// P15 ===== case ua2a
// P15 el type=4 id="" label="" frame=0,0,390,844
// P15 el type=1 id="" label="" frame=0,0,390,844
// P15 el type=1 id="" label="" frame=0,0,390,844
// P15 el type=1 id="" label="" frame=0,0,390,844
// P15 el type=1 id="" label="" frame=0,0,390,844
// P15 el type=48 id="before" label="Before" frame=169,367,50,20
// P15 el type=9 id="" label="Custom label" frame=0,403,390,50
// P15 el type=48 id="after" label="After" frame=176,469,37,20
// P15 el type=48 id="" label="RepButton" frame=158,419,73,18
// P15 dbg Other, 0x10a095680, {{0.0, 0.0}, {390.0, 844.0}}
// P15 dbg Other, 0x10a095400, {{0.0, 0.0}, {390.0, 844.0}}
// P15 dbg Other, 0x10a095cc0, {{0.0, 0.0}, {390.0, 844.0}}
// P15 dbg Other, 0x10a096080, {{0.0, 0.0}, {390.0, 844.0}}
// P15 dbg StaticText, 0x10a0957c0, {{169.8, 367.2}, {50.3, 20.3}}, identifier: 'before', label: 'Before'
// P15 dbg Button, 0x10a095e00, {{0.0, 403.7}, {390.0, 50.0}}, label: 'Custom label'
// P15 dbg StaticText, 0x10a095b80, {{158.7, 419.7}, {73.0, 18.0}}, label: 'RepButton'
// P15 dbg StaticText, 0x10a095900, {{176.2, 469.5}, {37.7, 20.3}}, identifier: 'after', label: 'After'
// P15 buttons[Custom label] exists=true buttons[RepButton] exists=false
// P15 ===== case ua2b
// P15 el type=4 id="" label="" frame=0,0,390,844
// P15 el type=1 id="" label="" frame=0,0,390,844
// P15 el type=1 id="" label="" frame=0,0,390,844
// P15 el type=1 id="" label="" frame=0,0,390,844
// P15 el type=1 id="" label="" frame=0,0,390,844
// P15 el type=48 id="before" label="Before" frame=169,367,50,20
// P15 el type=9 id="" label="RepButton" frame=0,403,390,50
// P15 el type=48 id="after" label="After" frame=176,469,37,20
// P15 el type=48 id="" label="RepButton" frame=158,419,73,18
// P15 dbg Other, 0x10ac2d400, {{0.0, 0.0}, {390.0, 844.0}}
// P15 dbg Other, 0x10ac2d540, {{0.0, 0.0}, {390.0, 844.0}}
// P15 dbg Other, 0x10ac2c000, {{0.0, 0.0}, {390.0, 844.0}}
// P15 dbg Other, 0x10ac2c3c0, {{0.0, 0.0}, {390.0, 844.0}}
// P15 dbg StaticText, 0x10ac2c780, {{169.8, 367.2}, {50.3, 20.3}}, identifier: 'before', label: 'Before'
// P15 dbg Button, 0x10ac2c500, {{0.0, 403.7}, {390.0, 50.0}}, label: 'RepButton'
// P15 dbg StaticText, 0x10ac2c640, {{158.7, 419.7}, {73.0, 18.0}}, label: 'RepButton'
// P15 dbg StaticText, 0x10ac2c280, {{176.2, 469.5}, {37.7, 20.3}}, identifier: 'after', label: 'After'
// P15 buttons[RepButton] exists=true buttonCount=1
// P15 ===== case ua2c
// P15 el type=4 id="" label="" frame=0,0,390,844
// P15 el type=1 id="" label="" frame=0,0,390,844
// P15 el type=1 id="" label="" frame=0,0,390,844
// P15 el type=1 id="" label="" frame=0,0,390,844
// P15 el type=1 id="" label="" frame=0,0,390,844
// P15 el type=48 id="before" label="Before" frame=169,367,50,20
// P15 el type=9 id="repId" label="RepButton" frame=0,403,390,50
// P15 el type=48 id="after" label="After" frame=176,469,37,20
// P15 el type=48 id="" label="RepButton" frame=158,419,73,18
// P15 dbg Other, 0x10a094a00, {{0.0, 0.0}, {390.0, 844.0}}
// P15 dbg Other, 0x10a097980, {{0.0, 0.0}, {390.0, 844.0}}
// P15 dbg Other, 0x10a096300, {{0.0, 0.0}, {390.0, 844.0}}
// P15 dbg Other, 0x10a097480, {{0.0, 0.0}, {390.0, 844.0}}
// P15 dbg StaticText, 0x10a096bc0, {{169.8, 367.2}, {50.3, 20.3}}, identifier: 'before', label: 'Before'
// P15 dbg Button, 0x10a096e40, {{0.0, 403.7}, {390.0, 50.0}}, identifier: 'repId', label: 'RepButton'
// P15 dbg StaticText, 0x10a0961c0, {{158.7, 419.7}, {73.0, 18.0}}, label: 'RepButton'
// P15 dbg StaticText, 0x10a096440, {{176.2, 469.5}, {37.7, 20.3}}, identifier: 'after', label: 'After'
// P15 any[repId] exists=true buttons[RepButton] exists=true
// P15 ===== case ua3
// P15 el type=4 id="" label="" frame=0,0,390,844
// P15 el type=1 id="" label="" frame=0,0,390,844
// P15 el type=1 id="" label="" frame=0,0,390,844
// P15 el type=1 id="" label="" frame=0,0,390,844
// P15 el type=1 id="" label="" frame=0,0,390,844
// P15 el type=48 id="before" label="Before" frame=169,332,50,20
// P15 el type=1 id="" label="" frame=0,368,390,120
// P15 el type=48 id="after" label="After" frame=176,504,37,20
// P15 el type=1 id="" label="" frame=0,368,390,120
// P15 el type=9 id="" label="Sub1" frame=0,368,390,60
// P15 el type=9 id="" label="Sub2" frame=0,428,390,60
// P15 el type=48 id="" label="Sub1" frame=178,389,34,18
// P15 el type=48 id="" label="Sub2" frame=177,449,36,18
// P15 dbg Other, 0x10b2330c0, {{0.0, 0.0}, {390.0, 844.0}}
// P15 dbg Other, 0x10b233200, {{0.0, 0.0}, {390.0, 844.0}}
// P15 dbg Other, 0x10b233840, {{0.0, 0.0}, {390.0, 844.0}}
// P15 dbg Other, 0x10b233480, {{0.0, 0.0}, {390.0, 844.0}}
// P15 dbg StaticText, 0x10b233ac0, {{169.8, 332.2}, {50.3, 20.3}}, identifier: 'before', label: 'Before'
// P15 dbg Other, 0x10b233700, {{0.0, 368.7}, {390.0, 120.0}}
// P15 dbg Other, 0x10b233980, {{0.0, 368.7}, {390.0, 120.0}}
// P15 dbg Button, 0x10b232800, {{0.0, 368.7}, {390.0, 60.0}}, label: 'Sub1'
// P15 dbg StaticText, 0x10b233340, {{178.0, 389.7}, {34.0, 18.0}}, label: 'Sub1'
// P15 dbg Button, 0x10b2335c0, {{0.0, 428.7}, {390.0, 60.0}}, label: 'Sub2'
// P15 dbg StaticText, 0x10b232440, {{177.0, 449.7}, {36.0, 18.0}}, label: 'Sub2'
// P15 dbg StaticText, 0x10b232bc0, {{176.2, 504.5}, {37.7, 20.3}}, identifier: 'after', label: 'After'
// P15 buttons Sub1 exists=true Sub2 exists=true
// P15 t=942479.317 Sub2 ACTION
// ---- iPad (A16) ----
// P15 ===== case ua1
// P15 el type=4 id="" label="" frame=0,0,820,1180
// P15 el type=4 id="" label="" frame=0,0,820,1180
// P15 el type=1 id="" label="" frame=0,0,820,1180
// P15 el type=1 id="" label="" frame=0,0,820,1180
// P15 el type=1 id="" label="" frame=0,0,820,1180
// P15 el type=1 id="" label="" frame=0,0,820,1180
// P15 el type=1 id="" label="" frame=0,0,820,1180
// P15 el type=1 id="" label="" frame=0,0,820,1180
// P15 el type=48 id="before" label="Before" frame=384,534,50,20
// P15 el type=9 id="" label="RepButton" frame=0,571,820,50
// P15 el type=48 id="after" label="After" frame=391,637,37,20
// P15 el type=48 id="" label="RepButton" frame=373,587,73,18
// P15 dbg Other, 0x109b7a080, {{0.0, 0.0}, {820.0, 1180.0}}
// P15 dbg Other, 0x109b7ad00, {{0.0, 0.0}, {820.0, 1180.0}}
// P15 dbg Other, 0x109b7abc0, {{0.0, 0.0}, {820.0, 1180.0}}
// P15 dbg Other, 0x109b7a440, {{0.0, 0.0}, {820.0, 1180.0}}
// P15 dbg StaticText, 0x109b7a580, {{384.8, 534.5}, {50.5, 20.5}}, identifier: 'before', label: 'Before'
// P15 dbg Button, 0x109b7a300, {{0.0, 571.0}, {820.0, 50.0}}, label: 'RepButton'
// P15 dbg StaticText, 0x109b7a1c0, {{373.5, 587.0}, {73.0, 18.0}}, label: 'RepButton'
// P15 dbg StaticText, 0x109b7a940, {{391.2, 637.0}, {37.5, 20.5}}, identifier: 'after', label: 'After'
// P15 dbg Other, 0x109b7a800, {{0.0, 0.0}, {820.0, 1180.0}}
// P15 dbg Other, 0x109b7aa80, {{0.0, 0.0}, {820.0, 1180.0}}
// P15 buttons[RepButton] exists=true
// P15 t=942585.486 RepButton ACTION
// P15 ===== case ua2a
// P15 el type=4 id="" label="" frame=0,0,820,1180
// P15 el type=4 id="" label="" frame=0,0,820,1180
// P15 el type=1 id="" label="" frame=0,0,820,1180
// P15 el type=1 id="" label="" frame=0,0,820,1180
// P15 el type=1 id="" label="" frame=0,0,820,1180
// P15 el type=1 id="" label="" frame=0,0,820,1180
// P15 el type=1 id="" label="" frame=0,0,820,1180
// P15 el type=1 id="" label="" frame=0,0,820,1180
// P15 el type=48 id="before" label="Before" frame=384,534,50,20
// P15 el type=9 id="" label="Custom label" frame=0,571,820,50
// P15 el type=48 id="after" label="After" frame=391,637,37,20
// P15 el type=48 id="" label="RepButton" frame=373,587,73,18
// P15 dbg Other, 0x109676080, {{0.0, 0.0}, {820.0, 1180.0}}
// P15 dbg Other, 0x109676d00, {{0.0, 0.0}, {820.0, 1180.0}}
// P15 dbg Other, 0x109676bc0, {{0.0, 0.0}, {820.0, 1180.0}}
// P15 dbg Other, 0x109676440, {{0.0, 0.0}, {820.0, 1180.0}}
// P15 dbg StaticText, 0x109676580, {{384.8, 534.5}, {50.5, 20.5}}, identifier: 'before', label: 'Before'
// P15 dbg Button, 0x109676300, {{0.0, 571.0}, {820.0, 50.0}}, label: 'Custom label'
// P15 dbg StaticText, 0x1096761c0, {{373.5, 587.0}, {73.0, 18.0}}, label: 'RepButton'
// P15 dbg StaticText, 0x109676940, {{391.2, 637.0}, {37.5, 20.5}}, identifier: 'after', label: 'After'
// P15 dbg Other, 0x109676800, {{0.0, 0.0}, {820.0, 1180.0}}
// P15 dbg Other, 0x109676a80, {{0.0, 0.0}, {820.0, 1180.0}}
// P15 buttons[Custom label] exists=true buttons[RepButton] exists=false
// P15 ===== case ua2b
// P15 el type=4 id="" label="" frame=0,0,820,1180
// P15 el type=4 id="" label="" frame=0,0,820,1180
// P15 el type=1 id="" label="" frame=0,0,820,1180
// P15 el type=1 id="" label="" frame=0,0,820,1180
// P15 el type=1 id="" label="" frame=0,0,820,1180
// P15 el type=1 id="" label="" frame=0,0,820,1180
// P15 el type=1 id="" label="" frame=0,0,820,1180
// P15 el type=1 id="" label="" frame=0,0,820,1180
// P15 el type=48 id="before" label="Before" frame=384,534,50,20
// P15 el type=9 id="" label="RepButton" frame=0,571,820,50
// P15 el type=48 id="after" label="After" frame=391,637,37,20
// P15 el type=48 id="" label="RepButton" frame=373,587,73,18
// P15 dbg Other, 0x109676e40, {{0.0, 0.0}, {820.0, 1180.0}}
// P15 dbg Other, 0x109677ac0, {{0.0, 0.0}, {820.0, 1180.0}}
// P15 dbg Other, 0x109677980, {{0.0, 0.0}, {820.0, 1180.0}}
// P15 dbg Other, 0x109677200, {{0.0, 0.0}, {820.0, 1180.0}}
// P15 dbg StaticText, 0x109677340, {{384.8, 534.5}, {50.5, 20.5}}, identifier: 'before', label: 'Before'
// P15 dbg Button, 0x1096770c0, {{0.0, 571.0}, {820.0, 50.0}}, label: 'RepButton'
// P15 dbg StaticText, 0x109676f80, {{373.5, 587.0}, {73.0, 18.0}}, label: 'RepButton'
// P15 dbg StaticText, 0x109677700, {{391.2, 637.0}, {37.5, 20.5}}, identifier: 'after', label: 'After'
// P15 dbg Other, 0x1096775c0, {{0.0, 0.0}, {820.0, 1180.0}}
// P15 dbg Other, 0x109677840, {{0.0, 0.0}, {820.0, 1180.0}}
// P15 buttons[RepButton] exists=true buttonCount=1
// P15 ===== case ua2c
// P15 el type=4 id="" label="" frame=0,0,820,1180
// P15 el type=4 id="" label="" frame=0,0,820,1180
// P15 el type=1 id="" label="" frame=0,0,820,1180
// P15 el type=1 id="" label="" frame=0,0,820,1180
// P15 el type=1 id="" label="" frame=0,0,820,1180
// P15 el type=1 id="" label="" frame=0,0,820,1180
// P15 el type=1 id="" label="" frame=0,0,820,1180
// P15 el type=1 id="" label="" frame=0,0,820,1180
// P15 el type=48 id="before" label="Before" frame=384,534,50,20
// P15 el type=9 id="repId" label="RepButton" frame=0,571,820,50
// P15 el type=48 id="after" label="After" frame=391,637,37,20
// P15 el type=48 id="" label="RepButton" frame=373,587,73,18
// P15 dbg Other, 0x109676e40, {{0.0, 0.0}, {820.0, 1180.0}}
// P15 dbg Other, 0x109677ac0, {{0.0, 0.0}, {820.0, 1180.0}}
// P15 dbg Other, 0x109677980, {{0.0, 0.0}, {820.0, 1180.0}}
// P15 dbg Other, 0x109677200, {{0.0, 0.0}, {820.0, 1180.0}}
// P15 dbg StaticText, 0x109677340, {{384.8, 534.5}, {50.5, 20.5}}, identifier: 'before', label: 'Before'
// P15 dbg Button, 0x1096770c0, {{0.0, 571.0}, {820.0, 50.0}}, identifier: 'repId', label: 'RepButton'
// P15 dbg StaticText, 0x109676f80, {{373.5, 587.0}, {73.0, 18.0}}, label: 'RepButton'
// P15 dbg StaticText, 0x109677700, {{391.2, 637.0}, {37.5, 20.5}}, identifier: 'after', label: 'After'
// P15 dbg Other, 0x1096775c0, {{0.0, 0.0}, {820.0, 1180.0}}
// P15 dbg Other, 0x109677840, {{0.0, 0.0}, {820.0, 1180.0}}
// P15 any[repId] exists=true buttons[RepButton] exists=true
// P15 ===== case ua3
// P15 el type=4 id="" label="" frame=0,0,820,1180
// P15 el type=4 id="" label="" frame=0,0,820,1180
// P15 el type=1 id="" label="" frame=0,0,820,1180
// P15 el type=1 id="" label="" frame=0,0,820,1180
// P15 el type=1 id="" label="" frame=0,0,820,1180
// P15 el type=1 id="" label="" frame=0,0,820,1180
// P15 el type=1 id="" label="" frame=0,0,820,1180
// P15 el type=1 id="" label="" frame=0,0,820,1180
// P15 el type=48 id="before" label="Before" frame=384,499,50,20
// P15 el type=1 id="" label="" frame=0,536,820,120
// P15 el type=48 id="after" label="After" frame=391,672,37,20
// P15 el type=1 id="" label="" frame=0,536,820,120
// P15 el type=9 id="" label="Sub1" frame=0,536,820,60
// P15 el type=9 id="" label="Sub2" frame=0,596,820,60
// P15 el type=48 id="" label="Sub1" frame=393,557,34,18
// P15 el type=48 id="" label="Sub2" frame=392,617,36,18
// P15 dbg Other, 0x10a0e7e80, {{0.0, 0.0}, {820.0, 1180.0}}
// P15 dbg Other, 0x10a0e7980, {{0.0, 0.0}, {820.0, 1180.0}}
// P15 dbg Other, 0x10a0e6f80, {{0.0, 0.0}, {820.0, 1180.0}}
// P15 dbg Other, 0x10a0e75c0, {{0.0, 0.0}, {820.0, 1180.0}}
// P15 dbg StaticText, 0x10a0e70c0, {{384.8, 499.5}, {50.5, 20.5}}, identifier: 'before', label: 'Before'
// P15 dbg Other, 0x10808de00, {{0.0, 536.0}, {820.0, 120.0}}
// P15 dbg Other, 0x109b7aa80, {{0.0, 536.0}, {820.0, 120.0}}
// P15 dbg Button, 0x109b7bd40, {{0.0, 536.0}, {820.0, 60.0}}, label: 'Sub1'
// P15 dbg StaticText, 0x109b7b480, {{393.0, 557.0}, {34.0, 18.0}}, label: 'Sub1'
// P15 dbg Button, 0x109b78000, {{0.0, 596.0}, {820.0, 60.0}}, label: 'Sub2'
// P15 dbg StaticText, 0x109677700, {{392.0, 617.0}, {36.0, 18.0}}, label: 'Sub2'
// P15 dbg StaticText, 0x109677c00, {{391.2, 672.0}, {37.5, 20.5}}, identifier: 'after', label: 'After'
// P15 dbg Other, 0x109677340, {{0.0, 0.0}, {820.0, 1180.0}}
// P15 dbg Other, 0x109677ac0, {{0.0, 0.0}, {820.0, 1180.0}}
// P15 buttons Sub1 exists=true Sub2 exists=true
// P15 t=942610.217 Sub2 ACTION
import SwiftUI
import UIKit

func alog(_ s: String) { ProbeLog.write("P15 t=\(String(format: "%.3f", CACurrentMediaTime())) \(s)") }

struct Host: UIViewRepresentable {
    let build: @MainActor () -> UIView
    func makeUIView(context: Context) -> UIView { build() }
    func updateUIView(_ v: UIView, context: Context) {}
}
func repButton(_ title: String) -> UIButton {
    let b = UIButton(type: .system); b.setTitle(title, for: .normal); b.addAction(UIAction { _ in alog("\(title) ACTION") }, for: .touchUpInside); return b
}
func container() -> UIView {
    // a non-element container holding two element subviews, as a web or map view would
    let c = UIView()
    let s = UIStackView(arrangedSubviews: [repButton("Sub1"), repButton("Sub2")])
    s.axis = .vertical; s.distribution = .fillEqually; s.translatesAutoresizingMaskIntoConstraints = false
    c.addSubview(s)
    NSLayoutConstraint.activate([s.leadingAnchor.constraint(equalTo: c.leadingAnchor), s.trailingAnchor.constraint(equalTo: c.trailingAnchor), s.topAnchor.constraint(equalTo: c.topAnchor), s.bottomAnchor.constraint(equalTo: c.bottomAnchor)])
    c.isAccessibilityElement = false
    return c
}

struct Root: View {
    let which = ProcessInfo.processInfo.environment["CASE"] ?? "ua1"
    var body: some View {
        VStack(spacing: 16) {
            Text("Before").accessibilityIdentifier("before")
            switch which {
            case "ua1": Host { repButton("RepButton") }.frame(height: 50)
            case "ua2a": Host { repButton("RepButton") }.frame(height: 50).accessibilityLabel("Custom label")
            case "ua2b": Host { repButton("RepButton") }.frame(height: 50).accessibilityHidden(true)
            case "ua2c": Host { repButton("RepButton") }.frame(height: 50).accessibilityIdentifier("repId")
            case "ua3": Host { container() }.frame(height: 120)
            default: EmptyView()
            }
            Text("After").accessibilityIdentifier("after")
        }
    }
}
@main struct P15App: App { var body: some Scene { WindowGroup { Root() } } }

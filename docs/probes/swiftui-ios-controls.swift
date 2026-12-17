// SwiftUI probe: the size, parts and colours of SwiftUI's iOS controls (iOS stage 3, 2026-12-17).
// Evidence for the `UC-` rulings (docs/superpowers/2026-12-17-ios-control-styles-decisions.md) and the spec
// docs/superpowers/specs/2026-12-17-ios-stage3-control-styles.md, section 3.
//
// HOW TO RUN (iOS Simulator; the harness compiles, wraps in an .app, installs, launches):
//
//   docs/probes/ios/run-probe.sh docs/probes/swiftui-ios-controls.swift "iPad (A16)"
//
// `at0`, `at400`, `inf`: `UIHostingController.sizeThatFits` at a zero, a 400x2000 and an infinite proposal, safe area
// off. The indented lines are the UIKit views behind the control in a 400x200 slot. `IOS-K` arms read drawn pixels.
//
// FINDINGS:
// - IOS-T. `Toggle` automatic is a `UISwitch`: 61x28 (a 63x28 view), track radius 14, knob 37x24 inset 2, label leading,
//   switch trailing, the row as wide as the offer (110.5 = 41.5 label + 8 + 61 at an infinite one). `controlSize` and the
//   label's font do not change it. On is systemGreen, off #3C3C43 at 0.3. `.button` has the bordered button's size.
// - IOS-B. Automatic, `.plain` and `.borderless` are the label's own size. `.bordered` and `.borderedProminent`, label
//   41.5x20.5 at 17 pt: regular 65.5x34.5 (12 by 7 of padding), large and extraLarge 81.5x50.5 (20 by 15), mini and
//   small 57.5x28 (10 by 5 round a 15 pt label, 37.5x18).
// - IOS-P. `Picker` automatic is a menu button, 34.5 tall, 17 pt in the accent colour, 12 of padding, a 12x15
//   chevron.up.chevron.down 4 to 5 points after the title, no title row. Segmented: 31 tall laid out (a 32 view), radius
//   16, thumb inset 2 radius 14, 13 pt labels, the selected one medium, equal widths, greedy; `.small` the same, `.large` 48.
// - IOS-S1. `Slider`: 31 tall, greedy; a 6-point track; a 37x24 thumb.
// - IOS-S2, S3. `Stepper`: label leading, a 94x32 control trailing.
// - IOS-F. `TextField` automatic is bare (22 tall at 17 pt), `.roundedBorder` is 34 tall whatever the font, text inset 7,
//   radius 5. `TextEditor`: the text fragment starts 7 points down (y 57 in a view at 50); its horizontal inset is not read.
// - IOS-D. `DisclosureGroup`: greedy, 28.5 tall collapsed (20.5 + 4 + 4), the content directly below.
// - IOS-M. A `Menu` is its label, with no indicator; `.bordered` gives it the button's padding.
// - IOS-W. `ColorPicker`: a 36-point well, trailing; a 26-point swatch inside it.
// - IOS-X. `Divider` 0.5 points on a 2x display. Default stack spacing: 2 between two texts and between two borderless
//   buttons (43 = 2 x 20.5 + 2), 8 between two switches and between two bordered buttons. `padding()` 16.
// - IOS-K. The bordered fill is #E9E9EB / #262629 (light / dark), the same disabled; a disabled prominent button takes it
//   too; a `.button` toggle that is on is the accent at about 0.18; off draws no fill.
//
// RECORDED 2026-12-17, iOS Simulator 27.3, iPad (A16), Xcode 27.3, two runs byte-identical; the sizes were the same on 27.2.
//
// OUTPUT, verbatim:
//
//   device=iPad screen=820x1180 scale=2 os=27.3 hclass=2 category=UICTContentSizeCategoryL
//   === sizes
//   IOS-T1 Toggle on, automatic: at0=69x28 at400=400x28 inf=110.5x28
//       _UIHostingView<AnyView> (0,0 400x200) bg=#FFFFFF
//         UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Switc (339,86 61x28)
//           UISwitch (339,86 63x28)
//             UISwitchModernVisualElement (339,86 63x28)
//               UIView (339,86 63x28) r=14 bg=#3C3C43@0.3
//               UIView (339,86 63x28) r=14 bg=#34C759
//                 UIImageView (339,86 630x31)
//                 UIView (339,86 63x28)
//                   UIImageView (387,100 0x0)
//                   UIImageView (354,100 0x0)
//               _UILiquidLensView (363,88 37x24)
//                 UIView (363,88 37x24)
//                   UIView (363,88 37x24) bg=#FFFFFF
//   IOS-T2 Toggle labelsHidden: at0=61x28 at400=61x28 inf=61x28
//   IOS-T3 Toggle .button on: at0=24x14 at400=65.5x34.5 inf=65.5x34.5
//   IOS-T4 Toggle .button off: at0=24x14 at400=65.5x34.5 inf=65.5x34.5
//   IOS-T5 Toggle 13pt label: at0=69x28 at400=400x28 inf=102x28
//   IOS-T6 Toggle controlSize small: at0=69x28 at400=400x28 inf=110.5x28
//   IOS-B1 Button automatic: at0=0x0 at400=41.5x20.5 inf=41.5x20.5
//   IOS-B1t Text alone: at0=0x0 at400=41.5x20.5 inf=41.5x20.5
//   IOS-B2 Button .bordered mini: at0=20x10 at400=57.5x28 inf=57.5x28
//   IOS-B3 Button .bordered small: at0=20x10 at400=57.5x28 inf=57.5x28
//   IOS-B4 Button .bordered regular: at0=24x14 at400=65.5x34.5 inf=65.5x34.5
//   IOS-B5 Button .bordered large: at0=40x30 at400=81.5x50.5 inf=81.5x50.5
//   IOS-B6 Button .bordered extraLarge: at0=40x30 at400=81.5x50.5 inf=81.5x50.5
//   IOS-B7 Button .borderedProminent: at0=24x14 at400=65.5x34.5 inf=65.5x34.5
//   IOS-B8 Button .plain: at0=0x0 at400=41.5x20.5 inf=41.5x20.5
//   IOS-B9 Button .borderless: at0=0x0 at400=41.5x20.5 inf=41.5x20.5
//   IOS-B10 Text alone controlSize mini: at0=0x0 at400=41.5x20.5 inf=41.5x20.5
//   IOS-B11 Text alone controlSize large: at0=0x0 at400=41.5x20.5 inf=41.5x20.5
//   IOS-P1 Picker automatic: at0=71.5x34.5 at400=71.5x34.5 inf=71.5x34.5
//       _UIHostingView<AnyView> (0,0 400x200) bg=#FFFFFF
//         UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<UIKit (164.5,83 71.5x34.5)
//           UIKitIconPreferringButton (164.5,83 71.5x34.5) r=17
//             _UISystemBackgroundView (164.5,83 71.5x34.5)
//               UIView (164.5,83 71.5x34.5)
//                 UIImageView (212,92.5 12x15)
//                 UILabel (176.5,90 31.5x20.5) text=One font=.SFUI-Regular 17 color=#0088FF
//   IOS-P2 Picker segmented: at0=0x31 at400=400x31 inf=110x31
//       _UIHostingView<AnyView> (0,0 400x200) bg=#FFFFFF
//         UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Syste (0,84.5 400x31)
//           UISegmentedControl (0,84.5 400x32) r=16
//             UIView (0,84.5 400x32)
//             UIImageView (0,84.5 200x32)
//               UIImageView (200,84.5 0x32)
//                 UIImageView (200,84.5 0x32)
//             UIImageView (200,84.5 200x32)
//               UIImageView (400,84.5 0x32)
//                 UIImageView (400,84.5 0x32)
//             UIView (0,84.5 400x32)
//               _UILiquidLensView (2,86.5 196x28)
//                 UIView (2,86.5 196x28)
//                   UIView (2,86.5 196x28) bg=#FFFFFF
//               UIView (0,84.5 400x32)
//                 UISegment (200,84.5 200x32)
//                   UISegmentLabel (282.5,92.5 35.5x16) text=Three font=.SFUI-RegularG3 13 color=#000000
//                 UISegment (0,84.5 200x32)
//                   UISegmentLabel (87.5,92.5 25.5x16) text=One font=.SFUI-MediumG3 13 color=#000000
//               DestOutView (0,84.5 196x28) r=14 bg=#000000
//   IOS-P3 Picker segmented small: at0=0x31 at400=400x31 inf=110x31
//   IOS-P4 Picker segmented large: at0=0x48 at400=400x48 inf=110x48
//   IOS-P5 Picker segmented fixedSize: at0=110x31 at400=110x31 inf=110x31
//   IOS-P6 LabeledContent Picker menu: at0=79.5x34.5 at400=400x34.5 inf=123x34.5
//   IOS-S1 Slider: at0=0x31 at400=400x31 inf=0x31
//       _UIHostingView<AnyView> (0,0 400x200) bg=#FFFFFF
//         UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Syste (0,84.5 400x31)
//           UISlider (0,84.5 400x31)
//             _UISliderGlassVisualElement (0,84.5 400x31)
//               UIView (0,106 400x3)
//               UIView (0,97 400x6) r=3
//                 UIView (0,97 400x6) bg=#000000@0.1
//                 UIView (0,97 200x6) r=3 bg=#0088FF
//               _UILiquidLensView (182,88.5 37x24)
//                 UIView (182,88.5 37x24)
//                   UIView (182,88.5 37x24) bg=#FFFFFF
//   IOS-S2 Stepper: at0=101x32 at400=400x32 inf=142.5x32
//       _UIHostingView<AnyView> (0,0 400x200) bg=#FFFFFF
//         UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<UIKit (307,84 93x32)
//           UIStepper (307,84 93x32)
//             UIStepperDesignLibraryVisualElement (307,84 93x32)
//               UICoreHostingView<DesignLibraryStepper> (307,84 93x32)
//   IOS-S3 Stepper labelsHidden: at0=93x32 at400=93x32 inf=93x32
//   IOS-F1 TextField automatic: at0=0x22 at400=400x22 inf=90x22
//       _UIHostingView<AnyView> (0,0 400x200) bg=#FFFFFF
//         UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Platf (0,89 400x22)
//           UIKitTextField (0,89 400x22)
//             _UITouchPassthroughView (0,89 0x0)
//             _UITextLayoutCanvasView (0,89 400x22)
//               _UITextLayoutFragmentView (-11,88.5 92x22.5)
//   IOS-F2 TextField roundedBorder: at0=0x34 at400=400x34 inf=118x34
//       _UIHostingView<AnyView> (0,0 400x200) bg=#FFFFFF
//         UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Platf (0,83 400x34)
//           UIKitTextField (0,83 400x34)
//             _UITextFieldRoundedRectBackgroundViewNeue (0,83 400x34) r=5 bg=#FFFFFF
//             _UITouchPassthroughView (0,83 0x0)
//             _UITextLayoutCanvasView (7,85 386x30)
//               _UITextLayoutFragmentView (-4,88.5 92x22.5)
//   IOS-F3 SecureField roundedBorder: at0=0x34 at400=400x34 inf=118x34
//   IOS-F4 TextField roundedBorder 12pt: at0=0x34 at400=400x34 inf=57x34
//   IOS-F5 TextEditor: at0=0x100 at400=400x100 inf=0x100
//       _UIHostingView<AnyView> (0,0 400x200) bg=#FFFFFF
//         UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<UIKit (0,50 400x100)
//           TextEditorTextView (0,50 400x100) bg=#FFFFFF
//             _UITextLayoutView (0,50 0x0)
//             _UITextContainerView (0,50 400x38)
//               _UITextLayoutCanvasView (0,50 400x38)
//                 UIView (0,50 400x38)
//                 _UITextLayoutFragmentView (-6,57 92x23)
//             _UIScrollViewScrollIndicator (394,115 3x32)
//               UIView (394,115 3x32) r=1.5 bg=#000000@0.35
//   IOS-D1 DisclosureGroup collapsed: at0=18.5x22 at400=400x28.5 inf=60x28.5
//       _UIHostingView<AnyView> (0,0 400x200) bg=#FFFFFF
//   IOS-D2 DisclosureGroup expanded: at0=18.5x130.5 at400=400x49 inf=60x49
//   IOS-M1 Menu automatic: at0=0x0 at400=41.5x20.5 inf=41.5x20.5
//   IOS-M2 Menu bordered: at0=24x14 at400=65.5x34.5 inf=65.5x34.5
//   IOS-W1 ColorPicker: at0=44x36 at400=400x36 inf=73.5x36
//       _UIHostingView<AnyView> (0,0 400x200) bg=#FFFFFF
//         UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Bridg (364,82 36x36)
//           UIColorWell (364,82 36x36)
//             _UIColorWelliOSVisualStyle (364,82 36x36)
//               UIImageView (364,82 36x36)
//               UIButton (369,87 26x26) r=13 bg=#FF383C
//   IOS-W2 ColorPicker labelsHidden: at0=36x36 at400=36x36 inf=36x36
//   IOS-X1 Divider: at0=0x0.5 at400=400x0.5 inf=10x0.5
//   IOS-X2 Label: at0=31x19.5 at400=72.5x20.5 inf=72.5x20.5
//   IOS-X3 VStack default spacing of two Buttons: at0=0x2 at400=11.5x43 inf=11.5x43
//   IOS-X4 VStack default spacing of two Texts: at0=0x2 at400=11.5x43 inf=11.5x43
//   IOS-X5 VStack default spacing of two Toggles: at0=69x64 at400=400x64 inf=80.5x64
//   IOS-X6 HStack default spacing of two bordered Buttons: at0=56x14 at400=79x34.5 inf=79x34.5
//   IOS-X7 one bordered Button A: at0=24x14 at400=35.5x34.5 inf=35.5x34.5
//   IOS-X8 padding(): at0=32x32 at400=73.5x52.5 inf=73.5x52.5
//   === IOS-K colours read from the drawn pixels (light / dark), 400x80 slot, the control centred
//   IOS-K1 switch on: track=#34C759 knob=#FFFFFF / track=#30D158 knob=#FFFFFF
//   IOS-K2 switch off: track=#C5C5C7 knob=#FFFFFF / track=#464649 knob=#FFFFFF
//   IOS-K3 switch on disabled: track=#99E3AC / track=#18692C
//   IOS-K4 bordered: fill=#E9E9EB / fill=#262629
//   IOS-K5 bordered disabled: fill=#E9E9EB / fill=#262629
//   IOS-K6 prominent: fill=#0088FF / fill=#0091FF
//   IOS-K7 prominent disabled: fill=#E9E9EB / fill=#262629
//   IOS-K8 toggle .button on: fill=#D1EAFF / fill=#001A2E
//   IOS-K9 toggle .button off: fill=#FFFFFF / fill=#000000
//   IOS-K10 segmented: thumb=#FFFFFF track=#EEEEEF / thumb=#5A5A5F track=#1C1C1F
//   IOS-K11 slider: min=#0088FF max=#E6E6E6 thumb=#FFFFFF / min=#0091FF max=#191919 thumb=#FFFFFF
//   IOS-K12 stepper: fill=#EEEEEF divider=#B9B9BC / fill=#121213 divider=#535356
//   IOS-K13 field roundedBorder: edge=#CCCCCC fill=#FFFFFF / edge=#333333 fill=#000000
//   IOS-K14 window: fill=#FFFFFF / fill=#000000
//   === colours (light / dark)
//   systemBlue #0088FF / #0091FF
//   systemGreen #34C759 / #30D158
//   systemRed #FF383C / #FF4245
//   label #000000 / #FFFFFF
//   secondaryLabel #3C3C43@0.6 / #EBEBF5@0.6
//   tertiaryLabel #3C3C43@0.3 / #EBEBF5@0.3
//   separator #3C3C43@0.12 / #545458@0.5
//   systemBackground #FFFFFF / #000000
//   secondarySystemBackground #F2F2F7 / #1C1C1E
//   systemGroupedBackground #F2F2F7 / #000000
//   secondarySystemGroupedBackground #FFFFFF / #1C1C1E
//   systemFill #787880@0.2 / #787880@0.36
//   secondarySystemFill #787880@0.16 / #787880@0.32
//   tertiarySystemFill #767680@0.12 / #767680@0.24
//   quaternarySystemFill #747480@0.08 / #767680@0.18
//   systemGray4 #D1D1D6 / #3A3A3C
//   systemGray5 #E5E5EA / #2C2C2E
//   placeholderText #3C3C43@0.3 / #EBEBF5@0.3
//
// ON THE IPHONE (added 2026-12-17, Task P): iOS Simulator 27.3, iPhone 18 Pro (881DBC81-850A-4260-BF62-3E4FAAC09FF5), Xcode 27.3,
// two runs byte-identical, run with docs/probes/ios/run-probe.sh matching the UDID too (the device name repeats). Window 402x874
// at 3x, hclass 1 (compact), same content size category (L). Differences from the iPad run above:
// - Every control's width, and every height that is a whole number of points, is the same. Heights that were halves on the iPad's 2x
//   display are thirds at 3x: label 20.33 (iPad 20.5), regular bordered 34.33 (34.5), large and extraLarge 50.33 (50.5), Picker automatic
//   34.67 (34.5; its width 72 against 71.5), the menu Picker row 34.67, Disclosure group 28.33 (28.5), `Label` 20.33. Widths that
//   carry a label follow: 41.33 against 41.5, 65.33 against 65.5, `Toggle` at an infinite proposal 110.33 against 110.5, `Stepper` 142.33
//   against 142.5. Mini and small bordered stay 28 tall, 57.33 wide. These are the 1/scale rounding of the same layout (the probe
//   cannot tell a layout difference from it).
// - `Divider` 0.33 (iPad 0.5): one device pixel.
// - `ColorPicker` is smaller on the phone: the well is 28 by 28 (iPad 36 by 36) and the swatch button 18 by 18 with radius 9
//   (iPad 26 by 26, radius 13); with a label 36x28 at a zero proposal and 65.33x28 at an infinite one (iPad 44x36, 73.5x36). IOS-W2
//   labelsHidden 28x28.
// - Switch, segmented control, slider, stepper and text field parts are the same sizes and radii as the iPad's (switch 61x28 track and
//   37x24 knob, segmented 31 tall with radius 16 and 13 pt labels, slider 6-point track, stepper 93x32, field 34 tall with radius 5).
//   Text positions inside them differ by up to a third of a point (the field's text fragment at y 89 against 88.5).
// - IOS-K colours: all equal to the iPad's except the hairlines, which are read at 2x from a 3x display: stepper divider #B4B4B7
//   (iPad #B9B9BC) light and #59595C (iPad #535356) dark; the field edge #DEDEDE (iPad #CCCCCC) light and #212121 (iPad #333333)
//   dark. The probe cannot say whether the difference is the device or the resampling of a hairline.
//
// OUTPUT ON THE IPHONE, verbatim:
//
//   device=iPhone screen=402x874 scale=3 os=27.3 hclass=1 category=UICTContentSizeCategoryL
//   === sizes
//   IOS-T1 Toggle on, automatic: at0=69x28 at400=400x28 inf=110.33x28
//       _UIHostingView<AnyView> (0,0 400x200) bg=#FFFFFF
//         UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Switc (339,86 61x28)
//           UISwitch (339,86 63x28)
//             UISwitchModernVisualElement (339,86 63x28)
//               UIView (339,86 63x28) r=14 bg=#3C3C43@0.3
//               UIView (339,86 63x28) r=14 bg=#34C759
//                 UIImageView (339,86 630x31)
//                 UIView (339,86 63x28)
//                   UIImageView (387,100 0x0)
//                   UIImageView (354,100 0x0)
//               _UILiquidLensView (363,88 37x24)
//                 UIView (363,88 37x24)
//                   UIView (363,88 37x24) bg=#FFFFFF
//   IOS-T2 Toggle labelsHidden: at0=61x28 at400=61x28 inf=61x28
//   IOS-T3 Toggle .button on: at0=24x14 at400=65.33x34.33 inf=65.33x34.33
//   IOS-T4 Toggle .button off: at0=24x14 at400=65.33x34.33 inf=65.33x34.33
//   IOS-T5 Toggle 13pt label: at0=69x28 at400=400x28 inf=102x28
//   IOS-T6 Toggle controlSize small: at0=69x28 at400=400x28 inf=110.33x28
//   IOS-B1 Button automatic: at0=0x0 at400=41.33x20.33 inf=41.33x20.33
//   IOS-B1t Text alone: at0=0x0 at400=41.33x20.33 inf=41.33x20.33
//   IOS-B2 Button .bordered mini: at0=20x10 at400=57.33x28 inf=57.33x28
//   IOS-B3 Button .bordered small: at0=20x10 at400=57.33x28 inf=57.33x28
//   IOS-B4 Button .bordered regular: at0=24x14 at400=65.33x34.33 inf=65.33x34.33
//   IOS-B5 Button .bordered large: at0=40x30 at400=81.33x50.33 inf=81.33x50.33
//   IOS-B6 Button .bordered extraLarge: at0=40x30 at400=81.33x50.33 inf=81.33x50.33
//   IOS-B7 Button .borderedProminent: at0=24x14 at400=65.33x34.33 inf=65.33x34.33
//   IOS-B8 Button .plain: at0=0x0 at400=41.33x20.33 inf=41.33x20.33
//   IOS-B9 Button .borderless: at0=0x0 at400=41.33x20.33 inf=41.33x20.33
//   IOS-B10 Text alone controlSize mini: at0=0x0 at400=41.33x20.33 inf=41.33x20.33
//   IOS-B11 Text alone controlSize large: at0=0x0 at400=41.33x20.33 inf=41.33x20.33
//   IOS-P1 Picker automatic: at0=72x34.67 at400=72x34.67 inf=72x34.67
//       _UIHostingView<AnyView> (0,0 400x200) bg=#FFFFFF
//         UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<UIKit (164,83 72x34.33)
//           UIKitIconPreferringButton (164,83 72x34.33) r=17
//             _UISystemBackgroundView (164,83 72x34.33)
//               UIView (164,83 72x34.33)
//                 UIImageView (211.67,92.67 12.33x14.67)
//                 UILabel (176,90 31.67x20.33) text=One font=.SFUI-Regular 17 color=#0088FF
//   IOS-P2 Picker segmented: at0=0x31 at400=400x31 inf=110x31
//       _UIHostingView<AnyView> (0,0 400x200) bg=#FFFFFF
//         UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Syste (0,84.67 400x31)
//           UISegmentedControl (0,84.67 400x32) r=16
//             UIView (0,84.67 400x32)
//             UIImageView (0,84.67 200x32)
//               UIImageView (200,84.67 0x32)
//                 UIImageView (200,84.67 0x32)
//             UIImageView (200,84.67 200x32)
//               UIImageView (400,84.67 0x32)
//                 UIImageView (400,84.67 0x32)
//             UIView (0,84.67 400x32)
//               _UILiquidLensView (2,86.67 196x28)
//                 UIView (2,86.67 196x28)
//                   UIView (2,86.67 196x28) bg=#FFFFFF
//               UIView (0,84.67 400x32)
//                 UISegment (200,84.67 200x32)
//                   UISegmentLabel (282.33,93 35.33x15.67) text=Three font=.SFUI-RegularG3 13 color=#000000
//                 UISegment (0,84.67 200x32)
//                   UISegmentLabel (87.33,93 25.33x15.67) text=One font=.SFUI-MediumG3 13 color=#000000
//               DestOutView (0,84.67 196x28) r=14 bg=#000000
//   IOS-P3 Picker segmented small: at0=0x31 at400=400x31 inf=110x31
//   IOS-P4 Picker segmented large: at0=0x48 at400=400x48 inf=110x48
//   IOS-P5 Picker segmented fixedSize: at0=110x31 at400=110x31 inf=110x31
//   IOS-P6 LabeledContent Picker menu: at0=80x34.67 at400=400x34.67 inf=123.33x34.67
//   IOS-S1 Slider: at0=0x31 at400=400x31 inf=0x31
//       _UIHostingView<AnyView> (0,0 400x200) bg=#FFFFFF
//         UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Syste (0,84.67 400x31)
//           UISlider (0,84.67 400x31)
//             _UISliderGlassVisualElement (0,84.67 400x31)
//               UIView (0,106.17 400x3)
//               UIView (0,97.17 400x6) r=3
//                 UIView (0,97.17 400x6) bg=#000000@0.1
//                 UIView (0,97.17 200x6) r=3 bg=#0088FF
//               _UILiquidLensView (182,88.67 37x24)
//                 UIView (182,88.67 37x24)
//                   UIView (182,88.67 37x24) bg=#FFFFFF
//   IOS-S2 Stepper: at0=101x32 at400=400x32 inf=142.33x32
//       _UIHostingView<AnyView> (0,0 400x200) bg=#FFFFFF
//         UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<UIKit (307,84 93x32)
//           UIStepper (307,84 93x32)
//             UIStepperDesignLibraryVisualElement (307,84 93x32)
//               UICoreHostingView<DesignLibraryStepper> (307,84 93x32)
//   IOS-S3 Stepper labelsHidden: at0=93x32 at400=93x32 inf=93x32
//   IOS-F1 TextField automatic: at0=0x22 at400=400x22 inf=90x22
//       _UIHostingView<AnyView> (0,0 400x200) bg=#FFFFFF
//         UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Platf (0,89 400x22)
//           UIKitTextField (0,89 400x22)
//             _UITouchPassthroughView (0,89 0x0)
//             _UITextLayoutCanvasView (0,89 400x22)
//               _UITextLayoutFragmentView (-11,89 92x22.33)
//   IOS-F2 TextField roundedBorder: at0=0x34 at400=400x34 inf=118x34
//       _UIHostingView<AnyView> (0,0 400x200) bg=#FFFFFF
//         UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Platf (0,83 400x34)
//           UIKitTextField (0,83 400x34)
//             _UITextFieldRoundedRectBackgroundViewNeue (0,83 400x34) r=5 bg=#FFFFFF
//             _UITouchPassthroughView (0,83 0x0)
//             _UITextLayoutCanvasView (7,85 386x30)
//               _UITextLayoutFragmentView (-4,89 92x22.33)
//   IOS-F3 SecureField roundedBorder: at0=0x34 at400=400x34 inf=118x34
//   IOS-F4 TextField roundedBorder 12pt: at0=0x34 at400=400x34 inf=57x34
//   IOS-F5 TextEditor: at0=0x100 at400=400x100 inf=0x100
//       _UIHostingView<AnyView> (0,0 400x200) bg=#FFFFFF
//         UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<UIKit (0,50 400x100)
//           TextEditorTextView (0,50 400x100) bg=#FFFFFF
//             _UITextLayoutView (0,50 0x0)
//             _UITextContainerView (0,50 400x38)
//               _UITextLayoutCanvasView (0,50 400x38)
//                 UIView (0,50 400x38)
//                 _UITextLayoutFragmentView (-6,57 92x23)
//             _UIScrollViewScrollIndicator (394,115 3x32)
//               UIView (394,115 3x32) r=1.5 bg=#000000@0.35
//   IOS-D1 DisclosureGroup collapsed: at0=18.33x22 at400=400x28.33 inf=59.67x28.33
//       _UIHostingView<AnyView> (0,0 400x200) bg=#FFFFFF
//   IOS-D2 DisclosureGroup expanded: at0=18.33x130.33 at400=400x48.67 inf=59.67x48.67
//   IOS-M1 Menu automatic: at0=0x0 at400=41.33x20.33 inf=41.33x20.33
//   IOS-M2 Menu bordered: at0=24x14 at400=65.33x34.33 inf=65.33x34.33
//   IOS-W1 ColorPicker: at0=36x28 at400=400x28 inf=65.33x28
//       _UIHostingView<AnyView> (0,0 400x200) bg=#FFFFFF
//         UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Bridg (372,86 28x28)
//           UIColorWell (372,86 28x28)
//             _UIColorWelliOSVisualStyle (372,86 28x28)
//               UIImageView (372,86 28x28)
//               UIButton (377,91 18x18) r=9 bg=#FF383C
//   IOS-W2 ColorPicker labelsHidden: at0=28x28 at400=28x28 inf=28x28
//   IOS-X1 Divider: at0=0x0.33 at400=400x0.33 inf=10x0.33
//   IOS-X2 Label: at0=31x19.67 at400=72.33x20.33 inf=72.33x20.33
//   IOS-X3 VStack default spacing of two Buttons: at0=0x2 at400=11.33x42.67 inf=11.33x42.67
//   IOS-X4 VStack default spacing of two Texts: at0=0x2 at400=11.33x42.67 inf=11.33x42.67
//   IOS-X5 VStack default spacing of two Toggles: at0=69x64 at400=400x64 inf=80.33x64
//   IOS-X6 HStack default spacing of two bordered Buttons: at0=56x14 at400=78.67x34.33 inf=78.67x34.33
//   IOS-X7 one bordered Button A: at0=24x14 at400=35.33x34.33 inf=35.33x34.33
//   IOS-X8 padding(): at0=32x32 at400=73.33x52.33 inf=73.33x52.33
//   === IOS-K colours read from the drawn pixels (light / dark), 400x80 slot, the control centred
//   IOS-K1 switch on: track=#34C759 knob=#FFFFFF / track=#30D158 knob=#FFFFFF
//   IOS-K2 switch off: track=#C5C5C7 knob=#FFFFFF / track=#464649 knob=#FFFFFF
//   IOS-K3 switch on disabled: track=#99E3AC / track=#18692C
//   IOS-K4 bordered: fill=#E9E9EB / fill=#262629
//   IOS-K5 bordered disabled: fill=#E9E9EB / fill=#262629
//   IOS-K6 prominent: fill=#0088FF / fill=#0091FF
//   IOS-K7 prominent disabled: fill=#E9E9EB / fill=#262629
//   IOS-K8 toggle .button on: fill=#D1EAFF / fill=#001A2E
//   IOS-K9 toggle .button off: fill=#FFFFFF / fill=#000000
//   IOS-K10 segmented: thumb=#FFFFFF track=#EEEEEF / thumb=#5A5A5F track=#1C1C1F
//   IOS-K11 slider: min=#0088FF max=#E6E6E6 thumb=#FFFFFF / min=#0091FF max=#191919 thumb=#FFFFFF
//   IOS-K12 stepper: fill=#EEEEEF divider=#B4B4B7 / fill=#121213 divider=#59595C
//   IOS-K13 field roundedBorder: edge=#DEDEDE fill=#FFFFFF / edge=#212121 fill=#000000
//   IOS-K14 window: fill=#FFFFFF / fill=#000000
//   === colours (light / dark)
//   systemBlue #0088FF / #0091FF
//   systemGreen #34C759 / #30D158
//   systemRed #FF383C / #FF4245
//   label #000000 / #FFFFFF
//   secondaryLabel #3C3C43@0.6 / #EBEBF5@0.6
//   tertiaryLabel #3C3C43@0.3 / #EBEBF5@0.3
//   separator #3C3C43@0.12 / #545458@0.5
//   systemBackground #FFFFFF / #000000
//   secondarySystemBackground #F2F2F7 / #1C1C1E
//   systemGroupedBackground #F2F2F7 / #000000
//   secondarySystemGroupedBackground #FFFFFF / #1C1C1E
//   systemFill #787880@0.2 / #787880@0.36
//   secondarySystemFill #787880@0.16 / #787880@0.32
//   tertiarySystemFill #767680@0.12 / #767680@0.24
//   quaternarySystemFill #747480@0.08 / #767680@0.18
//   systemGray4 #D1D1D6 / #3A3A3C
//   systemGray5 #E5E5EA / #2C2C2E
//   placeholderText #3C3C43@0.3 / #EBEBF5@0.3

import SwiftUI
import UIKit

@MainActor final class Log { static func p(_ s: String) { print(s); fflush(stdout) } }
func n(_ v: CGFloat) -> String { let r = (v * 100).rounded() / 100; return r == r.rounded() ? String(Int(r)) : String(Double(r)) }
func s(_ c: CGSize) -> String { "\(n(c.width))x\(n(c.height))" }
func r(_ c: CGRect) -> String { "(\(n(c.minX)),\(n(c.minY)) \(s(c.size)))" }

struct Choice: Hashable, Identifiable { var id: Int; var name: String; var children: [Choice]? = nil }

@MainActor struct Arm {
    let id: String; let name: String
    let view: AnyView
    var dump = false
    init<V: View>(_ id: String, _ name: String, dump: Bool = false, @ViewBuilder _ v: () -> V) { self.id = id; self.name = name; self.view = AnyView(v()); self.dump = dump }
}

@MainActor enum Runner {
    static var window: UIWindow!
    static func sizes(_ v: AnyView) -> String {
        func m(_ p: CGSize) -> CGSize {
            let h = UIHostingController(rootView: v); h.safeAreaRegions = []
            return h.sizeThatFits(in: p)
        }
        return "at0=\(s(m(.zero))) at400=\(s(m(CGSize(width: 400, height: 2000)))) inf=\(s(m(CGSize(width: CGFloat.infinity, height: CGFloat.infinity))))"
    }
    static func wait(_ t: Double) async { try? await Task.sleep(nanoseconds: UInt64(t * 1e9)) }
    static func dump(_ v: UIView, _ d: Int, into root: UIView) {
        let name = String(describing: type(of: v)).prefix(60)
        let f = v.convert(v.bounds, to: root)
        var extra = ""
        if v.layer.cornerRadius > 0 { extra += " r=\(n(v.layer.cornerRadius))" }
        if let c = v.backgroundColor, c.cgColor.alpha > 0 { extra += " bg=\(hex(c, v.traitCollection))" }
        if let l = v as? UILabel { extra += " text=\(l.text ?? "") font=\(l.font.fontName) \(n(l.font.pointSize)) color=\(hex(l.textColor, v.traitCollection))" }
        Log.p(String(repeating: "  ", count: d + 2) + "\(name) \(r(f))\(extra)")
        if d < 14 { for c in v.subviews { dump(c, d + 1, into: root) } }
    }
    static func hex(_ c: UIColor, _ t: UITraitCollection) -> String {
        var a: (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        c.resolvedColor(with: t).getRed(&a.0, green: &a.1, blue: &a.2, alpha: &a.3)
        func h(_ x: CGFloat) -> String { String(format: "%02X", Int((min(max(x, 0), 1) * 255).rounded())) }
        return "#" + h(a.0) + h(a.1) + h(a.2) + (a.3 < 0.999 ? "@" + n(a.3) : "")
    }
}

struct Frames: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) { value.merge(nextValue()) { $1 } }
}
extension View {
    func mark(_ k: String) -> some View { background(GeometryReader { g in Color.clear.preference(key: Frames.self, value: [k: g.frame(in: .global)]) }) }
}

struct Root: View {
    @State var on = true
    @State var v = 0.5
    @State var i = 1
    @State var t = "Hello"
    var body: some View { Color.white }
}

@MainActor func arms() -> [Arm] {
    let on = Binding.constant(true), off = Binding.constant(false), pick = Binding.constant(1)
    return [
        Arm("T1", "Toggle on, automatic", dump: true) { Toggle("Label", isOn: on) },
        Arm("T2", "Toggle labelsHidden") { Toggle("Label", isOn: on).labelsHidden() },
        Arm("T3", "Toggle .button on", dump: false) { Toggle("Label", isOn: on).toggleStyle(.button) },
        Arm("T4", "Toggle .button off") { Toggle("Label", isOn: off).toggleStyle(.button) },
        Arm("T5", "Toggle 13pt label") { Toggle(isOn: on) { Text("Label").font(.system(size: 13)) } },
        Arm("T6", "Toggle controlSize small") { Toggle("Label", isOn: on).controlSize(.small) },
        Arm("B1", "Button automatic") { Button("Label") {} },
        Arm("B1t", "Text alone") { Text("Label") },
        Arm("B2", "Button .bordered mini") { Button("Label") {}.buttonStyle(.bordered).controlSize(.mini) },
        Arm("B3", "Button .bordered small") { Button("Label") {}.buttonStyle(.bordered).controlSize(.small) },
        Arm("B4", "Button .bordered regular") { Button("Label") {}.buttonStyle(.bordered) },
        Arm("B5", "Button .bordered large") { Button("Label") {}.buttonStyle(.bordered).controlSize(.large) },
        Arm("B6", "Button .bordered extraLarge") { Button("Label") {}.buttonStyle(.bordered).controlSize(.extraLarge) },
        Arm("B7", "Button .borderedProminent") { Button("Label") {}.buttonStyle(.borderedProminent) },
        Arm("B8", "Button .plain") { Button("Label") {}.buttonStyle(.plain) },
        Arm("B9", "Button .borderless") { Button("Label") {}.buttonStyle(.borderless) },
        Arm("B10", "Text alone controlSize mini") { Text("Label").controlSize(.mini) },
        Arm("B11", "Text alone controlSize large") { Text("Label").controlSize(.large) },
        Arm("P1", "Picker automatic", dump: true) { Picker("Mode", selection: pick) { Text("One").tag(1); Text("Three").tag(2) } },
        Arm("P2", "Picker segmented", dump: true) { Picker("Mode", selection: pick) { Text("One").tag(1); Text("Three").tag(2) }.pickerStyle(.segmented) },
        Arm("P3", "Picker segmented small") { Picker("Mode", selection: pick) { Text("One").tag(1); Text("Three").tag(2) }.pickerStyle(.segmented).controlSize(.small) },
        Arm("P4", "Picker segmented large") { Picker("Mode", selection: pick) { Text("One").tag(1); Text("Three").tag(2) }.pickerStyle(.segmented).controlSize(.large) },
        Arm("P5", "Picker segmented fixedSize") { Picker("Mode", selection: pick) { Text("One").tag(1); Text("Three").tag(2) }.pickerStyle(.segmented).fixedSize() },
        Arm("P6", "LabeledContent Picker menu") { LabeledContent("Mode") { Picker("Mode", selection: pick) { Text("One").tag(1) } } },
        Arm("S1", "Slider", dump: true) { Slider(value: .constant(0.5)) },
        Arm("S2", "Stepper", dump: true) { Stepper("Label", value: .constant(3), in: 0...5) },
        Arm("S3", "Stepper labelsHidden") { Stepper("Label", value: .constant(3), in: 0...5).labelsHidden() },
        Arm("F1", "TextField automatic", dump: true) { TextField("Placeholder", text: .constant("Hello")) },
        Arm("F2", "TextField roundedBorder", dump: true) { TextField("Placeholder", text: .constant("Hello")).textFieldStyle(.roundedBorder) },
        Arm("F3", "SecureField roundedBorder") { SecureField("Placeholder", text: .constant("Hello")).textFieldStyle(.roundedBorder) },
        Arm("F4", "TextField roundedBorder 12pt") { TextField("P", text: .constant("Hello")).font(.system(size: 12)).textFieldStyle(.roundedBorder) },
        Arm("F5", "TextEditor", dump: true) { TextEditor(text: .constant("Hello")).frame(height: 100) },
        Arm("D1", "DisclosureGroup collapsed", dump: true) { DisclosureGroup("Label", isExpanded: off) { Text("Child") } },
        Arm("D2", "DisclosureGroup expanded") { DisclosureGroup("Label", isExpanded: on) { Text("Child") } },
        Arm("M1", "Menu automatic") { Menu("Label") { Button("A") {} } },
        Arm("M2", "Menu bordered") { Menu("Label") { Button("A") {} }.buttonStyle(.bordered) },
        Arm("W1", "ColorPicker", dump: true) { ColorPicker("Tint", selection: .constant(.red)) },
        Arm("W2", "ColorPicker labelsHidden") { ColorPicker("Tint", selection: .constant(.red)).labelsHidden() },
        Arm("X1", "Divider") { Divider() },
        Arm("X2", "Label") { Label("Label", systemImage: "folder") },
        Arm("X3", "VStack default spacing of two Buttons") { VStack { Button("A") {}; Button("A") {} } },
        Arm("X4", "VStack default spacing of two Texts") { VStack { Text("A"); Text("A") } },
        Arm("X5", "VStack default spacing of two Toggles") { VStack { Toggle("A", isOn: on); Toggle("A", isOn: on) } },
        Arm("X6", "HStack default spacing of two bordered Buttons") { HStack { Button("A") {}.buttonStyle(.bordered); Button("A") {}.buttonStyle(.bordered) } },
        Arm("X7", "one bordered Button A") { Button("A") {}.buttonStyle(.bordered) },
        Arm("X8", "padding()") { Text("Label").padding() },
    ]
}

@MainActor func run(_ window: UIWindow) async {
    Runner.window = window
    let t = window.traitCollection
    Log.p("device=\(UIDevice.current.model) screen=\(s(UIScreen.main.bounds.size)) scale=\(n(UIScreen.main.scale)) os=\(UIDevice.current.systemVersion) hclass=\(t.horizontalSizeClass.rawValue) category=\(t.preferredContentSizeCategory.rawValue)")
    Log.p("=== sizes")
    for a in arms() {
        Log.p("IOS-\(a.id) \(a.name): \(Runner.sizes(a.view))")
        if a.dump {
            let h = UIHostingController(rootView: a.view); h.safeAreaRegions = []
            h.view.frame = CGRect(x: 100, y: 100, width: 400, height: 200)
            window.rootViewController!.view.addSubview(h.view)
            h.view.layoutIfNeeded(); await Runner.wait(0.15)
            Runner.dump(h.view, 0, into: h.view)
            h.view.removeFromSuperview()
        }
    }
    Log.p("=== IOS-K colours read from the drawn pixels (light / dark), 400x80 slot, the control centred")
    func sample(_ v: AnyView, _ pts: [(String, CGPoint)], _ style: UIUserInterfaceStyle) async -> [String] {
        let h = UIHostingController(rootView: AnyView(v.frame(width: 400, height: 80))); h.safeAreaRegions = []
        h.overrideUserInterfaceStyle = style; h.view.frame = CGRect(x: 100, y: 300, width: 400, height: 80)
        window.rootViewController!.view.addSubview(h.view); h.view.layoutIfNeeded(); await Runner.wait(0.5)
        let f = UIGraphicsImageRendererFormat(); f.scale = 2; f.opaque = true; f.preferredRange = .standard
        let img = UIGraphicsImageRenderer(bounds: h.view.bounds, format: f).image { _ in h.view.drawHierarchy(in: h.view.bounds, afterScreenUpdates: true) }
        h.view.removeFromSuperview()
        let cg = img.cgImage!; var px = [UInt8](repeating: 0, count: 4 * cg.width * cg.height)
        let c = CGContext(data: &px, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: 4 * cg.width, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        return pts.map { let i = 4 * (Int($0.1.y * 2) * cg.width + Int($0.1.x * 2)); return "\($0.0)=#" + (0..<3).map { String(format: "%02X", px[i + $0]) }.joined() }
    }
    let pick = Binding.constant(1)
    let wide = Text("          ")
    let cases: [(String, AnyView, [(String, CGPoint)])] = [
        ("K1 switch on", AnyView(Toggle("", isOn: .constant(true)).labelsHidden()), [("track", CGPoint(x: 178, y: 40)), ("knob", CGPoint(x: 212, y: 40))]),
        ("K2 switch off", AnyView(Toggle("", isOn: .constant(false)).labelsHidden()), [("track", CGPoint(x: 222, y: 40)), ("knob", CGPoint(x: 188, y: 40))]),
        ("K3 switch on disabled", AnyView(Toggle("", isOn: .constant(true)).labelsHidden().disabled(true)), [("track", CGPoint(x: 178, y: 40))]),
        ("K4 bordered", AnyView(Button {} label: { wide }.buttonStyle(.bordered)), [("fill", CGPoint(x: 200, y: 40))]),
        ("K5 bordered disabled", AnyView(Button {} label: { wide }.buttonStyle(.bordered).disabled(true)), [("fill", CGPoint(x: 200, y: 40))]),
        ("K6 prominent", AnyView(Button {} label: { wide }.buttonStyle(.borderedProminent)), [("fill", CGPoint(x: 200, y: 40))]),
        ("K7 prominent disabled", AnyView(Button {} label: { wide }.buttonStyle(.borderedProminent).disabled(true)), [("fill", CGPoint(x: 200, y: 40))]),
        ("K8 toggle .button on", AnyView(Toggle(isOn: .constant(true)) { wide }.toggleStyle(.button)), [("fill", CGPoint(x: 200, y: 40))]),
        ("K9 toggle .button off", AnyView(Toggle(isOn: .constant(false)) { wide }.toggleStyle(.button)), [("fill", CGPoint(x: 200, y: 40))]),
        ("K10 segmented", AnyView(Picker("", selection: pick) { Text("One").tag(1); Text("Two").tag(2) }.pickerStyle(.segmented)), [("thumb", CGPoint(x: 40, y: 40)), ("track", CGPoint(x: 250, y: 40))]),
        ("K11 slider", AnyView(Slider(value: .constant(0.5))), [("min", CGPoint(x: 60, y: 39.5)), ("max", CGPoint(x: 340, y: 39.5)), ("thumb", CGPoint(x: 200, y: 39.5))]),
        ("K12 stepper", AnyView(Stepper("", value: .constant(3)).labelsHidden()), [("fill", CGPoint(x: 162, y: 32)), ("divider", CGPoint(x: 200, y: 40))]),
        ("K13 field roundedBorder", AnyView(TextField("", text: .constant("")).textFieldStyle(.roundedBorder)), [("edge", CGPoint(x: 200, y: 23)), ("fill", CGPoint(x: 200, y: 40))]),
        ("K14 window", AnyView(Color(uiColor: .systemBackground)), [("fill", CGPoint(x: 200, y: 40))]),
    ]
    for (nm, v, pts) in cases {
        let l = await sample(v, pts, .light), d = await sample(v, pts, .dark)
        Log.p("IOS-\(nm): \(l.joined(separator: " ")) / \(d.joined(separator: " "))")
    }
    Log.p("=== colours (light / dark)")
    let dark = UITraitCollection(userInterfaceStyle: .dark), light = UITraitCollection(userInterfaceStyle: .light)
    for (name, c) in [("systemBlue", UIColor.systemBlue), ("systemGreen", .systemGreen), ("systemRed", .systemRed), ("label", .label), ("secondaryLabel", .secondaryLabel), ("tertiaryLabel", .tertiaryLabel), ("separator", .separator), ("systemBackground", .systemBackground), ("secondarySystemBackground", .secondarySystemBackground), ("systemGroupedBackground", .systemGroupedBackground), ("secondarySystemGroupedBackground", .secondarySystemGroupedBackground), ("systemFill", .systemFill), ("secondarySystemFill", .secondarySystemFill), ("tertiarySystemFill", .tertiarySystemFill), ("quaternarySystemFill", .quaternarySystemFill), ("systemGray4", .systemGray4), ("systemGray5", .systemGray5), ("placeholderText", .placeholderText)] {
        Log.p("\(name) \(Runner.hex(c, light)) / \(Runner.hex(c, dark))")
    }
}

@main struct Probe: App {
    var body: some Scene { WindowGroup { Root().onAppear {
        Task { @MainActor in
            await Runner.wait(0.8)
            let w = (UIApplication.shared.connectedScenes.first as! UIWindowScene).windows.first!
            await run(w); exit(0)
        } } } }
}

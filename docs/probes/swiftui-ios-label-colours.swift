// SwiftUI probe: which colour a button's or menu's label is drawn in (iOS stage 3, Task P, 2026-12-17).
// Evidence for the button ruling (`UC-F`, spec section 3.4) and Task 3 of docs/superpowers/plans/2026-12-17-ios-stage3-control-styles.md.
//
// HOW TO RUN (iOS Simulator; the harness compiles, wraps in an .app, installs, launches):
//
//   docs/probes/ios/run-probe.sh docs/probes/swiftui-ios-label-colours.swift "iPad Air 11-inch"
//
// Method, as `IOS-K` of swiftui-ios-controls.swift: each arm is hosted in a 400x80 slot with the control centred, drawn at
// 2x with `drawHierarchy`, and read from the pixels, in light and dark. The label is `Text("████")` (U+2588 full blocks), so
// the glyph interior is flat colour. The arm prints the three most frequent colours that are not the slot's background
// (the pixel at (5,5)) as `#RRGGBB:count`; a fill, where there is one (over 12,000 pixels), is the most frequent, and the label colour is the
// most frequent after it (or the first, with no fill). `size` is `UIHostingController.sizeThatFits` at 400x2000, `ink` the
// bounding box of the pixels of the label's colour (the block glyphs), so a font change shows as a different ink height.
//
// FINDINGS (iPad, light and dark; every rule below holds in both unless a dark value is given):
// - Writing order, any style: the NEAREST writer to the label wins. A `.foregroundStyle` on the label beats one on the button, which
//   beats one on a container (A-*-LB: label green, button red = green; A-*-BC: button green, container red = green).
// - `.foregroundStyle(.red)` on the label, the button or a container gives the same red (#FF383C / #FF4245) in automatic, bordered,
//   borderedProminent, plain and borderless buttons. On a prominent button it replaces the white label; the accent fill stays.
// - `.tint` does not touch a label that was given a foreground style: `.tint(.green)` plus `.foregroundStyle(.red)` is red (A-*-TF).
// - `.tint(.green)` alone, on the button or on a container (A-*-T, A-*-TC): automatic/borderless label = green #34C759 / #30D158;
//   bordered label = green and the fill becomes the tint at about 0.18 (#DAF5E1 light, #0C3416 dark, against #E9E9EB / #262629);
//   prominent fill = green (#34C759), label stays white (read in dark, #FFFFFF; in light a white label is the slot's own
//   background colour, which the arm leaves out, so light shows no label colour there). Same for A-prom-0 and A-prom-D.
// - `role: .destructive`: label #FF383C / #FF4245 in automatic and bordered; prominent: fill red, label white; `.plain`: NOT red,
//   the label stays `label` (#000000 / #FFFFFF) (A-plain-D). A `.foregroundStyle` on a destructive button wins over the role
//   (A-*-DF: green).
// - Plain, nothing written: label colour #000000 / #FFFFFF. Borderless: accent, like automatic.
// - Disabled with nothing written: automatic label #C5C5C7 / #464649, bordered and prominent label #C2C2C5 / #525257; bordered and
//   prominent fills are #E9E9EB / #262629 (K5, K7). Disabled WITH `.foregroundStyle(.red)`: automatic keeps the full red
//   (#FF383C, A-auto-XF); bordered and prominent show a dimmed red (#F96468 light, #C93B3E dark, A-bord-XF, A-prom-XF).
// - Fonts (N-arms, 4 blocks, 17 pt body = 68 wide): a mini or small bordered button with no font is a 15 pt label (60 wide, 17 tall
//   ink) in an 80x28 button. `.font(.system(size: 13))` on a CONTAINER round it, on the button, or on its label all give the
//   same 13 pt label (52 wide, 14.5 tall ink) in a 72x26 button: the caller's font beats the control size's, padding unchanged
//   (10 by 5: 52 + 20, 16 + 10). A regular bordered button under the same container font is 76x30 (12 by 7 round 52x16). An
//   automatic button and a bare Text under the container font are both 52x16, the container font reaching the label.
// - Menu: automatic label = accent; `.tint` on it or a container recolours it (M1, M2); `.foregroundStyle(.red)` on it, on its label
//   or on a container recolours it (M3 to M5); `.tint` with `.foregroundStyle` is the foreground style (M6). Bordered Menu is a
//   bordered button: tint gives the 0.18 fill and a tint label (M8); `.foregroundStyle(.red)` a red label on the grey fill (M9);
//   prominent: the tint fill (M10). A destructive item does not change the label (M11).
// - Menu Picker: automatic title = accent; `.tint` (on it or a container) recolours the title (Q1, Q2, Q6); `.foregroundStyle(.red)`
//   on the Picker or on the option Text does NOT recolour it (Q3, Q4: still #0088FF), and `.tint` + `.foregroundStyle` shows the
//   tint (Q5). Under `.buttonStyle(.bordered)` the Picker takes a #E9E9EB fill and a BLACK title (#000000 / #FFFFFF, Q7), tint or
//   not, with a 108x34.5 size as unstyled.
//
// NOT MEASURED: a pressed button's colours (no program can hold it down); `.foregroundColor` (the older spelling); an `Image`
// or `Label` with an icon (the arms use `Text` only); a symbol's tint inside a label. Dark values for every arm are in the output.
// The ink box (`ink=`) is the bounding box of the label-colour pixels and is the whole button when the label colour fills the
// button (prominent) or the fill is the more frequent colour; read the `top=` counts there, not `ink`.
//
// RECORDED 2026-12-17, iOS Simulator 27.3, iPad Air 11-inch (F9EAB0EC-C914-4C3B-A506-166AB6605C7C), Xcode 27.3, two runs byte-identical.
// The runner takes a device name, and the name repeats, so the run used a copy of run-probe.sh matching the UDID too.
//
// OUTPUT, verbatim:
//
//   device=iPad screen=820x1180 scale=2 os=27.3 hclass=2 category=UICTContentSizeCategoryL
//   === reference colours (light / dark)
//   systemBlue #0088FF / #0091FF
//   systemGreen #34C759 / #30D158
//   systemRed #FF383C / #FF4245
//   label #000000 / #FFFFFF
//   tertiaryLabel #3C3C43@0.3 / #EBEBF5@0.3
//   white #FFFFFF / #FFFFFF
//   === arms: size, then light, then dark
//   IOS-A-auto-0 automatic, nothing written: size=68x20.5
//       light bg=#FFFFFF top=#0088FF:5304,#098CFF:136,#FAFDFF:136 ink=68x19.5
//       dark  bg=#000000 top=#0091FF:5304,#000305:136,#008CF6:136 ink=68x19.5
//   IOS-A-auto-L automatic, .foregroundStyle(.red) on the label: size=68x20.5
//       light bg=#FFFFFF top=#FF383C:5304,#FF3F43:136,#FFFBFB:136 ink=68x19.5
//       dark  bg=#000000 top=#FF4245:5304,#050101:136,#F64043:136 ink=68x19.5
//   IOS-A-auto-B automatic, .foregroundStyle(.red) on the button: size=68x20.5
//       light bg=#FFFFFF top=#FF383C:5304,#FF3F43:136,#FFFBFB:136 ink=68x19.5
//       dark  bg=#000000 top=#FF4245:5304,#050101:136,#F64043:136 ink=68x19.5
//   IOS-A-auto-C automatic, .foregroundStyle(.red) on a container: size=68x20.5
//       light bg=#FFFFFF top=#FF383C:5304,#FF3F43:136,#FFFBFB:136 ink=68x19.5
//       dark  bg=#000000 top=#FF4245:5304,#050101:136,#F64043:136 ink=68x19.5
//   IOS-A-auto-LB automatic, label green, button red: size=68x20.5
//       light bg=#FFFFFF top=#34C759:5304,#3BC95F:136,#FBFEFC:136 ink=68x19.5
//       dark  bg=#000000 top=#30D158:5304,#010402:136,#2ECA55:136 ink=68x19.5
//   IOS-A-auto-BC automatic, button green, container red: size=68x20.5
//       light bg=#FFFFFF top=#34C759:5304,#3BC95F:136,#FBFEFC:136 ink=68x19.5
//       dark  bg=#000000 top=#30D158:5304,#010402:136,#2ECA55:136 ink=68x19.5
//   IOS-A-auto-T automatic, .tint(.green) on the button: size=68x20.5
//       light bg=#FFFFFF top=#34C759:5304,#3BC95F:136,#FBFEFC:136 ink=68x19.5
//       dark  bg=#000000 top=#30D158:5304,#010402:136,#2ECA55:136 ink=68x19.5
//   IOS-A-auto-TC automatic, .tint(.green) on a container: size=68x20.5
//       light bg=#FFFFFF top=#34C759:5304,#3BC95F:136,#FBFEFC:136 ink=68x19.5
//       dark  bg=#000000 top=#30D158:5304,#010402:136,#2ECA55:136 ink=68x19.5
//   IOS-A-auto-TF automatic, .tint(.green) and .foregroundStyle(.red) on the button: size=68x20.5
//       light bg=#FFFFFF top=#FF383C:5304,#FF3F43:136,#FFFBFB:136 ink=68x19.5
//       dark  bg=#000000 top=#FF4245:5304,#050101:136,#F64043:136 ink=68x19.5
//   IOS-A-auto-D automatic, role .destructive: size=68x20.5
//       light bg=#FFFFFF top=#FF383C:5304,#FF3F43:136,#FFFBFB:136 ink=68x19.5
//       dark  bg=#000000 top=#FF4245:5304,#050101:136,#F64043:136 ink=68x19.5
//   IOS-A-auto-DF automatic, role .destructive, .foregroundStyle(.green) on the button: size=68x20.5
//       light bg=#FFFFFF top=#34C759:5304,#3BC95F:136,#FBFEFC:136 ink=68x19.5
//       dark  bg=#000000 top=#30D158:5304,#010402:136,#2ECA55:136 ink=68x19.5
//   IOS-A-auto-X automatic, disabled: size=68x20.5
//       light bg=#FFFFFF top=#C5C5C7:5304,#C6C6C8:136,#FDFDFE:136 ink=68x19.5
//       dark  bg=#000000 top=#464649:5304,#020202:136,#444447:136 ink=68x19.5
//   IOS-A-auto-XF automatic, disabled, .foregroundStyle(.red) on the button: size=68x20.5
//       light bg=#FFFFFF top=#FF383C:5304,#FF3F43:136,#FFFBFB:136 ink=68x19.5
//       dark  bg=#000000 top=#FF4245:5304,#050101:136,#F64043:136 ink=68x19.5
//   IOS-A-bord-0 bordered, nothing written: size=92x34.5
//       light bg=#FFFFFF top=#E9E9EB:5854,#0088FF:5304,#088BFE:136 ink=91x34.5
//       dark  bg=#000000 top=#262629:5856,#0091FF:5304,#018DF7:136 ink=92x34.5
//   IOS-A-bord-L bordered, .foregroundStyle(.red) on the label: size=92x34.5
//       light bg=#FFFFFF top=#E9E9EB:5854,#FF383C:5304,#E9E6E8:136 ink=91x34.5
//       dark  bg=#000000 top=#262629:5856,#FF4245:5304,#2A272A:136 ink=92x34.5
//   IOS-A-bord-B bordered, .foregroundStyle(.red) on the button: size=92x34.5
//       light bg=#FFFFFF top=#E9E9EB:5854,#FF383C:5304,#E9E6E8:136 ink=91x34.5
//       dark  bg=#000000 top=#262629:5856,#FF4245:5304,#2A272A:136 ink=92x34.5
//   IOS-A-bord-C bordered, .foregroundStyle(.red) on a container: size=92x34.5
//       light bg=#FFFFFF top=#E9E9EB:5854,#FF383C:5304,#E9E6E8:136 ink=91x34.5
//       dark  bg=#000000 top=#262629:5856,#FF4245:5304,#2A272A:136 ink=92x34.5
//   IOS-A-bord-LB bordered, label green, button red: size=92x34.5
//       light bg=#FFFFFF top=#E9E9EB:5854,#34C759:5304,#3AC85E:136 ink=91x34.5
//       dark  bg=#000000 top=#262629:5856,#30D158:5304,#26292A:136 ink=92x34.5
//   IOS-A-bord-BC bordered, button green, container red: size=92x34.5
//       light bg=#FFFFFF top=#E9E9EB:5854,#34C759:5304,#3AC85E:136 ink=91x34.5
//       dark  bg=#000000 top=#262629:5856,#30D158:5304,#26292A:136 ink=92x34.5
//   IOS-A-bord-T bordered, .tint(.green) on the button: size=92x34.5
//       light bg=#FFFFFF top=#DAF5E1:5854,#34C759:5304,#3AC95E:136 ink=91x34.5
//       dark  bg=#000000 top=#0C3416:5864,#30D158:5304,#0D3717:136 ink=92x34.5
//   IOS-A-bord-TC bordered, .tint(.green) on a container: size=92x34.5
//       light bg=#FFFFFF top=#DAF5E1:5854,#34C759:5304,#3AC95E:136 ink=91x34.5
//       dark  bg=#000000 top=#0C3416:5864,#30D158:5304,#0D3717:136 ink=92x34.5
//   IOS-A-bord-TF bordered, .tint(.green) and .foregroundStyle(.red) on the button: size=92x34.5
//       light bg=#FFFFFF top=#DAF5E1:5854,#FF383C:5304,#DBF1DE:136 ink=91x34.5
//       dark  bg=#000000 top=#0C3416:5864,#FF4245:5304,#113417:136 ink=92x34.5
//   IOS-A-bord-D bordered, role .destructive: size=92x34.5
//       light bg=#FFFFFF top=#E9E9EB:5854,#FF383C:5304,#E9E6E8:136 ink=91x34.5
//       dark  bg=#000000 top=#262629:5856,#FF4245:5304,#2A272A:136 ink=92x34.5
//   IOS-A-bord-DF bordered, role .destructive, .foregroundStyle(.green) on the button: size=92x34.5
//       light bg=#FFFFFF top=#E9E9EB:5854,#34C759:5304,#3AC85E:136 ink=91x34.5
//       dark  bg=#000000 top=#262629:5856,#30D158:5304,#26292A:136 ink=92x34.5
//   IOS-A-bord-X bordered, disabled: size=92x34.5
//       light bg=#FFFFFF top=#E9E9EB:5854,#C2C2C5:5304,#C3C3C6:136 ink=91x34.5
//       dark  bg=#000000 top=#262629:5856,#525257:5304,#27272A:136 ink=92x34.5
//   IOS-A-bord-XF bordered, disabled, .foregroundStyle(.red) on the button: size=92x34.5
//       light bg=#FFFFFF top=#E9E9EB:5854,#F96468:5304,#E9E6E8:136 ink=91x34.5
//       dark  bg=#000000 top=#262629:5856,#C93B3E:5304,#292629:136 ink=92x34.5
//   IOS-A-prom-0 borderedProminent, nothing written: size=92x34.5
//       light bg=#FFFFFF top=#0088FF:5854,#058AFF:138,#F6FBFF:136 ink=91x34.5
//       dark  bg=#000000 top=#0091FF:5854,#FFFFFF:5304,#0593FF:136 ink=91x34.5
//   IOS-A-prom-L borderedProminent, .foregroundStyle(.red) on the label: size=92x34.5
//       light bg=#FFFFFF top=#0088FF:5854,#FF383C:5304,#0586FB:136 ink=91x34.5
//       dark  bg=#000000 top=#0091FF:5854,#FF4245:5304,#058FFB:136 ink=91x34.5
//   IOS-A-prom-B borderedProminent, .foregroundStyle(.red) on the button: size=92x34.5
//       light bg=#FFFFFF top=#0088FF:5854,#FF383C:5304,#0586FB:136 ink=91x34.5
//       dark  bg=#000000 top=#0091FF:5854,#FF4245:5304,#058FFB:136 ink=91x34.5
//   IOS-A-prom-C borderedProminent, .foregroundStyle(.red) on a container: size=92x34.5
//       light bg=#FFFFFF top=#0088FF:5854,#FF383C:5304,#0586FB:136 ink=91x34.5
//       dark  bg=#000000 top=#0091FF:5854,#FF4245:5304,#058FFB:136 ink=91x34.5
//   IOS-A-prom-LB borderedProminent, label green, button red: size=92x34.5
//       light bg=#FFFFFF top=#0088FF:5854,#34C759:5304,#0189FC:136 ink=91x34.5
//       dark  bg=#000000 top=#0091FF:5854,#30D158:5304,#0192FC:136 ink=91x34.5
//   IOS-A-prom-BC borderedProminent, button green, container red: size=92x34.5
//       light bg=#FFFFFF top=#0088FF:5854,#34C759:5304,#0189FC:136 ink=91x34.5
//       dark  bg=#000000 top=#0091FF:5854,#30D158:5304,#0192FC:136 ink=91x34.5
//   IOS-A-prom-T borderedProminent, .tint(.green) on the button: size=92x34.5
//       light bg=#FFFFFF top=#34C759:5854,#38C85C:138,#F8FDF9:136 ink=91x34.5
//       dark  bg=#000000 top=#30D158:5854,#FFFFFF:5304,#34D25B:136 ink=91x34.5
//   IOS-A-prom-TC borderedProminent, .tint(.green) on a container: size=92x34.5
//       light bg=#FFFFFF top=#34C759:5854,#38C85C:138,#F8FDF9:136 ink=91x34.5
//       dark  bg=#000000 top=#30D158:5854,#FFFFFF:5304,#34D25B:136 ink=91x34.5
//   IOS-A-prom-TF borderedProminent, .tint(.green) and .foregroundStyle(.red) on the button: size=92x34.5
//       light bg=#FFFFFF top=#34C759:5854,#FF383C:5304,#38C458:136 ink=91x34.5
//       dark  bg=#000000 top=#30D158:5854,#FF4245:5304,#34CE58:136 ink=91x34.5
//   IOS-A-prom-D borderedProminent, role .destructive: size=92x34.5
//       light bg=#FFFFFF top=#FF383C:5854,#FF3C40:142,#FFF8F8:136 ink=91x34.5
//       dark  bg=#000000 top=#FF4245:5854,#FFFFFF:5304,#FF4649:136 ink=91x34.5
//   IOS-A-prom-DF borderedProminent, role .destructive, .foregroundStyle(.green) on the button: size=92x34.5
//       light bg=#FFFFFF top=#FF383C:5854,#34C759:5304,#3BC258:136 ink=91x34.5
//       dark  bg=#000000 top=#FF4245:5854,#30D158:5304,#37CC57:136 ink=91x34.5
//   IOS-A-prom-X borderedProminent, disabled: size=92x34.5
//       light bg=#FFFFFF top=#E9E9EB:5854,#C2C2C5:5304,#C3C3C6:136 ink=91x34.5
//       dark  bg=#000000 top=#262629:5856,#525257:5304,#27272A:136 ink=92x34.5
//   IOS-A-prom-XF borderedProminent, disabled, .foregroundStyle(.red) on the button: size=92x34.5
//       light bg=#FFFFFF top=#E9E9EB:5854,#F96468:5304,#E9E6E8:136 ink=91x34.5
//       dark  bg=#000000 top=#262629:5856,#C93B3E:5304,#292629:136 ink=92x34.5
//   IOS-A-plain-0 plain, nothing written: size=68x20.5
//       light bg=#FFFFFF top=#000000:5304,#090909:136,#FAFAFA:136 ink=68x19.5
//       dark  bg=#000000 top=#FFFFFF:5304,#050505:136,#F6F6F6:136 ink=68x19.5
//   IOS-A-plain-B plain, .foregroundStyle(.red) on the button: size=68x20.5
//       light bg=#FFFFFF top=#FF383C:5304,#FF3F43:136,#FFFBFB:136 ink=68x19.5
//       dark  bg=#000000 top=#FF4245:5304,#050101:136,#F64043:136 ink=68x19.5
//   IOS-A-plain-D plain, role .destructive: size=68x20.5
//       light bg=#FFFFFF top=#000000:5304,#090909:136,#FAFAFA:136 ink=68x19.5
//       dark  bg=#000000 top=#FFFFFF:5304,#050505:136,#F6F6F6:136 ink=68x19.5
//   IOS-A-bless-0 borderless, nothing written: size=68x20.5
//       light bg=#FFFFFF top=#0088FF:5304,#098CFF:136,#FAFDFF:136 ink=68x19.5
//       dark  bg=#000000 top=#0091FF:5304,#000305:136,#008CF6:136 ink=68x19.5
//   IOS-A-bless-B borderless, .foregroundStyle(.red) on the button: size=68x20.5
//       light bg=#FFFFFF top=#FF383C:5304,#FF3F43:136,#FFFBFB:136 ink=68x19.5
//       dark  bg=#000000 top=#FF4245:5304,#050101:136,#F64043:136 ink=68x19.5
//   IOS-N0 mini bordered, no font: size=80x28
//       light bg=#FFFFFF top=#0088FF:4080,#E9E9EB:3776,#309CFB:120 ink=60x17
//       dark  bg=#000000 top=#0091FF:4080,#262629:3780,#087BD3:120 ink=60x17
//   IOS-N1 .font(.system(size: 13)) on a container round a mini bordered button: size=72x26
//       light bg=#FFFFFF top=#E9E9EB:3508,#0088FF:3016,#098CFE:104 ink=71x26
//       dark  bg=#000000 top=#262629:3512,#0091FF:3016,#018DF7:104 ink=71x26
//   IOS-N2 .font(.system(size: 13)) on the mini bordered button: size=72x26
//       light bg=#FFFFFF top=#E9E9EB:3508,#0088FF:3016,#098CFE:104 ink=71x26
//       dark  bg=#000000 top=#262629:3512,#0091FF:3016,#018DF7:104 ink=71x26
//   IOS-N3 .font(.system(size: 13)) on the label of a mini bordered button: size=72x26
//       light bg=#FFFFFF top=#E9E9EB:3508,#0088FF:3016,#098CFE:104 ink=71x26
//       dark  bg=#000000 top=#262629:3512,#0091FF:3016,#018DF7:104 ink=71x26
//   IOS-N4 .font(.system(size: 13)) on a container round a regular bordered button: size=76x30
//       light bg=#FFFFFF top=#E9E9EB:4924,#0088FF:3016,#098CFE:104 ink=75x30
//       dark  bg=#000000 top=#262629:4928,#0091FF:3016,#018DF7:104 ink=75x30
//   IOS-N5 .font(.system(size: 13)) on a container round an automatic button: size=52x16
//       light bg=#FFFFFF top=#0088FF:3016,#0A8DFF:104,#61B5FF:104 ink=52x14.5
//       dark  bg=#000000 top=#0091FF:3016,#005A9E:104,#008BF5:104 ink=52x14.5
//   IOS-N6 .font(.system(size: 13)) on a container round a Text: size=52x16
//       light bg=#FFFFFF top=#000000:3016,#0A0A0A:104,#616161:104 ink=52x14.5
//       dark  bg=#000000 top=#FFFFFF:3016,#9E9E9E:104,#F5F5F5:104 ink=52x14.5
//   IOS-N7 .font(.system(size: 13)) on a container round a small bordered button: size=72x26
//       light bg=#FFFFFF top=#E9E9EB:3508,#0088FF:3016,#098CFE:104 ink=71x26
//       dark  bg=#000000 top=#262629:3512,#0091FF:3016,#018DF7:104 ink=71x26
//   IOS-N8 small bordered, no font: size=80x28
//       light bg=#FFFFFF top=#0088FF:4080,#E9E9EB:3776,#309CFB:120 ink=60x17
//       dark  bg=#000000 top=#0091FF:4080,#262629:3780,#087BD3:120 ink=60x17
//   IOS-N9 regular bordered, no font: size=92x34.5
//       light bg=#FFFFFF top=#E9E9EB:5854,#0088FF:5304,#088BFE:136 ink=91x34.5
//       dark  bg=#000000 top=#262629:5856,#0091FF:5304,#018DF7:136 ink=92x34.5
//   IOS-M0 Menu, nothing written: size=68x20.5
//       light bg=#FFFFFF top=#0088FF:5304,#098CFF:136,#FAFDFF:136 ink=68x19.5
//       dark  bg=#000000 top=#0091FF:5304,#000305:136,#008CF6:136 ink=68x19.5
//   IOS-M1 Menu, .tint(.green): size=68x20.5
//       light bg=#FFFFFF top=#34C759:5304,#3BC95F:136,#FBFEFC:136 ink=68x19.5
//       dark  bg=#000000 top=#30D158:5304,#010402:136,#2ECA55:136 ink=68x19.5
//   IOS-M2 Menu, .tint(.green) on a container: size=68x20.5
//       light bg=#FFFFFF top=#34C759:5304,#3BC95F:136,#FBFEFC:136 ink=68x19.5
//       dark  bg=#000000 top=#30D158:5304,#010402:136,#2ECA55:136 ink=68x19.5
//   IOS-M3 Menu, .foregroundStyle(.red): size=68x20.5
//       light bg=#FFFFFF top=#FF383C:5304,#FF3F43:136,#FFFBFB:136 ink=68x19.5
//       dark  bg=#000000 top=#FF4245:5304,#050101:136,#F64043:136 ink=68x19.5
//   IOS-M4 Menu, .foregroundStyle(.red) on the label: size=68x20.5
//       light bg=#FFFFFF top=#FF383C:5304,#FF3F43:136,#FFFBFB:136 ink=68x19.5
//       dark  bg=#000000 top=#FF4245:5304,#050101:136,#F64043:136 ink=68x19.5
//   IOS-M5 Menu, .foregroundStyle(.red) on a container: size=68x20.5
//       light bg=#FFFFFF top=#FF383C:5304,#FF3F43:136,#FFFBFB:136 ink=68x19.5
//       dark  bg=#000000 top=#FF4245:5304,#050101:136,#F64043:136 ink=68x19.5
//   IOS-M6 Menu, .tint(.green) and .foregroundStyle(.red): size=68x20.5
//       light bg=#FFFFFF top=#FF383C:5304,#FF3F43:136,#FFFBFB:136 ink=68x19.5
//       dark  bg=#000000 top=#FF4245:5304,#050101:136,#F64043:136 ink=68x19.5
//   IOS-M7 Menu bordered, nothing written: size=92x34.5
//       light bg=#FFFFFF top=#E9E9EB:5854,#0088FF:5304,#088BFE:136 ink=91x34.5
//       dark  bg=#000000 top=#262629:5856,#0091FF:5304,#018DF7:136 ink=92x34.5
//   IOS-M8 Menu bordered, .tint(.green): size=92x34.5
//       light bg=#FFFFFF top=#DAF5E1:5854,#34C759:5304,#3AC95E:136 ink=91x34.5
//       dark  bg=#000000 top=#0C3416:5864,#30D158:5304,#0D3717:136 ink=92x34.5
//   IOS-M9 Menu bordered, .foregroundStyle(.red): size=92x34.5
//       light bg=#FFFFFF top=#E9E9EB:5854,#FF383C:5304,#E9E6E8:136 ink=91x34.5
//       dark  bg=#000000 top=#262629:5856,#FF4245:5304,#2A272A:136 ink=92x34.5
//   IOS-M10 Menu borderedProminent, .tint(.green): size=92x34.5
//       light bg=#FFFFFF top=#34C759:5854,#38C85C:138,#F8FDF9:136 ink=91x34.5
//       dark  bg=#000000 top=#30D158:5854,#FFFFFF:5304,#34D25B:136 ink=91x34.5
//   IOS-M11 Menu, role .destructive item, nothing written: size=68x20.5
//       light bg=#FFFFFF top=#0088FF:5304,#098CFF:136,#FAFDFF:136 ink=68x19.5
//       dark  bg=#000000 top=#0091FF:5304,#000305:136,#008CF6:136 ink=68x19.5
//   IOS-Q0 menu Picker, nothing written: size=108x34.5
//       light bg=#FFFFFF top=#0088FF:5365,#098CFF:138,#FAFDFF:136 ink=82x19.5
//       dark  bg=#000000 top=#0091FF:5365,#008CF6:138,#000305:136 ink=82x19.5
//   IOS-Q1 menu Picker, .tint(.green): size=108x34.5
//       light bg=#FFFFFF top=#34C759:5365,#3BC95F:138,#FBFEFC:136 ink=82x19.5
//       dark  bg=#000000 top=#30D158:5365,#2ECA55:138,#010402:136 ink=82x19.5
//   IOS-Q2 menu Picker, .tint(.green) on a container: size=108x34.5
//       light bg=#FFFFFF top=#34C759:5365,#3BC95F:138,#FBFEFC:136 ink=82x19.5
//       dark  bg=#000000 top=#30D158:5365,#2ECA55:138,#010402:136 ink=82x19.5
//   IOS-Q3 menu Picker, .foregroundStyle(.red): size=108x34.5
//       light bg=#FFFFFF top=#0088FF:5365,#098CFF:138,#FAFDFF:136 ink=82x19.5
//       dark  bg=#000000 top=#0091FF:5365,#008CF6:138,#000305:136 ink=82x19.5
//   IOS-Q4 menu Picker, .foregroundStyle(.red) on the option: size=108x34.5
//       light bg=#FFFFFF top=#0088FF:5365,#098CFF:138,#FAFDFF:136 ink=82x19.5
//       dark  bg=#000000 top=#0091FF:5365,#008CF6:138,#000305:136 ink=82x19.5
//   IOS-Q5 menu Picker, .tint(.green) and .foregroundStyle(.red): size=108x34.5
//       light bg=#FFFFFF top=#34C759:5365,#3BC95F:138,#FBFEFC:136 ink=82x19.5
//       dark  bg=#000000 top=#30D158:5365,#2ECA55:138,#010402:136 ink=82x19.5
//   IOS-Q6 menu Picker, .pickerStyle(.menu), .tint(.green): size=108x34.5
//       light bg=#FFFFFF top=#34C759:5365,#3BC95F:138,#FBFEFC:136 ink=82x19.5
//       dark  bg=#000000 top=#30D158:5365,#2ECA55:138,#010402:136 ink=82x19.5
//   IOS-Q7 menu Picker bordered, .tint(.green): size=108x34.5
//       light bg=#FFFFFF top=#E9E9EB:7915,#000000:5365,#080808:138 ink=107x34.5
//       dark  bg=#000000 top=#262629:7917,#FFFFFF:5365,#F7F7F7:138 ink=107x34.5

import SwiftUI
import UIKit

@MainActor func p(_ s: String) { print(s); fflush(stdout) }
func n(_ v: CGFloat) -> String { let r = (v * 100).rounded() / 100; return r == r.rounded() ? String(Int(r)) : String(Double(r)) }
@MainActor func w(_ t: Double) async { try? await Task.sleep(nanoseconds: UInt64(t * 1e9)) }
func hex(_ c: UIColor, _ t: UITraitCollection) -> String {
    var a: (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
    c.resolvedColor(with: t).getRed(&a.0, green: &a.1, blue: &a.2, alpha: &a.3)
    func h(_ x: CGFloat) -> String { String(format: "%02X", Int((min(max(x, 0), 1) * 255).rounded())) }
    return "#" + h(a.0) + h(a.1) + h(a.2) + (a.3 < 0.999 ? "@" + n(a.3) : "")
}

let ink = "████"
struct Arm { let id: String; let name: String; let view: AnyView
    init<V: View>(_ id: String, _ name: String, @ViewBuilder _ v: () -> V) { self.id = id; self.name = name; self.view = AnyView(v()) } }

@MainActor func read(_ v: AnyView, _ style: UIUserInterfaceStyle, in window: UIWindow) async -> String {
    let h = UIHostingController(rootView: AnyView(v.frame(width: 400, height: 80))); h.safeAreaRegions = []
    h.overrideUserInterfaceStyle = style; h.view.frame = CGRect(x: 100, y: 300, width: 400, height: 80)
    window.rootViewController!.view.addSubview(h.view); h.view.layoutIfNeeded(); await w(0.5)
    let f = UIGraphicsImageRendererFormat(); f.scale = 2; f.opaque = true; f.preferredRange = .standard
    let img = UIGraphicsImageRenderer(bounds: h.view.bounds, format: f).image { _ in h.view.drawHierarchy(in: h.view.bounds, afterScreenUpdates: true) }
    h.view.removeFromSuperview()
    let cg = img.cgImage!; let W = cg.width, H = cg.height
    var px = [UInt8](repeating: 0, count: 4 * W * H)
    let c = CGContext(data: &px, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 4 * W, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.draw(cg, in: CGRect(x: 0, y: 0, width: W, height: H))
    func key(_ i: Int) -> UInt32 { UInt32(px[i]) << 16 | UInt32(px[i + 1]) << 8 | UInt32(px[i + 2]) }
    let bg = key(4 * (10 * W + 10))
    var count: [UInt32: Int] = [:]
    for i in stride(from: 0, to: 4 * W * H, by: 4) { let k = key(i); if k != bg { count[k, default: 0] += 1 } }
    let top = count.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(3)
    func s(_ k: UInt32) -> String { String(format: "#%06X", k) }
    // the label's ink: the second colour if a fill exists (the most frequent colour covers a large area), else the first
    var inkKey = top.first?.key ?? bg
    if top.count > 1, let a = top.first, a.value > 12000 { inkKey = top[top.index(top.startIndex, offsetBy: 1)].key }
    var x0 = W, x1 = -1, y0 = H, y1 = -1
    for y in 0..<H { for x in 0..<W where key(4 * (y * W + x)) == inkKey { x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y) } }
    let box = x1 < 0 ? "none" : "\(n(CGFloat(x1 - x0 + 1) / 2))x\(n(CGFloat(y1 - y0 + 1) / 2))"
    return "bg=\(s(bg)) top=" + top.map { "\(s($0.key)):\($0.value)" }.joined(separator: ",") + " ink=\(box)"
}

@MainActor func arms() -> [Arm] {
    let pick = Binding.constant(1)
    var a: [Arm] = []
    // button styles x where the foreground style is written
    let styles: [(String, String)] = [("auto", "automatic"), ("bord", "bordered"), ("prom", "borderedProminent")]
    func styled<V: View>(_ v: V, _ k: String) -> AnyView {
        switch k { case "bord": return AnyView(v.buttonStyle(.bordered)); case "prom": return AnyView(v.buttonStyle(.borderedProminent)); default: return AnyView(v) }
    }
    for (k, nm) in styles {
        a.append(Arm("A-\(k)-0", "\(nm), nothing written") { styled(Button {} label: { Text(ink) }, k) })
        a.append(Arm("A-\(k)-L", "\(nm), .foregroundStyle(.red) on the label") { styled(Button {} label: { Text(ink).foregroundStyle(.red) }, k) })
        a.append(Arm("A-\(k)-B", "\(nm), .foregroundStyle(.red) on the button") { styled(Button {} label: { Text(ink) }, k).foregroundStyle(.red) })
        a.append(Arm("A-\(k)-C", "\(nm), .foregroundStyle(.red) on a container") { VStack { styled(Button {} label: { Text(ink) }, k) }.foregroundStyle(.red) })
        a.append(Arm("A-\(k)-LB", "\(nm), label green, button red") { styled(Button {} label: { Text(ink).foregroundStyle(.green) }, k).foregroundStyle(.red) })
        a.append(Arm("A-\(k)-BC", "\(nm), button green, container red") { VStack { styled(Button {} label: { Text(ink) }, k).foregroundStyle(.green) }.foregroundStyle(.red) })
        a.append(Arm("A-\(k)-T", "\(nm), .tint(.green) on the button") { styled(Button {} label: { Text(ink) }, k).tint(.green) })
        a.append(Arm("A-\(k)-TC", "\(nm), .tint(.green) on a container") { VStack { styled(Button {} label: { Text(ink) }, k) }.tint(.green) })
        a.append(Arm("A-\(k)-TF", "\(nm), .tint(.green) and .foregroundStyle(.red) on the button") { styled(Button {} label: { Text(ink) }, k).tint(.green).foregroundStyle(.red) })
        a.append(Arm("A-\(k)-D", "\(nm), role .destructive") { styled(Button(role: .destructive) {} label: { Text(ink) }, k) })
        a.append(Arm("A-\(k)-DF", "\(nm), role .destructive, .foregroundStyle(.green) on the button") { styled(Button(role: .destructive) {} label: { Text(ink) }, k).foregroundStyle(.green) })
        a.append(Arm("A-\(k)-X", "\(nm), disabled") { styled(Button {} label: { Text(ink) }, k).disabled(true) })
        a.append(Arm("A-\(k)-XF", "\(nm), disabled, .foregroundStyle(.red) on the button") { styled(Button {} label: { Text(ink) }, k).foregroundStyle(.red).disabled(true) })
    }
    a.append(Arm("A-plain-0", "plain, nothing written") { Button {} label: { Text(ink) }.buttonStyle(.plain) })
    a.append(Arm("A-plain-B", "plain, .foregroundStyle(.red) on the button") { Button {} label: { Text(ink) }.buttonStyle(.plain).foregroundStyle(.red) })
    a.append(Arm("A-plain-D", "plain, role .destructive") { Button(role: .destructive) {} label: { Text(ink) }.buttonStyle(.plain) })
    a.append(Arm("A-bless-0", "borderless, nothing written") { Button {} label: { Text(ink) }.buttonStyle(.borderless) })
    a.append(Arm("A-bless-B", "borderless, .foregroundStyle(.red) on the button") { Button {} label: { Text(ink) }.buttonStyle(.borderless).foregroundStyle(.red) })
    // fonts on a container round a mini bordered button
    a.append(Arm("N0", "mini bordered, no font") { Button {} label: { Text(ink) }.buttonStyle(.bordered).controlSize(.mini) })
    a.append(Arm("N1", ".font(.system(size: 13)) on a container round a mini bordered button") { VStack { Button {} label: { Text(ink) }.buttonStyle(.bordered).controlSize(.mini) }.font(.system(size: 13)) })
    a.append(Arm("N2", ".font(.system(size: 13)) on the mini bordered button") { Button {} label: { Text(ink) }.buttonStyle(.bordered).controlSize(.mini).font(.system(size: 13)) })
    a.append(Arm("N3", ".font(.system(size: 13)) on the label of a mini bordered button") { Button {} label: { Text(ink).font(.system(size: 13)) }.buttonStyle(.bordered).controlSize(.mini) })
    a.append(Arm("N4", ".font(.system(size: 13)) on a container round a regular bordered button") { VStack { Button {} label: { Text(ink) }.buttonStyle(.bordered) }.font(.system(size: 13)) })
    a.append(Arm("N5", ".font(.system(size: 13)) on a container round an automatic button") { VStack { Button {} label: { Text(ink) } }.font(.system(size: 13)) })
    a.append(Arm("N6", ".font(.system(size: 13)) on a container round a Text") { VStack { Text(ink) }.font(.system(size: 13)) })
    a.append(Arm("N7", ".font(.system(size: 13)) on a container round a small bordered button") { VStack { Button {} label: { Text(ink) }.buttonStyle(.bordered).controlSize(.small) }.font(.system(size: 13)) })
    a.append(Arm("N8", "small bordered, no font") { Button {} label: { Text(ink) }.buttonStyle(.bordered).controlSize(.small) })
    a.append(Arm("N9", "regular bordered, no font") { Button {} label: { Text(ink) }.buttonStyle(.bordered) })
    // tint on a Menu and a menu Picker
    func menu() -> some View { Menu { Button("A") {} } label: { Text(ink) } }
    func picker() -> some View { Picker("", selection: pick) { Text(ink).tag(1); Text("B").tag(2) } }
    a.append(Arm("M0", "Menu, nothing written") { menu() })
    a.append(Arm("M1", "Menu, .tint(.green)") { menu().tint(.green) })
    a.append(Arm("M2", "Menu, .tint(.green) on a container") { VStack { menu() }.tint(.green) })
    a.append(Arm("M3", "Menu, .foregroundStyle(.red)") { menu().foregroundStyle(.red) })
    a.append(Arm("M4", "Menu, .foregroundStyle(.red) on the label") { Menu { Button("A") {} } label: { Text(ink).foregroundStyle(.red) } })
    a.append(Arm("M5", "Menu, .foregroundStyle(.red) on a container") { VStack { menu() }.foregroundStyle(.red) })
    a.append(Arm("M6", "Menu, .tint(.green) and .foregroundStyle(.red)") { menu().tint(.green).foregroundStyle(.red) })
    a.append(Arm("M7", "Menu bordered, nothing written") { menu().buttonStyle(.bordered) })
    a.append(Arm("M8", "Menu bordered, .tint(.green)") { menu().buttonStyle(.bordered).tint(.green) })
    a.append(Arm("M9", "Menu bordered, .foregroundStyle(.red)") { menu().buttonStyle(.bordered).foregroundStyle(.red) })
    a.append(Arm("M10", "Menu borderedProminent, .tint(.green)") { menu().buttonStyle(.borderedProminent).tint(.green) })
    a.append(Arm("M11", "Menu, role .destructive item, nothing written") { Menu { Button("A", role: .destructive) {} } label: { Text(ink) } })
    a.append(Arm("Q0", "menu Picker, nothing written") { picker() })
    a.append(Arm("Q1", "menu Picker, .tint(.green)") { picker().tint(.green) })
    a.append(Arm("Q2", "menu Picker, .tint(.green) on a container") { VStack { picker() }.tint(.green) })
    a.append(Arm("Q3", "menu Picker, .foregroundStyle(.red)") { picker().foregroundStyle(.red) })
    a.append(Arm("Q4", "menu Picker, .foregroundStyle(.red) on the option") { Picker("", selection: pick) { Text(ink).foregroundStyle(.red).tag(1); Text("B").tag(2) } })
    a.append(Arm("Q5", "menu Picker, .tint(.green) and .foregroundStyle(.red)") { picker().tint(.green).foregroundStyle(.red) })
    a.append(Arm("Q6", "menu Picker, .pickerStyle(.menu), .tint(.green)") { picker().pickerStyle(.menu).tint(.green) })
    a.append(Arm("Q7", "menu Picker bordered, .tint(.green)") { picker().buttonStyle(.bordered).tint(.green) })
    return a
}

@MainActor func sizeOf(_ v: AnyView) -> String {
    let h = UIHostingController(rootView: v); h.safeAreaRegions = []
    let s = h.sizeThatFits(in: CGSize(width: 400, height: 2000)); return "\(n(s.width))x\(n(s.height))"
}

@main struct Probe: App { var body: some Scene { WindowGroup { Color.white.onAppear { Task { @MainActor in
    await w(0.8)
    let win = (UIApplication.shared.connectedScenes.first as! UIWindowScene).windows.first!
    p("device=\(UIDevice.current.model) screen=\(n(UIScreen.main.bounds.width))x\(n(UIScreen.main.bounds.height)) scale=\(n(UIScreen.main.scale)) os=\(UIDevice.current.systemVersion) hclass=\(win.traitCollection.horizontalSizeClass.rawValue) category=\(win.traitCollection.preferredContentSizeCategory.rawValue)")
    let light = UITraitCollection(userInterfaceStyle: .light), dark = UITraitCollection(userInterfaceStyle: .dark)
    p("=== reference colours (light / dark)")
    for (name, c) in [("systemBlue", UIColor.systemBlue), ("systemGreen", .systemGreen), ("systemRed", .systemRed), ("label", .label), ("tertiaryLabel", .tertiaryLabel), ("white", .white)] { p("\(name) \(hex(c, light)) / \(hex(c, dark))") }
    p("=== arms: size, then light, then dark")
    for arm in arms() {
        let l = await read(arm.view, .light, in: win), d = await read(arm.view, .dark, in: win)
        p("IOS-\(arm.id) \(arm.name): size=\(sizeOf(arm.view))")
        p("    light \(l)")
        p("    dark  \(d)")
    }
    exit(0)
} } } } }

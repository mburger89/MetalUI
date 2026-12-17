// SwiftUI probe P1: where a single tap puts the caret in a `TextField` on iOS (iOS stage 2, Task 2, 2026-12-17).
// Evidence for spec 2026-12-17-ios-stage2-text-input.md S1 (tap to caret); T7 takes this rule.
//
// HOW TO RUN (real touches through XCUITest; developer-only, never CI):
//   docs/probes/ios/run-ui-probe.sh docs/probes/ios/ui/p1-tap-caret "UT-T2" P1Tests/testA_HelloWonderfulWorld
//   (other test methods: testA2_..NoSpell, testB_WordLengths, testC_Punctuation, testD_Spaces, testE_NonASCII,
//    testF_Threshold, testG_Misspelled, testH_LongWords). Env: TEXT, STYLE, SPELL (default off), RESET.
//
// One roundedBorder `TextField` (17 pt system font, field x 20..382) bound to a `TextSelection`. The test taps at x
// points taken from the caret geometry of every UTF-16 boundary b(i) (`caretRect(for:).midX`) and reads the selection
// back after each tap, unfocused (first tap focuses) and focused. A tap's result is printed as `x:unfocused/focused`.
//
// FINDINGS (iPhone 17, iOS 27.2 simulator, Xcode 27 SDK 27.3, software keyboard; agreeing runs only):
// - Single tap rule. Let a "word" be UIKit's (below), ws its first UTF-16 offset, we its end, b(i) the caret x of
//   boundary i. A tap at x inside the word's region (below) puts the caret at ws if x <= b(ws+2) + 2.0 pt, else at
//   we. The 2.0 is a fixed offset in points (the sweep F: hello, wonderful, world, foo start up to +2.0 and end from
//   +2.5; abc start up to +1.5 and end from +2.0; resolution 0.5 pt), not the midpoint of the third character. A word of
//   one or two letters therefore always goes to its start (a tap on its last letter is at most b(ws+2)).
// - Region of a word: it runs from the middle of the first space after the previous word to the middle of the first
//   space after this word. So a tap in the first half of the first space after a word follows that word's rule
//   (three letters or more: its end; shorter: its start), the rest of a gap (second and later spaces, the second half
//   of the first) belongs to the NEXT word's rule and lands on its start for a tap left of b(ws+2)+2. A tap exactly at
//   the middle of one space goes to the later word (ties go forward). Leading blanks: the first word's start.
//   Trailing blanks and past the last word: the end of the text. Left of the field (x=15) nothing happens (no focus).
// - Word definition seen: letters and digits; an apostrophe between letters is inside (it's), a full stop between
//   digits is inside (3.14); '.', '-', '@' between letters split (foo.bar, a-b, x@y.z are 2 or 3 words).
// - Focused and unfocused give the same caret in every run (the first tap focuses and places the caret).
// - `.autocorrectionDisabled(true)` against spell checking on: identical results. Misspelled ordinary words
//   (wonderfull, wrold) are not selected by a tap (G).
// - A 20-letter known word (internationalization, H, 45 points, run 10 only) follows the same rule (b2 + 2.0).
// - Does not fit the rule: (1) the 17-letter unknown word abcdefghijklmnopq tapped at x=147.83 (2 pt left of
//   b(ws+2)) selected the whole word (14,31) with a "No Replacements Found" bubble, in every run and also with
//   autocorrection off; the bubble covers the field's neighbours so later taps in that run read the stale selection
//   and B's later points are unreliable. (2) In E, "héllo": a tap at x=36.67 selects (0,5) and x=39.92 (0,14), a tap at
//   b1 gives 5, not 0. (3) CJK 日本語 (6..9): taps give 6 up to the middle of 本 and 8 from b8 to b8+12.5, then 10; it
//   does not follow the Latin rule (looks like 日本|語, not verified). (4) c7-8@25 in E differs between runs (14 / 5).
//   (5) The meaning of b (caret midX against glyph edge) is not settled; caret width is 2.0, so b is the caret centre.
// - Wedge for repeats: P1 runs were cut by XCUITest idle timeouts after 30..100 taps in one session; the harness
//   relaunches every 20 taps and PROBE_REBOOT=1 reboots the simulator per invocation. System load during the runs was
//   20..400 (1 minute average); P1's results do not depend on timing.
//
// RECORDED: 2026-12-17, iPhone 17 simulator (UT-T2), iOS 27.2, Xcode 27 (iPhoneSimulator27.3 SDK).
//
// OUTPUT (every tap: x position, result offset; `unfocused/focused`; the geom line gives b(i) per offset):
//   --- A: "hello wonderful world", spell checker on (run 1; run 2 identical); result unfocused/focused
//   left-edge@23.00:0/0  before-first-6@15.00:21/21  c0-1@20@22.73:0/0  c0-1@50@25.34:0/0  c0-1@80@27.94:0/0
//   c1-2@20@31.54:0/0  c1-2@50@34.34:0/0  c1-2@80@37.13:0/0  c2-3@20@39.73:0/0  c2-3@50@40.84:0/0
//   c2-3@80@41.94:5/5  c3-4@20@43.47:5/5  c3-4@50@44.67:5/5  c3-4@80@45.87:5/5  c4-5@20@48.60:5/5
//   c4-5@50@51.50:5/5  c4-5@80@54.40:5/5  c5-6@20@57.20:5/5  c5-6@50@58.50:6/6  c5-6@80@59.80:6/6
//   c6-7@20@63.14:6/6  c6-7@50@66.84:6/6  c6-7@80@70.53:6/6  c7-8@20@74.93:6/6  c7-8@50@77.84:6/6
//   c7-8@80@80.74:6/6  c8-9@20@84.54:6/6  c8-9@50@87.34:15/15  c8-9@80@90.13:15/15  c9-10@20@94.00:15/15
//   c9-10@50@97.00:15/15  c9-10@80@100.00:15/15  c10-11@20@103.87:15/15  c10-11@50@106.66:15/15
//   c10-11@80@109.46:15/15  c11-12@20@112.60:15/15  c11-12@50@114.50:15/15  c11-12@80@116.40:15/15
//   c12-13@20@118.87:15/15  c12-13@50@120.67:15/15  c12-13@80@122.47:15/15  c13-14@20@125.54:15/15
//   c13-14@50@128.34:15/15  c13-14@80@131.13:15/15  c14-15@20@133.80:15/15  c14-15@50@135.00:15/15
//   c14-15@80@136.20:15/15  c15-16@20@137.87:15/15  c15-16@50@139.17:15/15  c15-16@80@140.46:15/15
//   c16-17@20@143.86:16/16  c16-17@50@147.67:16/16  c16-17@80@151.47:16/16  c17-18@20@155.87:16/16
//   c17-18@50@158.67:16/16  c17-18@80@161.46:16/16  c18-19@20@164.53:16/16  c18-19@50@166.33:21/21
//   c18-19@80@168.13:21/21  c19-20@20@170.13:21/21  c19-20@50@171.33:21/21  c19-20@80@172.53:21/21
//   c20-21@20@175.33:21/21  c20-21@50@178.33:21/21  c20-21@80@181.33:21/21  past-end+6@189.33:21/21
//   past-end+40@223.33:21/21  right-edge@379.00:21/21
//   --- A2: the same text, .autocorrectionDisabled(true), unfocused only (identical to A)
//   geom y=99.00 field=20.00,82.00,362.00,34.00 x=0:21.00;1:29.67;2:39.00;3:42.67;4:46.67;5:56.33;6:60.67;7:73.00;8:82.67;9:92.00;10:102.00;11:111.33;12:117.67;13:123.67;14:133.00;15:137.00;16:141.33;17:154.00;18:163.33;19:169.33;20:173.33;21:183.33
//   left-edge@23.00:0  before-first-6@15.00:21  c0-1@20@22.73:0  c0-1@50@25.34:0  c0-1@80@27.94:0  c1-2@20@31.54:0
//   c1-2@50@34.34:0  c1-2@80@37.13:0  c2-3@20@39.73:0  c2-3@50@40.84:0  c2-3@80@41.94:5  c3-4@20@43.47:5
//   c3-4@50@44.67:5  c3-4@80@45.87:5  c4-5@20@48.60:5  c4-5@50@51.50:5  c4-5@80@54.40:5  c5-6@20@57.20:5
//   c5-6@50@58.50:6  c5-6@80@59.80:6  c6-7@20@63.14:6  c6-7@50@66.84:6  c6-7@80@70.53:6  c7-8@20@74.93:6
//   c7-8@50@77.84:6  c7-8@80@80.74:6  c8-9@20@84.54:6  c8-9@50@87.34:15  c8-9@80@90.13:15  c9-10@20@94.00:15
//   c9-10@50@97.00:15  c9-10@80@100.00:15  c10-11@20@103.87:15  c10-11@50@106.66:15  c10-11@80@109.46:15
//   c11-12@20@112.60:15  c11-12@50@114.50:15  c11-12@80@116.40:15  c12-13@20@118.87:15  c12-13@50@120.67:15
//   c12-13@80@122.47:15  c13-14@20@125.54:15  c13-14@50@128.34:15  c13-14@80@131.13:15  c14-15@20@133.80:15
//   c14-15@50@135.00:15  c14-15@80@136.20:15  c15-16@20@137.87:15  c15-16@50@139.17:15  c15-16@80@140.46:15
//   c16-17@20@143.86:16  c16-17@50@147.67:16  c16-17@80@151.47:16  c17-18@20@155.87:16  c17-18@50@158.67:16
//   c17-18@80@161.46:16  c18-19@20@164.53:16  c18-19@50@166.33:21  c18-19@80@168.13:21  c19-20@20@170.13:21
//   c19-20@50@171.33:21  c19-20@80@172.53:21  c20-21@20@175.33:21  c20-21@50@178.33:21  c20-21@80@181.33:21
//   past-end+6@189.33:21  past-end+40@223.33:21  right-edge@379.00:21
//   --- B: "a ab abc abcd abcdefghijklmnopq", caret reset to offset 1 before each tap (run 8; the far-end reset of run 2/4 agrees up to the bubble)
//   geom y=99.00 field=20.00,82.00,362.00,34.00 caret1.minX=28.00 caret1.width=2.00 caret1.height=22.00 x=0:21.00;1:29.00;2:33.33;3:42.33;4:52.33;5:56.67;6:65.67;7:75.67;8:84.67;9:89.00;10:98.00;11:108.00;12:117.00;13:127.00;14:131.33;15:140.33;16:150.33;17:159.33;18:169.33;19:178.67;20:184.33;21:194.00;22:203.67;23:207.33;24:211.00;25:220.00;26:223.67;27:238.00;28:247.67;29:257.33;30:267.33;31:277.00
//   left-edge@23.00:0  before-first-6@15.00:1  c0-1@25@23.00:0  c0-1@75@27.00:0  b0@21.00:0  c1-2@25@30.08:0
//   c1-2@75@32.25:2  b1@29.00:0  c2-3@25@35.58:2  c2-3@75@40.08:2  b2@33.33:2  c3-4@25@44.83:2  c3-4@75@49.83:2
//   b3@42.33:2  c4-5@25@53.41:2  c4-5@75@55.59:5  b4@52.33:2  c5-6@25@58.92:5  c5-6@75@63.42:5  b5@56.67:5
//   c6-7@25@68.17:5  c6-7@75@73.17:5  b6@65.67:5  c7-8@25@77.92:8  c7-8@75@82.42:8  b7@75.67:5  c8-9@25@85.75:8
//   c8-9@75@87.92:9  b8@84.67:8  c9-10@25@91.25:9  c9-10@75@95.75:9  b9@89.00:9  c10-11@25@100.50:9
//   c10-11@75@105.50:9  b10@98.00:9  c11-12@25@110.25:13  c11-12@75@114.75:13  b11@108.00:9  c12-13@25@119.50:13
//   c12-13@75@124.50:13  b12@117.00:13  c13-14@25@128.08:13  c13-14@75@130.25:14  b13@127.00:13
//   c14-15@25@133.58:14  c14-15@75@138.08:14  b14@131.33:14  c15-16@25@142.83:14  c15-16@75@147.83:14-31
//   b15@140.33:14-31  c16-17@25@152.58:14-31  c16-17@75@157.08:14-31  b16@150.33:14-31  c17-18@25@161.83:14-31
//   c17-18@75@166.83:14-31  b17@159.33:14-31  c18-19@25@171.67:14-31  c18-19@75@176.33:14-31  b18@169.33:14-31
//   c19-20@25@180.08:14-31  c19-20@75@182.92:31  b19@178.67:14-31  c20-21@25@186.75:14-31  c20-21@75@191.58:14-31
//   b20@184.33:14-31  c21-22@25@196.42:14-31  c21-22@75@201.25:14-31  b21@194.00:14-31  c22-23@25@204.58:14-31
//   c22-23@75@206.42:14-31  b22@203.67:14-31  c23-24@25@208.25:14-31  c23-24@75@210.08:14-31  b23@207.33:14-31
//   c24-25@25@213.25:14-31  c24-25@75@217.75:14-31  b24@211.00:14-31  c25-26@25@220.92:14-31
//   c25-26@75@222.75:14-31  b25@220.00:14-31  c26-27@25@227.25:31  c26-27@75@234.42:14-31  b26@223.67:14-31
//   c27-28@25@240.42:14-31  c27-28@75@245.25:14-31  b27@238.00:14-31  c28-29@25@250.08:14-31
//   c28-29@75@254.91:14-31  b28@247.67:14-31  c29-30@25@259.83:14-31  c29-30@75@264.83:14-31  b29@257.33:14-31
//   c30-31@25@269.75:14-31  c30-31@75@274.58:14-31  b30@267.33:14-31  past-end+6@283.00:14-31
//   past-end+40@317.00:31  right-edge@379.00:14-31
//   --- C: "foo.bar it's a-b 3.14 x@y.z" (runs 2 and 4 agree on all 86)
//   geom y=99.00 field=20.00,82.00,362.00,34.00 x=0:21.00;1:29.67;2:39.00;3:42.67;4:46.67;5:56.33;6:60.67;7:73.00;8:82.67;9:92.00;10:102.00;11:111.33;12:117.67;13:123.67;14:133.00;15:137.00;16:141.33;17:154.00;18:163.33;19:169.33;20:173.33;21:183.33
//   left-edge@23.00:0  before-first-6@15.00:27  c0-1@25@22.17:0  c0-1@75@24.50:0  b0@21.00:0  c1-2@25@28.00:0
//   c1-2@75@32.67:0  b1@25.67:0  c2-3@25@37.33:3  c2-3@75@42.00:3  b2@35.00:0  c3-4@25@45.50:3  c3-4@75@47.83:4
//   b3@44.33:3  c4-5@25@51.50:4  c4-5@75@56.50:4  b4@49.00:4  c5-6@25@61.25:4  c5-6@75@65.75:4  b5@59.00:4
//   c6-7@25@69.50:4  c6-7@75@72.50:7  b6@68.00:4  c7-8@25@75.08:7  c7-8@75@77.25:7  b7@74.00:7  c8-9@25@79.25:8
//   c8-9@75@81.08:8  b8@78.33:8  c9-10@25@83.50:8  c9-10@75@86.50:8  b9@82.00:8  c10-11@25@89.08:8
//   c10-11@75@91.25:8  b10@88.00:8  c11-12@25@94.50:12  c11-12@75@98.83:12  b11@92.33:12  c12-13@25@102.08:12
//   c12-13@75@104.25:13  b12@101.00:12  c13-14@25@107.58:13  c13-14@75@112.08:13  b13@105.33:13
//   c14-15@25@116.25:13  c14-15@75@120.08:15  b14@114.33:13  c15-16@25@124.50:15  c15-16@75@129.50:15
//   b15@122.00:15  c16-17@25@133.08:15  c16-17@75@135.25:17  b16@132.00:15  c17-18@25@138.75:17
//   c17-18@75@143.58:17  b17@136.33:17  c18-19@25@147.08:17  c18-19@75@149.25:17  b18@146.00:17
//   c19-20@25@152.08:17  c19-20@75@155.58:21  b19@150.33:17  c20-21@25@160.00:21  c20-21@75@165.33:21
//   b20@157.33:21  c21-22@25@169.08:21  c21-22@75@171.25:22  b21@168.00:21  c22-23@25@174.42:22
//   c22-23@75@178.58:22  b22@172.33:22  c23-24@25@184.42:24  c23-24@75@191.92:24  b23@180.67:22
//   c24-25@25@197.75:24  c24-25@75@201.92:24  b24@195.67:24  c25-26@25@205.00:24  c25-26@75@207.00:26
//   b25@204.00:24  c26-27@25@210.17:26  c26-27@75@214.50:26  b26@208.00:26  past-end+6@222.67:27
//   past-end+40@256.67:27  right-edge@379.00:27
//   --- D: " x  y   z " (three runs agree)
//   left-edge@23.00:1  before-first-6@15.00:10  c0-1@25@21.83:1  c0-1@75@23.50:1  b0@21.00:1  c1-2@25@26.41:1
//   c1-2@75@30.59:1  b1@24.33:1  c2-3@25@33.84:1  c2-3@75@36.16:4  b2@32.67:1  c3-4@25@38.41:4  c3-4@75@40.59:4
//   b3@37.33:4  c4-5@25@43.84:4  c4-5@75@48.16:4  b4@41.67:4  c5-6@25@51.41:4  c5-6@75@53.59:8  b5@50.33:4
//   c6-7@25@55.75:8  c6-7@75@57.92:8  b6@54.67:8  c7-8@25@60.08:8  c7-8@75@62.25:8  b7@59.00:8  c8-9@25@65.50:8
//   c8-9@75@69.83:8  b8@63.33:8  c9-10@25@73.08:8  c9-10@75@75.25:10  b9@72.00:8  past-end+6@82.33:10
//   past-end+40@116.33:10  right-edge@379.00:10
//   --- E: "héllo 日本語 😀ab" (run 6; the run 7 differs only at c7-8@25: 5 against 14)
//   geom y=99.00 field=20.00,82.00,362.00,34.00 x=0:21.00;1:29.67;2:38.67;3:42.33;4:46.33;5:56.00;6:60.33;7:77.00;8:94.00;9:110.67;10:115.00;12:138.00;13:147.00;14:157.00
//   left-edge@23.00:0  before-first-6@15.00:14  c0-1@25@23.17:0  c0-1@75@27.50:0  b0@21.00:0  c1-2@25@32.00:0
//   c1-2@75@36.67:0-5  b1@29.67:5  c2-3@25@39.92:0-14  c2-3@75@41.75:5  b2@39.00:0  c3-4@25@43.67:5
//   c3-4@75@45.67:5  b3@42.67:5  c4-5@25@49.09:5  c4-5@75@53.91:5  b4@46.67:5  c5-6@25@57.41:5  c5-6@75@59.59:6
//   b5@56.33:5  c6-7@25@64.84:6  c6-7@75@73.16:6  b6@60.67:0-5  c7-8@25@81.58:14  c7-8@75@90.08:6  b7@77.33:6
//   c8-9@25@98.50:8  c8-9@75@106.83:8  b8@94.33:8  c9-10@25@112.08:10  c9-10@75@114.25:10  b9@111.00:10
//   c10-12@25@121.08:10  c10-12@75@132.58:10  b10@115.33:10  c12-13@25@140.58:12  c12-13@75@145.08:12
//   b12@138.33:12  c13-14@25@149.83:12  c13-14@75@154.83:12  b13@147.33:12  past-end+6@163.33:14
//   past-end+40@197.33:14  right-edge@379.00:14
//   --- F: threshold: taps d points right of the caret x of word start + 2 (runs 6 and 7 identical)
//   geom y=99.00 field=20.00,82.00,362.00,34.00 x=0:21.00;1:29.67;2:39.00;3:42.67;4:46.67;5:56.33;6:60.67;7:73.00;8:82.67;9:92.00;10:102.00;11:111.33;12:117.67;13:123.67;14:133.00;15:137.00;16:141.33;17:154.00;18:163.33;19:169.33;20:173.33;21:183.33;22:187.67;23:196.67;24:206.67;25:215.67;26:220.00;27:225.67;28:235.00;29:244.67
//   hello+2@0.0@39.00:0  hello+2@1.0@40.00:0  hello+2@1.5@40.50:0  hello+2@2.0@41.00:0  hello+2@2.5@41.50:5
//   hello+2@3.0@42.00:5  hello+2@4.0@43.00:5  wonderful+2@0.0@82.67:6  wonderful+2@1.0@83.67:6
//   wonderful+2@1.5@84.17:6  wonderful+2@2.0@84.67:6  wonderful+2@2.5@85.17:15  wonderful+2@3.0@85.67:15
//   wonderful+2@4.0@86.67:15  world+2@0.0@163.33:16  world+2@1.0@164.33:16  world+2@1.5@164.83:16
//   world+2@2.0@165.33:16  world+2@2.5@165.83:21  world+2@3.0@166.33:21  world+2@4.0@167.33:21  abc+2@0.0@206.67:22
//   abc+2@1.0@207.67:22  abc+2@1.5@208.17:22  abc+2@2.0@208.67:25  abc+2@2.5@209.17:25  abc+2@3.0@209.67:25
//   abc+2@4.0@210.67:25  foo+2@0.0@235.00:26  foo+2@1.0@236.00:26  foo+2@1.5@236.50:26  foo+2@2.0@237.00:26
//   foo+2@2.5@237.50:29  foo+2@3.0@238.00:29  foo+2@4.0@239.00:29
//   --- H: "internationalization responsibilities", reset offset 1 (run 10 only, cut short at the sim stalling)
//   geom y=99.00 field=20.00,82.00,362.00,34.00 caret1.minX=22.67 caret1.width=2.00 caret1.height=22.00 x=0:21.00;1:23.67;2:33.33;3:39.00;4:48.00;5:54.33;6:64.00;7:72.67;8:78.67;9:82.33;10:92.00;11:101.33;12:110.33;13:114.33;14:118.00;15:126.67;16:135.67;17:141.33;18:145.33;19:154.67;20:164.33;21:168.67;22:174.67;23:183.67;24:192.33;25:202.00;26:211.67;27:221.33;28:229.67;29:233.33;30:243.33;31:247.33;32:251.00;33:255.00;34:260.67;35:264.33;36:273.67;37:282.00
//   left-edge@23.00:0  before-first-6@15.00:1  c0-1@50@22.34:0  b0@21.00:0  c1-2@50@28.50:0  b1@23.67:0
//   c2-3@50@36.16:20  b2@33.33:0  c3-4@50@43.50:20  b3@39.00:20  c4-5@50@51.16:20  b4@48.00:20  c5-6@50@59.16:20
//   b5@54.33:20  c6-7@50@68.34:20  b6@64.00:20  c7-8@50@75.67:20  b7@72.67:20  c8-9@50@80.50:20  b8@78.67:20
//   c9-10@50@87.16:20  b9@82.33:20  c10-11@50@96.66:20  b10@92.00:20  c11-12@50@105.83:20  b11@101.33:20
//   c12-13@50@112.33:20  b12@110.33:20  c13-14@50@116.16:20  b13@114.33:20  c14-15@50@122.34:20  b14@118.00:20
//   c15-16@50@131.17:20  b15@126.67:20  c16-17@50@138.50:20  b16@135.67:20  c17-18@50@143.33:20  b17@141.33:20
//   c18-19@50@150.00:20  b18@145.33:20  c19-20@50@159.50:20  b19@154.67:20  c20-21@50@166.50:21  b20@164.33:20
//   c21-22@50@171.67:21  b21@168.67:21


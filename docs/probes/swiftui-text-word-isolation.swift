// How SwiftUI and CoreText draw a command line holding right-to-left words
// (Bismuth gap 10: an opt-in left-to-right isolation per word of a `Text`).
//
// Run (macOS 26 or later; no window, nothing is shown):
//   swiftc -parse-as-library docs/probes/swiftui-text-word-isolation.swift -o /tmp/p && /tmp/p
//
// Part S renders SwiftUI `Text` with `ImageRenderer`, each word in its own
// colour, and reports the drawn ink's x range per word. `order` is the words
// left to right as drawn (indices into the string's words).
// Part C shapes the same strings with CoreText and reports each word's glyph
// x range, then wrapping ranges with and without each mechanism.
//
// Parts E, K, B and W: controls inside words, caret x at word edges, hard breaks, serif widths. Parts P, Q, R
// and Z: the mechanism MetalUI's CoreText path takes, with U+200C and U+206A as the substitute.
//
// Read from them: the system face's 13 differing widths under "with controls" (parts Q) are the plain string's
// own unterminated U+202E reversing everything after it — against the same text with a lone PDF in its place
// (part R) the mechanism differs at no width. U+200C breaks Arabic joining across it (part Z: 22.86 against
// 23.43); U+206A does not.
//
// Recorded output (macOS 27.3.1, 2026-12-26, two identical runs):
//   S command ltr plain: size 108x28 order [0, 1, 2, 4, 3] x 0:3.5-24.0 1:31.0-42.0 2:47.5-64.0 3:95.0-105.5 4:70.5-88.5
//   S command ltr isolates: size 108x28 order [0, 1, 2, 3, 4] x 0:3.5-24.0 1:31.0-42.0 2:47.5-64.0 3:70.5-81.0 4:86.5-105.0
//   S command ltr attributedLTR: size 108x28 order [0, 1, 2, 4, 3] x 0:3.5-24.0 1:31.0-42.0 2:47.5-64.0 3:95.0-105.5 4:70.5-88.5
//   S command ltr strategyLayout: size 108x28 order [0, 1, 2, 4, 3] x 0:3.5-24.0 1:31.0-42.0 2:47.5-64.0 3:95.0-105.5 4:70.5-88.5
//   S command ltr strategyContent: size 108x28 order [0, 1, 2, 4, 3] x 0:3.5-24.0 1:31.0-42.0 2:47.5-64.0 3:95.0-105.5 4:70.5-88.5
//   S command rtl plain: size 108x28 order [0, 1, 2, 4, 3] x 0:3.5-24.5 1:31.0-42.0 2:47.5-64.0 3:95.5-106.0 4:70.5-88.5
//   S command rtl isolates: size 108x28 order [0, 1, 2, 3, 4] x 0:3.5-24.5 1:31.0-42.0 2:47.5-64.0 3:70.5-81.0 4:86.5-105.0
//   S command rtl attributedLTR: size 108x28 order [0, 1, 2, 4, 3] x 0:3.5-24.5 1:31.0-42.0 2:47.5-64.0 3:95.5-106.0 4:70.5-88.5
//   S command rtl strategyLayout: size 108x28 order [4, 3, 2, 1, 0] x 0:83.5-104.5 1:66.0-77.0 2:44.5-60.5 3:28.0-38.5 4:3.0-21.0
//   S command rtl strategyContent: size 108x28 order [0, 1, 2, 4, 3] x 0:3.5-24.5 1:31.0-42.0 2:47.5-64.0 3:95.5-106.0 4:70.5-88.5
//   S rtl-first ltr plain: size 86x28 order [3, 2, 1, 0] x 0:72.5-83.5 1:44.5-65.5 2:27.5-38.0 3:3.0-21.0
//   S rtl-first ltr isolates: size 86x28 order [0, 1, 2, 3] x 0:3.0-14.0 1:20.5-41.5 2:48.5-59.0 3:64.5-83.0
//   S rtl-first ltr attributedLTR: size 86x28 order [0, 1, 3, 2] x 0:3.0-14.0 1:20.5-41.5 2:73.5-84.0 3:48.5-66.5
//   S rtl-first ltr strategyLayout: size 86x28 order [0, 1, 3, 2] x 0:3.0-14.0 1:20.5-41.5 2:73.5-84.0 3:48.5-66.5
//   S rtl-first ltr strategyContent: size 86x28 order [3, 2, 1, 0] x 0:72.5-83.5 1:44.5-65.5 2:27.5-38.0 3:3.0-21.0
//   S rtl-first rtl plain: size 86x28 order [3, 2, 1, 0] x 0:73.0-84.0 1:45.0-66.0 2:28.0-38.5 3:3.0-21.5
//   S rtl-first rtl isolates: size 86x28 order [0, 1, 2, 3] x 0:3.0-14.0 1:21.0-42.0 2:49.0-59.5 3:65.0-83.5
//   S rtl-first rtl attributedLTR: size 86x28 order [0, 1, 3, 2] x 0:3.0-14.0 1:21.0-42.0 2:74.0-84.5 3:49.0-67.0
//   S rtl-first rtl strategyLayout: size 86x28 order [3, 2, 1, 0] x 0:73.0-84.0 1:45.0-66.0 2:28.0-38.5 3:3.0-21.5
//   S rtl-first rtl strategyContent: size 86x28 order [3, 2, 1, 0] x 0:73.0-84.0 1:45.0-66.0 2:28.0-38.5 3:3.0-21.5
//   S arabic ltr plain: size 103x28 order [0, 2, 1, 3] x 0:3.0-23.0 1:58.5-80.0 2:30.0-52.0 3:85.5-100.5
//   S arabic ltr isolates: size 103x28 order [0, 1, 2, 3] x 0:3.0-23.0 1:29.5-51.0 2:58.0-80.0 3:85.5-100.5
//   S arabic ltr attributedLTR: size 103x28 order [0, 2, 1, 3] x 0:3.0-23.0 1:58.5-80.0 2:30.0-52.0 3:85.5-100.5
//   S arabic ltr strategyLayout: size 103x28 order [0, 2, 1, 3] x 0:3.0-23.0 1:58.5-80.0 2:30.0-52.0 3:85.5-100.5
//   S arabic ltr strategyContent: size 103x28 order [0, 2, 1, 3] x 0:3.0-23.0 1:58.5-80.0 2:30.0-52.0 3:85.5-100.5
//   S arabic rtl plain: size 103x28 order [0, 2, 1, 3] x 0:3.0-23.5 1:58.5-80.0 2:30.0-52.0 3:86.0-101.0
//   S arabic rtl isolates: size 103x28 order [0, 1, 2, 3] x 0:3.0-23.5 1:29.5-51.0 2:58.5-80.5 3:86.0-101.0
//   S arabic rtl attributedLTR: size 103x28 order [0, 2, 1, 3] x 0:3.0-23.5 1:58.5-80.0 2:30.0-52.0 3:86.0-101.0
//   S arabic rtl strategyLayout: size 103x28 order [3, 2, 1, 0] x 0:80.5-101.0 1:52.0-73.5 2:23.5-45.5 3:2.5-18.0
//   S arabic rtl strategyContent: size 103x28 order [0, 2, 1, 3] x 0:3.0-23.5 1:58.5-80.0 2:30.0-52.0 3:86.0-101.0
//   S in-word ltr plain: size 131x28 order [0, 1, 2, 3] x 0:3.0-11.5 1:18.0-48.0 2:54.0-112.5 3:119.0-128.5
//   S in-word ltr isolates: size 131x28 order [0, 1, 2, 3] x 0:3.0-11.5 1:18.0-48.0 2:54.0-112.5 3:119.0-128.5
//   S in-word ltr attributedLTR: size 131x28 order [0, 1, 2, 3] x 0:3.0-11.5 1:18.0-48.0 2:54.0-112.5 3:119.0-128.5
//   S in-word ltr strategyLayout: size 131x28 order [0, 1, 2, 3] x 0:3.0-11.5 1:18.0-48.0 2:54.0-112.5 3:119.0-128.5
//   S in-word ltr strategyContent: size 131x28 order [0, 1, 2, 3] x 0:3.0-11.5 1:18.0-48.0 2:54.0-112.5 3:119.0-128.5
//   S in-word rtl plain: size 131x28 order [0, 1, 2, 3] x 0:3.0-11.5 1:18.0-48.5 2:54.0-112.5 3:119.0-128.5
//   S in-word rtl isolates: size 131x28 order [0, 1, 2, 3] x 0:3.0-11.5 1:18.0-48.5 2:54.0-112.5 3:119.0-128.5
//   S in-word rtl attributedLTR: size 131x28 order [0, 1, 2, 3] x 0:3.0-11.5 1:18.0-48.5 2:54.0-112.5 3:119.0-128.5
//   S in-word rtl strategyLayout: size 132x28 order [3, 2, 1, 0] x 0:120.5-129.0 1:84.0-114.0 2:19.0-78.0 3:3.5-13.0
//   S in-word rtl strategyContent: size 131x28 order [0, 1, 2, 3] x 0:3.0-11.5 1:18.0-48.5 2:54.0-112.5 3:119.0-128.5
//   C command plain: order [0, 1, 2, 4, 3] width 103.958 x 0:0.000-23.610 1:28.426-40.797 2:45.612-62.687 3:92.493-103.958 4:67.502-87.677
//   C command isolates: order [0, 1, 2, 3, 4] width 103.958 x 0:0.000-23.610 1:28.426-40.797 2:45.612-62.687 3:67.502-78.968 4:83.784-103.958 controls ["U+2066 glyph 65535 advance 0.0"]
//   C command baseLTR: order [0, 1, 2, 4, 3] width 103.958 x 0:0.000-23.610 1:28.426-40.797 2:45.612-62.687 3:92.493-103.958 4:67.502-87.677
//   C command embedding: order [0, 1, 2, 3, 4] width 103.958 x 0:0.000-23.610 1:28.426-40.797 2:45.612-62.687 3:67.502-78.968 4:83.784-103.958
//   C command override: order [0, 1, 2, 3, 4] width 103.958 x 0:0.000-23.610 1:28.426-40.797 2:45.612-62.687 3:67.502-78.968 4:83.784-103.958
//   C command embeddingBaseLTR: order [0, 1, 2, 3, 4] width 103.958 x 0:0.000-23.610 1:28.426-40.797 2:45.612-62.687 3:67.502-78.968 4:83.784-103.958
//   C rtl-first plain: order [3, 2, 1, 0] width 82.068 x 0:69.698-82.068 1:41.272-64.882 2:24.990-36.456 3:0.000-20.175
//   C rtl-first isolates: order [0, 1, 2, 3] width 82.068 x 0:0.000-12.371 1:17.187-40.797 2:45.612-57.078 3:61.894-82.068 controls ["U+2066 glyph 65535 advance 0.0"]
//   C rtl-first baseLTR: order [0, 1, 3, 2] width 82.068 x 0:0.000-12.371 1:17.187-40.797 2:70.603-82.068 3:45.612-65.787
//   C rtl-first embedding: order [0, 1, 2, 3] width 82.068 x 0:0.000-12.371 1:17.187-40.797 2:45.612-57.078 3:61.894-82.068
//   C rtl-first override: order [0, 1, 2, 3] width 82.068 x 0:0.000-12.371 1:17.187-40.797 2:45.612-57.078 3:61.894-82.068
//   C rtl-first embeddingBaseLTR: order [0, 1, 2, 3] width 82.068 x 0:0.000-12.371 1:17.187-40.797 2:45.612-57.078 3:61.894-82.068
//   C arabic plain: order [0, 2, 1, 3] width 99.267 x 0:0.000-21.935 1:55.727-79.153 2:26.750-50.911 3:83.969-99.267
//   C arabic isolates: order [0, 1, 2, 3] width 99.267 x 0:0.000-21.935 1:26.750-50.176 2:54.992-79.153 3:83.969-99.267 controls ["U+2066 glyph 65535 advance 0.0"]
//   C arabic baseLTR: order [0, 2, 1, 3] width 99.267 x 0:0.000-21.935 1:55.727-79.153 2:26.750-50.911 3:83.969-99.267
//   C arabic embedding: order [0, 1, 2, 3] width 99.267 x 0:0.000-21.935 1:26.750-50.176 2:54.992-79.153 3:83.969-99.267
//   C arabic override: order [0, 1, 2, 3] width 94.887 x 0:0.000-21.935 1:26.750-45.796 2:50.612-74.773 3:79.588-94.887
//   C arabic embeddingBaseLTR: order [0, 1, 2, 3] width 99.267 x 0:0.000-21.935 1:26.750-50.176 2:54.992-79.153 3:83.969-99.267
//   C in-word plain: order [0, 1, 2, 3] width 127.261 x 0:0.000-10.351 1:15.166-46.822 2:51.638-110.896 3:115.711-127.261
//   C in-word isolates: order [0, 1, 2, 3] width 127.261 x 0:0.000-10.351 1:15.166-46.822 2:51.638-110.896 3:115.711-127.261 controls ["U+2066 glyph 65535 advance 0.0"]
//   C in-word baseLTR: order [0, 1, 2, 3] width 127.261 x 0:0.000-10.351 1:15.166-46.822 2:51.638-110.896 3:115.711-127.261
//   C in-word embedding: order [0, 1, 2, 3] width 127.261 x 0:0.000-10.351 1:15.166-46.822 2:51.638-110.896 3:115.711-127.261
//   C in-word override: order [0, 1, 2, 3] width 127.261 x 0:0.000-10.351 1:15.166-46.822 2:51.638-110.896 3:115.711-127.261
//   C in-word embeddingBaseLTR: order [0, 1, 2, 3] width 127.261 x 0:0.000-10.351 1:15.166-46.822 2:51.638-110.896 3:115.711-127.261
//   C stray-pdi plain: order [0, 1, 2] width 76.138 x 0:0.000-23.610 1:28.426-76.138 2:38.776-58.951
//   C stray-pdi isolates: order [2, 1, 0] width 76.138 x 0:52.527-76.138 1:24.990-47.712 2:0.000-20.175 controls ["U+2066 glyph 65535 advance 0.0"]
//   C stray-pdi embedding: order [0, 1, 2] width 76.138 x 0:0.000-23.610 1:28.426-51.147 2:55.963-76.138
//   C rlo plain: order [0, 2, 1] width 85.782 x 0:0.000-23.610 1:53.416-85.782 2:28.426-48.601
//   C rlo isolates: order [0, 1, 2] width 85.782 x 0:0.000-23.610 1:28.426-60.791 2:65.607-85.782 controls ["U+2066 glyph 65535 advance 0.0"]
//   C rlo embedding: order [0, 1, 2] width 85.782 x 0:0.000-23.610 1:28.426-60.791 2:65.607-85.782
//   C rli plain: order [0, 1, 2] width 85.782 x 0:0.000-23.610 1:28.426-60.791 2:65.607-85.782
//   C rli isolates: order [0, 1, 2] width 85.782 x 0:0.000-23.610 1:28.426-60.791 2:65.607-85.782 controls ["U+2066 glyph 65535 advance 0.0"]
//   C rli embedding: order [0, 1, 2] width 85.782 x 0:0.000-23.610 1:28.426-60.791 2:65.607-85.782
//   C wrap isolates: widths 8...600 differing from plain: 49 [8, 9, 10, 11, 12, 13, 14, 15]
//   C wrap baseLTR: widths 8...600 differing from plain: 0 []
//   C wrap embedding: widths 8...600 differing from plain: 0 []
//   C wrap override: widths 8...600 differing from plain: 317 [20, 21, 22, 23, 32, 33, 34, 35]
//   C wrap embeddingBaseLTR: widths 8...600 differing from plain: 0 []
//   E pdf plain: order [0, 2, 1] width 65.787 x 0:0.000-23.610 1:53.416-65.787 2:28.426-48.601
//   E pdf embedding: order [0, 1, 2] width 65.787 x 0:0.000-23.610 1:28.426-40.797 2:45.612-65.787
//   E pdf embeddingBaseLTR: order [0, 1, 2] width 65.787 x 0:0.000-23.610 1:28.426-40.797 2:45.612-65.787
//   E pdf-mid plain: order [2, 1, 0] width 59.442 x 0:47.976-59.442 1:24.990-43.160 2:0.000-20.175
//   E pdf-mid embedding: order [2, 1, 0] width 59.442 x 0:32.810-44.276 1:24.990-59.442 2:0.000-20.175
//   E pdf-mid embeddingBaseLTR: order [0, 1, 2] width 59.442 x 0:0.000-11.466 1:16.281-34.451 2:39.267-59.442
//   E rlo-open plain: order [0, 1, 3, 2] width 91.682 x 0:0.000-23.610 1:28.426-38.776 2:63.767-86.866 3:38.776-58.951
//   E rlo-open embedding: order [0, 1, 2, 3] width 91.682 x 0:0.000-23.610 1:28.426-38.776 2:43.592-66.692 3:71.507-91.682
//   E rlo-open embeddingBaseLTR: order [0, 1, 2, 3] width 91.682 x 0:0.000-23.610 1:28.426-38.776 2:43.592-66.692 3:71.507-91.682
//   E rle-open plain: order [0, 3, 2, 1] width 82.068 x 0:0.000-23.610 1:69.698-82.068 2:53.416-64.882 3:28.426-48.601
//   E rle-open embedding: order [0, 1, 2, 3] width 82.068 x 0:0.000-23.610 1:28.426-40.797 2:45.612-57.078 3:61.894-82.068
//   E rle-open embeddingBaseLTR: order [0, 1, 2, 3] width 82.068 x 0:0.000-23.610 1:28.426-40.797 2:45.612-57.078 3:61.894-82.068
//   E rlm plain: order [0, 2, 1] width 77.577 x 0:0.000-23.610 1:57.403-77.577 2:28.426-52.587
//   E rlm embedding: order [0, 1, 2] width 77.577 x 0:0.000-23.610 1:28.426-48.601 2:53.416-77.577
//   E rlm embeddingBaseLTR: order [0, 1, 2] width 77.577 x 0:0.000-23.610 1:28.426-48.601 2:53.416-77.577
//   E fsi-open plain: order [0, 3, 2, 1] width 82.068 x 0:0.000-23.610 1:69.698-82.068 2:53.416-64.882 3:28.426-48.601
//   E fsi-open embedding: order [0, 2, 3, 1] width 82.068 x 0:0.000-23.610 1:69.698-82.068 2:28.426-39.892 3:44.707-64.882
//   E fsi-open embeddingBaseLTR: order [0, 2, 3, 1] width 82.068 x 0:0.000-23.610 1:69.698-82.068 2:28.426-39.892 3:44.707-64.882
//   E two-pdi plain: order [2, 1, 0] width 53.642 x 0:42.177-53.642 1:24.990-37.361 2:0.000-20.175
//   E two-pdi embedding: order [0, 1, 2] width 53.642 x 0:0.000-11.466 1:16.281-28.652 2:33.468-53.642
//   E two-pdi embeddingBaseLTR: order [0, 1, 2] width 53.642 x 0:0.000-11.466 1:16.281-28.652 2:33.468-53.642
//   K command plain: carets 0.000-23.610 28.426-28.426 45.612-62.687 67.502-92.493 87.677-87.677
//   K command embedding: carets 0.000-23.610 28.426-28.426 45.612-62.687 67.502-67.502 83.784-103.958
//   K rtl-first plain: carets 82.068-69.698 41.272-41.272 36.456-24.990 0.000-0.000
//   K rtl-first embedding: carets 12.371-12.371 17.187-40.797 57.078-57.078 61.894-61.894
//   K arabic plain: carets 0.000-21.935 26.750-55.727 50.911-50.911 83.969-99.267
//   K arabic embedding: carets 0.000-21.935 26.750-26.750 54.992-79.153 83.969-99.267
//   K in-word plain: carets 0.000-10.351 15.166-15.166 51.638-93.000 115.711-127.261
//   K in-word embedding: carets 0.000-10.351 15.166-15.166 51.638-93.000 115.711-127.261
//   B line 0..<7: units left to right [0, 1, 2, 3, 4, 5, 6]
//   B line 7..<16: units left to right [7, 8, 9, 10, 11, 12, 13, 14, 15]
//   W Times New Roman: plain 233.7402 embedding 236.6699
//   W Helvetica Neue: plain 246.6402 embedding 246.6402
//   W Menlo: plain 349.1113 embedding 349.1113
//   P 200c command: order [0, 1, 2, 3, 4] width 103.958 x 0:0.000-23.610 1:28.426-40.797 2:45.612-62.687 3:67.502-78.968 4:83.784-103.958
//   P 200c rtl-first: order [0, 1, 2, 3] width 82.068 x 0:0.000-12.371 1:17.187-40.797 2:45.612-57.078 3:61.894-82.068
//   P 200c arabic: order [0, 1, 2, 3] width 99.267 x 0:0.000-21.935 1:26.750-50.176 2:54.992-79.153 3:83.969-99.267
//   P 200c in-word: order [0, 1, 2, 3] width 127.261 x 0:0.000-10.351 1:15.166-46.822 2:51.638-110.896 3:115.711-127.261
//   P 200c pdf-mid: order [0, 1, 2] width 59.442 x 0:0.000-11.466 1:16.281-34.451 2:39.267-59.442
//   P 200c rlo-open: order [0, 1, 2, 3] width 91.682 x 0:0.000-23.610 1:28.426-38.776 2:43.592-66.692 3:71.507-91.682
//   P 200c rlo: order [0, 1, 2] width 85.782 x 0:0.000-23.610 1:28.426-60.791 2:65.607-85.782
//   P 200c fsi-open: order [0, 1, 2, 3] width 82.068 x 0:0.000-23.610 1:28.426-40.797 2:45.612-57.078 3:61.894-82.068
//   P 200c two-pdi: order [0, 1, 2] width 53.642 x 0:0.000-11.466 1:16.281-28.652 2:33.468-53.642
//   P 200c rlm: order [0, 1, 2] width 77.577 x 0:0.000-23.610 1:28.426-48.601 2:53.416-77.577
//   P 200c alm: order [0, 1, 2] width 77.577 x 0:0.000-23.610 1:28.426-48.601 2:53.416-77.577
//   P 200c neutrals: order [0, 1, 2, 3, 4, 5, 6] width 147.145 x 0:0.000-12.371 1:17.187-37.996 2:42.812-54.278 3:59.093-63.617 4:68.433-88.607 5:93.423-118.744 6:123.560-147.145
//   P 200c arabic-digits: order [0, 1, 2, 3] width 81.790 x 0:0.000-14.123 1:18.939-34.838 2:39.653-63.814 3:68.630-81.790
//   P 206a command: order [0, 1, 2, 3, 4] width 103.958 x 0:0.000-23.610 1:28.426-40.797 2:45.612-62.687 3:67.502-78.968 4:83.784-103.958
//   P 206a rtl-first: order [0, 1, 2, 3] width 82.068 x 0:0.000-12.371 1:17.187-40.797 2:45.612-57.078 3:61.894-82.068
//   P 206a arabic: order [0, 1, 2, 3] width 99.267 x 0:0.000-21.935 1:26.750-50.176 2:54.992-79.153 3:83.969-99.267
//   P 206a in-word: order [0, 1, 2, 3] width 127.261 x 0:0.000-10.351 1:15.166-46.822 2:51.638-110.896 3:115.711-127.261
//   P 206a pdf-mid: order [0, 1, 2] width 59.442 x 0:0.000-11.466 1:16.281-34.451 2:39.267-59.442
//   P 206a rlo-open: order [0, 1, 2, 3] width 91.682 x 0:0.000-23.610 1:28.426-38.776 2:43.592-66.692 3:71.507-91.682
//   P 206a rlo: order [0, 1, 2] width 85.782 x 0:0.000-23.610 1:28.426-60.791 2:65.607-85.782
//   P 206a fsi-open: order [0, 1, 2, 3] width 82.068 x 0:0.000-23.610 1:28.426-40.797 2:45.612-57.078 3:61.894-82.068
//   P 206a two-pdi: order [0, 1, 2] width 53.642 x 0:0.000-11.466 1:16.281-28.652 2:33.468-53.642
//   P 206a rlm: order [0, 1, 2] width 77.577 x 0:0.000-23.610 1:28.426-48.601 2:53.416-77.577
//   P 206a alm: order [0, 1, 2] width 77.577 x 0:0.000-23.610 1:28.426-48.601 2:53.416-77.577
//   P 206a neutrals: order [0, 1, 2, 3, 4, 5, 6] width 147.145 x 0:0.000-12.371 1:17.187-37.996 2:42.812-54.278 3:59.093-63.617 4:68.433-88.607 5:93.423-118.744 6:123.560-147.145
//   P 206a arabic-digits: order [0, 1, 2, 3] width 81.790 x 0:0.000-14.123 1:18.939-34.838 2:39.653-63.814 3:68.630-81.790
//   R no controls, system: 206a against plain-with-PDF, differing widths 0, line 2013.4746 against 2013.4746
//   Q no controls, system, 206a: differing widths 0 of 561, line 2013.4746 against 2013.4746
//   Q no controls, system, 200c: differing widths 0 of 561, line 2013.4746 against 2013.4746
//   Q no controls, system, embed only: differing widths 0 of 561, line 2013.4746 against 2013.4746
//   Q no controls, system, replace only 206a: differing widths 0 of 561, line 2013.4746 against 2013.4746
//   Q no controls, system, replace only 200c: differing widths 0 of 561, line 2013.4746 against 2013.4746
//   R no controls, Times New Roman: 206a against plain-with-PDF, differing widths 0, line 1861.6211 against 1861.6211
//   Q no controls, Times New Roman, 206a: differing widths 0 of 561, line 1861.6211 against 1861.6211
//   Q no controls, Times New Roman, 200c: differing widths 0 of 561, line 1861.6211 against 1861.6211
//   Q no controls, Times New Roman, embed only: differing widths 0 of 561, line 1861.6211 against 1861.6211
//   Q no controls, Times New Roman, replace only 206a: differing widths 0 of 561, line 1861.6211 against 1861.6211
//   Q no controls, Times New Roman, replace only 200c: differing widths 0 of 561, line 1861.6211 against 1861.6211
//   R no controls, Menlo: 206a against plain-with-PDF, differing widths 0, line 2949.1113 against 2949.1113
//   Q no controls, Menlo, 206a: differing widths 0 of 561, line 2949.1113 against 2949.1113
//   Q no controls, Menlo, 200c: differing widths 0 of 561, line 2949.1113 against 2949.1113
//   Q no controls, Menlo, embed only: differing widths 0 of 561, line 2949.1113 against 2949.1113
//   Q no controls, Menlo, replace only 206a: differing widths 0 of 561, line 2949.1113 against 2949.1113
//   Q no controls, Menlo, replace only 200c: differing widths 0 of 561, line 2949.1113 against 2949.1113
//   R with controls, system: 206a against plain-with-PDF, differing widths 0, line 2173.7709 against 2173.7709
//   Q with controls, system, 206a: differing widths 13 of 561, line 2173.7709 against 2174.5166
//   Q with controls, system, 200c: differing widths 13 of 561, line 2173.7709 against 2174.5166
//   Q with controls, system, embed only: differing widths 0 of 561, line 2174.5166 against 2174.5166
//   Q with controls, system, replace only 206a: differing widths 13 of 561, line 2173.7709 against 2174.5166
//   Q with controls, system, replace only 200c: differing widths 13 of 561, line 2173.7709 against 2174.5166
//   R with controls, Times New Roman: 206a against plain-with-PDF, differing widths 0, line 2004.8828 against 2004.8828
//   Q with controls, Times New Roman, 206a: differing widths 0 of 561, line 2004.8828 against 2004.8828
//   Q with controls, Times New Roman, 200c: differing widths 0 of 561, line 2004.8828 against 2004.8828
//   Q with controls, Times New Roman, embed only: differing widths 0 of 561, line 2004.8828 against 2004.8828
//   Q with controls, Times New Roman, replace only 206a: differing widths 0 of 561, line 2004.8828 against 2004.8828
//   Q with controls, Times New Roman, replace only 200c: differing widths 0 of 561, line 2004.8828 against 2004.8828
//   R with controls, Menlo: 206a against plain-with-PDF, differing widths 0, line 3165.8496 against 3165.8496
//   Q with controls, Menlo, 206a: differing widths 0 of 561, line 3165.8496 against 3165.8496
//   Q with controls, Menlo, 200c: differing widths 0 of 561, line 3165.8496 against 3165.8496
//   Q with controls, Menlo, embed only: differing widths 0 of 561, line 3165.8496 against 3165.8496
//   Q with controls, Menlo, replace only 206a: differing widths 0 of 561, line 3165.8496 against 3165.8496
//   Q with controls, Menlo, replace only 200c: differing widths 0 of 561, line 3165.8496 against 3165.8496
//   Z 61 62: width 21.9003 graphemes 2
//   Z 61 202e 62: width 21.9003 graphemes 3
//   Z 61 200c 62: width 21.9003 graphemes 2
//   Z 61 206a 62: width 21.9003 graphemes 3
//   Z 645 644: width 23.4259 graphemes 2
//   Z 645 202e 644: width 23.4259 graphemes 3
//   Z 645 200c 644: width 22.8622 graphemes 2
//   Z 645 206a 644: width 23.4259 graphemes 3

import SwiftUI
import CoreText

let LRI = "\u{2066}", PDI = "\u{2069}"

struct Sample {
    let name: String
    let words: [String]
    var plain: String { words.joined(separator: " ") }
    var isolated: String { words.map { LRI + $0 + PDI }.joined(separator: " ") }
}

let samples = [
    Sample(name: "command", words: ["rm", "א", "/b", "ב", "12"]),
    Sample(name: "rtl-first", words: ["א", "rm", "ב", "12"]),
    Sample(name: "arabic", words: ["cp", "مل", "34", "/x"]),
    Sample(name: "in-word", words: ["a", "אבג", "x=א/12", "b"]),
]

let palette: [(Double, Double, Double)] = [(1, 0, 0), (0, 0.7, 0), (0, 0, 1), (1, 0, 1), (0, 0.7, 0.7), (0.7, 0.6, 0)]

// MARK: SwiftUI

enum Variant: String, CaseIterable {
    case plain, isolates, attributedLTR, strategyLayout, strategyContent
}

func attributed(_ sample: Sample, isolates: Bool) -> AttributedString {
    var result = AttributedString()
    for (i, word) in sample.words.enumerated() {
        if i > 0 { result += AttributedString(" ") }
        var piece = AttributedString(isolates ? LRI + word + PDI : word)
        let c = palette[i]
        piece.foregroundColor = Color(.sRGB, red: c.0, green: c.1, blue: c.2)
        result += piece
    }
    return result
}

@MainActor
func render(_ view: some View) -> CGImage {
    let renderer = ImageRenderer(content: view)
    renderer.scale = 2
    return renderer.cgImage!
}

/// The drawn ink's x range per palette colour, in points.
func inkRanges(_ image: CGImage, count: Int) -> [(Int, ClosedRange<Double>?)] {
    let w = image.width, h = image.height
    var bytes = [UInt8](repeating: 255, count: w * h * 4)
    let context = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    var mins = [Int](repeating: .max, count: count), maxs = [Int](repeating: -1, count: count)
    for y in 0..<h {
        for x in 0..<w {
            let p = (y * w + x) * 4
            let r = Double(bytes[p]) / 255, g = Double(bytes[p + 1]) / 255, b = Double(bytes[p + 2]) / 255
            if max(r, g, b) - min(r, g, b) < 0.45 { continue }
            var best = 0, distance = Double.infinity
            for i in 0..<count {
                let c = palette[i]
                let d = (r - c.0) * (r - c.0) + (g - c.1) * (g - c.1) + (b - c.2) * (b - c.2)
                if d < distance { distance = d; best = i }
            }
            if distance < 0.12 { mins[best] = min(mins[best], x); maxs[best] = max(maxs[best], x) }
        }
    }
    return (0..<count).map { ($0, maxs[$0] < 0 ? nil : Double(mins[$0]) / 2 ... Double(maxs[$0] + 1) / 2) }
}

func report(_ ranges: [(Int, ClosedRange<Double>?)]) -> String {
    let order = ranges.compactMap { i, r in r.map { (i, $0.lowerBound) } }.sorted { $0.1 < $1.1 }.map(\.0)
    let spans = ranges.map { i, r in r.map { "\(i):\($0.lowerBound)-\($0.upperBound)" } ?? "\(i):none" }
    return "order \(order) x \(spans.joined(separator: " "))"
}

@available(macOS 26, *)
@MainActor
func swiftUI() {
    for sample in samples {
        for direction in [LayoutDirection.leftToRight, .rightToLeft] {
            for variant in Variant.allCases {
                var string = attributed(sample, isolates: variant == .isolates)
                if variant == .attributedLTR { string.writingDirection = .leftToRight }
                let text = Text(string).font(.system(size: 20)).fixedSize()
                let view: AnyView = switch variant {
                case .strategyLayout: AnyView(text.writingDirection(strategy: .layoutBased))
                case .strategyContent: AnyView(text.writingDirection(strategy: .contentBased))
                default: AnyView(text)
                }
                let image = render(view.environment(\.layoutDirection, direction).padding(2).background(.white))
                let d = direction == .leftToRight ? "ltr" : "rtl"
                print("S \(sample.name) \(d) \(variant.rawValue): size \(image.width / 2)x\(image.height / 2) "
                      + report(inkRanges(image, count: sample.words.count)))
            }
        }
    }
}

// MARK: CoreText

let font = CTFontCreateUIFontForLanguage(.system, 20, nil)!
let fontKey = NSAttributedString.Key(kCTFontAttributeName as String)

enum Mechanism: String, CaseIterable { case plain, isolates, baseLTR, embedding, override, embeddingBaseLTR }

/// The string CoreText gets, and each word's UTF-16 range in it.
func shaped(_ words: [String], _ mechanism: Mechanism) -> (NSAttributedString, [NSRange]) {
    let result = NSMutableAttributedString()
    var ranges: [NSRange] = []
    for (i, word) in words.enumerated() {
        if i > 0 { result.append(NSAttributedString(string: " ", attributes: [fontKey: font])) }
        let piece = mechanism == .isolates ? LRI + word + PDI : word
        let start = result.length + (mechanism == .isolates ? 1 : 0)
        ranges.append(NSRange(location: start, length: (word as NSString).length))
        var attributes: [NSAttributedString.Key: Any] = [fontKey: font]
        let ltr = CTWritingDirection.leftToRight.rawValue
        if mechanism == .embedding || mechanism == .embeddingBaseLTR {
            attributes[.writingDirection] = [Int(ltr) | kCTWritingDirectionEmbedding]
        }
        if mechanism == .override {
            attributes[.writingDirection] = [Int(ltr) | kCTWritingDirectionOverride]
        }
        result.append(NSAttributedString(string: piece, attributes: attributes))
    }
    if mechanism == .baseLTR || mechanism == .embeddingBaseLTR {
        var direction = CTWritingDirection.leftToRight
        let style = withUnsafeMutablePointer(to: &direction) { pointer in
            var setting = CTParagraphStyleSetting(spec: .baseWritingDirection,
                                                  valueSize: MemoryLayout<CTWritingDirection>.size, value: pointer)
            return CTParagraphStyleCreate(&setting, 1)
        }
        result.addAttribute(NSAttributedString.Key(kCTParagraphStyleAttributeName as String), value: style,
                            range: NSRange(location: 0, length: result.length))
    }
    return (result, ranges)
}

/// Each word's glyph x range, and the advance of glyphs belonging to no word.
func glyphRanges(_ string: NSAttributedString, _ ranges: [NSRange]) -> String {
    let line = CTLineCreateWithAttributedString(string)
    var spans = [(Double, Double)?](repeating: nil, count: ranges.count)
    var controls: [String] = []
    for run in CTLineGetGlyphRuns(line) as! [CTRun] {
        let n = CTRunGetGlyphCount(run)
        var positions = [CGPoint](repeating: .zero, count: n)
        var advances = [CGSize](repeating: .zero, count: n)
        var indices = [CFIndex](repeating: 0, count: n)
        var glyphs = [CGGlyph](repeating: 0, count: n)
        CTRunGetPositions(run, CFRange(), &positions)
        CTRunGetAdvances(run, CFRange(), &advances)
        CTRunGetStringIndices(run, CFRange(), &indices)
        CTRunGetGlyphs(run, CFRange(), &glyphs)
        for g in 0..<n {
            let x = Double(positions[g].x), end = x + Double(advances[g].width)
            let code = (string.string as NSString).character(at: indices[g])
            if code >= 0x2066 && code <= 0x2069 {
                controls.append("U+\(String(code, radix: 16)) glyph \(glyphs[g]) advance \(Double(advances[g].width))")
            }
            guard let w = ranges.firstIndex(where: { NSLocationInRange(indices[g], $0) }) else { continue }
            let s = spans[w] ?? (x, end)
            spans[w] = (min(s.0, x), max(s.1, end))
        }
    }
    let order = spans.indices.compactMap { i in spans[i].map { (i, $0.0) } }.sorted { $0.1 < $1.1 }.map(\.0)
    let text = spans.enumerated().map { i, s in
        s.map { String(format: "%d:%.3f-%.3f", i, $0.0, $0.1) } ?? "\(i):none"
    }
    return "order \(order) width \(String(format: "%.3f", CTLineGetTypographicBounds(line, nil, nil, nil))) "
        + "x \(text.joined(separator: " "))" + (controls.isEmpty ? "" : " controls \(controls)")
}

/// The wrapped lines at `width`, as ranges in the original string's units.
func lines(_ string: NSAttributedString, width: Double, _ mechanism: Mechanism) -> [String] {
    let setter = CTTypesetterCreateWithAttributedString(string)
    var start = 0, result: [String] = []
    let units = Array(string.string.utf16)
    func original(_ i: Int) -> Int { i - units[..<i].filter { $0 >= 0x2066 && $0 <= 0x2069 }.count }
    while start < string.length {
        let count = CTTypesetterSuggestLineBreak(setter, start, width)
        result.append("\(original(start))..<\(original(start + count))")
        start += count
    }
    return result
}

/// The caret x at each word's start and end (what a selection highlight spans).
func carets(_ string: NSAttributedString, _ ranges: [NSRange]) -> String {
    let line = CTLineCreateWithAttributedString(string)
    return ranges.map { r in
        String(format: "%.3f-%.3f", CTLineGetOffsetForStringIndex(line, r.location, nil),
               CTLineGetOffsetForStringIndex(line, NSMaxRange(r), nil))
    }.joined(separator: " ")
}

func coreTextEdges() {
    // Controls inside a word, and words over hard breaks.
    let cases: [(String, [String])] = [
        ("pdf", ["rm", "\u{202C}א", "12"]), ("pdf-mid", ["ב", "a\u{202C}ג", "12"]),
        ("rlo-open", ["rm", "a\u{202E}", "bb", "12"]), ("rle-open", ["rm", "\u{202B}א", "ב", "12"]),
        ("rlm", ["rm", "\u{200F}12", "34"]), ("fsi-open", ["rm", "\u{2068}א", "ב", "12"]),
        ("two-pdi", ["ב", "\u{2069}\u{2069}א", "12"]),
    ]
    for (name, words) in cases {
        for mechanism in [Mechanism.plain, .embedding, .embeddingBaseLTR] {
            let (string, ranges) = shaped(words, mechanism)
            print("E \(name) \(mechanism.rawValue): \(glyphRanges(string, ranges))")
        }
    }
    for sample in samples {
        for mechanism in [Mechanism.plain, .embedding] {
            let (string, ranges) = shaped(sample.words, mechanism)
            print("K \(sample.name) \(mechanism.rawValue): carets \(carets(string, ranges))")
        }
    }
    // A hard break: each line of a two-paragraph string.
    let (string, _) = shaped(["a", "א", "12\nב", "rm", "ג", "34"], .embedding)
    let setter = CTTypesetterCreateWithAttributedString(string)
    var start = 0
    while start < string.length {
        let count = CTTypesetterSuggestLineBreak(setter, start, 1000)
        let line = CTTypesetterCreateLine(setter, CFRange(location: start, length: count))
        var order: [(CGFloat, Int)] = []
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let n = CTRunGetGlyphCount(run)
            var positions = [CGPoint](repeating: .zero, count: n)
            var indices = [CFIndex](repeating: 0, count: n)
            CTRunGetPositions(run, CFRange(), &positions)
            CTRunGetStringIndices(run, CFRange(), &indices)
            for g in 0..<n { order.append((positions[g].x, indices[g])) }
        }
        print("B line \(start)..<\(start + count): units left to right \(order.sorted { $0.0 < $1.0 }.map(\.1))")
        start += count
    }
    // Line widths with a serif face, whose space kerns: embedding against plain.
    for name in ["Times New Roman", "Helvetica Neue", "Menlo"] {
        let face = CTFontCreateWithName(name as CFString, 20, nil)
        let text = "AV To. Wa א Yo, ב r. 12 fi AT"
        let words = text.split(separator: " ").map(String.init)
        func width(_ embed: Bool) -> Double {
            let result = NSMutableAttributedString(string: text, attributes: [fontKey: face])
            var location = 0
            for word in words {
                let length = (word as NSString).length
                if embed {
                    result.addAttribute(.writingDirection, value: [kCTWritingDirectionEmbedding],
                                        range: NSRange(location: location, length: length))
                }
                location += length + 1
            }
            return CTLineGetTypographicBounds(CTLineCreateWithAttributedString(result), nil, nil, nil)
        }
        print(String(format: "W %@: plain %.4f embedding %.4f", name, width(false), width(true)))
    }
}

/// The mechanism MetalUI's CoreText path takes: the paragraph left to right, each word holding a
/// right-to-left character embedded left to right, and each bidi formatting character in the shaped copy
/// replaced by `substitute` (the same UTF-16 length). `replaces` and `embeds` switch one half off, to tell
/// which half moves a width.
func proposed(_ text: String, font: CTFont, substitute: UInt16 = 0x206A, replaces: Bool = true,
              embeds: Bool = true) -> NSAttributedString {
    var units = Array(text.utf16)
    for i in units.indices where replaces && isFormatting(units[i]) { units[i] = substitute }
    let shapedText = String(utf16CodeUnits: units, count: units.count)
    var direction = CTWritingDirection.leftToRight
    let style = withUnsafeMutablePointer(to: &direction) { pointer in
        var setting = CTParagraphStyleSetting(spec: .baseWritingDirection,
                                              valueSize: MemoryLayout<CTWritingDirection>.size, value: pointer)
        return CTParagraphStyleCreate(&setting, 1)
    }
    let result = NSMutableAttributedString(string: shapedText, attributes: [
        fontKey: font, NSAttributedString.Key(kCTParagraphStyleAttributeName as String): style])
    var start = 0
    for i in 0...units.count {
        guard i == units.count || [0x20, 0x09, 0x0A, 0x0D].contains(units[i]) else { continue }
        if embeds, units[start..<i].contains(where: { (0x0590...0x08FF).contains($0) || (0xFB1D...0xFDFF).contains($0)
                                                      || (0xFE70...0xFEFC).contains($0) }) {
            result.addAttribute(.writingDirection, value: [kCTWritingDirectionEmbedding],
                                range: NSRange(location: start, length: i - start))
        }
        start = i + 1
    }
    return result
}

func isFormatting(_ unit: UInt16) -> Bool {
    unit == 0x061C || unit == 0x200E || unit == 0x200F || (0x202A...0x202E).contains(unit)
        || (0x2066...0x2069).contains(unit)
}

func ranges(of words: [String]) -> [NSRange] {
    var location = 0
    return words.map { word in
        defer { location += (word as NSString).length + 1 }
        return NSRange(location: location, length: (word as NSString).length)
    }
}

func coreTextProposed() {
    let adversarial: [(String, [String])] = samples.map { ($0.name, $0.words) } + [
        ("pdf-mid", ["ב", "a\u{202C}ג", "12"]), ("rlo-open", ["rm", "a\u{202E}", "bb", "12"]),
        ("rlo", ["rm", "\u{202E}abc", "12"]), ("fsi-open", ["rm", "\u{2068}א", "ב", "12"]),
        ("two-pdi", ["ב", "\u{2069}\u{2069}א", "12"]), ("rlm", ["rm", "\u{200F}12", "34"]),
        ("alm", ["rm", "\u{061C}12", "34"]), ("neutrals", ["א", "->", "ב", "|", "12", "\"ג\"", "(x)"]),
        ("arabic-digits", ["ls", "١٢", "34", "-l"]),
    ]
    for substitute in [UInt16(0x200C), 0x206A] {
        for (name, words) in adversarial {
            let string = proposed(words.joined(separator: " "), font: font, substitute: substitute)
            print("P \(String(substitute, radix: 16)) \(name): \(glyphRanges(string, ranges(of: words)))")
        }
    }
    func width(_ s: NSAttributedString) -> Double {
        CTLineGetTypographicBounds(CTLineCreateWithAttributedString(s), nil, nil, nil)
    }
    func differing(_ a: NSAttributedString, _ b: NSAttributedString) -> Int {
        (40...600).count { lines(a, width: Double($0), .plain) != lines(b, width: Double($0), .plain) }
    }
    let words = ["rm", "א", "/usr/local/bin", "ב", "12", "a-b.c,d(e)", "مل", "x"]
    for (label, unit) in [("no controls", words), ("with controls", words + ["a\u{202E}b"])] {
        var long: [String] = []
        for _ in 0..<6 { long += unit }
        let text = long.joined(separator: " ")
        for name in ["system", "Times New Roman", "Menlo"] {
            let face = name == "system" ? font : CTFontCreateWithName(name as CFString, 20, nil)
            let plain = NSAttributedString(string: text, attributes: [fontKey: face])
            let variants: [(String, NSAttributedString)] = [
                ("206a", proposed(text, font: face)), ("200c", proposed(text, font: face, substitute: 0x200C)),
                ("embed only", proposed(text, font: face, replaces: false)),
                ("replace only 206a", proposed(text, font: face, embeds: false)),
                ("replace only 200c", proposed(text, font: face, substitute: 0x200C, embeds: false)),
            ]
            // The same text with each RLO swapped for a lone PDF, which reorders nothing and draws nothing:
            // what the line measures when the override is taken out of the typesetter's hands.
            let harmless = NSAttributedString(string: text.replacingOccurrences(of: "\u{202E}", with: "\u{202C}"),
                                              attributes: [fontKey: face])
            print(String(format: "R %@, %@: 206a against plain-with-PDF, differing widths %d, line %.4f against %.4f",
                         label, name, differing(harmless, variants[0].1), width(variants[0].1), width(harmless)))
            for (variant, other) in variants {
                print(String(format: "Q %@, %@, %@: differing widths %d of 561, line %.4f against %.4f",
                             label, name, variant, differing(plain, other), width(other), width(plain)))
            }
        }
    }
    // Does each substitute change a line's width or its grapheme count by itself?
    for text in ["ab", "a\u{202E}b", "a\u{200C}b", "a\u{206A}b", "مل", "م\u{202E}ل", "م\u{200C}ل", "م\u{206A}ل"] {
        let line = NSAttributedString(string: text, attributes: [fontKey: font])
        let scalars = text.unicodeScalars.map { String($0.value, radix: 16) }.joined(separator: " ")
        print(String(format: "Z %@: width %.4f graphemes %d", scalars, width(line), text.count))
    }
}

func coreText() {
    for sample in samples {
        for mechanism in Mechanism.allCases {
            let (string, ranges) = shaped(sample.words, mechanism)
            print("C \(sample.name) \(mechanism.rawValue): \(glyphRanges(string, ranges))")
        }
    }
    // Controls inside a word: a stray PDI, an RLO, an RLI.
    for (name, words) in [("stray-pdi", ["rm", "a\u{2069}א", "12"]), ("rlo", ["rm", "\u{202E}abc", "12"]),
                          ("rli", ["rm", "\u{2067}abc", "12"])] {
        for mechanism in [Mechanism.plain, .isolates, .embedding] {
            let (string, ranges) = shaped(words, mechanism)
            print("C \(name) \(mechanism.rawValue): \(glyphRanges(string, ranges))")
        }
    }
    // Wrapping: the same original ranges at every whole width?
    var long: [String] = []
    for _ in 0..<6 { long += ["rm", "א", "/usr/local/bin", "ב", "12", "a-b.c,d(e)", "مل", "x"] }
    for mechanism in Mechanism.allCases where mechanism != .plain {
        let (plain, _) = shaped(long, .plain)
        let (other, _) = shaped(long, mechanism)
        var differing: [Int] = []
        for width in stride(from: 8, through: 600, by: 1)
        where lines(plain, width: Double(width), .plain) != lines(other, width: Double(width), mechanism) {
            differing.append(width)
        }
        print("C wrap \(mechanism.rawValue): widths 8...600 differing from plain: \(differing.count) "
              + "\(differing.prefix(8))")
    }
}

@main
struct Probe {
    @MainActor
    static func main() {
        if #available(macOS 26, *) { swiftUI() }
        coreText()
        coreTextEdges()
        coreTextProposed()
    }
}

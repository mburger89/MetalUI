// Probe: what `NSRegularExpression` matches for Alloy's find modes (Alloy request, 2026-12-05).
// Evidence for ruling CV-CB in docs/superpowers/2026-11-07-code-view-decisions.md; record 471.
//
// HOW TO RUN (compiled form, SA-O):
//
//   xcrun swiftc docs/probes/code-find-unicode.swift -o /tmp/code-find-unicode-probe
//   /tmp/code-find-unicode-probe
//
// Headless, self-exiting. Each arm builds Alloy's pattern the way its regex mode does:
// `NSRegularExpression.escapedPattern(for: query)`, wrapped in `\b...\b` for whole word, with
// `.caseInsensitive` for the case option, and prints every match as a UTF-8 byte range (the unit
// `CodeSnapshot.ranges(of:options:)` returns) as `name opts [lo..<hi, ...]`. The recorded ranges
// are hard-coded in `Tests/MetalUICodeBufferTests/UnicodeFindTests.swift`.
//
// FINDINGS (macOS 27.2, Foundation's ICU; the 52 texts of the corpus, each run four ways):
// - Case folding is FULL case folding, not simple: `straße`, `STRASSE`, `strasse` and `STRAẞE` all match one another
//   under `.caseInsensitive` (S1..S5; `ß` matches `ss`, `SS` and `ẞ`), `ﬁ` matches `fi` and `FI` (H1, H2), `ǰ`
//   matches `J` + U+030C (Z3). Simple folding would not match any of these.
// - `σ`, `ς` and `Σ` all fold together (G1..G3); `É`/`é`, `Ä`/`ä`, Cyrillic, `Ⅷ`/`ⅷ` fold (E, A, Y1,
//   W7). `K` (U+212A Kelvin) matches `k` and `ſ` (U+017F) matches `s` (K1, K2): the only non-ASCII
//   scalars that fold to one ASCII letter;
//   `ß`, `ẞ` and the ligatures fold to two. Fullwidth `ＡＢＣ` does not match `ABC` (F2).
// - Turkish i is not special: `i` matches `I` and `i` only; `ı` and `İ` match nothing but themselves (T1..T4). `İstanbul`
//   does not match `istanbul` from the other side (R1 matches `istanbul` and `ISTANBUL` only).
// - Matching does not normalise: `cafe` + U+0301 matches neither `café` (C1 query) nor the reverse (C2), and `cafe` is
//   not a whole word before the accent (C3 `iw`: no match).
// - `\b` is ICU's: a word scalar is `\p{Alphabetic}`, a mark (`\p{M}`, so `a` + U+0301 is one word, W5), `\p{Nd}` (Arabic-
//   Indic `٣` is a word scalar, D1, W4), `\p{Pc}` (`_`, U1..U3) and the joiners U+200C/U+200D (W8). Not `²` (`\p{No}`, W6),
//   not emoji (M1), not `'` or U+2019 (P1, P2), but yes `ʼ` U+02BC, a modifier letter (P3), `ⅷ` (`\p{Nl}`, alphabetic, W7)
//   and CJK (J1). The request's `[\p{L}\p{N}_]` differs on marks (in ICU's word, not in it) and on `\p{No}`/`\p{Nl}`.
// - `\b...\b` is a boundary between a word and a non-word scalar. For a query that begins and ends with a word scalar that
//   is "no word scalar touches the match", which is what `.wholeWord` has always meant. For one that does not it is
//   the opposite: `\b😀\b` matched only the emoji between letters (M1: 1..<5), `\b²\b` only `un²deux` (W6), `\b\(foo\b`
//   nothing at all (Q1). MetalUI keeps "touches no word scalar" there (record 471); the six arms are listed in
//   `UnicodeFindTests.nonWordEdgeCorpus`.
//
// RECORDED OUTPUT (two identical runs; `name` is the corpus entry, then `i` when `.caseInsensitive` and `w` when whole
// word, then the matches as UTF-8 byte ranges):
//
//   E1 -- [2..<4, 5..<7]
//   E1 -w []
//   E1 i- [0..<2, 2..<4, 5..<7, 7..<9]
//   E1 iw []
//   E2 -- [0..<2, 7..<9]
//   E2 -w []
//   E2 i- [0..<2, 2..<4, 5..<7, 7..<9]
//   E2 iw []
//   A1 -- [7..<13]
//   A1 -w [7..<13]
//   A1 i- [0..<6, 7..<13, 14..<20]
//   A1 iw [0..<6, 7..<13, 14..<20]
//   S1 -- [16..<23]
//   S1 -w [16..<23]
//   S1 i- [0..<7, 8..<15, 16..<23, 24..<32, 33..<40]
//   S1 iw [0..<7, 8..<15, 16..<23, 24..<32, 33..<40]
//   S2 -- [33..<40]
//   S2 -w [33..<40]
//   S2 i- [0..<7, 8..<15, 16..<23, 24..<32, 33..<40]
//   S2 iw [0..<7, 8..<15, 16..<23, 24..<32, 33..<40]
//   S3 -- [24..<32]
//   S3 -w [24..<32]
//   S3 i- [0..<7, 8..<15, 16..<23, 24..<32, 33..<40]
//   S3 iw [0..<7, 8..<15, 16..<23, 24..<32, 33..<40]
//   S4 -- [6..<8]
//   S4 -w [6..<8]
//   S4 i- [0..<2, 3..<5, 6..<8, 9..<12]
//   S4 iw [0..<2, 3..<5, 6..<8, 9..<12]
//   S5 -- [0..<2]
//   S5 -w [0..<2]
//   S5 i- [0..<2, 3..<5, 6..<8, 9..<12]
//   S5 iw [0..<2, 3..<5, 6..<8, 9..<12]
//   G1 -- [2..<4, 14..<16]
//   G1 -w []
//   G1 i- [0..<2, 2..<4, 4..<6, 7..<9, 11..<13, 14..<16, 18..<20, 27..<29, 29..<31, 35..<37]
//   G1 iw []
//   G2 -- [4..<6, 18..<20]
//   G2 -w []
//   G2 i- [0..<2, 2..<4, 4..<6, 7..<9, 11..<13, 14..<16, 18..<20]
//   G2 iw []
//   G3 -- [0..<2, 7..<9, 11..<13]
//   G3 -w []
//   G3 i- [0..<2, 2..<4, 4..<6, 7..<9, 11..<13, 14..<16, 18..<20]
//   G3 iw []
//   G4 -- [0..<10]
//   G4 -w [0..<10]
//   G4 i- [0..<10, 11..<21, 22..<32]
//   G4 iw [0..<10, 11..<21, 22..<32]
//   T1 -- [2..<3, 14..<15]
//   T1 -w [2..<3]
//   T1 i- [0..<1, 2..<3, 12..<13, 14..<15]
//   T1 iw [0..<1, 2..<3]
//   T2 -- [0..<1]
//   T2 -w [0..<1]
//   T2 i- [0..<1, 2..<3]
//   T2 iw [0..<1, 2..<3]
//   T3 -- [4..<6]
//   T3 -w [4..<6]
//   T3 i- [4..<6]
//   T3 iw [4..<6]
//   T4 -- [7..<9]
//   T4 -w [7..<9]
//   T4 i- [7..<9]
//   T4 iw [7..<9]
//   Y1 -- [0..<12, 39..<51]
//   Y1 -w [0..<12]
//   Y1 i- [0..<12, 13..<25, 26..<38, 39..<51]
//   Y1 iw [0..<12, 13..<25, 26..<38]
//   C1 -- [7..<12]
//   C1 -w [7..<12]
//   C1 i- [7..<12, 13..<18]
//   C1 iw [7..<12, 13..<18]
//   C2 -- [0..<6]
//   C2 -w [0..<6]
//   C2 i- [0..<6]
//   C2 iw [0..<6]
//   C3 -- [0..<4]
//   C3 -w []
//   C3 i- [0..<4]
//   C3 iw []
//   D1 -- [1..<3, 5..<7, 9..<11, 12..<14, 14..<16, 17..<19]
//   D1 -w [5..<7]
//   D1 i- [1..<3, 5..<7, 9..<11, 12..<14, 14..<16, 17..<19]
//   D1 iw [5..<7]
//   F1 -- [10..<19]
//   F1 -w [10..<19]
//   F1 i- [0..<9, 10..<19]
//   F1 iw [0..<9, 10..<19]
//   F2 -- []
//   F2 -w []
//   F2 i- [20..<23]
//   F2 iw [20..<23]
//   J1 -- [0..<6, 10..<16, 20..<26]
//   J1 -w [10..<16]
//   J1 i- [0..<6, 10..<16, 20..<26]
//   J1 iw [10..<16]
//   M1 -- [1..<5, 7..<11, 12..<16, 16..<20]
//   M1 -w [1..<5]
//   M1 i- [1..<5, 7..<11, 12..<16, 16..<20]
//   M1 iw [1..<5]
//   U1 -- [0..<3, 8..<11, 18..<21, 22..<25]
//   U1 -w [8..<11]
//   U1 i- [0..<3, 8..<11, 18..<21, 22..<25]
//   U1 iw [8..<11]
//   U2 -- [4..<7, 12..<15]
//   U2 -w []
//   U2 i- [4..<7, 12..<15]
//   U2 iw []
//   U3 -- [0..<3, 8..<11, 15..<18]
//   U3 -w []
//   U3 i- [0..<3, 8..<11, 15..<18]
//   U3 iw []
//   P1 -- [1..<2, 11..<12]
//   P1 -w [11..<12]
//   P1 i- [1..<2, 11..<12]
//   P1 iw [11..<12]
//   P2 -- [5..<8]
//   P2 -w [5..<8]
//   P2 i- [5..<8]
//   P2 iw [5..<8]
//   P3 -- [2..<5, 6..<9, 14..<17, 20..<23]
//   P3 -w [20..<23]
//   P3 i- [2..<5, 6..<9, 14..<17, 20..<23]
//   P3 iw [20..<23]
//   K1 -- [2..<3]
//   K1 -w [2..<3]
//   K1 i- [0..<1, 2..<3, 4..<7]
//   K1 iw [0..<1, 2..<3, 4..<7]
//   K2 -- [11..<12]
//   K2 -w [11..<12]
//   K2 i- [8..<10, 11..<12, 13..<14]
//   K2 iw [8..<10, 11..<12, 13..<14]
//   W1 -- [0..<2, 3..<5, 8..<10, 12..<14, 17..<19]
//   W1 -w [0..<2, 12..<14, 17..<19]
//   W1 i- [0..<2, 3..<5, 8..<10, 12..<14, 17..<19]
//   W1 iw [0..<2, 12..<14, 17..<19]
//   W2 -- [0..<2, 9..<11, 13..<15]
//   W2 -w [13..<15]
//   W2 i- [0..<2, 9..<11, 13..<15]
//   W2 iw [13..<15]
//   W3 -- [0..<5, 12..<17]
//   W3 -w [0..<5]
//   W3 i- [0..<5, 6..<11, 12..<17]
//   W3 iw [0..<5, 6..<11]
//   W4 -- [1..<3, 4..<6, 8..<10, 11..<13, 13..<15]
//   W4 -w [8..<10]
//   W4 i- [1..<3, 4..<6, 8..<10, 11..<13, 13..<15]
//   W4 iw [8..<10]
//   W5 -- [0..<1]
//   W5 -w []
//   W5 i- [0..<1]
//   W5 iw []
//   W6 -- [2..<4, 10..<12, 14..<16]
//   W6 -w [2..<4]
//   W6 i- [2..<4, 10..<12, 14..<16]
//   W6 iw [2..<4]
//   W7 -- [0..<3]
//   W7 -w [0..<3]
//   W7 i- [0..<3, 4..<7]
//   W7 iw [0..<3, 4..<7]
//   W8 -- [0..<1, 6..<7]
//   W8 -w [6..<7]
//   W8 i- [0..<1, 6..<7]
//   W8 iw [6..<7]
//   Q1 -- [0..<4, 11..<15]
//   Q1 -w []
//   Q1 i- [0..<4, 11..<15]
//   Q1 iw []
//   Q2 -- [0..<3, 8..<11]
//   Q2 -w [0..<3, 8..<11]
//   Q2 i- [0..<3, 8..<11]
//   Q2 iw [0..<3, 8..<11]
//   L1 -- [4..<7]
//   L1 -w [4..<7]
//   L1 i- [0..<3, 4..<7, 8..<11]
//   L1 iw [0..<3, 4..<7, 8..<11]
//   Z1 -- [3..<5]
//   Z1 -w [3..<5]
//   Z1 i- [0..<2, 3..<5, 6..<8]
//   Z1 iw [0..<2, 3..<5, 6..<8]
//   Z2 -- [0..<2, 3..<5]
//   Z2 -w [0..<2, 3..<5]
//   Z2 i- [0..<2, 3..<5]
//   Z2 iw [0..<2, 3..<5]
//   Z3 -- [0..<2]
//   Z3 -w [0..<2]
//   Z3 i- [0..<2, 3..<6]
//   Z3 iw [0..<2, 3..<6]
//   R1 -- [10..<18]
//   R1 -w [10..<18]
//   R1 i- [10..<18, 19..<27]
//   R1 iw [10..<18, 19..<27]
//   H1 -- [4..<6]
//   H1 -w [4..<6]
//   H1 i- [0..<3, 4..<6, 7..<9]
//   H1 iw [0..<3, 4..<6, 7..<9]
//   H2 -- [0..<3]
//   H2 -w [0..<3]
//   H2 i- [0..<3, 4..<6, 7..<9]
//   H2 iw [0..<3, 4..<6, 7..<9]
//   O1 -- [18..<35]
//   O1 -w [18..<35]
//   O1 i- [0..<17, 18..<35]
//   O1 iw [0..<17, 18..<35]
//   B1 -- [0..<2]
//   B1 -w [0..<2]
//   B1 i- [0..<2, 3..<5, 6..<8]
//   B1 iw [0..<2, 3..<5, 6..<8]
//
import Foundation

struct Arm { let name: String; let text: String; let query: String; let fold: Bool; let whole: Bool }

let arms: [Arm] = [
    Arm(name: "E1", text: "Éé éÉ e", query: "é", fold: false, whole: false),
    Arm(name: "E1", text: "Éé éÉ e", query: "é", fold: false, whole: true),
    Arm(name: "E1", text: "Éé éÉ e", query: "é", fold: true, whole: false),
    Arm(name: "E1", text: "Éé éÉ e", query: "é", fold: true, whole: true),
    Arm(name: "E2", text: "Éé éÉ e", query: "É", fold: false, whole: false),
    Arm(name: "E2", text: "Éé éÉ e", query: "É", fold: false, whole: true),
    Arm(name: "E2", text: "Éé éÉ e", query: "É", fold: true, whole: false),
    Arm(name: "E2", text: "Éé éÉ e", query: "É", fold: true, whole: true),
    Arm(name: "A1", text: "Ärger ärger ÄRGER", query: "ärger", fold: false, whole: false),
    Arm(name: "A1", text: "Ärger ärger ÄRGER", query: "ärger", fold: false, whole: true),
    Arm(name: "A1", text: "Ärger ärger ÄRGER", query: "ärger", fold: true, whole: false),
    Arm(name: "A1", text: "Ärger ärger ÄRGER", query: "ärger", fold: true, whole: true),
    Arm(name: "S1", text: "Straße STRASSE strasse STRAẞE straße", query: "strasse", fold: false, whole: false),
    Arm(name: "S1", text: "Straße STRASSE strasse STRAẞE straße", query: "strasse", fold: false, whole: true),
    Arm(name: "S1", text: "Straße STRASSE strasse STRAẞE straße", query: "strasse", fold: true, whole: false),
    Arm(name: "S1", text: "Straße STRASSE strasse STRAẞE straße", query: "strasse", fold: true, whole: true),
    Arm(name: "S2", text: "Straße STRASSE strasse STRAẞE straße", query: "straße", fold: false, whole: false),
    Arm(name: "S2", text: "Straße STRASSE strasse STRAẞE straße", query: "straße", fold: false, whole: true),
    Arm(name: "S2", text: "Straße STRASSE strasse STRAẞE straße", query: "straße", fold: true, whole: false),
    Arm(name: "S2", text: "Straße STRASSE strasse STRAẞE straße", query: "straße", fold: true, whole: true),
    Arm(name: "S3", text: "Straße STRASSE strasse STRAẞE straße", query: "STRAẞE", fold: false, whole: false),
    Arm(name: "S3", text: "Straße STRASSE strasse STRAẞE straße", query: "STRAẞE", fold: false, whole: true),
    Arm(name: "S3", text: "Straße STRASSE strasse STRAẞE straße", query: "STRAẞE", fold: true, whole: false),
    Arm(name: "S3", text: "Straße STRASSE strasse STRAẞE straße", query: "STRAẞE", fold: true, whole: true),
    Arm(name: "S4", text: "ss SS ß ẞ", query: "ß", fold: false, whole: false),
    Arm(name: "S4", text: "ss SS ß ẞ", query: "ß", fold: false, whole: true),
    Arm(name: "S4", text: "ss SS ß ẞ", query: "ß", fold: true, whole: false),
    Arm(name: "S4", text: "ss SS ß ẞ", query: "ß", fold: true, whole: true),
    Arm(name: "S5", text: "ss SS ß ẞ", query: "ss", fold: false, whole: false),
    Arm(name: "S5", text: "ss SS ß ẞ", query: "ss", fold: false, whole: true),
    Arm(name: "S5", text: "ss SS ß ẞ", query: "ss", fold: true, whole: false),
    Arm(name: "S5", text: "ss SS ß ẞ", query: "ss", fold: true, whole: true),
    Arm(name: "G1", text: "Σσς ΣΑΣ σας ΟΔΥΣΣΕΑΣ", query: "σ", fold: false, whole: false),
    Arm(name: "G1", text: "Σσς ΣΑΣ σας ΟΔΥΣΣΕΑΣ", query: "σ", fold: false, whole: true),
    Arm(name: "G1", text: "Σσς ΣΑΣ σας ΟΔΥΣΣΕΑΣ", query: "σ", fold: true, whole: false),
    Arm(name: "G1", text: "Σσς ΣΑΣ σας ΟΔΥΣΣΕΑΣ", query: "σ", fold: true, whole: true),
    Arm(name: "G2", text: "Σσς ΣΑΣ σας", query: "ς", fold: false, whole: false),
    Arm(name: "G2", text: "Σσς ΣΑΣ σας", query: "ς", fold: false, whole: true),
    Arm(name: "G2", text: "Σσς ΣΑΣ σας", query: "ς", fold: true, whole: false),
    Arm(name: "G2", text: "Σσς ΣΑΣ σας", query: "ς", fold: true, whole: true),
    Arm(name: "G3", text: "Σσς ΣΑΣ σας", query: "Σ", fold: false, whole: false),
    Arm(name: "G3", text: "Σσς ΣΑΣ σας", query: "Σ", fold: false, whole: true),
    Arm(name: "G3", text: "Σσς ΣΑΣ σας", query: "Σ", fold: true, whole: false),
    Arm(name: "G3", text: "Σσς ΣΑΣ σας", query: "Σ", fold: true, whole: true),
    Arm(name: "G4", text: "λόγος ΛΌΓΟΣ Λόγος", query: "λόγος", fold: false, whole: false),
    Arm(name: "G4", text: "λόγος ΛΌΓΟΣ Λόγος", query: "λόγος", fold: false, whole: true),
    Arm(name: "G4", text: "λόγος ΛΌΓΟΣ Λόγος", query: "λόγος", fold: true, whole: false),
    Arm(name: "G4", text: "λόγος ΛΌΓΟΣ Λόγος", query: "λόγος", fold: true, whole: true),
    Arm(name: "T1", text: "I i İ ı ıI iİ", query: "i", fold: false, whole: false),
    Arm(name: "T1", text: "I i İ ı ıI iİ", query: "i", fold: false, whole: true),
    Arm(name: "T1", text: "I i İ ı ıI iİ", query: "i", fold: true, whole: false),
    Arm(name: "T1", text: "I i İ ı ıI iİ", query: "i", fold: true, whole: true),
    Arm(name: "T2", text: "I i İ ı", query: "I", fold: false, whole: false),
    Arm(name: "T2", text: "I i İ ı", query: "I", fold: false, whole: true),
    Arm(name: "T2", text: "I i İ ı", query: "I", fold: true, whole: false),
    Arm(name: "T2", text: "I i İ ı", query: "I", fold: true, whole: true),
    Arm(name: "T3", text: "I i İ ı", query: "İ", fold: false, whole: false),
    Arm(name: "T3", text: "I i İ ı", query: "İ", fold: false, whole: true),
    Arm(name: "T3", text: "I i İ ı", query: "İ", fold: true, whole: false),
    Arm(name: "T3", text: "I i İ ı", query: "İ", fold: true, whole: true),
    Arm(name: "T4", text: "I i İ ı", query: "ı", fold: false, whole: false),
    Arm(name: "T4", text: "I i İ ı", query: "ı", fold: false, whole: true),
    Arm(name: "T4", text: "I i İ ı", query: "ı", fold: true, whole: false),
    Arm(name: "T4", text: "I i İ ı", query: "ı", fold: true, whole: true),
    Arm(name: "Y1", text: "привет Привет ПРИВЕТ приветик", query: "привет", fold: false, whole: false),
    Arm(name: "Y1", text: "привет Привет ПРИВЕТ приветик", query: "привет", fold: false, whole: true),
    Arm(name: "Y1", text: "привет Привет ПРИВЕТ приветик", query: "привет", fold: true, whole: false),
    Arm(name: "Y1", text: "привет Привет ПРИВЕТ приветик", query: "привет", fold: true, whole: true),
    Arm(name: "C1", text: "cafe\u{301} café CAFÉ", query: "café", fold: false, whole: false),
    Arm(name: "C1", text: "cafe\u{301} café CAFÉ", query: "café", fold: false, whole: true),
    Arm(name: "C1", text: "cafe\u{301} café CAFÉ", query: "café", fold: true, whole: false),
    Arm(name: "C1", text: "cafe\u{301} café CAFÉ", query: "café", fold: true, whole: true),
    Arm(name: "C2", text: "cafe\u{301} café CAFÉ", query: "cafe\u{301}", fold: false, whole: false),
    Arm(name: "C2", text: "cafe\u{301} café CAFÉ", query: "cafe\u{301}", fold: false, whole: true),
    Arm(name: "C2", text: "cafe\u{301} café CAFÉ", query: "cafe\u{301}", fold: true, whole: false),
    Arm(name: "C2", text: "cafe\u{301} café CAFÉ", query: "cafe\u{301}", fold: true, whole: true),
    Arm(name: "C3", text: "cafe\u{301} café", query: "cafe", fold: false, whole: false),
    Arm(name: "C3", text: "cafe\u{301} café", query: "cafe", fold: false, whole: true),
    Arm(name: "C3", text: "cafe\u{301} café", query: "cafe", fold: true, whole: false),
    Arm(name: "C3", text: "cafe\u{301} café", query: "cafe", fold: true, whole: true),
    Arm(name: "D1", text: "a٣b ٣ x٣ ٣٣ ٣a", query: "٣", fold: false, whole: false),
    Arm(name: "D1", text: "a٣b ٣ x٣ ٣٣ ٣a", query: "٣", fold: false, whole: true),
    Arm(name: "D1", text: "a٣b ٣ x٣ ٣٣ ٣a", query: "٣", fold: true, whole: false),
    Arm(name: "D1", text: "a٣b ٣ x٣ ٣٣ ٣a", query: "٣", fold: true, whole: true),
    Arm(name: "F1", text: "ＡＢＣ ａｂｃ abc", query: "ａｂｃ", fold: false, whole: false),
    Arm(name: "F1", text: "ＡＢＣ ａｂｃ abc", query: "ａｂｃ", fold: false, whole: true),
    Arm(name: "F1", text: "ＡＢＣ ａｂｃ abc", query: "ａｂｃ", fold: true, whole: false),
    Arm(name: "F1", text: "ＡＢＣ ａｂｃ abc", query: "ａｂｃ", fold: true, whole: true),
    Arm(name: "F2", text: "ＡＢＣ ａｂｃ abc", query: "ABC", fold: false, whole: false),
    Arm(name: "F2", text: "ＡＢＣ ａｂｃ abc", query: "ABC", fold: false, whole: true),
    Arm(name: "F2", text: "ＡＢＣ ａｂｃ abc", query: "ABC", fold: true, whole: false),
    Arm(name: "F2", text: "ＡＢＣ ａｂｃ abc", query: "ABC", fold: true, whole: true),
    Arm(name: "J1", text: "日本語 日本 語日本語", query: "日本", fold: false, whole: false),
    Arm(name: "J1", text: "日本語 日本 語日本語", query: "日本", fold: false, whole: true),
    Arm(name: "J1", text: "日本語 日本 語日本語", query: "日本", fold: true, whole: false),
    Arm(name: "J1", text: "日本語 日本 語日本語", query: "日本", fold: true, whole: true),
    Arm(name: "M1", text: "a😀b 😀 😀😀", query: "😀", fold: false, whole: false),
    Arm(name: "M1", text: "a😀b 😀 😀😀", query: "😀", fold: false, whole: true),
    Arm(name: "M1", text: "a😀b 😀 😀😀", query: "😀", fold: true, whole: false),
    Arm(name: "M1", text: "a😀b 😀 😀😀", query: "😀", fold: true, whole: true),
    Arm(name: "U1", text: "foo_bar foo bar_ _foo foo_", query: "foo", fold: false, whole: false),
    Arm(name: "U1", text: "foo_bar foo bar_ _foo foo_", query: "foo", fold: false, whole: true),
    Arm(name: "U1", text: "foo_bar foo bar_ _foo foo_", query: "foo", fold: true, whole: false),
    Arm(name: "U1", text: "foo_bar foo bar_ _foo foo_", query: "foo", fold: true, whole: true),
    Arm(name: "U2", text: "foo_bar foo bar_ _foo foo_", query: "bar", fold: false, whole: false),
    Arm(name: "U2", text: "foo_bar foo bar_ _foo foo_", query: "bar", fold: false, whole: true),
    Arm(name: "U2", text: "foo_bar foo bar_ _foo foo_", query: "bar", fold: true, whole: false),
    Arm(name: "U2", text: "foo_bar foo bar_ _foo foo_", query: "bar", fold: true, whole: true),
    Arm(name: "U3", text: "foo_bar fooBar foobar", query: "foo", fold: false, whole: false),
    Arm(name: "U3", text: "foo_bar fooBar foobar", query: "foo", fold: false, whole: true),
    Arm(name: "U3", text: "foo_bar fooBar foobar", query: "foo", fold: true, whole: false),
    Arm(name: "U3", text: "foo_bar fooBar foobar", query: "foo", fold: true, whole: true),
    Arm(name: "P1", text: "it's don\u{2019}t l\u{2019}eau ʼn", query: "t", fold: false, whole: false),
    Arm(name: "P1", text: "it's don\u{2019}t l\u{2019}eau ʼn", query: "t", fold: false, whole: true),
    Arm(name: "P1", text: "it's don\u{2019}t l\u{2019}eau ʼn", query: "t", fold: true, whole: false),
    Arm(name: "P1", text: "it's don\u{2019}t l\u{2019}eau ʼn", query: "t", fold: true, whole: true),
    Arm(name: "P2", text: "it's don\u{2019}t", query: "don", fold: false, whole: false),
    Arm(name: "P2", text: "it's don\u{2019}t", query: "don", fold: false, whole: true),
    Arm(name: "P2", text: "it's don\u{2019}t", query: "don", fold: true, whole: false),
    Arm(name: "P2", text: "it's don\u{2019}t", query: "don", fold: true, whole: true),
    Arm(name: "P3", text: "ʼfoo fooʼ ʼfooʼ foo", query: "foo", fold: false, whole: false),
    Arm(name: "P3", text: "ʼfoo fooʼ ʼfooʼ foo", query: "foo", fold: false, whole: true),
    Arm(name: "P3", text: "ʼfoo fooʼ ʼfooʼ foo", query: "foo", fold: true, whole: false),
    Arm(name: "P3", text: "ʼfoo fooʼ ʼfooʼ foo", query: "foo", fold: true, whole: true),
    Arm(name: "K1", text: "K k \u{212A} ſ s S", query: "k", fold: false, whole: false),
    Arm(name: "K1", text: "K k \u{212A} ſ s S", query: "k", fold: false, whole: true),
    Arm(name: "K1", text: "K k \u{212A} ſ s S", query: "k", fold: true, whole: false),
    Arm(name: "K1", text: "K k \u{212A} ſ s S", query: "k", fold: true, whole: true),
    Arm(name: "K2", text: "K k \u{212A} ſ s S", query: "s", fold: false, whole: false),
    Arm(name: "K2", text: "K k \u{212A} ſ s S", query: "s", fold: false, whole: true),
    Arm(name: "K2", text: "K k \u{212A} ſ s S", query: "s", fold: true, whole: false),
    Arm(name: "K2", text: "K k \u{212A} ſ s S", query: "s", fold: true, whole: true),
    Arm(name: "W1", text: "é éa aé (é) -é-", query: "é", fold: false, whole: false),
    Arm(name: "W1", text: "é éa aé (é) -é-", query: "é", fold: false, whole: true),
    Arm(name: "W1", text: "é éa aé (é) -é-", query: "é", fold: true, whole: false),
    Arm(name: "W1", text: "é éa aé (é) -é-", query: "é", fold: true, whole: true),
    Arm(name: "W2", text: "ñandú año ñ", query: "ñ", fold: false, whole: false),
    Arm(name: "W2", text: "ñandú año ñ", query: "ñ", fold: false, whole: true),
    Arm(name: "W2", text: "ñandú año ñ", query: "ñ", fold: true, whole: false),
    Arm(name: "W2", text: "ñandú año ñ", query: "ñ", fold: true, whole: true),
    Arm(name: "W3", text: "über Über übermorgen", query: "über", fold: false, whole: false),
    Arm(name: "W3", text: "über Über übermorgen", query: "über", fold: false, whole: true),
    Arm(name: "W3", text: "über Über übermorgen", query: "über", fold: true, whole: false),
    Arm(name: "W3", text: "über Über übermorgen", query: "über", fold: true, whole: true),
    Arm(name: "W4", text: "x٣ ٣x ٣ ٣٣", query: "٣", fold: false, whole: false),
    Arm(name: "W4", text: "x٣ ٣x ٣ ٣٣", query: "٣", fold: false, whole: true),
    Arm(name: "W4", text: "x٣ ٣x ٣ ٣٣", query: "٣", fold: true, whole: false),
    Arm(name: "W4", text: "x٣ ٣x ٣ ٣٣", query: "٣", fold: true, whole: true),
    Arm(name: "W5", text: "a\u{301} á b", query: "a", fold: false, whole: false),
    Arm(name: "W5", text: "a\u{301} á b", query: "a", fold: false, whole: true),
    Arm(name: "W5", text: "a\u{301} á b", query: "a", fold: true, whole: false),
    Arm(name: "W5", text: "a\u{301} á b", query: "a", fold: true, whole: true),
    Arm(name: "W6", text: "un²deux 2² x²", query: "²", fold: false, whole: false),
    Arm(name: "W6", text: "un²deux 2² x²", query: "²", fold: false, whole: true),
    Arm(name: "W6", text: "un²deux 2² x²", query: "²", fold: true, whole: false),
    Arm(name: "W6", text: "un²deux 2² x²", query: "²", fold: true, whole: true),
    Arm(name: "W7", text: "ⅷ Ⅷ 5", query: "ⅷ", fold: false, whole: false),
    Arm(name: "W7", text: "ⅷ Ⅷ 5", query: "ⅷ", fold: false, whole: true),
    Arm(name: "W7", text: "ⅷ Ⅷ 5", query: "ⅷ", fold: true, whole: false),
    Arm(name: "W7", text: "ⅷ Ⅷ 5", query: "ⅷ", fold: true, whole: true),
    Arm(name: "W8", text: "a\u{200D}b a b", query: "a", fold: false, whole: false),
    Arm(name: "W8", text: "a\u{200D}b a b", query: "a", fold: false, whole: true),
    Arm(name: "W8", text: "a\u{200D}b a b", query: "a", fold: true, whole: false),
    Arm(name: "W8", text: "a\u{200D}b a b", query: "a", fold: true, whole: true),
    Arm(name: "Q1", text: "(foo) foo( (foo", query: "(foo", fold: false, whole: false),
    Arm(name: "Q1", text: "(foo) foo( (foo", query: "(foo", fold: false, whole: true),
    Arm(name: "Q1", text: "(foo) foo( (foo", query: "(foo", fold: true, whole: false),
    Arm(name: "Q1", text: "(foo) foo( (foo", query: "(foo", fold: true, whole: true),
    Arm(name: "Q2", text: "a.b a-b a.b", query: "a.b", fold: false, whole: false),
    Arm(name: "Q2", text: "a.b a-b a.b", query: "a.b", fold: false, whole: true),
    Arm(name: "Q2", text: "a.b a-b a.b", query: "a.b", fold: true, whole: false),
    Arm(name: "Q2", text: "a.b a-b a.b", query: "a.b", fold: true, whole: true),
    Arm(name: "L1", text: "FOO foo Foo", query: "foo", fold: false, whole: false),
    Arm(name: "L1", text: "FOO foo Foo", query: "foo", fold: false, whole: true),
    Arm(name: "L1", text: "FOO foo Foo", query: "foo", fold: true, whole: false),
    Arm(name: "L1", text: "FOO foo Foo", query: "foo", fold: true, whole: true),
    Arm(name: "Z1", text: "ǅ ǆ Ǆ ǈ", query: "ǆ", fold: false, whole: false),
    Arm(name: "Z1", text: "ǅ ǆ Ǆ ǈ", query: "ǆ", fold: false, whole: true),
    Arm(name: "Z1", text: "ǅ ǆ Ǆ ǈ", query: "ǆ", fold: true, whole: false),
    Arm(name: "Z1", text: "ǅ ǆ Ǆ ǈ", query: "ǆ", fold: true, whole: true),
    Arm(name: "Z2", text: "ΐ ΐ", query: "ΐ", fold: false, whole: false),
    Arm(name: "Z2", text: "ΐ ΐ", query: "ΐ", fold: false, whole: true),
    Arm(name: "Z2", text: "ΐ ΐ", query: "ΐ", fold: true, whole: false),
    Arm(name: "Z2", text: "ΐ ΐ", query: "ΐ", fold: true, whole: true),
    Arm(name: "Z3", text: "ǰ J̌", query: "ǰ", fold: false, whole: false),
    Arm(name: "Z3", text: "ǰ J̌", query: "ǰ", fold: false, whole: true),
    Arm(name: "Z3", text: "ǰ J̌", query: "ǰ", fold: true, whole: false),
    Arm(name: "Z3", text: "ǰ J̌", query: "ǰ", fold: true, whole: true),
    Arm(name: "R1", text: "İstanbul istanbul ISTANBUL", query: "istanbul", fold: false, whole: false),
    Arm(name: "R1", text: "İstanbul istanbul ISTANBUL", query: "istanbul", fold: false, whole: true),
    Arm(name: "R1", text: "İstanbul istanbul ISTANBUL", query: "istanbul", fold: true, whole: false),
    Arm(name: "R1", text: "İstanbul istanbul ISTANBUL", query: "istanbul", fold: true, whole: true),
    Arm(name: "H1", text: "ﬁ fi FI", query: "fi", fold: false, whole: false),
    Arm(name: "H1", text: "ﬁ fi FI", query: "fi", fold: false, whole: true),
    Arm(name: "H1", text: "ﬁ fi FI", query: "fi", fold: true, whole: false),
    Arm(name: "H1", text: "ﬁ fi FI", query: "fi", fold: true, whole: true),
    Arm(name: "H2", text: "ﬁ fi FI", query: "ﬁ", fold: false, whole: false),
    Arm(name: "H2", text: "ﬁ fi FI", query: "ﬁ", fold: false, whole: true),
    Arm(name: "H2", text: "ﬁ fi FI", query: "ﬁ", fold: true, whole: false),
    Arm(name: "H2", text: "ﬁ fi FI", query: "ﬁ", fold: true, whole: true),
    Arm(name: "O1", text: "ὈΔΥΣΣΕΎΣ ὀδυσσεύς", query: "ὀδυσσεύς", fold: false, whole: false),
    Arm(name: "O1", text: "ὈΔΥΣΣΕΎΣ ὀδυσσεύς", query: "ὀδυσσεύς", fold: false, whole: true),
    Arm(name: "O1", text: "ὈΔΥΣΣΕΎΣ ὀδυσσεύς", query: "ὀδυσσεύς", fold: true, whole: false),
    Arm(name: "O1", text: "ὈΔΥΣΣΕΎΣ ὀδυσσεύς", query: "ὀδυσσεύς", fold: true, whole: true),
    Arm(name: "B1", text: "ǉ Ǉ ǈ", query: "ǉ", fold: false, whole: false),
    Arm(name: "B1", text: "ǉ Ǉ ǈ", query: "ǉ", fold: false, whole: true),
    Arm(name: "B1", text: "ǉ Ǉ ǈ", query: "ǉ", fold: true, whole: false),
    Arm(name: "B1", text: "ǉ Ǉ ǈ", query: "ǉ", fold: true, whole: true)
]

func run(_ a: Arm) -> String {
    var pattern = NSRegularExpression.escapedPattern(for: a.query)
    if a.whole { pattern = "\\b" + pattern + "\\b" }
    let opts: NSRegularExpression.Options = a.fold ? [.caseInsensitive] : []
    guard let re = try? NSRegularExpression(pattern: pattern, options: opts) else { return "\(a.name) ERROR" }
    let ns = a.text as NSString
    let utf8 = a.text.utf8
    var out: [String] = []
    for m in re.matches(in: a.text, range: NSRange(location: 0, length: ns.length)) {
        let r = Range(m.range, in: a.text)!
        let lo = utf8.distance(from: utf8.startIndex, to: r.lowerBound.samePosition(in: utf8)!)
        let hi = utf8.distance(from: utf8.startIndex, to: r.upperBound.samePosition(in: utf8)!)
        out.append("\(lo)..<\(hi)")
    }
    return "\(a.name) \(a.fold ? "i" : "-")\(a.whole ? "w" : "-") [\(out.joined(separator: ", "))]"
}
for a in arms { print(run(a)) }

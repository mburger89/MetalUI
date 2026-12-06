import Testing
@testable import MetalUICodeBuffer

// MARK: The find engine over Unicode (`CV-CB`)

/// One arm of `docs/probes/code-find-unicode.swift`: the ranges (UTF-8 bytes) `NSRegularExpression` matched for
/// `escapedPattern(for: query)`, `\b...\b` under whole word and `.caseInsensitive` under fold, recorded on macOS
/// 27.2 in two identical runs. Hard-coded: the test never calls `NSRegularExpression`.
struct Probe: CustomTestStringConvertible, Sendable {
    let name: String, text: String, query: String, fold: Bool, whole: Bool
    let expected: [Range<Int>]
    init(_ name: String, _ text: String, _ query: String, _ fold: Bool, _ whole: Bool, _ expected: [Range<Int>]) {
        self.name = name; self.text = text; self.query = query; self.fold = fold; self.whole = whole; self.expected = expected
    }
    var testDescription: String { "\(name) \(fold ? "i" : "-")\(whole ? "w" : "-")" }
    var options: CodeFindOptions {
        var o: CodeFindOptions = []
        if fold { o.insert(.caseInsensitive) }
        if whole { o.insert(.wholeWord) }
        return o
    }
}

let probeCorpus: [Probe] = [
        Probe("E1", "Éé éÉ e", "é", false, false, [2..<4, 5..<7]),
        Probe("E1", "Éé éÉ e", "é", false, true, []),
        Probe("E1", "Éé éÉ e", "é", true, false, [0..<2, 2..<4, 5..<7, 7..<9]),
        Probe("E1", "Éé éÉ e", "é", true, true, []),
        Probe("E2", "Éé éÉ e", "É", false, false, [0..<2, 7..<9]),
        Probe("E2", "Éé éÉ e", "É", false, true, []),
        Probe("E2", "Éé éÉ e", "É", true, false, [0..<2, 2..<4, 5..<7, 7..<9]),
        Probe("E2", "Éé éÉ e", "É", true, true, []),
        Probe("A1", "Ärger ärger ÄRGER", "ärger", false, false, [7..<13]),
        Probe("A1", "Ärger ärger ÄRGER", "ärger", false, true, [7..<13]),
        Probe("A1", "Ärger ärger ÄRGER", "ärger", true, false, [0..<6, 7..<13, 14..<20]),
        Probe("A1", "Ärger ärger ÄRGER", "ärger", true, true, [0..<6, 7..<13, 14..<20]),
        Probe("S1", "Straße STRASSE strasse STRAẞE straße", "strasse", false, false, [16..<23]),
        Probe("S1", "Straße STRASSE strasse STRAẞE straße", "strasse", false, true, [16..<23]),
        Probe("S1", "Straße STRASSE strasse STRAẞE straße", "strasse", true, false, [0..<7, 8..<15, 16..<23, 24..<32, 33..<40]),
        Probe("S1", "Straße STRASSE strasse STRAẞE straße", "strasse", true, true, [0..<7, 8..<15, 16..<23, 24..<32, 33..<40]),
        Probe("S2", "Straße STRASSE strasse STRAẞE straße", "straße", false, false, [33..<40]),
        Probe("S2", "Straße STRASSE strasse STRAẞE straße", "straße", false, true, [33..<40]),
        Probe("S2", "Straße STRASSE strasse STRAẞE straße", "straße", true, false, [0..<7, 8..<15, 16..<23, 24..<32, 33..<40]),
        Probe("S2", "Straße STRASSE strasse STRAẞE straße", "straße", true, true, [0..<7, 8..<15, 16..<23, 24..<32, 33..<40]),
        Probe("S3", "Straße STRASSE strasse STRAẞE straße", "STRAẞE", false, false, [24..<32]),
        Probe("S3", "Straße STRASSE strasse STRAẞE straße", "STRAẞE", false, true, [24..<32]),
        Probe("S3", "Straße STRASSE strasse STRAẞE straße", "STRAẞE", true, false, [0..<7, 8..<15, 16..<23, 24..<32, 33..<40]),
        Probe("S3", "Straße STRASSE strasse STRAẞE straße", "STRAẞE", true, true, [0..<7, 8..<15, 16..<23, 24..<32, 33..<40]),
        Probe("S4", "ss SS ß ẞ", "ß", false, false, [6..<8]),
        Probe("S4", "ss SS ß ẞ", "ß", false, true, [6..<8]),
        Probe("S4", "ss SS ß ẞ", "ß", true, false, [0..<2, 3..<5, 6..<8, 9..<12]),
        Probe("S4", "ss SS ß ẞ", "ß", true, true, [0..<2, 3..<5, 6..<8, 9..<12]),
        Probe("S5", "ss SS ß ẞ", "ss", false, false, [0..<2]),
        Probe("S5", "ss SS ß ẞ", "ss", false, true, [0..<2]),
        Probe("S5", "ss SS ß ẞ", "ss", true, false, [0..<2, 3..<5, 6..<8, 9..<12]),
        Probe("S5", "ss SS ß ẞ", "ss", true, true, [0..<2, 3..<5, 6..<8, 9..<12]),
        Probe("G1", "Σσς ΣΑΣ σας ΟΔΥΣΣΕΑΣ", "σ", false, false, [2..<4, 14..<16]),
        Probe("G1", "Σσς ΣΑΣ σας ΟΔΥΣΣΕΑΣ", "σ", false, true, []),
        Probe("G1", "Σσς ΣΑΣ σας ΟΔΥΣΣΕΑΣ", "σ", true, false, [0..<2, 2..<4, 4..<6, 7..<9, 11..<13, 14..<16, 18..<20, 27..<29, 29..<31, 35..<37]),
        Probe("G1", "Σσς ΣΑΣ σας ΟΔΥΣΣΕΑΣ", "σ", true, true, []),
        Probe("G2", "Σσς ΣΑΣ σας", "ς", false, false, [4..<6, 18..<20]),
        Probe("G2", "Σσς ΣΑΣ σας", "ς", false, true, []),
        Probe("G2", "Σσς ΣΑΣ σας", "ς", true, false, [0..<2, 2..<4, 4..<6, 7..<9, 11..<13, 14..<16, 18..<20]),
        Probe("G2", "Σσς ΣΑΣ σας", "ς", true, true, []),
        Probe("G3", "Σσς ΣΑΣ σας", "Σ", false, false, [0..<2, 7..<9, 11..<13]),
        Probe("G3", "Σσς ΣΑΣ σας", "Σ", false, true, []),
        Probe("G3", "Σσς ΣΑΣ σας", "Σ", true, false, [0..<2, 2..<4, 4..<6, 7..<9, 11..<13, 14..<16, 18..<20]),
        Probe("G3", "Σσς ΣΑΣ σας", "Σ", true, true, []),
        Probe("G4", "λόγος ΛΌΓΟΣ Λόγος", "λόγος", false, false, [0..<10]),
        Probe("G4", "λόγος ΛΌΓΟΣ Λόγος", "λόγος", false, true, [0..<10]),
        Probe("G4", "λόγος ΛΌΓΟΣ Λόγος", "λόγος", true, false, [0..<10, 11..<21, 22..<32]),
        Probe("G4", "λόγος ΛΌΓΟΣ Λόγος", "λόγος", true, true, [0..<10, 11..<21, 22..<32]),
        Probe("T1", "I i İ ı ıI iİ", "i", false, false, [2..<3, 14..<15]),
        Probe("T1", "I i İ ı ıI iİ", "i", false, true, [2..<3]),
        Probe("T1", "I i İ ı ıI iİ", "i", true, false, [0..<1, 2..<3, 12..<13, 14..<15]),
        Probe("T1", "I i İ ı ıI iİ", "i", true, true, [0..<1, 2..<3]),
        Probe("T2", "I i İ ı", "I", false, false, [0..<1]),
        Probe("T2", "I i İ ı", "I", false, true, [0..<1]),
        Probe("T2", "I i İ ı", "I", true, false, [0..<1, 2..<3]),
        Probe("T2", "I i İ ı", "I", true, true, [0..<1, 2..<3]),
        Probe("T3", "I i İ ı", "İ", false, false, [4..<6]),
        Probe("T3", "I i İ ı", "İ", false, true, [4..<6]),
        Probe("T3", "I i İ ı", "İ", true, false, [4..<6]),
        Probe("T3", "I i İ ı", "İ", true, true, [4..<6]),
        Probe("T4", "I i İ ı", "ı", false, false, [7..<9]),
        Probe("T4", "I i İ ı", "ı", false, true, [7..<9]),
        Probe("T4", "I i İ ı", "ı", true, false, [7..<9]),
        Probe("T4", "I i İ ı", "ı", true, true, [7..<9]),
        Probe("Y1", "привет Привет ПРИВЕТ приветик", "привет", false, false, [0..<12, 39..<51]),
        Probe("Y1", "привет Привет ПРИВЕТ приветик", "привет", false, true, [0..<12]),
        Probe("Y1", "привет Привет ПРИВЕТ приветик", "привет", true, false, [0..<12, 13..<25, 26..<38, 39..<51]),
        Probe("Y1", "привет Привет ПРИВЕТ приветик", "привет", true, true, [0..<12, 13..<25, 26..<38]),
        Probe("C1", "cafe\u{301} café CAFÉ", "café", false, false, [7..<12]),
        Probe("C1", "cafe\u{301} café CAFÉ", "café", false, true, [7..<12]),
        Probe("C1", "cafe\u{301} café CAFÉ", "café", true, false, [7..<12, 13..<18]),
        Probe("C1", "cafe\u{301} café CAFÉ", "café", true, true, [7..<12, 13..<18]),
        Probe("C2", "cafe\u{301} café CAFÉ", "cafe\u{301}", false, false, [0..<6]),
        Probe("C2", "cafe\u{301} café CAFÉ", "cafe\u{301}", false, true, [0..<6]),
        Probe("C2", "cafe\u{301} café CAFÉ", "cafe\u{301}", true, false, [0..<6]),
        Probe("C2", "cafe\u{301} café CAFÉ", "cafe\u{301}", true, true, [0..<6]),
        Probe("C3", "cafe\u{301} café", "cafe", false, false, [0..<4]),
        Probe("C3", "cafe\u{301} café", "cafe", false, true, []),
        Probe("C3", "cafe\u{301} café", "cafe", true, false, [0..<4]),
        Probe("C3", "cafe\u{301} café", "cafe", true, true, []),
        Probe("D1", "a٣b ٣ x٣ ٣٣ ٣a", "٣", false, false, [1..<3, 5..<7, 9..<11, 12..<14, 14..<16, 17..<19]),
        Probe("D1", "a٣b ٣ x٣ ٣٣ ٣a", "٣", false, true, [5..<7]),
        Probe("D1", "a٣b ٣ x٣ ٣٣ ٣a", "٣", true, false, [1..<3, 5..<7, 9..<11, 12..<14, 14..<16, 17..<19]),
        Probe("D1", "a٣b ٣ x٣ ٣٣ ٣a", "٣", true, true, [5..<7]),
        Probe("F1", "ＡＢＣ ａｂｃ abc", "ａｂｃ", false, false, [10..<19]),
        Probe("F1", "ＡＢＣ ａｂｃ abc", "ａｂｃ", false, true, [10..<19]),
        Probe("F1", "ＡＢＣ ａｂｃ abc", "ａｂｃ", true, false, [0..<9, 10..<19]),
        Probe("F1", "ＡＢＣ ａｂｃ abc", "ａｂｃ", true, true, [0..<9, 10..<19]),
        Probe("F2", "ＡＢＣ ａｂｃ abc", "ABC", false, false, []),
        Probe("F2", "ＡＢＣ ａｂｃ abc", "ABC", false, true, []),
        Probe("F2", "ＡＢＣ ａｂｃ abc", "ABC", true, false, [20..<23]),
        Probe("F2", "ＡＢＣ ａｂｃ abc", "ABC", true, true, [20..<23]),
        Probe("J1", "日本語 日本 語日本語", "日本", false, false, [0..<6, 10..<16, 20..<26]),
        Probe("J1", "日本語 日本 語日本語", "日本", false, true, [10..<16]),
        Probe("J1", "日本語 日本 語日本語", "日本", true, false, [0..<6, 10..<16, 20..<26]),
        Probe("J1", "日本語 日本 語日本語", "日本", true, true, [10..<16]),
        Probe("M1", "a😀b 😀 😀😀", "😀", false, false, [1..<5, 7..<11, 12..<16, 16..<20]),
        Probe("M1", "a😀b 😀 😀😀", "😀", true, false, [1..<5, 7..<11, 12..<16, 16..<20]),
        Probe("U1", "foo_bar foo bar_ _foo foo_", "foo", false, false, [0..<3, 8..<11, 18..<21, 22..<25]),
        Probe("U1", "foo_bar foo bar_ _foo foo_", "foo", false, true, [8..<11]),
        Probe("U1", "foo_bar foo bar_ _foo foo_", "foo", true, false, [0..<3, 8..<11, 18..<21, 22..<25]),
        Probe("U1", "foo_bar foo bar_ _foo foo_", "foo", true, true, [8..<11]),
        Probe("U2", "foo_bar foo bar_ _foo foo_", "bar", false, false, [4..<7, 12..<15]),
        Probe("U2", "foo_bar foo bar_ _foo foo_", "bar", false, true, []),
        Probe("U2", "foo_bar foo bar_ _foo foo_", "bar", true, false, [4..<7, 12..<15]),
        Probe("U2", "foo_bar foo bar_ _foo foo_", "bar", true, true, []),
        Probe("U3", "foo_bar fooBar foobar", "foo", false, false, [0..<3, 8..<11, 15..<18]),
        Probe("U3", "foo_bar fooBar foobar", "foo", false, true, []),
        Probe("U3", "foo_bar fooBar foobar", "foo", true, false, [0..<3, 8..<11, 15..<18]),
        Probe("U3", "foo_bar fooBar foobar", "foo", true, true, []),
        Probe("P1", "it's don\u{2019}t l\u{2019}eau ʼn", "t", false, false, [1..<2, 11..<12]),
        Probe("P1", "it's don\u{2019}t l\u{2019}eau ʼn", "t", false, true, [11..<12]),
        Probe("P1", "it's don\u{2019}t l\u{2019}eau ʼn", "t", true, false, [1..<2, 11..<12]),
        Probe("P1", "it's don\u{2019}t l\u{2019}eau ʼn", "t", true, true, [11..<12]),
        Probe("P2", "it's don\u{2019}t", "don", false, false, [5..<8]),
        Probe("P2", "it's don\u{2019}t", "don", false, true, [5..<8]),
        Probe("P2", "it's don\u{2019}t", "don", true, false, [5..<8]),
        Probe("P2", "it's don\u{2019}t", "don", true, true, [5..<8]),
        Probe("P3", "ʼfoo fooʼ ʼfooʼ foo", "foo", false, false, [2..<5, 6..<9, 14..<17, 20..<23]),
        Probe("P3", "ʼfoo fooʼ ʼfooʼ foo", "foo", false, true, [20..<23]),
        Probe("P3", "ʼfoo fooʼ ʼfooʼ foo", "foo", true, false, [2..<5, 6..<9, 14..<17, 20..<23]),
        Probe("P3", "ʼfoo fooʼ ʼfooʼ foo", "foo", true, true, [20..<23]),
        Probe("K1", "K k \u{212A} ſ s S", "k", false, false, [2..<3]),
        Probe("K1", "K k \u{212A} ſ s S", "k", false, true, [2..<3]),
        Probe("K1", "K k \u{212A} ſ s S", "k", true, false, [0..<1, 2..<3, 4..<7]),
        Probe("K1", "K k \u{212A} ſ s S", "k", true, true, [0..<1, 2..<3, 4..<7]),
        Probe("K2", "K k \u{212A} ſ s S", "s", false, false, [11..<12]),
        Probe("K2", "K k \u{212A} ſ s S", "s", false, true, [11..<12]),
        Probe("K2", "K k \u{212A} ſ s S", "s", true, false, [8..<10, 11..<12, 13..<14]),
        Probe("K2", "K k \u{212A} ſ s S", "s", true, true, [8..<10, 11..<12, 13..<14]),
        Probe("W1", "é éa aé (é) -é-", "é", false, false, [0..<2, 3..<5, 8..<10, 12..<14, 17..<19]),
        Probe("W1", "é éa aé (é) -é-", "é", false, true, [0..<2, 12..<14, 17..<19]),
        Probe("W1", "é éa aé (é) -é-", "é", true, false, [0..<2, 3..<5, 8..<10, 12..<14, 17..<19]),
        Probe("W1", "é éa aé (é) -é-", "é", true, true, [0..<2, 12..<14, 17..<19]),
        Probe("W2", "ñandú año ñ", "ñ", false, false, [0..<2, 9..<11, 13..<15]),
        Probe("W2", "ñandú año ñ", "ñ", false, true, [13..<15]),
        Probe("W2", "ñandú año ñ", "ñ", true, false, [0..<2, 9..<11, 13..<15]),
        Probe("W2", "ñandú año ñ", "ñ", true, true, [13..<15]),
        Probe("W3", "über Über übermorgen", "über", false, false, [0..<5, 12..<17]),
        Probe("W3", "über Über übermorgen", "über", false, true, [0..<5]),
        Probe("W3", "über Über übermorgen", "über", true, false, [0..<5, 6..<11, 12..<17]),
        Probe("W3", "über Über übermorgen", "über", true, true, [0..<5, 6..<11]),
        Probe("W4", "x٣ ٣x ٣ ٣٣", "٣", false, false, [1..<3, 4..<6, 8..<10, 11..<13, 13..<15]),
        Probe("W4", "x٣ ٣x ٣ ٣٣", "٣", false, true, [8..<10]),
        Probe("W4", "x٣ ٣x ٣ ٣٣", "٣", true, false, [1..<3, 4..<6, 8..<10, 11..<13, 13..<15]),
        Probe("W4", "x٣ ٣x ٣ ٣٣", "٣", true, true, [8..<10]),
        Probe("W5", "a\u{301} á b", "a", false, false, [0..<1]),
        Probe("W5", "a\u{301} á b", "a", false, true, []),
        Probe("W5", "a\u{301} á b", "a", true, false, [0..<1]),
        Probe("W5", "a\u{301} á b", "a", true, true, []),
        Probe("W6", "un²deux 2² x²", "²", false, false, [2..<4, 10..<12, 14..<16]),
        Probe("W6", "un²deux 2² x²", "²", true, false, [2..<4, 10..<12, 14..<16]),
        Probe("W7", "ⅷ Ⅷ 5", "ⅷ", false, false, [0..<3]),
        Probe("W7", "ⅷ Ⅷ 5", "ⅷ", false, true, [0..<3]),
        Probe("W7", "ⅷ Ⅷ 5", "ⅷ", true, false, [0..<3, 4..<7]),
        Probe("W7", "ⅷ Ⅷ 5", "ⅷ", true, true, [0..<3, 4..<7]),
        Probe("W8", "a\u{200D}b a b", "a", false, false, [0..<1, 6..<7]),
        Probe("W8", "a\u{200D}b a b", "a", false, true, [6..<7]),
        Probe("W8", "a\u{200D}b a b", "a", true, false, [0..<1, 6..<7]),
        Probe("W8", "a\u{200D}b a b", "a", true, true, [6..<7]),
        Probe("Q1", "(foo) foo( (foo", "(foo", false, false, [0..<4, 11..<15]),
        Probe("Q1", "(foo) foo( (foo", "(foo", true, false, [0..<4, 11..<15]),
        Probe("Q2", "a.b a-b a.b", "a.b", false, false, [0..<3, 8..<11]),
        Probe("Q2", "a.b a-b a.b", "a.b", false, true, [0..<3, 8..<11]),
        Probe("Q2", "a.b a-b a.b", "a.b", true, false, [0..<3, 8..<11]),
        Probe("Q2", "a.b a-b a.b", "a.b", true, true, [0..<3, 8..<11]),
        Probe("L1", "FOO foo Foo", "foo", false, false, [4..<7]),
        Probe("L1", "FOO foo Foo", "foo", false, true, [4..<7]),
        Probe("L1", "FOO foo Foo", "foo", true, false, [0..<3, 4..<7, 8..<11]),
        Probe("L1", "FOO foo Foo", "foo", true, true, [0..<3, 4..<7, 8..<11]),
        Probe("Z1", "ǅ ǆ Ǆ ǈ", "ǆ", false, false, [3..<5]),
        Probe("Z1", "ǅ ǆ Ǆ ǈ", "ǆ", false, true, [3..<5]),
        Probe("Z1", "ǅ ǆ Ǆ ǈ", "ǆ", true, false, [0..<2, 3..<5, 6..<8]),
        Probe("Z1", "ǅ ǆ Ǆ ǈ", "ǆ", true, true, [0..<2, 3..<5, 6..<8]),
        Probe("Z2", "ΐ ΐ", "ΐ", false, false, [0..<2, 3..<5]),
        Probe("Z2", "ΐ ΐ", "ΐ", false, true, [0..<2, 3..<5]),
        Probe("Z2", "ΐ ΐ", "ΐ", true, false, [0..<2, 3..<5]),
        Probe("Z2", "ΐ ΐ", "ΐ", true, true, [0..<2, 3..<5]),
        Probe("Z3", "ǰ J̌", "ǰ", false, false, [0..<2]),
        Probe("Z3", "ǰ J̌", "ǰ", false, true, [0..<2]),
        Probe("Z3", "ǰ J̌", "ǰ", true, false, [0..<2, 3..<6]),
        Probe("Z3", "ǰ J̌", "ǰ", true, true, [0..<2, 3..<6]),
        Probe("R1", "İstanbul istanbul ISTANBUL", "istanbul", false, false, [10..<18]),
        Probe("R1", "İstanbul istanbul ISTANBUL", "istanbul", false, true, [10..<18]),
        Probe("R1", "İstanbul istanbul ISTANBUL", "istanbul", true, false, [10..<18, 19..<27]),
        Probe("R1", "İstanbul istanbul ISTANBUL", "istanbul", true, true, [10..<18, 19..<27]),
        Probe("H1", "ﬁ fi FI", "fi", false, false, [4..<6]),
        Probe("H1", "ﬁ fi FI", "fi", false, true, [4..<6]),
        Probe("H1", "ﬁ fi FI", "fi", true, false, [0..<3, 4..<6, 7..<9]),
        Probe("H1", "ﬁ fi FI", "fi", true, true, [0..<3, 4..<6, 7..<9]),
        Probe("H2", "ﬁ fi FI", "ﬁ", false, false, [0..<3]),
        Probe("H2", "ﬁ fi FI", "ﬁ", false, true, [0..<3]),
        Probe("H2", "ﬁ fi FI", "ﬁ", true, false, [0..<3, 4..<6, 7..<9]),
        Probe("H2", "ﬁ fi FI", "ﬁ", true, true, [0..<3, 4..<6, 7..<9]),
        Probe("O1", "ὈΔΥΣΣΕΎΣ ὀδυσσεύς", "ὀδυσσεύς", false, false, [18..<35]),
        Probe("O1", "ὈΔΥΣΣΕΎΣ ὀδυσσεύς", "ὀδυσσεύς", false, true, [18..<35]),
        Probe("O1", "ὈΔΥΣΣΕΎΣ ὀδυσσεύς", "ὀδυσσεύς", true, false, [0..<17, 18..<35]),
        Probe("O1", "ὈΔΥΣΣΕΎΣ ὀδυσσεύς", "ὀδυσσεύς", true, true, [0..<17, 18..<35]),
        Probe("B1", "ǉ Ǉ ǈ", "ǉ", false, false, [0..<2]),
        Probe("B1", "ǉ Ǉ ǈ", "ǉ", false, true, [0..<2]),
        Probe("B1", "ǉ Ǉ ǈ", "ǉ", true, false, [0..<2, 3..<5, 6..<8]),
        Probe("B1", "ǉ Ǉ ǈ", "ǉ", true, true, [0..<2, 3..<5, 6..<8])

]

/// The arms where `\b...\b` and `.wholeWord` differ (`CV-CB`): a query whose first or last scalar is not a word
/// scalar. ICU's `\b` is a boundary between a word and a non-word, so there it demands a word scalar beside the
/// match (`M1` `\b😀\b` matched only `a😀b`, 1..<5; `W6` `\b²\b` matched `un²deux`, 2..<4; `Q1` `\b\(foo\b` matched
/// nothing). `.wholeWord` means a match that touches no word scalar, as before, so these are MetalUI's ranges.
let nonWordEdgeCorpus: [Probe] = [
    Probe("M1", "a😀b 😀 😀😀", "😀", false, true, [7..<11, 12..<16, 16..<20]),
    Probe("M1", "a😀b 😀 😀😀", "😀", true, true, [7..<11, 12..<16, 16..<20]),
    Probe("W6", "un²deux 2² x²", "²", false, true, []),
    Probe("W6", "un²deux 2² x²", "²", true, true, []),
    Probe("Q1", "(foo) foo( (foo", "(foo", false, true, [0..<4, 11..<15]),
    Probe("Q1", "(foo) foo( (foo", "(foo", true, true, [0..<4, 11..<15])
]

@MainActor
@Suite struct UnicodeFindTests {
    @Test(arguments: nonWordEdgeCorpus) func aMatchThatTouchesNoWordScalarIsWholeWhateverItsEdgesAre(_ p: Probe) {
        #expect(CodeBuffer(p.text).snapshot().ranges(of: p.query, options: p.options) == p.expected)
    }

    @Test(arguments: probeCorpus) func theRangesAreTheRegularExpressionsOnTheProbeCorpus(_ p: Probe) {
        #expect(CodeBuffer(p.text).snapshot().ranges(of: p.query, options: p.options) == p.expected)
    }

    /// `limit` caps the folded scan as the byte scan: the first matches in order, none for 0.
    @Test func theLimitCapsAFoldedSearch() {
        let snap = CodeBuffer("é É é É é").snapshot()
        #expect(snap.ranges(of: "é", options: .caseInsensitive).count == 5)
        #expect(snap.ranges(of: "É", options: .caseInsensitive, limit: 2) == [0..<2, 3..<5])
        #expect(snap.ranges(of: "é", options: .caseInsensitive, limit: 0).isEmpty)
        #expect(snap.ranges(of: "é", options: [.caseInsensitive, .wholeWord], limit: 3) == [0..<2, 3..<5, 6..<8])
    }

    /// A folded text of 24,000 scalars spans many rope chunks, so a multi-byte scalar and a match are cut by a
    /// chunk edge somewhere; every match agrees with a reference that tries each scalar boundary. **Mutation:**
    /// the matcher reset at each slice (`matcher = ScalarMatcher(q)` in the closure) loses the matches a chunk cuts.
    @Test func foldedMatchesAcrossChunkBoundariesAgreeWithAReference() {
        var rng = SplitMix64(seed: 471)
        let pool = ["ß", "ss", "SS", "ẞ", "é", "É", "e\u{301}", "σ", "ς", "Σ", "ﬁ", "fi", " ", "x", "_", "日", "😀", "İ", "i", "K", "k", "\u{212A}", "ſ", "s", "\n"]
        let text = (0..<24_000).map { _ in pool[Int(rng.next() % UInt64(pool.count))] }.joined()
        let snap = CodeBuffer(text).snapshot()
        for (query, whole) in [("ss", false), ("ß", false), ("fi", true), ("σ", false), ("é", true), ("kss", false), ("İ", false), ("e\u{301}", false), ("ſs", false)] {
            let options: CodeFindOptions = whole ? [.caseInsensitive, .wholeWord] : [.caseInsensitive]
            #expect(snap.ranges(of: query, options: options) == referenceFold(text, query, whole: whole), "\(query) whole \(whole)")
        }
        #expect(snap.ranges(of: "ss", options: .caseInsensitive).count > 100)
    }

    /// `firstRange` wraps with a window long enough for a folded match that straddles `from`.
    @Test func aFoldedMatchStraddlingTheStartOfTheSearchIsFoundOnTheWrap() {
        let snap = CodeBuffer("abßc").snapshot()
        #expect(snap.firstRange(of: "BSS", options: .caseInsensitive, from: 2) == 1..<4)
        #expect(snap.firstRange(of: "SS", options: .caseInsensitive, from: 4) == 2..<4)
        #expect(snap.firstRange(of: "ss", options: .caseInsensitive, from: 0) == 2..<4)
        #expect(snap.firstRange(of: "ss", options: [.caseInsensitive, .wholeWord], from: 0) == nil)
        // The match covers more bytes than the query has, so the wrap window must be longer than the query.
        #expect(CodeBuffer("aẞb").snapshot().firstRange(of: "ASS", options: .caseInsensitive, from: 1) == 0..<4)
    }

    /// A match starts on the first folded scalar of a text scalar and ends on the last: `s` is not half of `ß`.
    @Test func aMatchNeverCutsAFoldedScalar() {
        #expect(CodeBuffer("ß").snapshot().ranges(of: "s", options: .caseInsensitive).isEmpty)
        #expect(CodeBuffer("aßb").snapshot().ranges(of: "sb", options: .caseInsensitive).isEmpty)
        #expect(CodeBuffer("aßb").snapshot().ranges(of: "as", options: .caseInsensitive).isEmpty)
        #expect(CodeBuffer("aßb").snapshot().ranges(of: "ass", options: .caseInsensitive) == [0..<3])
        #expect(CodeBuffer("sß").snapshot().ranges(of: "sss", options: .caseInsensitive) == [0..<3])
    }

    /// The word ⌘D selects and the word its whole-word search recognises are one rule (`CV-CB`).
    @Test(arguments: [
        ("über übermorgen", 2, 0..<5), ("über übermorgen", 6, 6..<17), ("caf\u{E9}s x", 0, 0..<6),
        ("cafe\u{301} x", 4, 0..<6), ("a\u{200D}b", 1, 0..<5), ("foo’bar", 1, 0..<3), ("foo’bar", 6, 6..<9),
        ("x٣y ٣", 7, 5..<7), ("日本語 x", 3, 0..<9), ("un²deux", 2, 0..<2), ("😀 x", 0, nil), ("a — b", 2, nil), ("ʼn", 0, 0..<3)
    ]) func theWordAtAScalarIsTheFindEnginesWord(_ text: String, _ offset: Int, _ expected: Range<Int>?) {
        #expect(CodeBuffer(text).snapshot().wordRange(at: offset) == expected)
    }

    /// ⌘D, skip and select all over non-ASCII words: a word is a run of word scalars, a search is exact and whole
    /// word. **Mutation:** `wordRange` back on "any byte at or above 0x80" selects `foo’bar` and a lone emoji.
    @Test func theSelectionHelpersTakeUnicodeWords() {
        var buffers: [CodeBuffer] = []
        func state(_ text: String, caret: Int) -> CodeSelectionState {
            let buffer = CodeBuffer(text)
            buffers.append(buffer)
            let s = buffer.selectionState
            s.setSelections([CodeSelection(anchor: caret, head: caret)], primary: 0)
            return s
        }
        defer { withExtendedLifetime(buffers) {} }
        let a = state("über übermorgen über", caret: 2)
        #expect(a.addNextOccurrence() && a.addNextOccurrence())
        #expect(a.selections.map(\.range) == [0..<5, 18..<23])
        let b = state("foo’bar foo", caret: 1)
        #expect(b.addNextOccurrence() && b.addNextOccurrence())
        #expect(b.selections.map(\.range) == [0..<3, 10..<13])
        let c = state("😀 x 😀", caret: 0)
        #expect(c.addNextOccurrence())
        #expect(c.selections.map(\.range) == [0..<0])
        let d = state("Ünï ünï Ünï Ünï", caret: 0)
        #expect(d.selectAllOccurrences())
        #expect(d.selections.map(\.range) == [0..<5, 12..<17, 18..<23])
        let e = state("ǅ x ǅ", caret: 0)
        e.setSelections([CodeSelection(anchor: 0, head: 2)], primary: 0)
        #expect(e.addNextOccurrence())
        #expect(e.selections.map(\.range) == [0..<2, 5..<7])
    }
}

/// A reference for a folded search: try every scalar boundary and the one end whose folded scalars equal the
/// query's, leftmost, not overlapping, whole word when asked (`CV-CB`).
private func referenceFold(_ text: String, _ query: String, whole: Bool) -> [Range<Int>] {
    func folded(_ v: UInt32) -> [UInt32] { var out: [UInt32] = []; CodeFolding.fold(v) { out.append($0) }; return out }
    let q = query.unicodeScalars.flatMap { folded($0.value) }
    let scalars = Array(text.unicodeScalars)
    var offsets = [0]
    var total = 0
    for s in scalars { total += String(s).utf8.count; offsets.append(total) }
    var out: [Range<Int>] = []
    var i = 0
    while i < scalars.count {
        var elements: [UInt32] = []
        var j = i
        while j < scalars.count && elements.count < q.count { elements += folded(scalars[j].value); j += 1 }
        if elements == q,
           !whole || ((i == 0 || !CodeFolding.isWord(scalars[i - 1].value)) && (j == scalars.count || !CodeFolding.isWord(scalars[j].value))) {
            out.append(offsets[i]..<offsets[j])
            i = j
        } else { i += 1 }
    }
    return out
}

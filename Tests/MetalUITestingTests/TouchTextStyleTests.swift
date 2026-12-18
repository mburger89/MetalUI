import Foundation
@testable import MetalUI
import MetalUICore
import MetalUIPlatform
import MetalUITesting
import MetalUITestSupport
import MetalUITextSystem
import Testing

// `UC-C`: on a touch window the eleven text styles take iOS's point sizes, one column per Dynamic Type size
// (`docs/probes/swiftui-ios-text-styles.swift`, `IOS-F1`), and the default font is `.body` whatever the control size
// (`IOS-F3`). Each test names the mutation that reddens it.

private func touch(_ size: PlatformInterfaceTraits.TextSize = .large) -> PlatformInterfaceTraits {
    PlatformInterfaceTraits(idiom: .touch, isHorizontallyCompact: false, textSize: size)
}

private func touchEnvironment(_ size: DynamicTypeSize = .large) -> EnvironmentValues {
    var environment = EnvironmentValues()
    environment.stampInterfaceTraits(touch())
    environment.dynamicTypeSize = size
    return environment
}

private let styles: [Font] = [.largeTitle, .title, .title2, .title3, .headline, .subheadline, .body, .callout, .footnote, .caption, .caption2]

private func size(of font: Font, in environment: EnvironmentValues) -> Double {
    resolveTextStyle(TextStyleRequest(font: .explicit(font)), in: environment).descriptor.size
}

/// The measured table, written out again from the probe's output (largeTitle, title, title2, title3, headline, subheadline,
/// body, callout, footnote, caption, caption2).
private let measured: [(DynamicTypeSize, [Double])] = [
    (.xSmall, [31, 25, 19, 17, 14, 12, 14, 13, 12, 11, 11]),
    (.small, [32, 26, 20, 18, 15, 13, 15, 14, 12, 11, 11]),
    (.medium, [33, 27, 21, 19, 16, 14, 16, 15, 12, 11, 11]),
    (.large, [34, 28, 22, 20, 17, 15, 17, 16, 13, 12, 11]),
    (.xLarge, [36, 30, 24, 22, 19, 17, 19, 18, 15, 14, 13]),
    (.xxLarge, [38, 32, 26, 24, 21, 19, 21, 20, 17, 16, 15]),
    (.xxxLarge, [40, 34, 28, 26, 23, 21, 23, 22, 19, 18, 17]),
    (.accessibility1, [44, 38, 34, 31, 28, 25, 28, 26, 23, 22, 20]),
    (.accessibility2, [48, 43, 39, 37, 33, 30, 33, 32, 27, 26, 24]),
    (.accessibility3, [52, 48, 44, 43, 40, 36, 40, 38, 33, 32, 29]),
    (.accessibility4, [56, 53, 50, 49, 47, 42, 47, 44, 38, 37, 34]),
    (.accessibility5, [60, 58, 56, 55, 53, 49, 53, 51, 44, 43, 40])
]

/// **Every style at every size is the measured table** (132 values, `IOS-F1`). Mutation: swap two columns of
/// `TouchTextStyles.sizes` (the footnote and caption columns) and 12 rows go red.
@Test func everyStyleAtEverySizeIsTheMeasuredTable() {
    #expect(DynamicTypeSize.allCases.count == measured.count)
    for (dynamicSize, row) in measured {
        let environment = touchEnvironment(dynamicSize)
        for (font, expected) in zip(styles, row) {
            #expect(size(of: font, in: environment) == expected, "\(font) at \(dynamicSize)")
        }
    }
}

/// **The default font is `.body` at every control size**, as SwiftUI's iOS is (`IOS-F3`); a desktop window keeps 9, 11 and 13.
/// Mutation: call `defaultFont(for:)` on touch.
@Test func theDefaultFontIsBodyAtEveryControlSize() {
    for controlSize in ControlSize.allCases {
        var environment = touchEnvironment()
        environment.controlSize = controlSize
        #expect(resolveTextStyle(TextStyleRequest(), in: environment).descriptor.size == 17, "\(controlSize)")
        #expect(resolveTextStyle(TextStyleRequest(font: .defaultFont), in: environment).descriptor.size == 17, "\(controlSize)")
    }
    var desktop = EnvironmentValues()
    desktop.controlSize = .small
    #expect(resolveTextStyle(TextStyleRequest(), in: desktop).descriptor.size == 11)
    var large = touchEnvironment(.accessibility5)
    large.controlSize = .mini
    #expect(resolveTextStyle(TextStyleRequest(), in: large).descriptor.size == 53, "the default font scales with Dynamic Type")
}

/// **`.system(size:)` and `.custom(_:size:)` do not scale**, as SwiftUI's `.system(size:)` does not (`IOS-F2`); `.custom` stays
/// fixed where SwiftUI scales it (divergence 1176). Mutation: scale a system font by the body column.
@Test func anExplicitSizeDoesNotScale() {
    for dynamicSize in [DynamicTypeSize.xSmall, .large, .accessibility5] {
        let environment = touchEnvironment(dynamicSize)
        #expect(size(of: .system(size: 13), in: environment) == 13, "system at \(dynamicSize)")
        #expect(size(of: .custom("Menlo", size: 13), in: environment) == 13, "custom at \(dynamicSize)")
    }
    // An environment font that is a size, and one that is a style, over the default.
    var sized = touchEnvironment(.accessibility3)
    sized.font = .system(size: 12)
    #expect(resolveTextStyle(TextStyleRequest(), in: sized).descriptor.size == 12)
    sized.font = .footnote
    #expect(resolveTextStyle(TextStyleRequest(), in: sized).descriptor.size == 33)
}

/// **A headline is semibold unless it names a weight; the other styles are regular; design and italic are kept** (`IOS-F5`).
/// Mutation: leave the macOS `.bold` on `.headline`.
@Test func aHeadlineIsSemiboldAndItsOwnWeightWins() {
    let environment = touchEnvironment()
    func descriptor(_ font: Font) -> FontDescriptor {
        resolveTextStyle(TextStyleRequest(font: .explicit(font)), in: environment).descriptor
    }
    #expect(descriptor(.headline).weight == Font.Weight.semibold.value)
    #expect(descriptor(.headline.weight(.light)).weight == Font.Weight.light.value)
    #expect(descriptor(.body).weight == nil)
    #expect(descriptor(.caption2).weight == nil, "caption2 is regular on iOS (macOS's is medium)")
    let styled = descriptor(.system(.headline, design: .serif).italic())
    #expect(styled.design == .serif && styled.italic && styled.size == 17)
    // `fontWeight` over a headline still wins.
    var weighted = environment
    weighted.fontWeight = .black
    #expect(resolveTextStyle(TextStyleRequest(font: .explicit(.headline)), in: weighted).descriptor.weight == Font.Weight.black.value)
}

/// **A desktop window ignores the table and `dynamicTypeSize`**: the macOS sizes, whatever the size (`TE-E`). Mutation: resolve
/// the touch font whatever the idiom.
@Test func theDesktopTableIsUntouched() {
    var environment = EnvironmentValues()
    environment.dynamicTypeSize = .accessibility5
    let macOS: [Double] = [26, 22, 17, 15, 13, 11, 13, 12, 10, 10, 10]
    for (font, expected) in zip(styles, macOS) { #expect(size(of: font, in: environment) == expected, "\(font)") }
    #expect(resolveTextStyle(TextStyleRequest(font: .explicit(.headline)), in: environment).descriptor.weight == Font.Weight.bold.value)
    #expect(resolveTextStyle(TextStyleRequest(), in: environment).descriptor.size == 13)
}

private struct SizedReader: Component, Equatable {
    var content: some ElementGroup { Text("Sized body") }
}

/// **A text is laid out at the touch size, the same box a hand-written 17 point font gives on a desktop window**, and a symbol
/// follows its text style. Mutation: the layout path resolves with the desktop default font.
@Test @MainActor func aTouchTextIsLaidOutAtTheTableSize() throws {
    let touchWindow = try harnessWindow(options: .init(interfaceTraits: touch())) {
        VStack(spacing: 0) { Text("Sized body"); Text("Title two").font(.title2); Image(systemName: "star").id("star") }
    }
    let desktopWindow = try harnessWindow {
        VStack(spacing: 0) {
            Text("Sized body").font(.system(size: 17))
            Text("Title two").font(.system(size: 22))
            Image(systemName: "star").font(.system(size: 17)).id("star")
        }
    }
    for label in ["Sized body", "Title two"] {
        let onTouch = try touchWindow.element(label: label).frame, onDesktop = try desktopWindow.element(label: label).frame
        #expect(onTouch.size == onDesktop.size, "\(label): \(onTouch.size) against \(onDesktop.size)")
    }
    let bodyWide = try touchWindow.element(label: "Sized body").frame.size.width
    let macWindow = try harnessWindow { VStack(spacing: 0) { Text("Sized body") } }
    #expect(bodyWide > (try macWindow.element(label: "Sized body").frame.size.width) * 1.2)
}

/// **A system text size change re-lays out text under an `.equatable()` occurrence.** Mutation: `touchFont` reads
/// `.large` instead of the environment's size.
@Test @MainActor func aTextSizeChangeRelaysOutRetainedText() throws {
    let w = try harnessWindow(options: .init(interfaceTraits: touch())) { VStack(spacing: 0) { SizedReader().equatable() } }
    for _ in 0..<4 { w.window.setNeedsRedraw(); w.tick() }
    let before = try w.element(label: "Sized body").frame.size
    w.setInterfaceTraits(touch(.accessibility3))
    let after = try w.element(label: "Sized body").frame.size
    #expect(after.width.value > before.width.value * 2 && after.height.value > before.height.value * 2,
            "\(before) became \(after): 17 became 40 points")
    w.setInterfaceTraits(touch())
    #expect(try w.element(label: "Sized body").frame.size == before)
}

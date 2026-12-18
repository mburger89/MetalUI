#if os(iOS)
import Testing
import UIKit
import MetalUIPlatform
@testable import MetalUIUIKit

@Suite @MainActor struct InterfaceTraitsTests {
    /// **A UIKit window reports touch traits (`UC-A`).** Mutation: answer `.desktop`, or drop the content-size mapping.
    @Test func theWindowReportsTouchTraits() throws {
        let w = try UIKitTestSupport.window(points: CGSize(width: 390, height: 844), scale: 3)
        #expect(w.interfaceTraits.idiom == .touch)
        #expect(UIKitWindow.textSize(of: .extraSmall) == .xSmall)
        #expect(UIKitWindow.textSize(of: .large) == .large)
        #expect(UIKitWindow.textSize(of: .accessibilityExtraExtraExtraLarge) == .accessibility5)
        #expect(UIKitWindow.textSize(of: .unspecified) == .large)
    }

    /// **A size-class change is reported once it happens (`UC-A`).** Mutation: drop `UITraitHorizontalSizeClass` from the list.
    @Test func aSizeClassChangeIsReported() throws {
        let w = try UIKitTestSupport.window(points: CGSize(width: 390, height: 844), scale: 3)
        let host = try #require(w.hostView.window)
        host.traitOverrides.horizontalSizeClass = .regular   // a bare test window starts compact; settle on regular first
        host.layoutIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        #expect(!w.interfaceTraits.isHorizontallyCompact)
        var reported: [PlatformInterfaceTraits] = []
        w.onInterfaceTraitsChange = { reported.append($0) }
        host.traitOverrides.horizontalSizeClass = .compact
        host.layoutIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))   // trait observers run on UIKit's own pass
        #expect(reported.last?.isHorizontallyCompact == true)
        #expect(w.interfaceTraits.isHorizontallyCompact)
        host.traitOverrides.horizontalSizeClass = .regular
        host.layoutIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        #expect(reported.last?.isHorizontallyCompact == false)
        #expect(reported.count == 2)
    }

    /// **A text-size change is reported (`UC-A`).** Mutation: drop `UITraitPreferredContentSizeCategory` from the list.
    @Test func aTextSizeChangeIsReported() throws {
        let w = try UIKitTestSupport.window(points: CGSize(width: 390, height: 844), scale: 3)
        let host = try #require(w.hostView.window)
        var reported: [PlatformInterfaceTraits] = []
        w.onInterfaceTraitsChange = { reported.append($0) }
        host.traitOverrides.preferredContentSizeCategory = .accessibilityExtraLarge
        host.layoutIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))   // trait observers run on UIKit's own pass
        #expect(reported.last?.textSize == .accessibility3)
    }
}
#endif

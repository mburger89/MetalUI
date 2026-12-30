import Foundation
@testable import MetalUI
import MetalUITesting
import Testing

// Record 550 (`AS-Z`): an app under test names a sender through `HeadlessPlatform`, parked batches included.

@Test @MainActor func theHeadlessPlatformDeliversAnOpenWithItsSender() throws {
    let platform = HeadlessPlatform()
    let finder = OpenSender(bundleIdentifier: "com.apple.finder", name: "Finder", bundleURL: nil,
                            isCurrentApplication: false)
    var seen: [OpenSender?] = []
    platform.simulateOpenURLs(["file:///tmp/a"], sender: finder)
    platform.simulateOpenURLs(["file:///tmp/b"])
    platform.onOpenURLs = { _ in seen.append(platform.openSender) }
    platform.simulateOpenURLs(["file:///tmp/c"], sender: finder)
    #expect(seen == [finder, nil, finder], "\(seen)")
    #expect(platform.openSender == nil, "only during the call")
}

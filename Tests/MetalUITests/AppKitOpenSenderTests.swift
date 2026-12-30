#if os(macOS)
import AppKit
import Foundation
import Metal
import Testing
import MetalUIPlatform
@testable import MetalUIAppKit

// Record 550 (`AS-Z`): the AppKit side of `Platform.openSender`. No test opens anything.

private let chat = OpenSender(bundleIdentifier: "com.example.chat", name: "Chat", bundleURL: nil,
                              isCurrentApplication: false)

/// The sender is read once per delivery, inside `application(_:open:)`, kept with a parked batch, and answered only
/// while the handler runs. Mutations: read at hand-over instead of delivery; not parked; not cleared afterwards.
@MainActor
@Test func theDelegateReadsTheSenderAtDeliveryAndKeepsItWithAParkedBatch() throws {
    let delegate = AppKitApplicationDelegate()
    var senders: [OpenSender?] = [chat, nil, chat]
    var reads = 0
    delegate.readOpenSender = {
        reads += 1
        return senders.isEmpty ? nil : senders.removeFirst()
    }
    let url = try #require(URL(string: "metalcreator://x"))
    delegate.application(NSApplication.shared, open: [url])
    delegate.application(NSApplication.shared, open: [url])
    #expect(reads == 2, "read at delivery, before any handler: \(reads)")
    var seen: [OpenSender?] = []
    delegate.onOpenURLs = { _ in seen.append(delegate.openSender) }
    #expect(seen == [chat, nil], "each parked batch its own: \(seen)")
    #expect(delegate.openSender == nil, "cleared after the handler")
    delegate.application(NSApplication.shared, open: [url])
    #expect(reads == 3 && seen == [chat, nil, chat], "\(seen)")
    #expect(delegate.openSender == nil)
    delegate.application(NSApplication.shared, open: [])
    #expect(reads == 3, "no URLs, no read")
}

/// A sender is named only for a PID that is a running application: none for no PID, 0 or a process that has ended;
/// this application is marked. Mutations: a sender made from any PID; the self mark dropped.
@MainActor
@Test func aSenderIsNamedOnlyForARunningApplication() throws {
    #expect(AppKitApplicationDelegate.openSender(senderPID: nil) == nil)
    #expect(AppKitApplicationDelegate.openSender(senderPID: 0) == nil)
    let ended = try Process.run(URL(fileURLWithPath: "/usr/bin/true"), arguments: [])
    ended.waitUntilExit()
    #expect(AppKitApplicationDelegate.openSender(senderPID: ended.processIdentifier) == nil)
    let own = try #require(AppKitApplicationDelegate.openSender(
        senderPID: ProcessInfo.processInfo.processIdentifier))
    #expect(own.isCurrentApplication)
    let other = try #require(NSWorkspace.shared.runningApplications.first {
        $0.bundleIdentifier != nil && $0.bundleURL != nil && $0.processIdentifier != getpid()
    })
    let named = try #require(AppKitApplicationDelegate.openSender(senderPID: other.processIdentifier))
    #expect(named == OpenSender(bundleIdentifier: other.bundleIdentifier, name: other.localizedName,
                                bundleURL: other.bundleURL, isCurrentApplication: false))
}

/// The PID is `keySenderPIDAttr` and nothing else: no other attribute is asked for, and with none there is no
/// sender. A test cannot set that attribute on an event (it is read-only), so the reader is given the lookup.
/// Mutation: another keyword, or a `keyAddressAttr` fallback.
@MainActor
@Test func theSenderPIDIsReadFromTheEventsSenderPIDAttribute() {
    var asked: [AEKeyword] = []
    let pid = AppKitApplicationDelegate.senderPID {
        asked.append($0)
        return NSAppleEventDescriptor(int32: 4321)
    }
    #expect(pid == 4321 && asked == [AEKeyword(keySenderPIDAttr)], "\(asked)")
    asked = []
    let absent = AppKitApplicationDelegate.senderPID {
        asked.append($0)
        return nil
    }
    #expect(absent == nil && asked == [AEKeyword(keySenderPIDAttr)], "no fallback: \(asked)")
    #expect(AppKitApplicationDelegate().readOpenSender() == nil, "no current event, no sender")
}
#endif

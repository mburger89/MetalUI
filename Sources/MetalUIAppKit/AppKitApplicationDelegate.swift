#if os(macOS)
import AppKit
import MetalUIPlatform

/// `AppKitPlatform`'s `NSApplicationDelegate` (rulings `AS-C` item 7, `AS-G`
/// item 5): it answers `applicationShouldTerminate(_:)` from the platform's
/// `onTerminateRequest` and hands `application(_:open:)`'s URLs to
/// `onOpenURLs`, parking them until a handler is set. Owned by the platform
/// (`NSApp.delegate` is weak) and installed as `NSApp.delegate` by
/// ``AppKitPlatform/run()`` — never in a test process, which does not call
/// `run()`; a test drives it directly.
@MainActor
final class AppKitApplicationDelegate: NSObject, NSApplicationDelegate {
    /// The platform's ``Platform/onTerminateRequest``.
    var onTerminateRequest: (() -> CloseRequestReply)?

    /// Set by ``terminate()``: the termination that follows was approved by
    /// `App`, so `applicationShouldTerminate(_:)` answers `.terminateNow`
    /// without asking.
    private(set) var terminationApproved = false

    /// Ends the application — `NSApp.terminate(nil)` in production; a test
    /// injects a recorder so the test process survives.
    var terminator: @MainActor () -> Void = { NSApplication.shared.terminate(nil) }

    /// Answers a `.terminateLater` — `NSApp.reply(toApplicationShouldTerminate:)`
    /// in production; injectable for the same reason.
    var terminateReplier: @MainActor (Bool) -> Void = { NSApplication.shared.reply(toApplicationShouldTerminate: $0) }

    /// URL strings that arrived before ``onOpenURLs`` was set, in order, each batch with its sender.
    private var parkedURLs: [(urls: [String], sender: OpenSender?)] = []

    /// The sender of the batch ``onOpenURLs`` is being given (`AS-Z`); `nil` outside that call.
    private(set) var openSender: OpenSender?

    /// Who sent the open being delivered; read inside `application(_:open:)` only, where the event is current.
    /// Replaceable so a test names a sender without an Apple event.
    var readOpenSender: @MainActor () -> OpenSender? = {
        let event = NSAppleEventManager.shared().currentAppleEvent
        return AppKitApplicationDelegate.openSender(
            senderPID: AppKitApplicationDelegate.senderPID { event?.attributeDescriptor(forKeyword: $0) })
    }

    /// The event's `keySenderPIDAttr`, read through `attribute`, and nothing else (probe `appkit-open-event-sender.swift`: the address
    /// attributes name the same process).
    static func senderPID(reading attribute: (AEKeyword) -> NSAppleEventDescriptor?) -> pid_t? {
        attribute(AEKeyword(keySenderPIDAttr))?.int32Value
    }

    /// The running application with `senderPID`, or `nil`: the sender may have ended (`/usr/bin/open` at a cold
    /// launch), and a sender is never guessed.
    static func openSender(senderPID: pid_t?) -> OpenSender? {
        guard let pid = senderPID, pid > 0 else { return nil }
        let own = pid == ProcessInfo.processInfo.processIdentifier
        guard let app = own ? NSRunningApplication.current : NSRunningApplication(processIdentifier: pid) else {
            return nil
        }
        return OpenSender(bundleIdentifier: app.bundleIdentifier, name: app.localizedName,
                          bundleURL: app.bundleURL, isCurrentApplication: own)
    }

    /// The platform's ``Platform/onOpenURLs``; assigning a handler delivers
    /// the parked URLs to it, each batch once.
    var onOpenURLs: (([String]) -> Void)? {
        didSet {
            guard let onOpenURLs, !parkedURLs.isEmpty else { return }
            let parked = parkedURLs
            parkedURLs = []
            for batch in parked { deliver(batch.urls, from: batch.sender, to: onOpenURLs) }
        }
    }

    /// ⌘Q, Quit, a logout or shutdown, and ``terminate()``'s own call: the
    /// handler's `.now`/`.cancel`/`.later` as AppKit's
    /// `.terminateNow`/`.terminateCancel`/`.terminateLater`, `nil` answering
    /// `.terminateNow`; an approved termination is not asked about. Pinned by
    /// `appKitApplicationDelegateMapsTheTerminateReply`.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if terminationApproved { return .terminateNow }
        switch onTerminateRequest?() ?? .now {
        case .now: return .terminateNow
        case .cancel: return .terminateCancel
        case .later:
            terminateLaterPending = true
            return .terminateLater
        }
    }

    /// Documents and URLs the system asks the application to open: a Finder
    /// double-click, `open -a`, a drop on the Dock icon, Open Recent, a URL
    /// scheme (the bundle declares `CFBundleDocumentTypes`/`CFBundleURLTypes`,
    /// `docs/packaging.md`). Delivered as `absoluteString`s, in order, or
    /// parked. Pinned by `appKitOpenURLsReachOnOpenURLsAndParkUntilAHandler`.
    func application(_ application: NSApplication, open urls: [URL]) {
        let strings = urls.map(\.absoluteString)
        guard !strings.isEmpty else { return }
        let sender = readOpenSender()
        if let onOpenURLs {
            deliver(strings, from: sender, to: onOpenURLs)
        } else {
            parkedURLs.append((strings, sender))
        }
    }

    private func deliver(_ urls: [String], from sender: OpenSender?, to handler: ([String]) -> Void) {
        let outer = openSender
        openSender = sender
        handler(urls)
        openSender = outer
    }

    /// The platform's ``Platform/onReopen`` (`AS-W`).
    var onReopen: ((Bool) -> Void)?

    /// A Dock-icon click, a Finder open or `open -a` of the running app:
    /// hands the flag to ``onReopen`` and answers `true`, AppKit's own answer
    /// when the method is absent — measured (probe
    /// `appkit-activation-policy-reopen.swift`): with no visible window
    /// `true` and `false` do the same for a non-document app (nothing), and
    /// with a minimised window (a visible one: the flag is `true`) `true`
    /// brings it back and `false` leaves it, so `true` keeps today's
    /// behaviour. Pinned by `appKitReopenReachesOnReopenAndAnswersTrue`.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        onReopen?(flag)
        return true
    }

    /// Whether a `.terminateLater` awaits its reply.
    private(set) var terminateLaterPending = false

    /// Answers the pending `.terminateLater` (ruling `AS-C` item 6); with
    /// none pending it does nothing — AppKit's reply outside a pending
    /// termination is not called.
    func replyToTerminateRequest(_ shouldTerminate: Bool) {
        guard terminateLaterPending else { return }
        terminateLaterPending = false
        terminateReplier(shouldTerminate)
    }

    /// Ends the application asking nobody: the approval first, then
    /// `NSApp.terminate(nil)`. Pinned by `appKitTerminateIsApprovedAndAsksNobody`.
    func terminate() {
        terminationApproved = true
        terminator()
    }
}
#endif

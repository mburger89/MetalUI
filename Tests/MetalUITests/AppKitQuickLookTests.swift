import MetalUITestSupport
import Testing
import Foundation
import Metal
import AppKit
import Quartz
import CoreGraphics
import MetalUICore
import MetalUIRender
@testable import MetalUIPlatform
@testable import MetalUIAppKit

// Quick Look on AppKit (ruling `SV-BD`, record 512). A real `AppKitPlatform` window: the content view answers the
// responder chain's `QLPreviewPanelController` questions while a preview is requested and hands the panel its items;
// one test opens the real shared `QLPreviewPanel` (an unordered host window, nothing keyed).

private func px(_ v: Float) -> Pixels { Pixels(v) }
private func sessionFlag(_ key: String) -> Bool {
    (CGSessionCopyCurrentDictionary() as? [String: Any])?[key] as? Bool ?? false
}
private let canOpenWindows = sessionFlag("kCGSSessionOnConsoleKey")
private let canShowPanel = canOpenWindows && !sessionFlag("CGSSessionScreenIsLocked")

@MainActor private final class ConstantSignal: AccessibilityClientSignal {
    func observe(_ handler: @escaping @MainActor (Bool) -> Void) { handler(false) }
}

@MainActor private final class Log { var events: [InputEvent] = [] }

@MainActor private func turns(until done: () -> Bool) -> Bool {
    for _ in 0..<200 {
        if done() { return true }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.005))
    }
    return done()
}

@MainActor private func hostWindow() throws -> (AppKitWindow, NSWindow, Log) {
    let device = try #require(MTLCreateSystemDefaultDevice(), "no Metal device; run on macOS hardware")
    installAppKitEventSignal()
    let platform = AppKitPlatform(device: device, accessibilitySignal: { ConstantSignal() })
    let platformWindow = try platform.openWindow(title: "QuickLook \(UUID().uuidString)",
                                                 size: Size(width: px(300), height: px(200)))
    let appKit = try #require(platformWindow as? AppKitWindow)
    let log = Log()
    appKit.onInput = { event in log.events.append(event); return true }
    return (appKit, try #require(appKit.hostView.window), log)
}

private let urlA = URL(fileURLWithPath: "/tmp/ql-a.txt")
private let urlB = URL(fileURLWithPath: "/tmp/ql-b.txt")

@MainActor private func quickLookEvents(_ log: Log) -> [QuickLookEvent] {
    log.events.compactMap { if case .quickLook(let e) = $0 { e } else { nil } }
}

/// The content view answers the responder chain only while a preview is requested, and hands the panel its items.
/// Mutation: `acceptsPreviewPanelControl` answers `true` always; the data source returns the wrong index's item.
@MainActor @Test(.enabled(if: canOpenWindows, "needs a window-server session"))
func theContentViewAnswersThePanelControlQuestionsPerState() throws {
    let (appKit, nsWindow, _) = try hostWindow()
    defer { nsWindow.close() }
    let container = try #require(nsWindow.contentView as? HostContainerView)
    #expect(!container.acceptsPreviewPanelControl(nil), "no preview requested")
    let control = AppKitQuickLook(PlatformQuickLook(urls: [urlA, urlB], index: 1)) { _ in }
    container.quickLookControl = control
    #expect(container.acceptsPreviewPanelControl(nil))
    #expect(control.numberOfPreviewItems(in: nil) == 2)
    #expect((control.previewPanel(nil, previewItemAt: 1) as? NSURL) as URL? == urlB)
    #expect(control.previewPanel(nil, previewItemAt: 2) == nil)
    container.quickLookControl = nil
    #expect(!container.acceptsPreviewPanelControl(nil))
    withExtendedLifetime(appKit) {}
}

/// A window with no preview requested asks the responder chain for nothing and a close with none open does not touch
/// the shared panel. Mutation: `windowWillClose` hides unconditionally through `QLPreviewPanel.shared()`.
@MainActor @Test(.enabled(if: canOpenWindows, "needs a window-server session"))
func aWindowThatNeverPreviewsNeverCreatesThePanel() throws {
    let before = QLPreviewPanel.sharedPreviewPanelExists()
    let (_, nsWindow, _) = try hostWindow()
    nsWindow.close()
    #expect(QLPreviewPanel.sharedPreviewPanelExists() == before)
}

/// The real shared panel: `showQuickLook` opens it on the item, a second call replaces or pages it, the user's
/// ordering out and paging arrive as queued events, and `hideQuickLook` is silent. Mutation: the observers report
/// while the window drives (a stale close after a hide and show).
@MainActor @Test(.enabled(if: canShowPanel, "needs an unlocked window-server session"))
func theRealPanelOpensPagesAndReportsTheUser() throws {
    let (appKit, nsWindow, log) = try hostWindow()
    defer { appKit.hideQuickLook(); nsWindow.close() }
    #expect(appKit.showQuickLook(PlatformQuickLook(urls: [urlA, urlB], index: 1)))
    let panel = try #require(QLPreviewPanel.shared())
    #expect(panel.isVisible)
    #expect(panel.currentPreviewItemIndex == 1)
    #expect(panel.currentPreviewItem?.previewItemURL == urlB)
    #expect(appKit.showQuickLook(PlatformQuickLook(urls: [urlA, urlB], index: 0)))
    #expect(panel.currentPreviewItemIndex == 0)
    turns { false }
    #expect(quickLookEvents(log).isEmpty, "the window's own moves report nothing")
    panel.currentPreviewItemIndex = 1
    try #require(turns { !quickLookEvents(log).isEmpty }, "the user's paging must arrive")
    #expect(quickLookEvents(log) == [.index(1)])
    panel.orderOut(nil)
    try #require(turns { quickLookEvents(log).count == 2 }, "the user's close must arrive")
    #expect(quickLookEvents(log) == [.index(1), .closed])
    #expect(appKit.showQuickLook(PlatformQuickLook(urls: [urlA], index: 0)))
    #expect(panel.isVisible)
    appKit.hideQuickLook()
    #expect(turns { !panel.isVisible }, "hide orders the panel out")
    _ = turns { false }
    #expect(quickLookEvents(log).count == 2, "a hide from the window is silent")
}

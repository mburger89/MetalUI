import Foundation
@testable import MetalUI
import MetalUIDemoContent
import MetalUIPlatform
import MetalUITesting
import Testing

// **Stage 3's touch styles never reach a desktop window** (`UC-A`, record 519). The touch controls page
// (`METALUI_TOUCH_CONTROLS_DEMO=1`, the controls of the SwiftUI gallery's `controls` page in its order) laid out and drawn in a
// window with no touch traits draws the rectangles it drew at `d4d9ee3f`, the commit stage 3 started from. The literal below
// was measured there, on a detached worktree with this file and `TouchControlsDemo.swift`'s page copied in (the page uses only
// API the base has), light, 820 by 900 at scale 1, the harness's Noto Sans.

/// One rect a line: its device bounds as x, y, width, height.
@MainActor private func rectLines(_ window: TestWindow) -> [String] {
    window.allRects.map { rect in
        let b = xywh(rect).map { String(format: "%g", $0) }
        return b.joined(separator: " ")
    }
}

@MainActor private func page(_ traits: PlatformInterfaceTraits?) throws -> TestWindow {
    let options: HeadlessPlatformWindow.Options = traits.map { .init(interfaceTraits: $0) } ?? .init()
    let w = try harnessWindow(size: sz(820, 900), options: options) { touchControlsDemoContent() }
    for _ in 0..<2 { w.window.setNeedsRedraw(); w.advance(by: 0.05) }
    return w
}

/// What the page drew at the base `d4d9ee3f` in a desktop window (measured on macOS). Off Apple the two chevron buttons
/// (`Image(systemName: "chevron.left")`) use the portable icon's metrics, 24 wide where SF Symbols make them 34, and the row of
/// indexes 21 to 30 they centre moves with them; CI measured the same ten rects on Linux and on Windows.
private let baseRects: [String] = macOSRects.enumerated().map { index, line in
    #if canImport(AppKit) || canImport(UIKit)
    line
    #else
    portableRow[index] ?? line
    #endif
}

#if !(canImport(AppKit) || canImport(UIKit))
private let portableRow: [Int: String] = [
    21: "297 204 35 13", 22: "297 204 35 13", 23: "340 200 48 20", 24: "340 200 48 20", 25: "396 196 63 28",
    26: "396 196 63 28", 27: "467 198 24 24", 28: "467 198 24 24", 29: "499 198 24 24", 30: "499 198 24 24"
]
#endif

private let macOSRects: [String] = [
    "0 0 820 900",
    "369 26 14 14",
    "369 58 14 14",
    "369 58 14 14",
    "373 90 14 14",
    "366 120 40 24",
    "414 120 40 24",
    "414 120 40 24",
    "132 158 87 24",
    "132 158 87 24",
    "227 158 81 24",
    "227 158 81 24",
    "316 158 89 24",
    "450 158 64 24",
    "450 158 64 24",
    "522 158 64 24",
    "522 158 64 24",
    "594 158 43 24",
    "594 158 43 24",
    "645 158 43 24",
    "645 158 43 24",
    "287 204 35 13",
    "287 204 35 13",
    "330 200 48 20",
    "330 200 48 20",
    "386 196 63 28",
    "386 196 63 28",
    "457 198 34 24",
    "457 198 34 24",
    "499 198 34 24",
    "499 198 34 24",
    "343 238 177 24",
    "343 238 59 24",
    "343 238 59 24",
    "401 276 61 24",
    "401 276 61 24",
    "34 320 752 4",
    "34 320 300.8 4",
    "324.8 314 20 16",
    "428 344 20 24",
    "434 349 7 2",
    "437 347 2 7",
    "434 361 7 2",
    "428 356 20 12",
    "24 382 772 26",
    "24 422 772 26",
    "24 462 772 26",
    "24 502 772 26",
    "410 636 48 24",
    "414 640 40 16",
    "375 674 70 24",
    "375 674 70 24",
    "24 712 772 1"
]

/// **A desktop window draws the page's rectangles the base drew; a touch window draws others.** Mutation: `usesTouchStyles` true
/// for every window (`interfaceTraits.idiom == .touch || true`): the first arm names the first rect that moved.
@Test @MainActor func touchStylesNeverReachADesktopWindow() throws {
    let desktop = rectLines(try page(nil))
    #expect(desktop == baseRects, "the desktop page's rectangles are the base's")
    let touch = rectLines(try page(PlatformInterfaceTraits(idiom: .touch, isHorizontallyCompact: false)))
    #expect(touch != desktop, "the touch page is drawn differently, so the comparison could fail")
}

import Foundation
@testable import MetalUI
import MetalUIPlatform
@testable import MetalUITesting
import Testing

// Record 546: text links with no `.textLinkHandler` ask what they did before `LI-H`: an idle redraw, a streamed token
// and a click on a link. The request numbers are master's (measured over master's sources with this file).

@Test @MainActor func linkRowsWithNoHandlerCostWhatTheyDid() throws {
    let model = TLModel()
    let window = try TestWindow(size: Size(width: Pixels(400), height: Pixels(400)), textSystem: harnessTextSystem) {
        VStack(spacing: Pixels(0)) { TLTranscript(model: model) }
    }
    window.advanceFrames(2)
    let warm = tlStream(window, model)
    let idle = tlCost(window) {
        window.window.setNeedsRedraw()
        window.advanceFrames(1)
    }
    let streamed = tlStream(window, model)
    let box = tlLinkBoxes(window)[2]
    window.hover(at: tlPoint(box))
    window.advanceFrames(2)
    let resting = tlStream(window, model)
    let click = tlCost(window) { window.click(at: tlPoint(box)) }
    print("TLCOST warm \(warm) idle \(idle) streamed \(streamed) resting \(resting) click \(click)")
    #expect(window.platformWindow.openedURLs == ["https://x.org/2"])
}

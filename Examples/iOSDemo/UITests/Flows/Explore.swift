import XCTest
@MainActor final class ExploreTests: XCTestCase {
    func testExplore() {
        let app = Flow.launch("fields")
        Flow.note("TREE " + app.debugDescription)
        let f = app.textFields["plain-field"]
        Flow.note("field exists=\(f.exists) ")
        f.tap()
        Flow.sleep(1.5)
        Flow.note("keyboards=\(app.keyboards.count) ti=\(Flow.ti())")
        app.typeText("hello")
        Flow.sleep(0.5)
        Flow.note("after typeText ti=\(Flow.ti())")
        Flow.shot("explore")
    }
}

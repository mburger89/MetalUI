#if os(iOS)
import Testing
import UIKit
@testable import MetalUIUIKit

@Suite @MainActor struct TouchMappingTests {
    /// **Touch ids are stable and reused** (`UK-D`): two fingers get 0 and 1, the same finger keeps its id, a freed id is the
    /// next finger's, and after both end the next finger gets 0. Mutation: ids never freed.
    @Test func touchIdsAreStableAndReused() {
        var ids = TouchIDAllocator()
        let a = NSObject(), b = NSObject(), c = NSObject(), d = NSObject()
        let ka = ObjectIdentifier(a), kb = ObjectIdentifier(b), kc = ObjectIdentifier(c), kd = ObjectIdentifier(d)
        #expect(ids.id(for: ka) == 0)
        #expect(ids.id(for: kb) == 1)
        #expect(ids.id(for: ka) == 0, "the same finger keeps its id")
        ids.release(ka)
        #expect(ids.id(for: kc) == 0, "a freed id is the next finger's")
        ids.release(kb)
        ids.release(kc)
        #expect(ids.id(for: kd) == 0, "after both end the next finger gets 0")
    }
}
#endif

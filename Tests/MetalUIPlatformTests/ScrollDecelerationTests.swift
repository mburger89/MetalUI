import Testing
import Foundation
@testable import MetalUIPlatform

@Suite struct ScrollDecelerationTests {
    private let rate = 0.998

    @Test func theOffsetBeginsAtZeroAndTheVelocityAtItsStart() {
        let d = ScrollDeceleration(velocity: 800, rate: rate)
        #expect(d.offset(at: 0) == 0)
        #expect(d.velocity(at: 0) == 800)
    }

    @Test func theOffsetLimitIsTheVelocityOverMinusLogRate() {
        let d = ScrollDeceleration(velocity: 800, rate: rate)
        let limit = -800.0 / 1000 / log(rate)
        #expect(abs(d.offset(at: .infinity) - limit) < 1e-9)
        #expect(abs(d.offset(at: 60) - limit) < 1e-6)
        #expect(d.offset(at: 1) < limit)
    }

    @Test func aNegativeVelocityGlidesTheOtherWay() {
        let d = ScrollDeceleration(velocity: -800, rate: rate)
        #expect(d.offset(at: 0.5) < 0)
        #expect(d.offset(at: .infinity) == -ScrollDeceleration(velocity: 800, rate: rate).offset(at: .infinity))
    }

    @Test func theVelocityDecaysByTheRatePerMillisecond() {
        let d = ScrollDeceleration(velocity: 1000, rate: rate)
        #expect(abs(d.velocity(at: 0.001) - 998) < 1e-9)
    }

    @Test func aGlideIsFinishedBelowFifteenPointsPerSecond() {
        let d = ScrollDeceleration(velocity: 800, rate: rate)
        #expect(!d.isFinished(at: 0))
        #expect(d.isFinished(at: 3))
        // 800 * 0.998^1986 is just under 15; 1900 ms is still above.
        #expect(!d.isFinished(at: 1.9))
        #expect(d.isFinished(at: 2.0))
    }

    @Test func rubberBandOfNothingIsNothing() {
        #expect(rubberBand(0, dimension: 500) == 0)
    }

    @Test func rubberBandGrowsAndStaysBelowTheDimension() {
        var last = 0.0
        for excess in stride(from: 1.0, through: 100_000, by: 137) {
            let b = rubberBand(excess, dimension: 500)
            #expect(b > last)
            #expect(b < 500)
            last = b
        }
    }

    @Test func rubberBandIsSignedLikeTheExcess() {
        #expect(rubberBand(-120, dimension: 500) == -rubberBand(120, dimension: 500))
        #expect(rubberBand(120, dimension: 500) < 120)
    }
}

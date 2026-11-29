import Foundation
import Testing
@testable import GitHubPRExplorerCore

/// The hover readout's rules: how long it waits before showing, and where it goes.
@Suite struct HoverReadoutTests {
    let start = Date(timeIntervalSinceReferenceDate: 1_000)

    @Test func waitsTheColdDelayWhenNothingShowedRecently() {
        let timing = HoverReadoutTiming.standard
        #expect(timing.delayBeforeShowing(at: start) == 0.5)
    }

    @Test func showsTheNextOneQuicklyAfterLeavingAShownReadout() {
        var timing = HoverReadoutTiming.standard
        timing.pointerLeftShownReadout(at: start)
        #expect(timing.delayBeforeShowing(at: start.addingTimeInterval(0.2)) == 0.1)
    }

    @Test func goesColdAgainOnceTheWarmWindowHasPassed() {
        var timing = HoverReadoutTiming.standard
        timing.pointerLeftShownReadout(at: start)
        #expect(timing.delayBeforeShowing(at: start.addingTimeInterval(0.5)) == 0.5)
        #expect(timing.delayBeforeShowing(at: start.addingTimeInterval(5)) == 0.5)
    }

    @Test func aDismissalDoesNotMakeTheNextOneWarm() {
        var timing = HoverReadoutTiming.standard
        timing.pointerLeftShownReadout(at: start)
        timing.dismissed()
        #expect(timing.delayBeforeShowing(at: start.addingTimeInterval(0.1)) == 0.5)
    }

    @Test func aClockThatWentBackwardsCountsAsCold() {
        var timing = HoverReadoutTiming.standard
        timing.pointerLeftShownReadout(at: start)
        #expect(timing.delayBeforeShowing(at: start.addingTimeInterval(-1)) == 0.5)
    }

    let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
    let size = CGSize(width: 284, height: 100)

    @Test func goesCentredBelowTheBadge() {
        let badge = CGRect(x: 400, y: 500, width: 40, height: 18)
        let frame = HoverReadoutPlacement.frame(size: size, below: badge, within: screen)
        #expect(frame == CGRect(x: 420 - 142, y: 500 - 4 - 100, width: 284, height: 100))
    }

    @Test func movesSidewaysToStayOnTheScreen() {
        let nearRight = CGRect(x: 980, y: 500, width: 20, height: 18)
        #expect(HoverReadoutPlacement.frame(size: size, below: nearRight, within: screen).maxX == 1000)
        let nearLeft = CGRect(x: 0, y: 500, width: 20, height: 18)
        #expect(HoverReadoutPlacement.frame(size: size, below: nearLeft, within: screen).minX == 0)
    }

    @Test func goesAboveWhenThereIsNoRoomBelow() {
        let nearBottom = CGRect(x: 400, y: 50, width: 40, height: 18)
        let frame = HoverReadoutPlacement.frame(size: size, below: nearBottom, within: screen)
        #expect(frame.minY == CGFloat(50 + 18 + 4))
    }
}

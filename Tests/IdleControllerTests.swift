import Foundation
import Testing
@testable import Lumen

@MainActor
struct IdleControllerTests {
    final class ManualTimer { var fire: (@MainActor () -> Void)? }
    let timer = ManualTimer()
    let idle: IdleController

    init() {
        let timer = timer
        idle = IdleController { _, action in timer.fire = action; return nil }
        idle.set(.notPlaying, false)
    }

    @Test func hidesAfterTheDelayWhilePlaying() {
        var hidden = 0
        idle.onHide = { hidden += 1 }
        idle.activity()
        timer.fire?()
        #expect(!idle.isVisible && hidden == 1)
        idle.activity()
        #expect(idle.isVisible)
    }

    /// Une condition « jamais » par cas.
    @Test(arguments: [IdleController.Blocker.notPlaying, .scrubbing, .hover("play"), .popover, .focus("play"), .voiceOver])
    func neverHidesWhile(_ blocker: IdleController.Blocker) {
        idle.activity()
        let armed = timer.fire
        timer.fire = nil
        idle.set(blocker, true)
        armed?()
        idle.activity()
        #expect(timer.fire == nil)
        idle.pointerExited()
        #expect(idle.isVisible)
        idle.set(blocker, false)
        timer.fire?()
        #expect(!idle.isVisible)
    }

    @Test func pausingShowsTheOverlay() {
        timer.fire?()
        idle.set(.notPlaying, true)
        #expect(idle.isVisible)
    }

    @Test func movingRestartsTheDelay() {
        idle.activity()
        let first = timer.fire
        idle.activity()
        first?()
        #expect(idle.isVisible)
    }

    @Test func leavingOneOfTwoControlsKeepsItVisible() {
        idle.set(.hover("a"), true)
        idle.set(.hover("b"), true)
        timer.fire = nil
        idle.set(.hover("a"), false)
        #expect(timer.fire == nil && idle.isVisible)
    }

    @Test func modelConditionsReachTheController() {
        let engine = MockEngine()
        let model = PlayerModel(engine: engine)
        model.open([URL(filePath: "/a.mkv")])
        engine.onEvent?(.duration(10_000))
        engine.onEvent?(.state(.playing))
        #expect(model.idle.blockers.isEmpty)
        model.beginScrub(at: 5000)
        #expect(model.idle.blockers == [.scrubbing])
        model.endScrub()
        model.popover = .audio
        #expect(model.idle.blockers == [.popover])
        model.popover = nil
        engine.onEvent?(.state(.paused))
        #expect(model.idle.blockers == [.notPlaying])
    }
}

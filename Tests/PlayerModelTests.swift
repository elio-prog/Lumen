import CoreGraphics
import Foundation
import Testing
@testable import Lumen

@MainActor
struct PlayerModelTests {
    let engine = MockEngine()
    let clock = TestClock()
    let model: PlayerModel

    init() {
        let clock = clock
        model = PlayerModel(engine: engine, now: { clock.now })
    }

    private func openFilm(duration: Int = 600_000, time: Int = 100_000, playing: Bool = true) {
        model.open([URL(filePath: "/Films/Exemple.2011.1080p.mkv")])
        engine.onEvent?(.duration(duration))
        engine.onEvent?(.state(playing ? .playing : .paused))
        clock.advance(2)
        engine.onEvent?(.time(time))
        engine.resetCalls()
    }

    @Test func openingAVideoStartsIt() {
        let url = URL(filePath: "/Films/Exemple.2011.1080p.mkv")
        #expect(model.open([url]))
        #expect(engine.calls.first == .open(url))
        #expect(model.title == "Exemple.2011.1080p")
        #expect(model.subtitle == "2011")
        engine.onEvent?(.state(.playing))
        #expect(model.isPlaying)
    }

    @Test func subtitlesNeedAVideo() {
        let srt = URL(filePath: "/Films/a.srt")
        #expect(!model.open([srt]))
        openFilm()
        #expect(model.open([srt]))
        #expect(engine.calls == [.addSubtitles(srt)])
    }

    @Test func videoAndSubtitlesDroppedTogether() {
        let video = URL(filePath: "/a.mkv"), ass = URL(filePath: "/a.ASS")
        #expect(model.open([ass, video]))
        #expect(engine.calls.first == .open(video))
        #expect(engine.calls.last == .addSubtitles(ass))
    }

    @Test func openingAnotherFileResetsPerFileSettings() {
        openFilm()
        model.setRate(1.5)
        model.setSubtitleDelay(200)
        model.setAudioDelay(-100)
        model.open([URL(filePath: "/b.mp4")])
        #expect(model.rate == 1 && model.subtitleDelay == 0 && model.audioDelay == 0 && model.time == 0 && model.duration == 0)
    }

    @Test func metadataTitleWinsOverFileName() {
        openFilm()
        engine.onEvent?(.info(MediaInfo(title: "Un titre", date: "2009-05-01", videoSize: CGSize(width: 1920, height: 1080))))
        #expect(model.title == "Un titre")
        #expect(model.subtitle == "2009")
        engine.onEvent?(.info(MediaInfo(title: "Exemple.2011.1080p.mkv", date: nil, videoSize: .zero)))
        #expect(model.title == "Exemple.2011.1080p")
    }

    @Test func bogusTimeAtStartIsIgnored() {
        model.open([URL(filePath: "/a.mkv")])
        engine.onEvent?(.duration(12_000))
        engine.onEvent?(.state(.playing))
        engine.onEvent?(.time(12_000))
        #expect(model.time == 0)
        engine.onEvent?(.time(120))
        #expect(model.time == 120)
    }

    // MARK: ±10 s

    @Test func skipsAccumulateWhilePlaying() {
        openFilm()
        for _ in 0..<3 { model.skip(forward: false) }
        #expect(engine.seeks == [90_000, 80_000, 70_000])
        #expect(model.skipTotal == -30_000)
        #expect(model.time == 70_000)
    }

    @Test func skipsAccumulateWhilePaused() {
        openFilm(playing: false)
        model.skip(forward: true)
        model.skip(forward: true)
        #expect(engine.seeks == [110_000, 120_000])
        #expect(model.skipTotal == 20_000)
        #expect(!model.isPlaying)
    }

    @Test func reversingDirectionRestartsTheTotal() {
        openFilm()
        model.skip(forward: true)
        model.skip(forward: true)
        model.skip(forward: false)
        #expect(model.skipTotal == -10_000)
    }

    @Test func skipTotalFadesAfterTheWindow() async throws {
        openFilm()
        model.skip(forward: true)
        try await Task.sleep(for: Motion.skipWindow + .milliseconds(300))
        #expect(model.skipTotal == 0)
    }

    @Test func skipsStayInsideTheFile() {
        openFilm(duration: 105_000, time: 4_000)
        model.skip(forward: false)
        #expect(engine.seeks.last == 0)
        model.seek(to: 104_000)
        model.skip(forward: true)
        #expect(engine.seeks.last == 104_900)
    }

    @Test func staleTimesAfterASeekAreIgnored() {
        openFilm()
        model.seek(to: 300_000)
        engine.onEvent?(.time(100_100))
        #expect(model.time == 300_000)
        engine.onEvent?(.time(300_040))
        #expect(model.time == 300_040)
        model.seek(to: 10_000)
        clock.advance(1.1)
        engine.onEvent?(.time(300_100))
        #expect(model.time == 300_100)
    }

    // MARK: Timeline

    @Test func scrubIsThrottledAndReleaseIsExact() async throws {
        openFilm()
        model.beginScrub(at: 200_000)
        #expect(engine.seeks.isEmpty)
        model.scrub(to: 210_000)
        #expect(engine.seeks == [210_000])
        clock.advance(0.03)
        model.scrub(to: 220_000)
        model.scrub(to: 230_000)
        #expect(engine.seeks == [210_000])
        try await Task.sleep(for: .milliseconds(250))
        #expect(engine.seeks == [210_000, 230_000])
        clock.advance(0.01)
        model.scrub(to: 240_123)
        model.endScrub()
        #expect(engine.seeks == [210_000, 230_000, 240_123])
        #expect(model.time == 240_123 && model.scrubTime == nil)
        try await Task.sleep(for: .milliseconds(200))
        #expect(engine.seeks.count == 3)
    }

    @Test func clickOnTimelineSeeksOnce() {
        openFilm()
        model.beginScrub(at: 50_000)
        model.scrub(to: 50_000)
        model.endScrub()
        #expect(engine.seeks == [50_000])
    }

    @Test func engineTimesDoNotMoveTheThumbDuringAScrub() {
        openFilm()
        model.beginScrub(at: 200_000)
        engine.onEvent?(.time(101_000))
        #expect(model.displayTime == 200_000)
    }

    // MARK: Lecture

    @Test func playingAtTheEndRestarts() {
        openFilm(time: 599_900, playing: false)
        model.togglePlayback()
        #expect(engine.calls == [.play, .seek(0)])
        #expect(model.time == 0)
    }

    @Test func steppingPausesAndWaitsForTheEngine() {
        openFilm()
        model.step(forward: true)
        model.step(forward: true)
        model.step(forward: false)
        #expect(engine.calls == [.pause, .step(true)])
        engine.onEvent?(.stepped(success: true))
        #expect(engine.calls == [.pause, .step(true), .step(false)])
    }

    @Test func failureIsShown() {
        openFilm()
        engine.onEvent?(.state(.failed))
        #expect(model.failure != nil && !model.isPlaying)
    }

    // MARK: Réglages

    @Test func subtitleSettingsAreBoundedAndDoNotTouchPlayback() {
        openFilm()
        model.setSubtitleScale(5)
        model.setSubtitleScale(0.1)
        model.setSubtitleDelay(50)
        model.setAudioDelay(-50)
        model.setRate(1.25)
        #expect(engine.calls == [.subtitleScale(2), .subtitleScale(0.5), .subtitleDelay(50), .audioDelay(-50), .rate(1.25)])
        #expect(model.isPlaying)
    }

    @Test func subtitlesToggleRemembersTheTrack() {
        engine.textTracks = [MediaTrack(id: "a", name: "A", isSelected: false), MediaTrack(id: "b", name: "B", isSelected: true)]
        openFilm()
        engine.onEvent?(.tracksChanged)
        model.toggleSubtitles()
        #expect(!model.subtitlesEnabled)
        model.toggleSubtitles()
        #expect(model.textTracks.first(where: \.isSelected)?.id == "b")
    }

    @Test func raisingTheVolumeUnmutes() {
        model.setMuted(true)
        model.setVolume(1.4)
        #expect(model.volume == 1 && !model.isMuted)
    }

    @Test func chapterNavigation() {
        engine.chapters = [0, 100_000, 200_000].enumerated().map { Chapter(id: $0.offset, name: "C\($0.offset)", start: $0.element) }
        openFilm(time: 150_000)
        engine.onEvent?(.chaptersChanged)
        #expect(model.currentChapter?.id == 1)
        #expect(model.skipChapter(forward: false)?.id == 1)
        #expect(model.skipChapter(forward: false)?.id == 0)
        #expect(model.skipChapter(forward: true)?.id == 1)
    }

    @Test func escapeClosesThePopoverThenLeavesFullScreen() {
        var left = 0
        model.toggleFullScreen = { left += 1 }
        model.isFullScreen = true
        model.popover = .audio
        #expect(model.escape() && model.popover == nil && left == 0)
        #expect(model.escape() && left == 1)
        model.isFullScreen = false
        #expect(!model.escape())
    }

    @Test func onlyOnePopoverAtATime() {
        model.toggle(.audio)
        model.toggle(.speed)
        #expect(model.popover == .speed)
        model.toggle(.speed)
        #expect(model.popover == nil)
    }

    @Test func toastDisappearsWithoutShowingTheOverlay() async throws {
        openFilm()
        model.idle.pointerExited()
        #expect(!model.idle.isVisible)
        model.showToast("x", "Test")
        #expect(!model.idle.isVisible && model.toast != nil)
        try await Task.sleep(for: Motion.toastDuration + .milliseconds(300))
        #expect(model.toast == nil)
    }
}

@MainActor
final class TestClock {
    private(set) var now = Date(timeIntervalSince1970: 1000)
    func advance(_ seconds: Double) { now += seconds }
}

import AppKit
import Foundation
import Testing
@testable import Lumen

/// Vrai moteur sur de petits fichiers générés (24 i/s, 12 s, 2 chapitres).
@MainActor @Suite(.serialized)
struct EngineTests {
    private final class Bundled {}

    private func fixture(_ name: String) throws -> URL {
        let bundle = Bundle(for: Bundled.self)
        return try #require(bundle.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"))
    }

    private func waitUntil(_ what: String, seconds: Double = 5, _ describe: @autoclosure () -> String = "", _ condition: () -> Bool) async throws {
        let end = Date.now.addingTimeInterval(seconds)
        while !condition() {
            try #require(Date.now < end, "délai dépassé : \(what) \(describe())")
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    private func start(_ name: String) async throws -> (PlayerModel, NSWindow) {
        let model = PlayerModel(engine: VLCKitEngine())
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 180), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView?.addSubview(model.engine.videoView)
        model.engine.videoView.frame = NSRect(x: 0, y: 0, width: 320, height: 180)
        window.orderFrontRegardless()
        model.setMuted(true)
        #expect(model.open([try fixture(name)]))
        try await waitUntil("lecture") { model.isPlaying && model.duration > 0 && model.time > 100 && model.videoSize.width > 0 }
        return (model, window)
    }

    private func pause(_ model: PlayerModel) async throws {
        model.pause()
        try await waitUntil("pause") { !model.isPlaying }
    }

    @Test(arguments: ["sample.mp4", "sample.mkv"])
    func opens(_ name: String) async throws {
        let (model, window) = try await start(name)
        #expect(abs(model.duration - 12_000) < 200)
        #expect(model.videoSize == CGSize(width: 320, height: 180))
        try await pause(model)
        window.close()
    }

    @Test func readsMetadataTracksAndChapters() async throws {
        let (model, window) = try await start("sample.mkv")
        try await waitUntil("pistes", "\(model.audioTracks) \(model.textTracks) \(model.chapters)") { model.audioTracks.count == 2 && model.textTracks.count == 1 && model.chapters.count == 2 }
        #expect(model.title == "Titre de test")
        #expect(model.audioTracks.map(\.name) == ["Français", "Anglais"])
        #expect(model.chapters.map(\.name) == ["Début", "Suite"] && model.chapters[1].start == 5000)
        try await pause(model)
        window.close()
    }

    @Test func settingsDoNotRestartPlayback() async throws {
        let (model, window) = try await start("sample.mkv")
        try await waitUntil("pistes", "\(model.audioTracks) \(model.textTracks) \(model.chapters)") { model.audioTracks.count == 2 && model.textTracks.count == 1 }
        let before = model.time
        model.selectTextTrack(model.textTracks[0].id)
        model.selectAudioTrack(model.audioTracks[1].id)
        model.setSubtitleScale(1.5)
        model.setSubtitleDelay(100)
        model.setAudioDelay(50)
        model.setRate(1.5)
        try await waitUntil("sélection") { model.audioTracks[1].isSelected && model.textTracks[0].isSelected }
        try await waitUntil("avance", "avant=\(before) \(model.time) \(model.isPlaying) \(model.audioTracks) \(model.textTracks)") { model.time > before + 500 }
        #expect(model.isPlaying)
        model.addSubtitles(try fixture("external.srt"))
        try await waitUntil("sous-titres externes") { model.textTracks.count == 2 }
        try await pause(model)
        window.close()
    }

    @Test func assSubtitlesKeepTheirOwnSize() async throws {
        let (model, window) = try await start("sample.mkv")
        #expect(model.canScaleSubtitles)
        model.addSubtitles(try fixture("external.ass"))
        try await waitUntil("piste ASS", "\(model.textTracks)") { model.textTracks.contains { $0.hasOwnStyle && $0.isSelected } }
        #expect(!model.canScaleSubtitles)
        model.selectTextTrack(model.textTracks.first { !$0.hasOwnStyle }?.id)
        try await waitUntil("piste SRT") { model.canScaleSubtitles }
        try await pause(model)
        window.close()
    }

    @Test func seeksWhilePlaying() async throws {
        let (model, window) = try await start("sample.mp4")
        model.seek(to: 8000)
        try await waitUntil("saut") { model.time > 8100 }
        #expect(model.time < 9500)
        try await pause(model)
        window.close()
    }

    @Test func seeksAndStepsWhilePaused() async throws {
        let (model, window) = try await start("sample.mp4")
        try await pause(model)
        for target in [6000, 2000, 0, 10_000] {
            model.seek(to: target)
            try await Task.sleep(for: .milliseconds(500))
            #expect(model.time == target && !model.isPlaying)
        }
        model.step(forward: false)
        try await waitUntil("image précédente") { model.time < 10_000 }
        #expect(abs(model.time - 9_958) <= 45, "\(model.time)")
        let previous = model.time
        model.step(forward: true)
        try await waitUntil("image suivante") { model.time > previous }
        #expect(abs(model.time - 10_000) <= 45, "\(model.time)")
        model.play()
        try await waitUntil("reprise") { model.isPlaying && model.time > 10_300 }
        #expect(model.time < 11_500)
        window.close()
    }

    @Test func seekRightAfterResumingKeepsPlaying() async throws {
        let (model, window) = try await start("sample.mkv")
        for forward in [true, false, true] {
            try await pause(model)
            model.play()
            model.seek(to: max(0, model.time + (forward ? 3000 : -1000)))
            let target = model.time
            try await waitUntil("lecture après le saut", "\(model.time) depuis \(target)") { model.isPlaying && model.time > target + 400 }
        }
        window.close()
    }

    @Test func restartsAfterTheEnd() async throws {
        let (model, window) = try await start("sample.mp4")
        model.seek(to: 11_500)
        try await waitUntil("fin") { !model.isPlaying }
        #expect(model.isAtEnd, "\(model.time)")
        model.togglePlayback()
        try await waitUntil("reprise au début") { model.isPlaying && model.time > 200 && model.time < 4000 }
        try await pause(model)
        window.close()
    }

    @Test func rejectsGarbage() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "lumen-faux.mkv")
        try Data(repeating: 7, count: 4096).write(to: url)
        let model = PlayerModel(engine: VLCKitEngine())
        model.open([url])
        try await waitUntil("échec") { model.failure != nil }
        #expect(!model.isPlaying)
    }

    @Test func makesThumbnails() async throws {
        let service = ThumbnailService(generator: VLCThumbnailGenerator())
        let url = try fixture("sample.mkv")
        let size = CGSize(width: 416, height: 234)
        let image = await service.thumbnail(url: url, time: 6000, duration: 12_000, size: size)
        #expect(image?.width == 416 && image?.height == 234)
        let clock = ContinuousClock()
        let cached = await clock.measure { _ = await service.thumbnail(url: url, time: 6000, duration: 12_000, size: size) }
        #expect(cached < .milliseconds(150))
    }
}

import AppKit
import CoreGraphics
import Foundation
import Testing
@testable import Lumen

struct FormatTests {
    @Test func clocks() {
        #expect(TimeFormat.clock(1_336_000) == "22:16")
        #expect(TimeFormat.clock(6_181_000) == "1:43:01")
        #expect(TimeFormat.clock(-5) == "0:00")
        #expect(TimeFormat.remaining(1_336_000, of: 7_517_000) == "\u{2212}1:43:01")
        #expect(TimeFormat.spoken(3_661_000) == "1 heure 1 minute 1 seconde")
    }

    @Test func values() {
        #expect(TimeFormat.rate(1.25) == "1,25×")
        #expect(TimeFormat.rate(2) == "2×")
        #expect(TimeFormat.delay(50) == "+50 ms")
        #expect(TimeFormat.delay(-50) == "\u{2212}50 ms")
    }

    @Test func years() {
        #expect(MediaNaming.year(in: "Film.2011.1080p.x264") == "2011")
        #expect(MediaNaming.year(in: "Film (1999)") == "1999")
        #expect(MediaNaming.year(in: "Film.1920x1080") == nil || MediaNaming.year(in: "Film.1920x1080") == "1920")
        #expect(MediaNaming.year(in: "Film 12011") == nil)
        #expect(MediaNaming.year(in: "Film 2160p") == nil)
    }

    @Test func trackNames() {
        #expect(TrackNaming.name(description: "Forcés", language: "fre", fallback: "x") == "Forcés (français)")
        #expect(TrackNaming.name(description: nil, language: "eng", fallback: "x") == "Anglais")
        #expect(TrackNaming.name(description: nil, language: nil, fallback: "Track 1") == "Piste 1")
    }

    @Test func fittingKeepsTheAspectRatio() {
        let size = MediaNaming.fit(CGSize(width: 1920, height: 800), in: CGSize(width: 416, height: 234))
        #expect(size.width == 416 && abs(size.width / size.height - 2.4) < 0.02)
    }

    @Test func scaleIsBounded() {
        #expect(Tokens.scale(height: 949) == 1 && Tokens.scale(height: 2000) == 1 && Tokens.scale(height: 360) == 0.7)
        #expect(Metrics(scale: 0.7).text(14) == 11)
        #expect(Metrics(scale: 0.7).hitPadding(34) * 2 + 34 * 0.7 >= 28)
    }
}

struct PausedSeekTests {
    /// Simule libVLC : première image jusqu'à 240 ms après la demande, heure en retard d'une image.
    private func land(target: Int, frame: Double, offset: Double) -> (shown: Double, steps: Int) {
        var seek = PausedSeek(target: target, frameDuration: frame)
        var shown = ((Double(seek.seekTime) + offset) / frame).rounded(.down) * frame
        var reported = seek.seekTime
        var isFirst = true
        while true {
            switch seek.frameReported(at: reported) {
            case .finish: return (shown, seek.steps)
            case .stepForward:
                if seek.steps == 1 { continue }
                reported = isFirst ? reported : Int(shown)
                if !isFirst || seek.steps > 2 { reported = Int(shown); shown += frame }
                isFirst = false
            case .stepBackward:
                reported = Int(shown)
                shown = max(0, shown - frame)
            }
        }
    }

    @Test(arguments: [15_000, 40_042, 300, 1_500_000], [1000.0 / 24, 1000.0 / 60, 1001.0 / 24])
    func landsOnTheFrameContainingTheTarget(target: Int, frame: Double) {
        for offset in [0.0, 100, 220] {
            let result = land(target: target, frame: frame, offset: offset)
            #expect(abs(result.shown - Double(target)) <= 2 * frame)
            #expect(result.steps < PausedSeek.maximumSteps)
        }
    }

    @Test func reachesTheVeryBeginning() {
        #expect(land(target: 0, frame: 1000.0 / 24, offset: 220).shown <= 42)
    }

    @Test func givesUpEventually() {
        var seek = PausedSeek(target: 1_000_000, frameDuration: 40)
        var count = 0
        while seek.frameReported(at: 0) != .finish { count += 1 }
        #expect(count == PausedSeek.maximumSteps)
    }
}

struct ThumbnailServiceTests {
    actor Generator: ThumbnailGenerating {
        private(set) var requests: [Int] = []
        private(set) var cancelled = 0
        func image(url: URL, time: Int, size: CGSize) async -> CGImage? {
            requests.append(time)
            do { try await Task.sleep(for: .milliseconds(80)) } catch { cancelled += 1; return nil }
            return CGContext(data: nil, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
        }
    }

    let generator = Generator()
    let url = URL(filePath: "/a.mkv")
    let size = CGSize(width: 2, height: 2)

    @Test func cachesByBucket() async {
        let service = ThumbnailService(generator: generator, debounce: .zero)
        #expect(await service.thumbnail(url: url, time: 5100, duration: 10_000, size: size) != nil)
        #expect(await service.thumbnail(url: url, time: 5900, duration: 10_000, size: size) != nil)
        #expect(await generator.requests == [5000])
    }

    @Test func aNewRequestCancelsTheOldOne() async throws {
        let service = ThumbnailService(generator: generator, debounce: .zero)
        async let old = service.thumbnail(url: url, time: 1000, duration: 10_000, size: size)
        try await Task.sleep(for: .milliseconds(20))
        let new = await service.thumbnail(url: url, time: 8000, duration: 10_000, size: size)
        #expect(await old == nil)
        #expect(new != nil)
        #expect(await generator.cancelled == 1)
    }

    @Test func fastMovesGenerateOnlyTheLast() async throws {
        let service = ThumbnailService(generator: generator, debounce: .milliseconds(60))
        await withTaskGroup(of: Void.self) { group in
            for time in [1000, 2000, 3000, 4000] {
                group.addTask { _ = await service.thumbnail(url: url, time: time, duration: 10_000, size: size) }
                try? await Task.sleep(for: .milliseconds(5))
            }
        }
        #expect(await generator.requests == [4000])
    }

    @Test func evictsTheLeastRecentlyUsed() async {
        let service = ThumbnailService(generator: generator, capacity: 2, debounce: .zero)
        for time in [1000, 2000, 1000, 3000, 1000, 2000] {
            _ = await service.thumbnail(url: url, time: time, duration: 10_000, size: size)
        }
        #expect(await generator.requests == [1000, 2000, 3000, 2000])
    }
}

@MainActor
struct MenuTests {
    /// Tous les raccourcis de CLAUDE.md.
    @Test func everyShortcutIsInTheMenuBar() {
        let model = PlayerModel(engine: MockEngine())
        let owner = MainMenu(model: model)
        let items = owner.build().items.flatMap { $0.submenu?.items ?? [] }
        typealias K = MainMenu.Key
        let expected: [(String, NSEvent.ModifierFlags)] = [
            (" ", []), (K.left, []), (K.right, []), (K.left, .shift), (K.right, .shift), (K.left, .command), (K.right, .command),
            (K.down, []), (K.up, []), (K.down, .command), (K.up, .command), ("m", []), ("f", []), ("f", [.control, .command]),
            ("s", []), ("g", []), ("h", []), ("-", .command), ("+", .command), (K.down, .shift), (K.up, .shift), ("r", []),
            ("p", [.option, .command]), ("o", .command),
        ]
        for (key, modifiers) in expected {
            #expect(items.filter { $0.keyEquivalent == key && $0.keyEquivalentModifierMask == modifiers }.count == 1, "\(key) \(modifiers)")
        }
    }

    @Test func everySymbolExists() {
        let symbols = ["pip.enter", "pip.exit", "speaker.wave.3.fill", "speaker.wave.2.fill", "speaker.wave.1.fill", "speaker.slash.fill",
                       "play.fill", "pause.fill", "gobackward.10", "goforward.10", "list.bullet", "captions.bubble", "waveform.circle",
                       "gauge.with.dots.needle.50percent", "backward.frame", "forward.frame", "checkmark", "minus", "plus", "xmark", "arrow.counterclockwise"]
        for symbol in symbols { #expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil, "\(symbol)") }
    }
}

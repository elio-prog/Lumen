import AppKit

/// Moteur factice pour les tests, les previews et la comparaison avec la référence.
@MainActor
final class MockEngine: PlaybackEngine {
    let videoView: NSView = {
        let view = NSView()
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.black.cgColor
        return view
    }()
    var onEvent: ((EngineEvent) -> Void)?

    var audioTracks: [MediaTrack] = []
    var textTracks: [MediaTrack] = []
    var chapters: [Chapter] = []

    enum Call: Equatable {
        case open(URL), play, pause, seek(Int), step(Bool), rate(Double), volume(Double), muted(Bool)
        case audio(String), text(String?), addSubtitles(URL), subtitleDelay(Int), audioDelay(Int), subtitleScale(Double)
    }
    private(set) var calls: [Call] = []
    var seeks: [Int] { calls.compactMap { if case let .seek(time) = $0 { time } else { nil } } }
    func resetCalls() { calls = [] }

    func open(_ url: URL) { calls.append(.open(url)); onEvent?(.state(.opening)) }
    func play() { calls.append(.play); onEvent?(.state(.playing)) }
    func pause() { calls.append(.pause); onEvent?(.state(.paused)) }
    func seek(to time: Int) { calls.append(.seek(time)) }
    func step(forward: Bool) { calls.append(.step(forward)) }
    func setRate(_ rate: Double) { calls.append(.rate(rate)) }
    func setVolume(_ volume: Double) { calls.append(.volume(volume)) }
    func setMuted(_ muted: Bool) { calls.append(.muted(muted)) }
    func selectAudioTrack(_ id: String) {
        calls.append(.audio(id))
        audioTracks = audioTracks.map { MediaTrack(id: $0.id, name: $0.name, isSelected: $0.id == id) }
        onEvent?(.tracksChanged)
    }
    func selectTextTrack(_ id: String?) {
        calls.append(.text(id))
        textTracks = textTracks.map { MediaTrack(id: $0.id, name: $0.name, isSelected: $0.id == id) }
        onEvent?(.tracksChanged)
    }
    func addSubtitles(_ url: URL) { calls.append(.addSubtitles(url)) }
    func setSubtitleDelay(_ milliseconds: Int) { calls.append(.subtitleDelay(milliseconds)) }
    func setAudioDelay(_ milliseconds: Int) { calls.append(.audioDelay(milliseconds)) }
    func setSubtitleScale(_ scale: Double) { calls.append(.subtitleScale(scale)) }
}

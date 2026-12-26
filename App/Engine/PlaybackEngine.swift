import AppKit

/// Toutes les durées et positions sont en millisecondes.
enum EngineState: Equatable, Sendable { case idle, opening, playing, paused, failed }

struct MediaTrack: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let isSelected: Bool
    /// Sous-titres ASS / SSA : ils portent leur propre taille, libVLC ignore la nôtre.
    var hasOwnStyle = false
}

struct Chapter: Identifiable, Equatable, Sendable {
    let id: Int
    let name: String
    let start: Int
}

struct MediaInfo: Equatable, Sendable {
    var title: String?
    var date: String?
    var videoSize: CGSize = .zero
}

enum EngineEvent: Sendable {
    case state(EngineState)
    case time(Int)
    case duration(Int)
    case tracksChanged
    case chaptersChanged
    case info(MediaInfo)
    /// Un pas image par image est terminé.
    case stepped(success: Bool)
}

@MainActor
protocol PlaybackEngine: AnyObject {
    /// Vue où la vidéo est dessinée. Elle peut changer de parent (fenêtre ou panneau flottant).
    var videoView: NSView { get }
    var onEvent: ((EngineEvent) -> Void)? { get set }

    var audioTracks: [MediaTrack] { get }
    var textTracks: [MediaTrack] { get }
    var chapters: [Chapter] { get }

    func open(_ url: URL)
    func play()
    func pause()
    /// Saut à l'image qui contient `time`, en lecture comme en pause.
    func seek(to time: Int)
    func step(forward: Bool)

    func setRate(_ rate: Double)
    /// Volume de 0 à 1.
    func setVolume(_ volume: Double)
    func setMuted(_ muted: Bool)

    func selectAudioTrack(_ id: String)
    /// `nil` désactive les sous-titres.
    func selectTextTrack(_ id: String?)
    func addSubtitles(_ url: URL)
    func setSubtitleDelay(_ milliseconds: Int)
    func setAudioDelay(_ milliseconds: Int)
    func setSubtitleScale(_ scale: Double)
}

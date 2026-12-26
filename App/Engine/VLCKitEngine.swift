import AppKit
import VLCKit

/// Moteur libVLC. Choix et pièges : voir docs/decisions.md.
@MainActor
final class VLCKitEngine: NSObject, PlaybackEngine {
    let videoView: NSView
    var onEvent: ((EngineEvent) -> Void)?

    private let player: VLCMediaPlayer
    private let observer = PlayerObserver()
    private var state = EngineState.idle

    private var pausedSeek: PausedSeek?
    /// Reprise demandée, pas encore confirmée : un saut ne doit plus passer par le pas image par image, qui remettrait en pause.
    private var isResuming = false
    private var queuedSeek: Int?
    private var seekWatchdog: Task<Void, Never>?
    private var pendingStep: Bool?
    private var refreshTask: Task<Void, Never>?

    private var volume = 1.0
    private var isMuted = false
    private var subtitleScale = 1.0

    override init() {
        // Remplace la sortie OpenGL que VLCKit impose par défaut.
        player = VLCMediaPlayer(options: ["--vout=samplebufferdisplay", "--verbose=0"])
        let view = NSView()
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.black.cgColor
        videoView = view
        super.init()
        player.drawable = view
        player.minimalTimePeriod = 100_000
        player.timeChangeUpdateInterval = 0.1
        observer.engine = self
        player.delegate = observer
    }

    // MARK: Lecture

    func open(_ url: URL) {
        cancelPausedSeek()
        pendingStep = nil
        player.media = VLCMedia(url: url)
        player.play()
    }

    func play() {
        cancelPausedSeek()
        pendingStep = nil
        isResuming = true
        player.play()
    }

    func pause() {
        isResuming = false
        player.pause()
    }

    func seek(to time: Int) {
        guard state == .paused, !isResuming else {
            player.time = VLCTime(int: Int32(clamping: time))
            return
        }
        if pausedSeek != nil { queuedSeek = time } else { startPausedSeek(to: time) }
    }

    func step(forward: Bool) {
        guard pausedSeek == nil, pendingStep == nil else {
            onEvent?(.stepped(success: false))
            return
        }
        pendingStep = forward
        forward ? player.gotoNextFrame() : player.gotoPreviousFrame()
    }

    private var frameDuration: Double {
        guard let video = player.videoTracks.first?.video, video.frameRate > 0 else { return 1000.0 / 24 }
        return 1000 * Double(max(1, video.frameRateDenominator)) / Double(video.frameRate)
    }

    private func startPausedSeek(to time: Int) {
        let seek = PausedSeek(target: time, frameDuration: frameDuration)
        pausedSeek = seek
        pendingStep = nil
        player.time = VLCTime(int: Int32(clamping: seek.seekTime))
        seekWatchdog?.cancel()
        // Si libVLC ne rappelle pas (fin de fichier, flux abîmé), ne pas rester bloqué.
        seekWatchdog = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            self?.finishPausedSeek()
        }
    }

    private func finishPausedSeek() {
        guard let seek = pausedSeek else { return }
        cancelPausedSeek(keepingQueue: true)
        if let next = queuedSeek {
            queuedSeek = nil
            startPausedSeek(to: next)
        } else {
            onEvent?(.time(seek.target))
        }
    }

    private func cancelPausedSeek(keepingQueue: Bool = false) {
        seekWatchdog?.cancel()
        seekWatchdog = nil
        pausedSeek = nil
        if !keepingQueue { queuedSeek = nil }
    }

    // MARK: Réglages

    func setRate(_ rate: Double) { player.rate = Float(rate) }

    func setVolume(_ volume: Double) {
        self.volume = volume
        player.audio?.volume = Int32((volume * 100).rounded())
    }

    func setMuted(_ muted: Bool) {
        isMuted = muted
        player.audio?.isMuted = muted
    }

    func setSubtitleDelay(_ milliseconds: Int) { player.currentVideoSubTitleDelay = milliseconds * 1000 }
    func setAudioDelay(_ milliseconds: Int) { player.currentAudioPlaybackDelay = milliseconds * 1000 }

    func setSubtitleScale(_ scale: Double) {
        subtitleScale = scale
        player.currentSubTitleFontScale = Float(scale)
    }

    // MARK: Pistes et chapitres

    var audioTracks: [MediaTrack] { player.audioTracks.map(Self.describe) }
    var textTracks: [MediaTrack] { player.textTracks.map(Self.describe) }

    var chapters: [Chapter] {
        let title = player.currentTitleIndex
        guard title >= 0 else { return [] }
        return player.chapterDescriptions(ofTitle: title).enumerated().map { index, chapter in
            let name = chapter.name?.trimmingCharacters(in: .whitespaces) ?? ""
            return Chapter(id: index, name: name.isEmpty ? "Chapitre \(index + 1)" : name, start: Int(chapter.timeOffset.intValue))
        }
    }

    /// Fourcc « ssa  » de libVLC, commun à SSA et ASS.
    private static let ssaCodec = Array("ssa ".utf8).reversed().reduce(UInt32(0)) { $0 << 8 | UInt32($1) }

    private static func describe(_ track: VLCMediaPlayer.Track) -> MediaTrack {
        MediaTrack(id: track.trackId,
                   name: TrackNaming.name(description: track.trackDescription, language: track.language, fallback: track.trackName),
                   isSelected: track.isSelected,
                   hasOwnStyle: track.codec == ssaCodec)
    }

    func selectAudioTrack(_ id: String) {
        player.audioTracks.first { $0.trackId == id }?.isSelectedExclusively = true
    }

    func selectTextTrack(_ id: String?) {
        if let track = player.textTracks.first(where: { $0.trackId == id }) {
            track.isSelectedExclusively = true
        } else {
            player.deselectAllTextTracks()
        }
    }

    func addSubtitles(_ url: URL) {
        _ = player.addPlaybackSlave(url, type: .subtitle, enforce: true)
    }

    // MARK: Rappels, déjà ramenés sur le MainActor

    fileprivate func stateChanged(_ new: VLCMediaPlayerState) {
        let mapped: EngineState? = switch new {
        case .opening: .opening
        case .playing: .playing
        case .paused: .paused
        case .stopped, .nothingSpecial: .idle
        case .error: .failed
        default: nil
        }
        guard let mapped else { return }
        state = mapped
        if mapped != .paused { isResuming = false }
        if mapped == .playing {
            // La sortie audio n'existe qu'une fois la lecture lancée.
            setVolume(volume)
            setMuted(isMuted)
            if subtitleScale != 1 { setSubtitleScale(subtitleScale) }
            refreshSoon()
        }
        onEvent?(.state(mapped))
    }

    fileprivate func timeChanged() {
        guard pausedSeek == nil, state == .playing else { return }
        onEvent?(.time(Int(player.time.intValue)))
    }

    fileprivate func lengthChanged(_ length: Int) { onEvent?(.duration(length)) }

    /// Regroupe les rafales de rappels de pistes.
    fileprivate func refreshSoon() {
        guard refreshTask == nil else { return }
        refreshTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(60))
            guard let self else { return }
            refreshTask = nil
            onEvent?(.tracksChanged)
            onEvent?(.chaptersChanged)
            let meta = player.media?.metaData
            onEvent?(.info(MediaInfo(title: meta?.title, date: meta?.date, videoSize: player.videoSize)))
        }
    }

    fileprivate func frameStepped(_ result: VLCMediaPlayerFrameStepResult, reported: Int) {
        if var seek = pausedSeek {
            let action = result == .success ? seek.frameReported(at: reported) : .finish
            pausedSeek = seek
            switch action {
            case .stepForward: player.gotoNextFrame()
            case .stepBackward: player.gotoPreviousFrame()
            case .finish: finishPausedSeek()
            }
            return
        }
        // Un saut en pause déclenche aussi un rappel : ne compter que les pas demandés.
        guard let forward = pendingStep else { return }
        if result == .pending { return forward ? player.gotoNextFrame() : player.gotoPreviousFrame() }
        pendingStep = nil
        if result == .success {
            onEvent?(.time(max(0, reported + Int((forward ? frameDuration : -frameDuration).rounded()))))
        }
        onEvent?(.stepped(success: result == .success))
    }
}

/// Reçoit les rappels sur les threads de libVLC et les renvoie sur le MainActor.
private final class PlayerObserver: NSObject, VLCMediaPlayerDelegate, @unchecked Sendable {
    /// Écrit une seule fois, avant le premier rappel.
    weak var engine: VLCKitEngine?

    private func send(_ body: @escaping @MainActor (VLCKitEngine) -> Void) {
        DispatchQueue.main.async { [self] in
            MainActor.assumeIsolated { if let engine { body(engine) } }
        }
    }

    func mediaPlayerStateChanged(_ newState: VLCMediaPlayerState) { send { $0.stateChanged(newState) } }
    func mediaPlayerTimeChanged(_ aNotification: Notification) { send { $0.timeChanged() } }
    func mediaPlayerLengthChanged(_ length: Int64) { send { $0.lengthChanged(Int(length)) } }
    func mediaPlayerTrackAdded(_ trackId: String, with trackType: VLCMedia.TrackType) { send { $0.refreshSoon() } }
    func mediaPlayerTrackRemoved(_ trackId: String, with trackType: VLCMedia.TrackType) { send { $0.refreshSoon() } }
    func mediaPlayerTrackSelected(_ trackType: VLCMedia.TrackType, selectedId: String, unselectedId: String) { send { $0.refreshSoon() } }
    func mediaPlayerTitleListChanged(_ aNotification: Notification) { send { $0.refreshSoon() } }
    func mediaPlayer(_ player: VLCMediaPlayer, nextFrameSteppedWith result: VLCMediaPlayerFrameStepResult) {
        let time = Int(player.time.intValue)
        send { $0.frameStepped(result, reported: time) }
    }
    func mediaPlayer(_ player: VLCMediaPlayer, previousFrameSteppedWith result: VLCMediaPlayerFrameStepResult) {
        let time = Int(player.time.intValue)
        send { $0.frameStepped(result, reported: time) }
    }
}

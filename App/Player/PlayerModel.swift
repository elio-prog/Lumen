import AppKit
import Observation

enum PopoverKind: String, CaseIterable { case chapters, subtitles, audio, speed }

struct Toast: Equatable, Identifiable {
    let id: Int
    let symbol: String
    let text: String
}

struct TimelinePreview: Equatable {
    var time: Int
    var image: CGImage?
}

/// Seul état lu par l'interface.
@MainActor @Observable
final class PlayerModel {
    static let rates: [Double] = [0.5, 0.75, 1, 1.25, 1.5, 2]
    static let subtitleScaleRange = 0.5...2.0
    static let skipInterval = 10_000
    static let delayStep = 50
    static let maximumDelay = 60_000
    static let videoExtensions: Set<String> = [
        "mkv", "mp4", "m4v", "mov", "avi", "webm", "wmv", "flv", "ts", "m2ts", "mts", "mpg", "mpeg",
        "vob", "ogv", "ogm", "3gp", "3g2", "asf", "divx", "f4v", "mxf", "rm", "rmvb", "dv", "wtv", "y4m", "hevc", "h264", "av1",
    ]
    static let subtitleExtensions: Set<String> = ["srt", "ass", "ssa", "vtt", "sub"]

    let engine: any PlaybackEngine
    let idle: IdleController
    @ObservationIgnored private let thumbnails: ThumbnailService?
    @ObservationIgnored private let now: () -> Date

    // Média
    private(set) var url: URL?
    private(set) var title = ""
    private(set) var subtitle = ""
    private(set) var videoSize = CGSize.zero
    private(set) var duration = 0
    private(set) var failure: String?

    // Lecture
    private(set) var isPlaying = false
    /// Position confirmée par le moteur, ou cible du dernier saut.
    private(set) var time = 0
    private(set) var scrubTime: Int?
    private(set) var rate = 1.0
    private(set) var volume = 1.0
    private(set) var isMuted = false
    /// Total des ±10 s rapprochés, en millisecondes. Nul hors rafale.
    private(set) var skipTotal = 0
    /// Augmente à chaque ±10 s : déclenche la rotation de l'icône.
    private(set) var backwardSkips = 0
    private(set) var forwardSkips = 0

    // Pistes
    private(set) var audioTracks: [MediaTrack] = []
    private(set) var textTracks: [MediaTrack] = []
    private(set) var chapters: [Chapter] = []
    private(set) var subtitleDelay = 0
    private(set) var audioDelay = 0
    private(set) var subtitleScale = 1.0

    // Interface
    var popover: PopoverKind? { didSet { idle.set(.popover, popover != nil) } }
    private(set) var toast: Toast?
    private(set) var preview: TimelinePreview?
    var showsTotalDuration = false
    var isPictureInPicture = false
    var isFullScreen = false

    /// Fournis par la fenêtre.
    @ObservationIgnored var toggleFullScreen: () -> Void = {}
    @ObservationIgnored var togglePictureInPicture: () -> Void = {}
    @ObservationIgnored var showOpenPanel: () -> Void = {}
    @ObservationIgnored var showSubtitlePanel: () -> Void = {}
    @ObservationIgnored var onVideoSize: (CGSize) -> Void = { _ in }
    @ObservationIgnored var onPlaybackChanged: () -> Void = {}

    @ObservationIgnored private var seekTarget: (time: Int, date: Date)?
    @ObservationIgnored private var lastScrubSeek = Date.distantPast
    @ObservationIgnored private var scrubTask: Task<Void, Never>?
    @ObservationIgnored private var skipReset: Task<Void, Never>?
    @ObservationIgnored private var toastReset: Task<Void, Never>?
    @ObservationIgnored private var toastCount = 0
    @ObservationIgnored private var previewTask: Task<Void, Never>?
    @ObservationIgnored private var isStepping = false
    @ObservationIgnored private var queuedStep: Bool?
    @ObservationIgnored private var lastTextTrack: String?

    init(engine: any PlaybackEngine, idle: IdleController? = nil, thumbnails: ThumbnailService? = nil, now: @escaping () -> Date = Date.init) {
        self.engine = engine
        self.idle = idle ?? IdleController()
        self.thumbnails = thumbnails
        self.now = now
        engine.onEvent = { [weak self] in self?.handle($0) }
    }

    var hasMedia: Bool { url != nil }
    /// Position affichée : celle du doigt pendant un scrub.
    var displayTime: Int { scrubTime ?? time }
    var isAtEnd: Bool { duration > 0 && time >= duration - 250 }
    var canScaleSubtitles: Bool { textTracks.first(where: \.isSelected)?.hasOwnStyle != true }
    var canStep: Bool { hasMedia && !isPlaying }
    var currentChapter: Chapter? { chapters.last { $0.start <= displayTime + 1 } }
    var subtitlesEnabled: Bool { textTracks.contains(where: \.isSelected) }

    // MARK: Ouverture

    /// Une vidéo s'ouvre, des sous-titres s'ajoutent à la vidéo en cours. Renvoie faux si rien n'est reconnu.
    @discardableResult
    func open(_ urls: [URL]) -> Bool {
        let subtitles = urls.filter { Self.subtitleExtensions.contains($0.pathExtension.lowercased()) }
        let video = urls.first { !subtitles.contains($0) }
        if let video { openVideo(video) }
        guard hasMedia else { return false }
        for file in subtitles { addSubtitles(file) }
        return video != nil || !subtitles.isEmpty
    }

    private func openVideo(_ url: URL) {
        endScrubState()
        self.url = url
        title = url.deletingPathExtension().lastPathComponent
        subtitle = MediaNaming.year(in: title) ?? ""
        videoSize = .zero
        (time, duration, failure, seekTarget, isStepping, queuedStep) = (0, 0, nil, nil, false, nil)
        (audioTracks, textTracks, chapters, lastTextTrack) = ([], [], [], nil)
        (subtitleDelay, audioDelay, rate, skipTotal) = (0, 0, 1, 0)
        popover = nil
        clearPreview()
        engine.open(url)
        engine.setRate(1)
        engine.setSubtitleDelay(0)
        engine.setAudioDelay(0)
        idle.activity()
    }

    func addSubtitles(_ file: URL) {
        engine.addSubtitles(file)
        showToast("captions.bubble", "Sous-titres ajoutés")
    }

    // MARK: Transport

    func togglePlayback() { isPlaying ? pause() : play() }

    func play() {
        guard hasMedia else { return showOpenPanel() }
        if isAtEnd {
            engine.play()
            commitSeek(0)
        } else {
            engine.play()
        }
    }

    func pause() {
        guard hasMedia else { return }
        engine.pause()
    }

    func seek(to target: Int) {
        guard hasMedia else { return }
        commitSeek(target)
    }

    private func commitSeek(_ target: Int) {
        let clamped = clamp(target)
        time = clamped
        seekTarget = (clamped, now())
        engine.seek(to: clamped)
        onPlaybackChanged()
    }

    private func clamp(_ target: Int) -> Int {
        // S'arrêter juste avant la fin : au-delà, libVLC termine la lecture.
        max(0, duration > 0 ? min(target, max(0, duration - 100)) : target)
    }

    /// ±10 s. Les appels rapprochés dans le même sens se cumulent.
    func skip(forward: Bool) {
        guard hasMedia else { return }
        let delta = forward ? Self.skipInterval : -Self.skipInterval
        skipTotal = skipTotal.signum() == delta.signum() ? skipTotal + delta : delta
        if forward { forwardSkips += 1 } else { backwardSkips += 1 }
        commitSeek(time + delta)
        skipReset?.cancel()
        skipReset = Task { [weak self] in
            try? await Task.sleep(for: Motion.skipWindow)
            if !Task.isCancelled { self?.skipTotal = 0 }
        }
    }

    func step(forward: Bool) {
        guard hasMedia else { return }
        if isPlaying { pause() }
        guard !isStepping else { queuedStep = forward; return }
        isStepping = true
        engine.step(forward: forward)
    }

    // MARK: Timeline

    func beginScrub(at target: Int) {
        guard hasMedia, duration > 0 else { return }
        idle.set(.scrubbing, true)
        scrubTime = clamp(target)
        showPreview(at: target)
    }

    /// La vidéo suit au plus toutes les 100 ms.
    func scrub(to target: Int) {
        guard scrubTime != nil else { return }
        let clamped = clamp(target)
        guard clamped != scrubTime else { return }
        scrubTime = clamped
        showPreview(at: clamped)
        guard scrubTask == nil else { return }
        let wait = max(0, Motion.scrubInterval - now().timeIntervalSince(lastScrubSeek))
        if wait == 0 { return sendScrub() }
        scrubTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled else { return }
            self?.sendScrub()
        }
    }

    private func sendScrub() {
        scrubTask = nil
        guard let scrubTime else { return }
        lastScrubSeek = now()
        engine.seek(to: scrubTime)
    }

    /// Le relâchement envoie toujours la position exacte.
    func endScrub() {
        guard let target = scrubTime else { return }
        endScrubState()
        commitSeek(target)
    }

    private func endScrubState() {
        scrubTask?.cancel()
        scrubTask = nil
        scrubTime = nil
        idle.set(.scrubbing, false)
    }

    func showPreview(at target: Int) {
        guard let url, duration > 0 else { return }
        let clamped = min(max(0, target), duration)
        preview = TimelinePreview(time: clamped, image: preview?.image)
        guard let thumbnails, videoSize.width > 0 else { return }
        let size = MediaNaming.fit(videoSize, in: CGSize(width: Tokens.Preview.width * 2, height: Tokens.Preview.height * 2))
        let duration = duration
        previewTask?.cancel()
        previewTask = Task { [weak self] in
            let image = await thumbnails.thumbnail(url: url, time: clamped, duration: duration, size: size)
            guard !Task.isCancelled, let self, let image, preview != nil else { return }
            preview?.image = image
        }
    }

    func clearPreview() {
        previewTask?.cancel()
        previewTask = nil
        preview = nil
        if let thumbnails { Task { await thumbnails.cancelCurrent() } }
    }

    // MARK: Son et vitesse

    func setVolume(_ value: Double) {
        volume = min(1, max(0, value))
        engine.setVolume(volume)
        if isMuted, volume > 0 { setMuted(false) }
    }

    func setMuted(_ muted: Bool) {
        isMuted = muted
        engine.setMuted(muted)
    }

    func toggleMute() { setMuted(!isMuted) }

    func setRate(_ value: Double) {
        rate = value
        engine.setRate(value)
        onPlaybackChanged()
    }

    // MARK: Pistes

    func selectAudioTrack(_ id: String) {
        engine.selectAudioTrack(id)
        refreshTracks()
    }

    func selectTextTrack(_ id: String?) {
        if id == nil { lastTextTrack = textTracks.first(where: \.isSelected)?.id ?? lastTextTrack }
        engine.selectTextTrack(id)
        refreshTracks()
    }

    func toggleSubtitles() {
        if subtitlesEnabled { return selectTextTrack(nil) }
        let previous = textTracks.first { $0.id == lastTextTrack } ?? textTracks.first
        if let previous { selectTextTrack(previous.id) }
    }

    func setSubtitleDelay(_ value: Int) {
        subtitleDelay = min(Self.maximumDelay, max(-Self.maximumDelay, value))
        engine.setSubtitleDelay(subtitleDelay)
    }

    func setAudioDelay(_ value: Int) {
        audioDelay = min(Self.maximumDelay, max(-Self.maximumDelay, value))
        engine.setAudioDelay(audioDelay)
    }

    func setSubtitleScale(_ value: Double) {
        let range = Self.subtitleScaleRange
        subtitleScale = min(range.upperBound, max(range.lowerBound, (value * 20).rounded() / 20))
        engine.setSubtitleScale(subtitleScale)
    }

    func seek(to chapter: Chapter) { seek(to: chapter.start) }

    /// Précédent : début du chapitre en cours, ou chapitre d'avant dans ses 3 premières secondes.
    func skipChapter(forward: Bool) -> Chapter? {
        guard let index = chapters.lastIndex(where: { $0.start <= time + 1 }) else { return nil }
        let target = forward ? index + 1 : (time - chapters[index].start > 3000 ? index : index - 1)
        guard chapters.indices.contains(target) else {
            if !forward, let first = chapters.first { seek(to: first); return first }
            return nil
        }
        seek(to: chapters[target])
        return chapters[target]
    }

    func toggle(_ kind: PopoverKind) {
        popover = popover == kind ? nil : kind
    }

    /// Échap : ferme le popover, puis quitte le plein écran.
    func escape() -> Bool {
        if popover != nil { popover = nil; return true }
        if isFullScreen { toggleFullScreen(); return true }
        return false
    }

    // MARK: Toast

    func showToast(_ symbol: String, _ text: String) {
        toastCount += 1
        toast = Toast(id: toastCount, symbol: symbol, text: text)
        toastReset?.cancel()
        toastReset = Task { [weak self] in
            try? await Task.sleep(for: Motion.toastDuration)
            if !Task.isCancelled { self?.toast = nil }
        }
    }

    func showVolumeToast() {
        showToast(VolumeCapsule.symbol(volume: volume, muted: isMuted), isMuted ? "Muet" : TimeFormat.percent(volume))
    }

    // MARK: Événements du moteur

    private func handle(_ event: EngineEvent) {
        switch event {
        case let .state(state): apply(state)
        case let .time(value): apply(time: value)
        case let .duration(value): duration = max(0, value)
        case .tracksChanged: refreshTracks()
        case .chaptersChanged: chapters = engine.chapters
        case let .info(info): apply(info)
        case .stepped:
            isStepping = false
            if let next = queuedStep {
                queuedStep = nil
                step(forward: next)
            }
        }
    }

    private func apply(_ state: EngineState) {
        isPlaying = state == .playing || (state == .opening && isPlaying)
        idle.set(.notPlaying, state != .playing && state != .opening)
        if state != .paused { (isStepping, queuedStep) = (false, nil) }
        if state == .failed { failure = "Impossible de lire ce fichier." }
        if state == .playing {
            failure = nil
            if time == 0, seekTarget == nil { seekTarget = (0, now()) }
        }
        onPlaybackChanged()
    }

    private func apply(time value: Int) {
        guard scrubTime == nil else { return }
        if let target = seekTarget {
            // Pendant une seconde, ignorer les positions d'avant le saut encore en route,
            // et la fin du fichier que libVLC annonce parfois à l'ouverture.
            if now().timeIntervalSince(target.date) >= 1 { seekTarget = nil } else if abs(value - target.time) > 2500 { return }
        }
        time = duration > 0 ? min(value, duration) : value
    }

    private func apply(_ info: MediaInfo) {
        guard let url else { return }
        let fileName = url.deletingPathExtension().lastPathComponent
        if let name = info.title, !name.isEmpty, name != url.lastPathComponent { title = name } else { title = fileName }
        if info.videoSize.width > 0, info.videoSize != videoSize {
            videoSize = info.videoSize
            onVideoSize(videoSize)
        }
        subtitle = MediaNaming.year(in: info.date) ?? MediaNaming.year(in: title) ?? MediaNaming.year(in: fileName)
            ?? MediaNaming.resolution(videoSize)
        onPlaybackChanged()
    }

    private func refreshTracks() {
        audioTracks = engine.audioTracks
        textTracks = engine.textTracks
    }
}

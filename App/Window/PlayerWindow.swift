import AppKit
import SwiftUI
import UniformTypeIdentifiers

final class PlayerWindow: NSWindow {
    weak var model: PlayerModel?

    /// Les raccourcis sans modificateur (espace, flèches) vivent dans les menus, qui passent avant la vue focalisée.
    /// Quand un contrôle a le focus clavier, Espace et Retour doivent l'activer lui.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if modifiers.isEmpty, model?.idle.hasKeyboardFocus == true, [" ", "\r"].contains(event.charactersIgnoringModifiers) {
            firstResponder?.keyDown(with: event)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown {
            if event.keyCode == 53 {
                if model?.escape() == true { return }
                leaveKeyboardFocus()
            }
            // Tab parcourt les contrôles : les montrer d'abord.
            if event.keyCode == 48 { model?.idle.activity() }
        }
        super.sendEvent(event)
        // Retour à la souris : sans cela l'overlay resterait affiché.
        if event.type == .leftMouseUp { leaveKeyboardFocus() }
    }

    private func leaveKeyboardFocus() {
        if model?.idle.hasKeyboardFocus == true { makeFirstResponder(nil) }
    }
}

/// Empile la vidéo et l'interface, reçoit les fichiers déposés.
final class PlayerRootView: NSView {
    private let model: PlayerModel
    private let overlay: NSView

    init(model: PlayerModel, overlay: NSView) {
        self.model = model
        self.overlay = overlay
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        overlay.autoresizingMask = [.width, .height]
        addSubview(overlay)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) non utilisé") }

    func embed(_ videoView: NSView) {
        videoView.frame = bounds
        videoView.autoresizingMask = [.width, .height]
        addSubview(videoView, positioned: .below, relativeTo: overlay)
    }

    override func layout() {
        super.layout()
        overlay.frame = bounds
    }

    private func files(_ info: any NSDraggingInfo) -> [URL] {
        info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { files(sender).isEmpty ? [] : .copy }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let opened = model.open(files(sender))
        if opened { NSApp.activate() }
        return opened
    }
}

@MainActor
final class PlayerWindowController: NSWindowController, NSWindowDelegate {
    private let model: PlayerModel
    private let root: PlayerRootView
    private let pip: PiPController
    private var voiceOver: NSKeyValueObservation?

    init(model: PlayerModel) {
        self.model = model
        let hosting = NSHostingView(rootView: PlayerView().environment(model))
        hosting.safeAreaRegions = []
        hosting.sizingOptions = []
        root = PlayerRootView(model: model, overlay: hosting)
        pip = PiPController(model: model)
        let window = PlayerWindow(contentRect: NSRect(origin: .zero, size: Tokens.defaultWindow),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
        super.init(window: window)
        window.model = model
        window.delegate = self
        window.title = "Lumen"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = .black
        window.contentMinSize = Tokens.minimumWindow
        window.collectionBehavior = [.fullScreenPrimary]
        window.acceptsMouseMovedEvents = true
        window.isReleasedWhenClosed = false
        window.contentView = root
        window.setContentSize(Tokens.defaultWindow)
        window.center()
        root.embed(model.engine.videoView)

        pip.onReturn = { [weak self] in
            guard let self else { return }
            root.embed(model.engine.videoView)
        }
        model.toggleFullScreen = { [weak window] in window?.toggleFullScreen(nil) }
        model.togglePictureInPicture = { [weak self] in self?.pip.toggle() }
        model.showOpenPanel = { [weak self] in self?.chooseFile(subtitles: false) }
        model.showSubtitlePanel = { [weak self] in self?.chooseFile(subtitles: true) }
        model.onVideoSize = { [weak self] in self?.fit($0) }
        model.idle.onHide = { [weak self] in self?.hideCursor() }
        voiceOver = NSWorkspace.shared.observe(\.isVoiceOverEnabled, options: [.initial, .new]) { [weak model] _, _ in
            Task { @MainActor in model?.idle.set(.voiceOver, NSWorkspace.shared.isVoiceOverEnabled) }
        }
        syncWithModel()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) non utilisé") }

    /// Boutons de fenêtre et titre suivent l'overlay.
    private func syncWithModel() {
        withObservationTracking {
            let visible = model.idle.isVisible || !model.hasMedia
            let title = model.hasMedia ? model.title : "Lumen"
            if window?.title != title { window?.title = title }
            guard let titlebar = window?.standardWindowButton(.closeButton)?.superview, !model.isFullScreen else {
                window?.standardWindowButton(.closeButton)?.superview?.alphaValue = 1
                return
            }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = visible ? Motion.titlebarIn : Motion.titlebarOut
                titlebar.animator().alphaValue = visible ? 1 : 0
            }
        } onChange: { [weak self] in
            Task { @MainActor in self?.syncWithModel() }
        }
    }

    private func hideCursor() {
        guard let window, window.isKeyWindow, let content = window.contentView else { return }
        guard content.bounds.contains(content.convert(window.mouseLocationOutsideOfEventStream, from: nil)) else { return }
        NSCursor.setHiddenUntilMouseMoves(true)
    }

    /// Donne à la fenêtre le rapport d'aspect de la vidéo, sans dépasser 80 % de l'écran.
    private func fit(_ video: CGSize) {
        guard let window, !model.isFullScreen, let screen = window.screen ?? .main else { return }
        let available = CGSize(width: screen.visibleFrame.width * 0.8, height: screen.visibleFrame.height * 0.8)
        let points = CGSize(width: video.width / screen.backingScaleFactor, height: video.height / screen.backingScaleFactor)
        let wanted = CGSize(width: max(points.width, Tokens.defaultWindow.width), height: max(points.height, Tokens.defaultWindow.height))
        var size = MediaNaming.fit(video, in: CGSize(width: min(wanted.width, available.width), height: min(wanted.height, available.height)))
        size.width = max(size.width, Tokens.minimumWindow.width)
        size.height = max(size.height, Tokens.minimumWindow.height)
        let old = window.frame
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        frame.origin = NSPoint(x: old.midX - frame.width / 2, y: old.midY - frame.height / 2)
        window.setFrame(window.constrainFrameRect(frame, to: screen), display: true, animate: false)
    }

    private func chooseFile(subtitles: Bool) {
        guard let window else { return }
        let panel = NSOpenPanel()
        let extensions = subtitles ? PlayerModel.subtitleExtensions : PlayerModel.videoExtensions
        panel.allowedContentTypes = extensions.compactMap { UTType(filenameExtension: $0) } + (subtitles ? [] : [.movie])
        panel.message = subtitles ? "Choisissez un fichier de sous-titres" : "Choisissez une vidéo"
        panel.beginSheetModal(for: window) { [model] response in
            if response == .OK { model.open(panel.urls) }
        }
    }

    func windowDidEnterFullScreen(_ notification: Notification) { model.isFullScreen = true; syncTitlebar() }
    func windowWillExitFullScreen(_ notification: Notification) { model.isFullScreen = false }
    func windowWillClose(_ notification: Notification) {
        model.pause()
        pip.close(pausing: true)
    }

    private func syncTitlebar() { window?.standardWindowButton(.closeButton)?.superview?.alphaValue = 1 }
}

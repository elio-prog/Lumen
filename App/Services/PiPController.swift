import AppKit
import SwiftUI

/// Image dans l'image : la vue vidéo passe dans un panneau flottant, la lecture continue.
/// VLCKit 4.0.0-b1 ne fournit pas de PiP sur macOS, voir docs/decisions.md.
@MainActor
final class PiPController: NSObject, NSWindowDelegate {
    private let model: PlayerModel
    private var panel: NSPanel?
    private var lastFrame: NSRect?
    /// La fenêtre principale reprend la vue vidéo.
    var onReturn: () -> Void = {}

    init(model: PlayerModel) { self.model = model }

    func toggle() { panel == nil ? open() : close(pausing: false) }

    private func open() {
        guard model.hasMedia else { return }
        let aspect = model.videoSize.width > 0 ? model.videoSize : CGSize(width: 16, height: 9)
        let size = CGSize(width: Tokens.Pip.width, height: (Tokens.Pip.width * aspect.height / aspect.width).rounded())
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.titled, .resizable, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { panel.standardWindowButton(button)?.isHidden = true }
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.backgroundColor = .black
        panel.contentAspectRatio = size
        panel.contentMinSize = CGSize(width: Tokens.Pip.minimumWidth, height: Tokens.Pip.minimumWidth * size.height / size.width)
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.title = "Image dans l’image"

        let controls = NSHostingView(rootView: PiPControls(restore: { [weak self] in self?.restore() },
                                                           dismiss: { [weak self] in self?.close(pausing: true) }).environment(model))
        controls.safeAreaRegions = []
        controls.sizingOptions = []
        let content = NSView(frame: NSRect(origin: .zero, size: size))
        let video = model.engine.videoView
        for view in [video, controls] {
            view.frame = content.bounds
            view.autoresizingMask = [.width, .height]
            content.addSubview(view)
        }
        panel.contentView = content
        panel.setFrame(frame(for: size), display: true)
        panel.orderFrontRegardless()
        self.panel = panel
        model.isPictureInPicture = true
    }

    /// Même place que la dernière fois, sinon en haut à droite de l'écran.
    private func frame(for size: CGSize) -> NSRect {
        if let lastFrame, NSScreen.screens.contains(where: { $0.visibleFrame.intersects(lastFrame) }) {
            let height = lastFrame.width * size.height / size.width
            return NSRect(x: lastFrame.minX, y: lastFrame.maxY - height, width: lastFrame.width, height: height)
        }
        let screen = NSScreen.main?.visibleFrame ?? .zero
        return NSRect(x: screen.maxX - size.width - Tokens.Pip.screenMargin, y: screen.maxY - size.height - Tokens.Pip.screenMargin,
                      width: size.width, height: size.height)
    }

    private func restore() {
        close(pausing: false)
        NSApp.activate()
        NSApp.windows.first { $0 is PlayerWindow }?.makeKeyAndOrderFront(nil)
    }

    func close(pausing: Bool) {
        guard let panel else { return }
        if pausing { model.pause() }
        lastFrame = panel.frame
        self.panel = nil
        onReturn()
        panel.orderOut(nil)
        model.isPictureInPicture = false
    }

    var panelFrame: NSRect? { panel?.frame }
}

/// Contrôles du panneau, visibles au survol.
private struct PiPControls: View {
    @Environment(PlayerModel.self) private var model
    let restore: () -> Void
    let dismiss: () -> Void
    @State private var isHovered = false

    var body: some View {
        ZStack {
            Color.clear.contentShape(Rectangle())
            Group {
                HStack {
                    button("xmark", "Fermer l’image dans l’image", action: dismiss)
                    Spacer()
                    button("pip.exit", "Revenir à la fenêtre", action: restore)
                }
                .padding(Tokens.Pip.corner)
                .frame(maxHeight: .infinity, alignment: .top)
                HStack(spacing: Tokens.Pip.screenMargin) {
                    button("gobackward.10", "Reculer de 10 secondes") { model.skip(forward: false) }
                    button(model.isPlaying ? "pause.fill" : "play.fill", model.isPlaying ? "Pause" : "Lecture") { model.togglePlayback() }
                    button("goforward.10", "Avancer de 10 secondes") { model.skip(forward: true) }
                }
            }
            .opacity(isHovered || !model.isPlaying ? 1 : 0)
            .animation(Motion.overlayIn, value: isHovered)
        }
        .foregroundStyle(.white)
        .onHover { isHovered = $0 }
        .modifier(AccessibilitySettings())
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
    }

    private func button(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: Tokens.Pip.icon, weight: .semibold))
                .modifier(SymbolReplacement())
                .frame(width: Tokens.Pip.button, height: Tokens.Pip.button)
                .glassEffect(.regular.interactive(), in: .circle)
                .contentShape(Circle())
        }
        .buttonStyle(ControlButtonStyle(opacity: Tokens.Opacity.centerIcon))
        .accessibilityLabel(label)
        .help(label)
    }
}

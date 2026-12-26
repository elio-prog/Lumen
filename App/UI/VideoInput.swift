import SwiftUI

/// Reçoit clics, défilement et mouvements du pointeur là où il n'y a pas de contrôle.
struct VideoInput: NSViewRepresentable {
    let model: PlayerModel
    func makeNSView(context: Context) -> VideoInputView { VideoInputView(model: model) }
    func updateNSView(_ view: VideoInputView, context: Context) {}
}

final class VideoInputView: NSView {
    private let model: PlayerModel
    private var pendingClick: Task<Void, Never>?
    private var dragOrigin: NSPoint?
    private var didDrag = false

    init(model: PlayerModel) {
        self.model = model
        super.init(frame: .zero)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) non utilisé") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseMoved(with event: NSEvent) { model.idle.activity() }
    override func mouseExited(with event: NSEvent) { if !model.isFullScreen { model.idle.pointerExited() } }

    override func mouseDown(with event: NSEvent) {
        dragOrigin = event.locationInWindow
        didDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let dragOrigin, !didDrag, !model.isFullScreen else { return }
        let point = event.locationInWindow
        guard hypot(point.x - dragOrigin.x, point.y - dragOrigin.y) > 4 else { return }
        didDrag = true
        window?.performDrag(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        guard !didDrag else { return }
        click(count: event.clickCount)
    }

    /// Un clic simple attend de savoir s'il devient un double-clic.
    func click(count: Int) {
        pendingClick?.cancel()
        pendingClick = nil
        if model.popover != nil { model.popover = nil; return }
        guard model.hasMedia else { return }
        if count >= 2 { return model.toggleFullScreen() }
        pendingClick = Task { [model] in
            try? await Task.sleep(for: Motion.singleClickDelay)
            if !Task.isCancelled { model.togglePlayback() }
        }
    }

    override func scrollWheel(with event: NSEvent) {
        guard model.hasMedia, event.momentumPhase == [], abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX) else { return }
        let direction = event.isDirectionInvertedFromDevice ? 1.0 : -1.0
        let step = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY / 400 : event.scrollingDeltaY * 0.02
        let volume = model.volume - step * direction
        model.setVolume(volume)
        model.showVolumeToast()
    }
}

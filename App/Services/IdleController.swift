import Foundation
import Observation

/// Décide quand l'overlay est visible.
@MainActor @Observable
final class IdleController {
    /// Tant qu'une raison est active, l'overlay reste affiché.
    enum Blocker: Hashable { case notPlaying, scrubbing, hover(String), popover, focus(String), voiceOver }
    typealias Scheduler = @MainActor (Duration, @escaping @MainActor () -> Void) -> Task<Void, Never>?

    private(set) var isVisible = true
    private(set) var blockers: Set<Blocker> = [.notPlaying]

    @ObservationIgnored var onHide: (() -> Void)?
    @ObservationIgnored private let delay: Duration
    @ObservationIgnored private let schedule: Scheduler
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var generation = 0

    init(delay: Duration = Motion.idleDelay, schedule: @escaping Scheduler = IdleController.sleep) {
        self.delay = delay
        self.schedule = schedule
    }

    static let sleep: Scheduler = { delay, action in
        Task { @MainActor in
            try? await Task.sleep(for: delay)
            if !Task.isCancelled { action() }
        }
    }

    var hasKeyboardFocus: Bool {
        blockers.contains { if case .focus = $0 { true } else { false } }
    }

    /// Le pointeur a bougé, ou l'utilisateur a navigué au clavier.
    func activity() {
        isVisible = true
        restart()
    }

    func set(_ blocker: Blocker, _ active: Bool) {
        let changed = active ? blockers.insert(blocker).inserted : blockers.remove(blocker) != nil
        guard changed else { return }
        // Une pause au clavier montre aussi l'overlay : il ne se masque jamais en pause.
        if active, blocker == .notPlaying || blocker == .voiceOver { isVisible = true }
        restart()
    }

    /// Le pointeur a quitté la fenêtre.
    func pointerExited() {
        guard blockers.isEmpty else { return }
        hide()
    }

    private func restart() {
        pending?.cancel()
        pending = nil
        generation += 1
        guard blockers.isEmpty, isVisible else { return }
        let expected = generation
        pending = schedule(delay) { [weak self] in
            guard let self, expected == generation, blockers.isEmpty else { return }
            hide()
        }
    }

    private func hide() {
        pending?.cancel()
        guard isVisible else { return }
        isVisible = false
        onHide?()
    }
}

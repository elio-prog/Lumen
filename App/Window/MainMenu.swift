import AppKit

/// Élément de menu porté par une fermeture.
final class ActionMenuItem: NSMenuItem {
    private let handler: () -> Void
    fileprivate let isAllowed: () -> Bool
    fileprivate let isChecked: () -> Bool

    init(_ title: String, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = [], enabled: @escaping () -> Bool = { true },
         checked: @escaping () -> Bool = { false }, handler: @escaping () -> Void) {
        self.handler = handler
        isAllowed = enabled
        isChecked = checked
        super.init(title: title, action: #selector(run), keyEquivalent: key)
        keyEquivalentModifierMask = modifiers
        target = self
    }

    required init(coder: NSCoder) { fatalError("init(coder:) non utilisé") }

    @objc private func run() { handler() }

    /// Second raccourci pour la même action, invisible dans le menu.
    func alternate(_ key: String, _ modifiers: NSEvent.ModifierFlags) -> ActionMenuItem {
        let item = ActionMenuItem(title, key, modifiers, enabled: isAllowed, checked: isChecked, handler: handler)
        item.isHidden = true
        item.allowsKeyEquivalentWhenHidden = true
        return item
    }
}

extension ActionMenuItem: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        state = isChecked() ? .on : .off
        return isAllowed()
    }
}

/// Toutes les actions du lecteur, avec leurs raccourcis. Un réglage au clavier affiche un toast, pas l'overlay.
@MainActor
final class MainMenu {
    enum Key {
        static let left = String(UnicodeScalar(NSLeftArrowFunctionKey)!)
        static let right = String(UnicodeScalar(NSRightArrowFunctionKey)!)
        static let up = String(UnicodeScalar(NSUpArrowFunctionKey)!)
        static let down = String(UnicodeScalar(NSDownArrowFunctionKey)!)
    }

    private let model: PlayerModel
    init(model: PlayerModel) { self.model = model }

    func build() -> NSMenu {
        let main = NSMenu()
        for menu in [appMenu(), fileMenu(), playbackMenu(), soundMenu(), subtitlesMenu(), viewMenu(), windowMenu()] {
            let item = NSMenuItem()
            item.submenu = menu
            main.addItem(item)
        }
        return main
    }

    private var hasMedia: () -> Bool { { [model] in model.hasMedia } }

    private func menu(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
        let menu = NSMenu(title: title)
        items.forEach(menu.addItem)
        return menu
    }

    private func appMenu() -> NSMenu {
        menu("Lumen", [
            NSMenuItem(title: "À propos de Lumen", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: ""),
            .separator(),
            NSMenuItem(title: "Masquer Lumen", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"),
            .separator(),
            NSMenuItem(title: "Quitter Lumen", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"),
        ])
    }

    private func fileMenu() -> NSMenu {
        menu("Fichier", [
            ActionMenuItem("Ouvrir…", "o", .command) { [model] in model.showOpenPanel() },
            ActionMenuItem("Ajouter des sous-titres…", enabled: hasMedia) { [model] in model.showSubtitlePanel() },
            .separator(),
            NSMenuItem(title: "Fermer la fenêtre", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"),
        ])
    }

    private func playbackMenu() -> NSMenu {
        menu("Lecture", [
            ActionMenuItem("Lecture / pause", " ", enabled: hasMedia) { [model] in model.togglePlayback() },
            .separator(),
            ActionMenuItem("Reculer de 10 secondes", Key.left, enabled: hasMedia) { [weak self] in self?.skip(forward: false) },
            ActionMenuItem("Avancer de 10 secondes", Key.right, enabled: hasMedia) { [weak self] in self?.skip(forward: true) },
            ActionMenuItem("Image précédente", Key.left, .shift, enabled: hasMedia) { [model] in model.step(forward: false) },
            ActionMenuItem("Image suivante", Key.right, .shift, enabled: hasMedia) { [model] in model.step(forward: true) },
            ActionMenuItem("Chapitre précédent", Key.left, .command, enabled: { [model] in !model.chapters.isEmpty }) { [weak self] in self?.chapter(forward: false) },
            ActionMenuItem("Chapitre suivant", Key.right, .command, enabled: { [model] in !model.chapters.isEmpty }) { [weak self] in self?.chapter(forward: true) },
            .separator(),
            ActionMenuItem("Ralentir", Key.down, .shift, enabled: hasMedia) { [weak self] in self?.changeRate(by: -1) },
            ActionMenuItem("Accélérer", Key.up, .shift, enabled: hasMedia) { [weak self] in self?.changeRate(by: 1) },
            ActionMenuItem("Vitesse normale", "r", enabled: hasMedia) { [weak self] in self?.setRate(1) },
        ])
    }

    private func soundMenu() -> NSMenu {
        let down = ActionMenuItem("Baisser le volume", Key.down) { [weak self] in self?.changeVolume(by: -0.05) }
        let up = ActionMenuItem("Augmenter le volume", Key.up) { [weak self] in self?.changeVolume(by: 0.05) }
        return menu("Son", [
            up, up.alternate(Key.up, .command), down, down.alternate(Key.down, .command),
            ActionMenuItem("Muet", "m", checked: { [model] in model.isMuted }) { [model] in
                model.toggleMute()
                model.showVolumeToast()
            },
        ])
    }

    private func subtitlesMenu() -> NSMenu {
        let bigger = ActionMenuItem("Agrandir", "+", .command, enabled: hasMedia) { [weak self] in self?.changeScale(by: 0.1) }
        return menu("Sous-titres", [
            ActionMenuItem("Afficher les sous-titres", "s", enabled: { [model] in !model.textTracks.isEmpty },
                           checked: { [model] in model.subtitlesEnabled }) { [weak self] in self?.toggleSubtitles() },
            .separator(),
            ActionMenuItem("Avancer de 50 ms", "g", enabled: hasMedia) { [weak self] in self?.changeDelay(by: -PlayerModel.delayStep) },
            ActionMenuItem("Retarder de 50 ms", "h", enabled: hasMedia) { [weak self] in self?.changeDelay(by: PlayerModel.delayStep) },
            .separator(),
            bigger, bigger.alternate("=", .command),
            ActionMenuItem("Réduire", "-", .command, enabled: hasMedia) { [weak self] in self?.changeScale(by: -0.1) },
        ])
    }

    private func viewMenu() -> NSMenu {
        let full = ActionMenuItem("Plein écran", "f", [.control, .command], checked: { [model] in model.isFullScreen }) { [model] in model.toggleFullScreen() }
        return menu("Présentation", [
            full, full.alternate("f", []),
            ActionMenuItem("Image dans l’image", "p", [.option, .command], enabled: hasMedia,
                           checked: { [model] in model.isPictureInPicture }) { [model] in model.togglePictureInPicture() },
        ])
    }

    private func windowMenu() -> NSMenu {
        let menu = menu("Fenêtre", [
            NSMenuItem(title: "Placer dans le Dock", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m"),
        ])
        NSApp.windowsMenu = menu
        return menu
    }

    // MARK: Actions avec toast

    private func skip(forward: Bool) {
        model.skip(forward: forward)
        model.showToast(forward ? "goforward.10" : "gobackward.10", TransportCluster.total(model.skipTotal))
    }

    private func chapter(forward: Bool) {
        if let chapter = model.skipChapter(forward: forward) { model.showToast("list.bullet", chapter.name) }
    }

    private func changeRate(by step: Int) {
        let index = PlayerModel.rates.firstIndex { $0 >= model.rate } ?? 2
        setRate(PlayerModel.rates[min(PlayerModel.rates.count - 1, max(0, index + step))])
    }

    private func setRate(_ rate: Double) {
        model.setRate(rate)
        model.showToast("gauge.with.dots.needle.50percent", TimeFormat.rate(rate))
    }

    private func changeVolume(by step: Double) {
        model.setVolume(model.volume + step)
        model.showVolumeToast()
    }

    private func toggleSubtitles() {
        model.toggleSubtitles()
        let name = model.textTracks.first(where: \.isSelected)?.name
        model.showToast("captions.bubble", name ?? "Sous-titres désactivés")
    }

    private func changeDelay(by step: Int) {
        model.setSubtitleDelay(model.subtitleDelay + step)
        model.showToast("captions.bubble", "Délai \(TimeFormat.delay(model.subtitleDelay))")
    }

    private func changeScale(by step: Double) {
        guard model.canScaleSubtitles else { return model.showToast("captions.bubble", "Taille fixée par les sous-titres") }
        model.setSubtitleScale(model.subtitleScale + step)
        model.showToast("captions.bubble", "Taille \(TimeFormat.percent(model.subtitleScale))")
    }
}

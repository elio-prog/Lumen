#if DEBUG
import AppKit
import ApplicationServices

/// Outils de vérification, absents de la version Release.
/// LUMEN_REFERENCE=1 : reproduit docs/reference.png avec le moteur factice.
/// LUMEN_COMMANDS=<fifo> : pilote l'app par des commandes texte.
@MainActor
enum DebugSupport {
    private static let environment = ProcessInfo.processInfo.environment

    static func referenceModel() -> PlayerModel? {
        guard environment["LUMEN_REFERENCE"] != nil else { return nil }
        let engine = MockEngine()
        engine.chapters = [Chapter(id: 0, name: "Chapitre 1", start: 0)]
        let model = PlayerModel(engine: engine)
        model.open([URL(filePath: "/film.mkv")])
        engine.onEvent?(.info(MediaInfo(title: "Tron: l'héritage", date: "2011", videoSize: .zero)))
        engine.onEvent?(.duration(7_517_000))
        engine.onEvent?(.chaptersChanged)
        engine.onEvent?(.time(1_336_000))
        engine.pause()
        return model
    }

    static func start(model: PlayerModel, window: NSWindow?) {
        if environment["LUMEN_REFERENCE"] != nil, let window {
            window.setFrame(NSRect(x: 0, y: 0, width: 1512, height: 949), display: true)
        }
        print("fenêtre=\(window?.windowNumber ?? 0)")
        fflush(stdout)
        guard let path = environment["LUMEN_COMMANDS"] else { return }
        Thread.detachNewThread {
            guard let file = fopen(path, "r") else { return }
            while let line = readCommand(file) { DispatchQueue.main.async { run(line, model, window) } }
        }
    }

    nonisolated private static func readCommand(_ file: UnsafeMutablePointer<FILE>) -> String? {
        var buffer = [CChar](repeating: 0, count: 4096)
        guard fgets(&buffer, Int32(buffer.count), file) != nil else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self).trimmingCharacters(in: .newlines)
    }

    private static func run(_ line: String, _ model: PlayerModel, _ window: NSWindow?) {
        let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
        guard let name = parts.first else { return }
        let argument = parts.count > 1 ? parts[1] : ""
        switch name {
        case "open": model.open([URL(filePath: argument)])
        case "toggle": model.togglePlayback()
        case "seek": model.seek(to: Int(argument) ?? 0)
        case "skip": model.skip(forward: argument == "+")
        case "step": model.step(forward: argument == "+")
        case "popover": model.popover = PopoverKind(rawValue: argument)
        case "sub": model.selectTextTrack(Int(argument).flatMap { model.textTracks.indices.contains($0) ? model.textTracks[$0].id : nil })
        case "audio": if let i = Int(argument) { model.selectAudioTrack(model.audioTracks[i].id) }
        case "scale": model.setSubtitleScale(Double(argument) ?? 1)
        case "subdelay": model.setSubtitleDelay(Int(argument) ?? 0)
        case "audiodelay": model.setAudioDelay(Int(argument) ?? 0)
        case "rate": model.setRate(Double(argument) ?? 1)
        case "mute": model.setMuted(true)
        case "hover": argument == "off" ? model.clearPreview() : model.showPreview(at: Int(argument) ?? 0)
        case "scrub": model.scrubTime == nil ? model.beginScrub(at: Int(argument) ?? 0) : model.scrub(to: Int(argument) ?? 0)
        case "endscrub": model.endScrub()
        case "pip": model.togglePictureInPicture()
        case "full": model.toggleFullScreen()
        case "activity": model.idle.activity()
        case "size":
            let numbers = argument.split(separator: " ").compactMap { Double($0) }
            if numbers.count == 2 { window?.setContentSize(CGSize(width: numbers[0], height: numbers[1])) }
        case "key":
            // « key 0x0020 » ou « key shift 0xF702 » : passe par le vrai chemin des menus.
            let words = argument.split(separator: " ")
            var flags: NSEvent.ModifierFlags = []
            if words.contains("shift") { flags.insert(.shift) }
            if words.contains("cmd") { flags.insert(.command) }
            if words.contains("alt") { flags.insert(.option) }
            guard let code = words.last.flatMap({ UInt32($0.dropFirst(2), radix: 16) }), let scalar = UnicodeScalar(code) else { return }
            if code >= 0xF700 { flags.formUnion([.function, .numericPad]) }
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window?.windowNumber ?? 0,
                                         context: nil, characters: String(scalar), charactersIgnoringModifiers: String(scalar), isARepeat: false, keyCode: [0x1B: 53, 0x09: 48, 0x19: 48, 0x20: 49, 0x0D: 36][code] ?? 0)
            if let event { NSApp.sendEvent(event) }
        case "mouse":
            // « mouse click x y », « mouse double x y », « mouse drag x1 y1 x2 y2 », « mouse down/move/up x y » ; origine en haut à gauche.
            let words = argument.split(separator: " ")
            let n = words.dropFirst().compactMap { Double($0) }
            guard let window, let action = words.first, n.count >= 2 else { return }
            let height = window.contentView?.bounds.height ?? 0
            func send(_ type: NSEvent.EventType, _ x: Double, _ y: Double, _ count: Int = 1) {
                let event = NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: height - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: count, pressure: type == .leftMouseUp ? 0 : 1)
                if let event { NSApp.postEvent(event, atStart: false) }
            }
            switch action {
            case "click": send(.leftMouseDown, n[0], n[1]); send(.leftMouseUp, n[0], n[1])
            case "double": for i in 1...2 { send(.leftMouseDown, n[0], n[1], i); send(.leftMouseUp, n[0], n[1], i) }
            case "down": send(.leftMouseDown, n[0], n[1])
            case "move": send(.leftMouseDragged, n[0], n[1])
            case "up": send(.leftMouseUp, n[0], n[1])
            default: break
            }
        case "ax":
            // Ce que VoiceOver peut lire : rôle, libellé, valeur, état.
            func dump(_ element: Any, _ depth: Int) {
                guard depth < 30, let e = element as? any NSAccessibilityProtocol else { return }
                let label = e.accessibilityLabel() ?? ""
                let role = "\(depth) " + (e.accessibilityRole()?.rawValue ?? "-")
                let value = e.accessibilityValue().map { "\($0)" } ?? ""
                if !label.isEmpty || !value.isEmpty || role.hasSuffix("AXButton") { print("AX \(role) « \(label) » = \(value) actif=\(e.isAccessibilityEnabled())") }
                e.accessibilityChildren()?.forEach { dump($0, depth + 1) }
            }
            print("AX clé=\(window?.isKeyWindow ?? false) active=\(NSApp.isActive) clavier=\(NSApp.isFullKeyboardAccessEnabled) répondeur=\(window?.firstResponder.map { String(describing: type(of: $0)) } ?? "-")")
            // Lecture par l'API système. Sur le thread principal : AppKit y sert aussi les requêtes de VoiceOver.
            let adjust = argument.isEmpty ? nil : argument == "+"
            AXProbe.run(adjust: adjust)
            if let content = window?.contentView {
                dump(content, 0)
                for view in content.subviews {
                    print("AX vue \(type(of: view)) enfants=\(view.accessibilityChildren()?.count ?? -1)")
                    dump(view, 0)
                }
            }
        case "state": break
        case "quit": NSApp.terminate(nil)
        default: print("commande inconnue : \(name)")
        }
        if model.isPictureInPicture { print("panneaux=\(NSApp.windows.filter { $0 is NSPanel && $0.isVisible }.map { "\($0.windowNumber) \(Int($0.frame.width))x\(Int($0.frame.height))" })") }
        print("[\(line)] lecture=\(model.isPlaying) temps=\(model.time) durée=\(model.duration) titre=\(model.title) | \(model.subtitle) vitesse=\(model.rate) volume=\(model.volume) muet=\(model.isMuted) délai=\(model.subtitleDelay) taille=\(model.subtitleScale) subs=\(model.textTracks.filter(\.isSelected).map(\.name)) audio=\(model.audioTracks.filter(\.isSelected).map(\.name)) chapitres=\(model.chapters.count) visible=\(model.idle.isVisible) blocs=\(model.idle.blockers) toast=\(model.toast?.text ?? "-") pip=\(model.isPictureInPicture) vignette=\(model.preview.map { "\($0.time) \($0.image != nil)" } ?? "-") popover=\(model.popover?.rawValue ?? "-") échec=\(model.failure ?? "-")")
        fflush(stdout)
    }
}

/// Lit l'arbre d'accessibilité de l'app elle-même.
@MainActor
private enum AXProbe {
    static func run(adjust: Bool?) {
        func get(_ element: AXUIElement, _ key: String) -> Any? {
            var value: CFTypeRef?
            return AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success ? value : nil
        }
        func dump(_ element: AXUIElement, _ depth: Int) {
            let role = get(element, "AXRole") as? String ?? "?"
            let label = [get(element, "AXDescription"), get(element, "AXTitle")].compactMap { $0 as? String }.first { !$0.isEmpty } ?? ""
            let value = [get(element, "AXValue"), get(element, "AXValueDescription")].compactMap { $0.map { "\($0)" } }.joined(separator: " / ")
            // « ax + » ou « ax - » : ajuste tous les curseurs, comme VoiceOver.
            if let adjust, role == "AXSlider" { AXUIElementPerformAction(element, (adjust ? "AXIncrement" : "AXDecrement") as CFString) }
            var actions: CFArray?
            AXUIElementCopyActionNames(element, &actions)
            print("ARBRE", String(repeating: " ", count: depth) + role, "« \(label) »", value.prefix(60), "actif=\(get(element, "AXEnabled") ?? "-")", (actions as? [String] ?? []).map { String($0.prefix(12)) })
            if depth < 14 { for child in get(element, "AXChildren") as? [AXUIElement] ?? [] { dump(child, depth + 1) } }
        }
        let windows = get(AXUIElementCreateApplication(getpid()), "AXWindows") as? [AXUIElement]
        print("ARBRE fenêtres=\(windows?.count ?? -1) autorisé=\(AXIsProcessTrusted())")
        windows?.forEach { dump($0, 0) }
        fflush(stdout)
    }
}
#endif

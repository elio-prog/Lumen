// Prototype jetable (étape 0). Piloté par des commandes sur stdin ou par la capsule.
import AppKit
import AVKit
import SwiftUI
import VLCKit

let t0 = DispatchTime.now().uptimeNanoseconds
func now() -> Double { Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6 }
func log(_ s: String) { print(String(format: "[%9.1f] ", now()) + s); fflush(stdout) }

/// Surface vidéo : VLCKit y ajoute sa propre vue et y cherche le contrat PiP.
final class VideoSurface: NSView, VLCPictureInPictureDrawable {
    nonisolated let controller: PiPMediaController
    nonisolated(unsafe) var onReady: ((any VLCPictureInPictureWindowControlling) -> Void)?
    init(controller: PiPMediaController) {
        self.controller = controller
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
    }
    required init?(coder: NSCoder) { fatalError() }
    nonisolated func mediaController() -> (any VLCPictureInPictureMediaControlling)! { controller }
    nonisolated func pictureInPictureReady() -> (((any VLCPictureInPictureWindowControlling)?) -> Void)! {
        { [weak self] c in
            log("pip: pictureInPictureReady appelé, contrôleur = \(c.map { String(describing: type(of: $0)) } ?? "nil")")
            if let c { self?.onReady?(c) }
        }
    }
}

final class PiPMediaController: NSObject, VLCPictureInPictureMediaControlling, @unchecked Sendable {
    weak var player: VLCMediaPlayer?
    func play() { log("pip→play"); player?.play() }
    func pause() { log("pip→pause"); player?.pause() }
    func seek(by offset: Int64, completion: (() -> Void)!) {
        log("pip→seek \(offset)")
        if let p = player { p.time = VLCTime(int: p.time.intValue + Int32(offset)) }
        completion?()
    }
    func mediaLength() -> Int64 { player?.media?.length.value?.int64Value ?? 0 }
    func mediaTime() -> Int64 { player?.time.value?.int64Value ?? 0 }
    func isMediaSeekable() -> Bool { player?.isSeekable ?? false }
    func isMediaPlaying() -> Bool { player?.isPlaying ?? false }
}

@MainActor final class Proto: NSObject, VLCMediaPlayerDelegate {
    let player: VLCMediaPlayer
    let pipMedia = PiPMediaController()
    let surface: VideoSurface
    var pip: (any VLCPictureInPictureWindowControlling)?
    let ownPiP = OwnPiP()
    var panel: NSPanel?
    var xTarget: Int32 = -1, xStart = 0.0, xCount = 0, xArmed = false
    var stepsLeft = 0, forward = false, sentAt = 0.0, samples: [Double] = []

    override init() {
        // VOUT=samplebufferdisplay remplace le « --vout=macosx » (OpenGL) que VLCKit impose par défaut.
        if let v = ProcessInfo.processInfo.environment["VOUT"] { player = VLCMediaPlayer(options: ["--vout=\(v)"]) } else { player = VLCMediaPlayer() }
        surface = VideoSurface(controller: pipMedia)
        super.init()
        pipMedia.player = player
        player.delegate = self
        surface.onReady = { c in
            nonisolated(unsafe) let c = c
            DispatchQueue.main.async {
                self.pip = c
                c.stateChangeEventHandler = { started in log("pip: état = \(started ? "ouvert" : "fermé")") }
            }
        }
        player.drawable = surface
    }

    func open(_ path: String) {
        player.media = VLCMedia(url: URL(fileURLWithPath: path))
        player.play()
        player.audio?.isMuted = true
    }
    func steps(_ n: Int, forward f: Bool) { stepsLeft = n; forward = f; samples = []; step() }
    func step() {
        guard stepsLeft > 0 else {
            let s = samples.sorted()
            if !s.isEmpty {
                log(String(format: "pas %@ : n=%d médiane=%.1f ms p95=%.1f ms max=%.1f ms premier=%.1f ms",
                           forward ? "avant" : "arrière", s.count, s[s.count / 2], s[min(s.count - 1, s.count * 95 / 100)], s.last!, samples[0]))
            }
            return
        }
        stepsLeft -= 1; sentAt = now()
        forward ? player.gotoNextFrame() : player.gotoPreviousFrame()
    }
    func stepped(_ r: VLCMediaPlayerFrameStepResult, at t: Double) {
        if xTarget >= 0 {
            let cur = player.time.intValue
            log(String(format: "  x rappel n=%d time=%d r=%d +%.1f ms", xCount, cur, r.rawValue, t - xStart))
            if xCount > 0 && cur >= xTarget - 20 { log("xseek fini cible=\(xTarget) time=\(cur) en \(t - xStart) ms, \(xCount) pas"); xTarget = -1; return }
            xCount += 1; if xCount < 40 { player.gotoNextFrame() } else { xTarget = -1 }
            return
        }
        let dt = t - sentAt
        log(String(format: "  pas résultat=%d %.1f ms time=%d", r.rawValue, dt, player.time.intValue))
        if r == .pending { sentAt = now(); forward ? player.gotoNextFrame() : player.gotoPreviousFrame(); return }
        if r == .success { samples.append(dt); step() } else { log("pas : ÉCHEC \(r.rawValue)"); stepsLeft = 0 }
    }
    // Les rappels arrivent sur un thread libVLC : on revient sur le MainActor.
    // L'horodatage est pris avant le saut de thread.
    nonisolated func mediaPlayer(_ player: VLCMediaPlayer, nextFrameSteppedWith result: VLCMediaPlayerFrameStepResult) {
        let t = now(); DispatchQueue.main.async { self.stepped(result, at: t) }
    }
    nonisolated func mediaPlayer(_ player: VLCMediaPlayer, previousFrameSteppedWith result: VLCMediaPlayerFrameStepResult) {
        let t = now(); DispatchQueue.main.async { self.stepped(result, at: t) }
    }
    nonisolated func mediaPlayerStateChanged(_ newState: VLCMediaPlayerState) {
        let main = Thread.isMainThread
        DispatchQueue.main.async { log("état = \(VLCMediaPlayerStateToString(newState)) (rappel sur thread principal : \(main))"); self.pip?.invalidatePlaybackState() }
    }

    func run(_ line: String) {
        let a = line.split(separator: " ").map(String.init)
        guard let c = a.first else { return }
        log("> \(line)")
        switch c {
        case "play": player.play()
        case "pause": player.pause()
        case "prev": steps(Int(a.dropFirst().first ?? "1") ?? 1, forward: false)
        case "next": steps(Int(a.dropFirst().first ?? "1") ?? 1, forward: true)
        case "seek": player.time = VLCTime(int: Int32(a[1])!)
        case "pip": pip == nil ? log("pip: AUCUN contrôleur") : (a[1] == "on" ? pip!.startPictureInPicture() : pip!.stopPictureInPicture())
        case "info":
            log("time=\(player.time.intValue) playing=\(player.isPlaying) taille=\(player.videoSize) subs=\(player.textTracks.map { "\($0.trackName) sel=\($0.isSelected)" })")
            for w in NSApp.windows { log("fenêtre \(w.windowNumber) \(type(of: w)) \(w.frame) visible=\(w.isVisible)") }
            func dump(_ v: NSView, _ d: Int) { log(String(repeating: "  ", count: d) + "\(type(of: v)) \(v.frame) calque=\(v.layer.map { String(describing: type(of: $0)) } ?? "-")"); v.subviews.forEach { dump($0, d + 1) } }
            dump(surface, 1)
        case "layers":
            func ld(_ l: CALayer, _ d: Int) {
                log(String(repeating: " ", count: d) + "\(type(of: l)) frame=\(l.frame) masque=\(l.autoresizingMask.rawValue) grav=\((l as? AVSampleBufferDisplayLayer)?.videoGravity.rawValue ?? l.contentsGravity.rawValue) délégué=\(l.delegate.map { String(describing: type(of: $0)) } ?? "-") t=\(l.transform.m11)")
                if d < 14 { l.sublayers?.forEach { ld($0, d + 1) } }
            }
            for w in NSApp.windows { log("== \(type(of: w)) \(w.frame)"); if let l = w.contentView?.superview?.layer ?? w.contentView?.layer { ld(l, 1) } }
        case "jump": let d = Double(a[1])!; d < 0 ? player.jumpBackward(-d) : player.jumpForward(d)
        case "xseek": // saut exact en pause : viser avant, puis avancer image par image jusqu'à la cible
            let target = Int32(a[1])!, lead = Int32(a.count > 2 ? a[2] : "300")!, t = now()
            player.time = VLCTime(int: max(0, target - lead))
            xTarget = target; xStart = t; xCount = 0; xArmed = false
            // le premier rappel (non demandé) signale que le saut est fait
        case "time": log("time=\(player.time.intValue) playing=\(player.isPlaying)")
        case "fitA":
            if let v = NSApp.windows.first(where: { String(describing: type(of: $0)) == "PIPPanel" })?.contentView?.subviews.first {
                v.autoresizingMask = [.width, .height]; v.frame = v.superview!.bounds
                log("fitA \(type(of: v)) → \(v.frame)")
            }
        case "fitB": // la surface prend la taille du panneau, ancrée en bas à gauche
            let W = Double(a[1])!; surface.autoresizingMask = []; surface.frame = NSRect(x: 0, y: 0, width: W, height: W * 9 / 16); log("fitB \(surface.frame)")
        case "panel":
            if a[1] == "on" {
                let W = 480.0
                let p = NSPanel(contentRect: NSRect(x: 900, y: 600, width: W, height: W * 9 / 16), styleMask: [.borderless, .resizable, .nonactivatingPanel], backing: .buffered, defer: false)
                p.level = .floating; p.isMovableByWindowBackground = true; p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
                p.contentAspectRatio = NSSize(width: 16, height: 9); p.backgroundColor = .black
                let t = now(); surface.frame = NSRect(x: 0, y: 0, width: W, height: W * 9 / 16); surface.autoresizingMask = [.width, .height]
                p.contentView!.addSubview(surface); p.orderFrontRegardless(); panel = p
                log("panneau ouvert \(p.windowNumber) en \(now() - t) ms time=\(player.time.intValue)")
            } else if a[1] == "off" {
                surface.frame = root.bounds; root.addSubview(surface, positioned: .below, relativeTo: overlay)
                panel?.orderOut(nil); panel = nil; log("panneau fermé time=\(player.time.intValue) playing=\(player.isPlaying)")
            } else { let W = Double(a[1])!; panel?.setFrame(NSRect(x: 700, y: 500, width: W, height: W * 9 / 16), display: true, animate: true); log("panneau \(panel!.frame.size) surface \(surface.frame.size)") }
        case "pipinfo":
            if let w = NSApp.windows.first(where: { String(describing: type(of: $0)) == "PIPPanel" }) { log("panneau \(w.frame.size) vues \(w.contentView!.subviews.map { "\(type(of: $0)) \($0.frame)" })") }
        case "pipsize":
            // Simule le redimensionnement par l'utilisateur.
            if let w = NSApp.windows.first(where: { String(describing: type(of: $0)) == "PIPPanel" }) {
                let W = Double(a[1])!; w.setFrame(NSRect(x: w.frame.maxX - W, y: w.frame.maxY - W * 9 / 16, width: W, height: W * 9 / 16), display: true, animate: true)
                log("PIPPanel \(w.frame)")
            }
        case "sub": player.textTracks.first?.isSelectedExclusively = true
        case "avpip": a[1] == "on" ? ownPiP.start(in: surface, media: pipMedia) : ownPiP.stop()
        case "quit": NSApp.terminate(nil)
        default: log("commande inconnue")
        }
    }
}

/// PiP avec l'API publique AVKit, branché sur le calque que libVLC alimente.
@MainActor final class OwnPiP: NSObject, @preconcurrency AVPictureInPictureControllerDelegate, @preconcurrency AVPictureInPictureSampleBufferPlaybackDelegate {
    var controller: AVPictureInPictureController?
    var media: PiPMediaController?
    var obs: NSKeyValueObservation?
    func findLayer(_ l: CALayer?) -> AVSampleBufferDisplayLayer? {
        guard let l else { return nil }
        if let s = l as? AVSampleBufferDisplayLayer { return s }
        for c in l.sublayers ?? [] { if let s = findLayer(c) { return s } }
        return nil
    }
    func start(in view: NSView, media: PiPMediaController) {
        self.media = media
        log("avpip: pris en charge = \(AVPictureInPictureController.isPictureInPictureSupported())")
        if controller == nil {
            guard let layer = findLayer(view.layer) else { log("avpip: pas d'AVSampleBufferDisplayLayer"); return }
            log("avpip: calque \(layer.bounds)")
            let c = AVPictureInPictureController(contentSource: .init(sampleBufferDisplayLayer: layer, playbackDelegate: self))
            c.delegate = self
            obs = c.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { c, _ in log("avpip: possible = \(c.isPictureInPicturePossible)") }
            controller = c
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.controller?.startPictureInPicture() }
    }
    func fit() { if let l = controller?.contentSource?.sampleBufferDisplayLayer, let s = l.superlayer { l.frame = s.bounds; log("fit → \(l.frame)") } }
    func stop() { controller?.stopPictureInPicture() }
    func pictureInPictureControllerDidStartPictureInPicture(_ c: AVPictureInPictureController) { log("avpip: OUVERT") }
    func pictureInPictureControllerDidStopPictureInPicture(_ c: AVPictureInPictureController) { log("avpip: FERMÉ time=\(media?.mediaTime() ?? -1)") }
    func pictureInPictureController(_ c: AVPictureInPictureController, failedToStartPictureInPictureWithError e: any Error) { log("avpip: ÉCHEC \(e)") }
    func pictureInPictureController(_ c: AVPictureInPictureController, restoreUserInterfaceForPictureInPictureStopWithCompletionHandler h: @escaping (Bool) -> Void) { log("avpip: restaurer"); h(true) }
    func pictureInPictureController(_ c: AVPictureInPictureController, setPlaying p: Bool) { log("avpip: setPlaying \(p)"); p ? media?.play() : media?.pause() }
    func pictureInPictureControllerTimeRangeForPlayback(_ c: AVPictureInPictureController) -> CMTimeRange {
        let t = Double(media?.mediaTime() ?? 0) / 1000, d = Double(media?.mediaLength() ?? 0) / 1000
        return CMTimeRange(start: CMTime(seconds: CACurrentMediaTime() - t, preferredTimescale: 1_000_000), duration: CMTime(seconds: d, preferredTimescale: 1_000_000))
    }
    func pictureInPictureControllerIsPlaybackPaused(_ c: AVPictureInPictureController) -> Bool { !(media?.isMediaPlaying() ?? false) }
    func pictureInPictureController(_ c: AVPictureInPictureController, didTransitionToRenderSize s: CMVideoDimensions) { if ProcessInfo.processInfo.environment["V"] != nil { log("avpip: taille de rendu \(s.width)×\(s.height)") } }
    func pictureInPictureController(_ c: AVPictureInPictureController, skipByInterval i: CMTime, completion h: @escaping () -> Void) {
        log("avpip: saut \(i.seconds)"); media?.seek(by: Int64(i.seconds * 1000), completion: nil); h()
    }
}

struct Capsules: View {
    let run: (String) -> Void
    var body: some View {
        VStack(spacing: 40) {
            // Grande zone de verre au centre : rend le flou facile à juger sur capture.
            Text("glassEffect(.regular)").font(.system(size: 26, weight: .bold))
                .frame(width: 520, height: 150).glassEffect(.regular.interactive(), in: .capsule)
            GlassEffectContainer {
                HStack(spacing: 24) {
                    ForEach([("backward.frame", "prev 1"), ("play.fill", "play"), ("pause.fill", "pause"),
                             ("forward.frame", "next 1"), ("pip.enter", "pip on"), ("pip.exit", "pip off")], id: \.0) { s, c in
                        Button { run(c) } label: { Image(systemName: s).font(.system(size: 18)) }.buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20).frame(height: 44).glassEffect(.regular.interactive(), in: .capsule)
            }
        }
        .foregroundStyle(.white).preferredColorScheme(.dark)
    }
}

setbuf(stdout, nil)
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let proto = Proto()
let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 1280, height: 720),
                      styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
window.title = "Prototype Lumen"
window.titlebarAppearsTransparent = true
let root = NSView(frame: window.contentLayoutRect)
let overlay = NSHostingView(rootView: Capsules { proto.run($0) })
for v in [proto.surface, overlay] as [NSView] {
    v.frame = root.bounds; v.autoresizingMask = [.width, .height]; root.addSubview(v)
}
window.contentView = root
window.makeKeyAndOrderFront(nil)
app.activate()
log("fenêtre=\(window.windowNumber)")
let path = CommandLine.arguments.dropFirst().first { !$0.hasPrefix("-") } ?? ""
if path.isEmpty { log("usage : LumenPrototype <fichier>") } else { proto.open(path) }
Thread.detachNewThread {
    while let l = readLine() { DispatchQueue.main.async { proto.run(l) } }
}
app.run()

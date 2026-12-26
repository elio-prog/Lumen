import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var model: PlayerModel?
    private var windowController: PlayerWindowController?
    private var menu: MainMenu?
    private var nowPlaying: NowPlayingService?
    private var filesToOpen: [URL] = []
    private static let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Les tests créent leurs propres modèles.
        guard !Self.isTesting else { return }
        let model = makeModel()
        self.model = model
        let windowController = PlayerWindowController(model: model)
        self.windowController = windowController
        let menu = MainMenu(model: model)
        self.menu = menu
        NSApp.mainMenu = menu.build()
        nowPlaying = NowPlayingService(model: model)
        windowController.showWindow(nil)
        NSApp.activate()
        if !filesToOpen.isEmpty { model.open(filesToOpen) }
        #if DEBUG
        DebugSupport.start(model: model, window: windowController.window)
        #endif
    }

    private func makeModel() -> PlayerModel {
        #if DEBUG
        if let mock = DebugSupport.referenceModel() { return mock }
        #endif
        return PlayerModel(engine: VLCKitEngine(), thumbnails: ThumbnailService(generator: VLCThumbnailGenerator()))
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if let model { model.open(urls) } else { filesToOpen = urls }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { !Self.isTesting }
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }
}

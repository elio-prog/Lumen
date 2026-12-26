import CoreGraphics
import VLCKit

/// Une vignette par demande, avec son propre média, séparé du lecteur.
final class VLCThumbnailGenerator: ThumbnailGenerating {
    func image(url: URL, time: Int, size: CGSize) async -> CGImage? {
        let job = ThumbnailJob()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { job.start(url: url, time: time, size: size, continuation: $0) }
        } onCancel: {
            job.cancel()
        }
    }
}

private final class ThumbnailJob: NSObject, VLCMediaThumbnailerDelegate, @unchecked Sendable {
    /// Protège tout l'état. Création et destruction de l'analyseur libVLC ont lieu ici, hors du thread principal.
    private static let queue = DispatchQueue(label: "lumen.thumbnails", qos: .userInitiated)
    private var thumbnailer: VLCMediaThumbnailer?
    private var continuation: CheckedContinuation<CGImage?, Never>?
    private var isCancelled = false

    func start(url: URL, time: Int, size: CGSize, continuation: CheckedContinuation<CGImage?, Never>) {
        Self.queue.async { [self] in
            guard !isCancelled, let media = VLCMedia(url: url) else { return continuation.resume(returning: nil) }
            self.continuation = continuation
            let thumbnailer = VLCMediaThumbnailer(media: media, andDelegate: self)
            thumbnailer.thumbnailWidth = size.width
            thumbnailer.thumbnailHeight = size.height
            thumbnailer.snapshotTime = VLCTime(int: Int32(clamping: time))
            thumbnailer.preciseSeek = false
            thumbnailer.hardwareDecodingEnabled = false
            self.thumbnailer = thumbnailer
            thumbnailer.fetchThumbnail()
        }
    }

    func cancel() {
        Self.queue.async { [self] in
            isCancelled = true
            thumbnailer?.cancel()
            finish(nil)
        }
    }

    private func finish(_ image: CGImage?) {
        continuation?.resume(returning: image)
        continuation = nil
        thumbnailer = nil
    }

    func mediaThumbnailerDidTimeOut(_ mediaThumbnailer: VLCMediaThumbnailer) {
        Self.queue.async { [self] in finish(nil) }
    }

    func mediaThumbnailer(_ mediaThumbnailer: VLCMediaThumbnailer, didFinishThumbnail thumbnail: CGImage) {
        Self.queue.async { [self] in finish(thumbnail) }
    }
}

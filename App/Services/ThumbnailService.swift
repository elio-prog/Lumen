import CoreGraphics
import Foundation

protocol ThumbnailGenerating: Sendable {
    func image(url: URL, time: Int, size: CGSize) async -> CGImage?
}

/// Cache LRU, une seule génération à la fois : une nouvelle demande annule la précédente.
actor ThumbnailService {
    private struct Key: Hashable { let url: URL; let bucket: Int }

    private let generator: any ThumbnailGenerating
    private let capacity: Int
    private let debounce: Duration
    private var cache: [Key: CGImage] = [:]
    private var order: [Key] = []
    private var current: (key: Key, task: Task<CGImage?, Never>)?

    init(generator: any ThumbnailGenerating, capacity: Int = 240, debounce: Duration = .milliseconds(40)) {
        self.generator = generator
        self.capacity = capacity
        self.debounce = debounce
    }

    /// Une vignette par tranche : environ 600 pour un film, jamais plus fin que 1 s.
    static func bucketSize(duration: Int) -> Int { max(1000, duration / 600) }

    func thumbnail(url: URL, time: Int, duration: Int, size: CGSize) async -> CGImage? {
        let step = Self.bucketSize(duration: duration)
        let key = Key(url: url, bucket: time / step)
        if let image = cache[key] {
            touch(key)
            cancelCurrent()
            return image
        }
        if let current, current.key == key { return await current.task.value }
        cancelCurrent()
        let generator = generator, debounce = debounce
        let task = Task<CGImage?, Never> {
            try? await Task.sleep(for: debounce)
            guard !Task.isCancelled else { return nil }
            return await generator.image(url: url, time: key.bucket * step, size: size)
        }
        current = (key, task)
        let image = await task.value
        if let image, !task.isCancelled { store(image, for: key) }
        if current?.key == key { current = nil }
        return task.isCancelled ? nil : image
    }

    func cancelCurrent() {
        current?.task.cancel()
        current = nil
    }

    private func touch(_ key: Key) {
        order.removeAll { $0 == key }
        order.append(key)
    }

    private func store(_ image: CGImage, for key: Key) {
        cache[key] = image
        touch(key)
        while order.count > capacity { cache[order.removeFirst()] = nil }
    }
}

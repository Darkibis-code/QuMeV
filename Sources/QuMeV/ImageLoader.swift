import AppKit
import ImageIO

/// Decodes full-resolution images off the main thread and keeps the few most recent ones
/// (the current image and its neighbours) ready, so flipping through a folder does not
/// block the UI on JPEG/HEIC/RAW decoding.
///
/// All methods must be called on the main thread; completions run on the main thread.
final class ImageLoader {
    private struct Entry {
        let image: NSImage
        let stamp: FileStamp
    }

    /// Modification date and size: a cached image is used only while the file is unchanged.
    struct FileStamp: Equatable {
        let modified: Date?
        let size: Int?

        init?(url: URL) {
            // Not url.resourceValues: those are cached on the URL object and would miss later edits.
            guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path) else { return nil }
            modified = attrs[.modificationDate] as? Date
            size = (attrs[.size] as? NSNumber)?.intValue
        }
    }

    /// Decoded full-size images cost width × height × 4 bytes each (≈100 MB for 24 MP), so keep
    /// only the current image and its immediate neighbours.
    private let capacity: Int
    private var cache: [URL: Entry] = [:]
    private var recency: [URL] = []
    private var waiting: [URL: [(NSImage?) -> Void]] = [:]
    /// Bumped by `invalidate`, so a decode started before the file changed is discarded.
    private var generation: [URL: Int] = [:]
    private let queue = DispatchQueue(label: "QuMeV.ImageLoader", qos: .userInitiated, attributes: .concurrent)

    init(capacity: Int = 3) {
        self.capacity = max(1, capacity)
    }

    /// The decoded image if it is cached and the file has not changed since.
    func cachedImage(for url: URL) -> NSImage? {
        guard let entry = cache[url] else { return nil }
        guard FileStamp(url: url) == entry.stamp else {
            remove(url)
            return nil
        }
        touch(url)
        return entry.image
    }

    /// Delivers the image for `url`, decoding it in the background unless it is cached.
    func load(_ url: URL, completion: @escaping (NSImage?) -> Void) {
        if let image = cachedImage(for: url) {
            completion(image)
            return
        }
        if waiting[url] != nil {
            waiting[url]?.append(completion)
            return
        }
        waiting[url] = [completion]
        let startGeneration = generation[url, default: 0]
        queue.async { [weak self] in
            let stamp = FileStamp(url: url)
            let image = Self.decode(url)
            DispatchQueue.main.async {
                guard let self else { return }
                let callbacks = self.waiting.removeValue(forKey: url) ?? []
                let stale = self.generation[url, default: 0] != startGeneration
                if let image, let stamp, !stale {
                    self.store(Entry(image: image, stamp: stamp), for: url)
                }
                if stale {
                    // The file changed while decoding: start over for whoever is still waiting.
                    callbacks.forEach { self.load(url, completion: $0) }
                } else {
                    callbacks.forEach { $0(image) }
                }
            }
        }
    }

    /// Starts decoding images that are likely to be shown next.
    func prefetch(_ urls: [URL]) {
        for url in urls where cache[url] == nil && waiting[url] == nil {
            load(url) { _ in }
        }
    }

    /// Drops a cached image after its file was changed (rotation, crop, undo).
    func invalidate(_ url: URL) {
        generation[url, default: 0] += 1
        remove(url)
    }

    func removeAll() {
        for url in cache.keys { generation[url, default: 0] += 1 }
        cache.removeAll()
        recency.removeAll()
    }

    private func store(_ entry: Entry, for url: URL) {
        cache[url] = entry
        touch(url)
        while recency.count > capacity {
            let evicted = recency.removeFirst()
            cache[evicted] = nil
        }
    }

    private func touch(_ url: URL) {
        recency.removeAll { $0 == url }
        recency.append(url)
    }

    private func remove(_ url: URL) {
        cache[url] = nil
        recency.removeAll { $0 == url }
    }

    /// Decodes the whole image now, on the calling thread. The result has the same size in points
    /// as `NSImage(contentsOf:)` (EXIF orientation and DPI applied), so zoom and "actual size"
    /// behave exactly as before; only the decoding moves off the main thread.
    static func decode(_ url: URL) -> NSImage? {
        // Cheap: reads only the header. Its size is the reference for the decoded image.
        guard let lazy = NSImage(contentsOf: url) else { return nil }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetCount(source) == 1,
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = props[kCGImagePropertyPixelWidth] as? Int,
              let height = props[kCGImagePropertyPixelHeight] as? Int else {
            // Animated GIFs and other multi-frame files: NSImage keeps the frames for playback.
            return lazy
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(width, height),
        ]
        guard let decoded = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return lazy
        }
        return NSImage(cgImage: decoded, size: lazy.size)
    }
}

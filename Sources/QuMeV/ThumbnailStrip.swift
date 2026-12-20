import AppKit
import AVFoundation
import ImageIO

// MARK: - Thumbnail provider

/// Generates preview-strip thumbnails on a bounded background queue and caches them in memory.
/// Only thumbnails for visible cells are requested, and requests for cells scrolled away are
/// cancelled, so a folder with thousands of files does not start thousands of decodes.
///
/// All instance methods must be called on the main thread; completions run on the main thread.
final class ThumbnailProvider {
    /// Thumbnail height in pixels (2× the strip's point height, for Retina).
    let pixelHeight: CGFloat

    private let cache = NSCache<NSURL, NSImage>()
    private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "QuMeV.Thumbnails"
        queue.qualityOfService = .userInitiated
        queue.maxConcurrentOperationCount = 4
        return queue
    }()
    private var pending: [URL: (operation: Operation, completions: [(NSImage?) -> Void])] = [:]
    private var generation: [URL: Int] = [:]

    init(pixelHeight: CGFloat) {
        self.pixelHeight = pixelHeight
        // ~64 MB of decoded thumbnails (a 192×128 thumbnail is ~100 KB).
        cache.totalCostLimit = 64 * 1024 * 1024
    }

    func cachedThumbnail(for url: URL) -> NSImage? {
        cache.object(forKey: url as NSURL)
    }

    func thumbnail(for url: URL, completion: @escaping (NSImage?) -> Void) {
        if let cached = cachedThumbnail(for: url) {
            completion(cached)
            return
        }
        if pending[url] != nil {
            pending[url]?.completions.append(completion)
            return
        }
        let height = pixelHeight
        let startGeneration = generation[url, default: 0]
        let operation = BlockOperation()
        operation.addExecutionBlock { [weak self, weak operation] in
            guard let operation, !operation.isCancelled else { return }
            let image = Self.makeThumbnail(url: url, height: height)
            DispatchQueue.main.async {
                guard let self, let entry = self.pending[url], entry.operation === operation else { return }
                self.pending[url] = nil
                guard self.generation[url, default: 0] == startGeneration else {
                    entry.completions.forEach { self.thumbnail(for: url, completion: $0) }
                    return
                }
                if let image {
                    self.cache.setObject(image, forKey: url as NSURL, cost: Self.cost(of: image))
                }
                entry.completions.forEach { $0(image) }
            }
        }
        pending[url] = (operation, [completion])
        queue.addOperation(operation)
    }

    /// Cancels a request whose cell is no longer visible.
    func cancel(_ url: URL) {
        guard let entry = pending.removeValue(forKey: url) else { return }
        entry.operation.cancel()
    }

    /// Drops a cached thumbnail after the file changed (rotation, crop, markup).
    func invalidate(_ url: URL) {
        generation[url, default: 0] += 1
        cache.removeObject(forKey: url as NSURL)
    }

    private static func cost(of image: NSImage) -> Int {
        Int(image.size.width * image.size.height * 4)
    }

    // MARK: Decoding (any thread)

    static func makeThumbnail(url: URL, height: CGFloat) -> NSImage? {
        let ext = url.pathExtension.lowercased()
        if ViewerModel.videoExtensions.contains(ext) {
            return makeVideoThumbnail(url: url, height: height)
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = downsampledImage(from: source, height: height) else {
            // Fallback: try AVFoundation (e.g. a video with unusual extension)
            return makeVideoThumbnail(url: url, height: height)
        }
        return scaledThumbnail(from: image, height: height)
    }

    /// Decodes straight to thumbnail size instead of decoding the full image and scaling it down.
    /// Applies EXIF orientation, so rotated photos show upright in the strip.
    static func downsampledImage(from source: CGImageSource, height: CGFloat) -> CGImage? {
        // kCGImageSourceThumbnailMaxPixelSize limits the longer side; we want `height` to be the
        // vertical side, so widen the limit by the aspect ratio (capped for panoramas).
        var maxPixelSize = height
        if let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           var w = props[kCGImagePropertyPixelWidth] as? CGFloat,
           var h = props[kCGImagePropertyPixelHeight] as? CGFloat, w > 0, h > 0 {
            if let orientation = props[kCGImagePropertyOrientation] as? UInt32, (5...8).contains(orientation) {
                swap(&w, &h)
            }
            maxPixelSize = height * min(4, max(1, w / h))
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(maxPixelSize.rounded(.up)),
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func makeVideoThumbnail(url: URL, height: CGFloat) -> NSImage? {
        let asset = AVURLAsset(url: url)
        guard !asset.tracks(withMediaType: .video).isEmpty else { return nil }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: height * 2, height: height * 2)
        let time = CMTime(seconds: 1, preferredTimescale: 600)
        guard let cgImage = try? generator.copyCGImage(at: time, actualTime: nil) else {
            if let cgImage = try? generator.copyCGImage(at: .zero, actualTime: nil) {
                return scaledThumbnail(from: cgImage, height: height)
            }
            return nil
        }
        return scaledThumbnail(from: cgImage, height: height)
    }

    private static func scaledThumbnail(from image: CGImage, height: CGFloat) -> NSImage? {
        let width = CGFloat(image.width)
        let imgHeight = CGFloat(image.height)
        guard width > 0, imgHeight > 0 else { return nil }
        let scale = height / imgHeight
        let thumbWidth = max(1, width * scale)
        let thumbHeightPx = max(1, imgHeight * scale)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(thumbWidth), pixelsHigh: Int(thumbHeightPx), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = NSSize(width: thumbWidth, height: thumbHeightPx)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSImage(cgImage: image, size: NSSize(width: width, height: imgHeight)).draw(in: NSRect(x: 0, y: 0, width: thumbWidth, height: thumbHeightPx))
        NSGraphicsContext.restoreGraphicsState()
        return NSImage(size: NSSize(width: thumbWidth, height: thumbHeightPx), flipped: false) { rect in
            rep.draw(in: rect)
            return true
        }
    }
}

// MARK: - Strip view

/// Horizontal strip of thumbnails for the current folder. Cells are created only for the visible
/// part of the strip (NSCollectionView), so very large folders stay fast.
final class ThumbnailStripView: NSView {
    /// Called when the user clicks a thumbnail.
    var onSelect: ((URL) -> Void)?

    private(set) var items: [URL] = []
    private var current: URL?
    private let itemSize: NSSize
    private let provider: ThumbnailProvider
    private let scrollView = HorizontalScrollView()
    private let collectionView = NSCollectionView()

    init(thumbHeight: CGFloat) {
        itemSize = NSSize(width: (thumbHeight * 1.5).rounded(), height: thumbHeight)
        provider = ThumbnailProvider(pixelHeight: thumbHeight * 2)
        super.init(frame: .zero)

        let layout = NSCollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.itemSize = itemSize
        layout.minimumLineSpacing = 6
        layout.minimumInteritemSpacing = 6
        layout.sectionInset = NSEdgeInsets(top: 4, left: 8, bottom: 4, right: 8)

        collectionView.collectionViewLayout = layout
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.isSelectable = true
        collectionView.allowsMultipleSelection = false
        collectionView.backgroundColors = [.clear]
        collectionView.register(ThumbnailItem.self, forItemWithIdentifier: ThumbnailItem.identifier)

        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.documentView = collectionView
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Shows `items`, reloading only when the list actually changed. Returns whether it changed.
    @discardableResult
    func setItems(_ newItems: [URL]) -> Bool {
        guard newItems != items else { return false }
        items = newItems
        collectionView.reloadData()
        applyCurrent(scroll: true)
        return true
    }

    /// Highlights `url` and scrolls it into view.
    func setCurrent(_ url: URL?) {
        guard url != current else { return }
        current = url
        applyCurrent(scroll: true)
    }

    /// Regenerates the thumbnail of a file that was changed on disk.
    func invalidate(_ url: URL) {
        provider.invalidate(url)
        guard let index = items.firstIndex(of: url) else { return }
        let path = IndexPath(item: index, section: 0)
        if let item = collectionView.item(at: path) as? ThumbnailItem {
            configure(item, with: url)
        }
    }

    /// Number of cells that currently exist (for tests: only the visible part is materialized).
    var materializedCellCount: Int { collectionView.visibleItems().count }

    /// Index of the highlighted thumbnail, if any (for tests).
    var highlightedIndex: Int? { collectionView.selectionIndexPaths.first?.item }

    /// Scrolls the current thumbnail into view (e.g. after the strip is shown again).
    func revealCurrent() {
        layoutSubtreeIfNeeded()
        applyCurrent(scroll: true)
    }

    private func applyCurrent(scroll: Bool) {
        guard let current, let index = items.firstIndex(of: current) else {
            collectionView.selectionIndexPaths = []
            return
        }
        let path = IndexPath(item: index, section: 0)
        collectionView.selectionIndexPaths = [path]
        if scroll {
            collectionView.scrollToItems(at: [path], scrollPosition: .nearestVerticalEdge)
        }
    }

    private func configure(_ item: ThumbnailItem, with url: URL) {
        item.url = url
        item.view.toolTip = url.lastPathComponent
        if let cached = provider.cachedThumbnail(for: url) {
            item.thumbnail = cached
            return
        }
        item.thumbnail = nil
        provider.thumbnail(for: url) { [weak item] image in
            guard let item, item.url == url else { return }
            item.thumbnail = image
        }
    }
}

extension ThumbnailStripView: NSCollectionViewDataSource, NSCollectionViewDelegate {
    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
        items.count
    }

    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        let item = collectionView.makeItem(withIdentifier: ThumbnailItem.identifier, for: indexPath)
        if let item = item as? ThumbnailItem, items.indices.contains(indexPath.item) {
            configure(item, with: items[indexPath.item])
        }
        return item
    }

    func collectionView(_ collectionView: NSCollectionView, didEndDisplaying item: NSCollectionViewItem, forRepresentedObjectAt indexPath: IndexPath) {
        guard let item = item as? ThumbnailItem, let url = item.url else { return }
        // Only cancel if no other visible cell shows this URL (e.g. right after a reload).
        let stillVisible = collectionView.visibleItems().contains { ($0 as? ThumbnailItem)?.url == url && $0 !== item }
        if !stillVisible { provider.cancel(url) }
    }

    func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) {
        guard let path = indexPaths.first, items.indices.contains(path.item) else { return }
        let url = items[path.item]
        current = url
        onSelect?(url)
    }

    func collectionView(_ collectionView: NSCollectionView, shouldDeselectItemsAt indexPaths: Set<IndexPath>) -> Set<IndexPath> {
        // Clicking empty space must not remove the highlight of the current file.
        []
    }
}

// MARK: - Cell

/// Cell background and highlight, redrawn through updateLayer so they follow light/dark mode.
final class ThumbnailCellView: NSView {
    var isCurrent = false {
        didSet { needsDisplay = true }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 4
        layer?.masksToBounds = true
        layer?.borderWidth = 2
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.underPageBackgroundColor.cgColor
        layer?.borderColor = isCurrent ? NSColor.controlAccentColor.cgColor : NSColor.clear.cgColor
    }
}

final class ThumbnailItem: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("ThumbnailItem")

    var url: URL?

    var thumbnail: NSImage? {
        didSet { thumbView.image = thumbnail }
    }

    private let thumbView = NSImageView()
    private let cell = ThumbnailCellView()

    override func loadView() {
        thumbView.imageScaling = .scaleProportionallyUpOrDown
        thumbView.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(thumbView)
        NSLayoutConstraint.activate([
            thumbView.topAnchor.constraint(equalTo: cell.topAnchor),
            thumbView.bottomAnchor.constraint(equalTo: cell.bottomAnchor),
            thumbView.leadingAnchor.constraint(equalTo: cell.leadingAnchor),
            thumbView.trailingAnchor.constraint(equalTo: cell.trailingAnchor),
        ])
        view = cell
    }

    override var isSelected: Bool {
        didSet { cell.isCurrent = isSelected }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        url = nil
        thumbnail = nil
    }
}

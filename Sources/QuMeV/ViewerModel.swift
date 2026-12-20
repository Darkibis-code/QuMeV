import AppKit
import AVKit
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

// MARK: - Model

@MainActor
final class ViewerModel: NSObject {
    static var defaultSlideshowInterval: TimeInterval {
        let v = UserDefaults.standard.double(forKey: "DefaultSlideshowInterval")
        return v > 0 ? v : 3
    }

    @objc dynamic var slideshowInterval: TimeInterval = ViewerModel.defaultSlideshowInterval {
        didSet {
            slideshowInterval = max(0.5, min(3600, slideshowInterval))
            restartSlideshowTask()
        }
    }

    @objc dynamic private(set) var url: URL?
    private(set) var items: [URL] = []
    private(set) var index: Int = 0
    private(set) var isSlideshow = false
    private(set) var rotations: [URL: Int] = [:]

    let player = AVPlayer()

    private var slideshowTask: Task<Void, Never>?
    private var slideshowOrder: [Int] = []
    private var slideshowPosition = 0

    enum Pref {
        static let shuffleKey = "SlideshowShuffle"
        static let repeatKey = "SlideshowRepeat"
        static let crossfadeKey = "SlideshowCrossfade"
        static var defaults: UserDefaults { UserDefaults.standard }
    }

    @objc dynamic var slideshowShuffle: Bool {
        get { Self.Pref.defaults.bool(forKey: Self.Pref.shuffleKey) }
        set { Self.Pref.defaults.set(newValue, forKey: Self.Pref.shuffleKey) }
    }

    @objc dynamic var slideshowRepeat: Bool {
        get { Self.Pref.defaults.object(forKey: Self.Pref.repeatKey) == nil ? true : Self.Pref.defaults.bool(forKey: Self.Pref.repeatKey) }
        set { Self.Pref.defaults.set(newValue, forKey: Self.Pref.repeatKey) }
    }

    @objc dynamic var slideshowTransition: Bool {
        get { Self.Pref.defaults.object(forKey: Self.Pref.crossfadeKey) == nil ? true : Self.Pref.defaults.bool(forKey: Self.Pref.crossfadeKey) }
        set { Self.Pref.defaults.set(newValue, forKey: Self.Pref.crossfadeKey) }
    }

    private var savedShuffleEnabled: Bool { slideshowShuffle }

    var current: URL? {
        guard items.indices.contains(index) else { return nil }
        return items[index]
    }

    var currentFolder: URL? {
        current?.deletingLastPathComponent()
    }

    var isVideo: Bool {
        guard let current else { return false }
        return Self.videoExtensions.contains(current.pathExtension.lowercased())
    }

    var positionLabel: String {
        guard !items.isEmpty else { return "" }
        return "\(index + 1) / \(items.count)"
    }

    nonisolated static let imageExtensions: Set<String> = [
        "jpg", "jpeg", "png", "gif", "heic", "heif", "webp",
        "bmp", "tiff", "tif", "jp2", "avif", "ico", "psd",
        "exr", "hdr", "jp2", "jpx", "pcx", "tga", "sgi",
        // camera RAW formats supported by ImageIO
        "cr2", "cr3", "crw", "nef", "nrw", "arw", "srf", "sr2",
        "dng", "raf", "orf", "rw2", "pef", "srw", "x3f", "3fr",
        "erf", "kdc", "mrw", "rwl", "dcr", "mos", "iiq",
    ]
    nonisolated static let videoExtensions: Set<String> = [
        "mp4", "mov", "m4v", "mpg", "mpeg",
    ]

    enum SortOrder: String, CaseIterable {
        case name, dateModified, size, ext

        static var saved: SortOrder {
            if let raw = UserDefaults.standard.string(forKey: "SortOrder"),
               let order = SortOrder(rawValue: raw) {
                return order
            }
            return .name
        }

    }

    private(set) var sortOrder: SortOrder = .saved

    override init() {
        super.init()
    }

    func sortURLs(_ urls: [URL]) -> [URL] {
        switch sortOrder {
        case .name:
            return urls.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        case .dateModified:
            return urls.sorted {
                let a = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let b = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                if a != b { return a > b }
                return $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
            }
        case .size:
            return urls.sorted {
                let a = (try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                let b = (try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                if a != b { return a > b }
                return $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
            }
        case .ext:
            return urls.sorted {
                let ea = $0.pathExtension.lowercased()
                let eb = $1.pathExtension.lowercased()
                if ea != eb { return ea < eb }
                return $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
            }
        }
    }

    func setSortOrder(_ order: SortOrder) {
        guard order != sortOrder else { return }
        sortOrder = order
        UserDefaults.standard.set(order.rawValue, forKey: "SortOrder")
        guard !items.isEmpty else { return }
        let current = url
        items = sortURLs(items)
        if let current, let idx = items.firstIndex(of: current) {
            index = idx
        }
        url = items[index]
        onItemsReordered?()
    }

    var onItemsReordered: (() -> Void)?

    func open(url: URL) {
        let folder = url.deletingLastPathComponent()
        let media = (try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        let filtered = sortURLs(media.filter {
            let ext = $0.pathExtension.lowercased()
            return Self.imageExtensions.contains(ext) || Self.videoExtensions.contains(ext)
        })

        guard !filtered.isEmpty else { return }
        items = filtered
        index = filtered.firstIndex { Self.isSameLocation($0, url) } ?? 0
        self.url = filtered[index]
        loadCurrent()
    }

    /// Compares file URLs by resolved path: `/var/…` and `/private/var/…`, or a path through a
    /// symlinked folder, name the same file even though the URLs are not equal.
    nonisolated static func isSameLocation(_ a: URL?, _ b: URL?) -> Bool {
        guard let a, let b else { return false }
        if a == b { return true }
        return canonicalPath(a) == canonicalPath(b)
    }

    /// Resolves symlinks in the parent folder, so the result is stable even when the item itself
    /// no longer exists (resolvingSymlinksInPath leaves paths to missing files untouched).
    private nonisolated static func canonicalPath(_ url: URL) -> String {
        let std = url.standardizedFileURL
        let parent = std.deletingLastPathComponent().resolvingSymlinksInPath()
        return parent.appendingPathComponent(std.lastPathComponent).path
    }

    func advance(_ delta: Int) {
        guard !items.isEmpty else { return }
        index = (index + delta + items.count) % items.count
        url = items[index]
        loadCurrent()
    }

    func select(url: URL) {
        guard let idx = items.firstIndex(where: { Self.isSameLocation($0, url) }) else { return }
        index = idx
        self.url = items[idx]
        loadCurrent()
    }

    /// Deletes the current file to Trash. Returns true if deleted.
    @discardableResult
    func deleteCurrent() -> Bool {
        guard let url else { return false }
        let wasIndex = index
        var trashResult: NSURL?
        do {
            try FileManager.default.trashItem(at: url, resultingItemURL: &trashResult)
        } catch {
            NSSound.beep()
            return false
        }
        items.remove(at: wasIndex)
        rotations[url] = nil
        thumbnailCleared?(url)
        pushUndo(.delete(url: url, trashURL: trashResult as URL?, originalIndex: wasIndex))

        guard !items.isEmpty else {
            index = 0
            self.url = nil
            player.pause()
            player.replaceCurrentItem(with: nil)
            return true
        }

        index = min(wasIndex, items.count - 1)
        self.url = items[index]
        loadCurrent()
        return true
    }

    var thumbnailCleared: ((URL) -> Void)?

    // MARK: - Document undo/redo (rotate, delete, overwrite)

    enum DocumentEdit {
        case rotate(url: URL, deltaDegrees: Int)
        case delete(url: URL, trashURL: URL?, originalIndex: Int)
        case overwrite(url: URL, oldBackup: URL, newCopy: URL)
    }

    private var undoStack: [DocumentEdit] = []
    private var redoStack: [DocumentEdit] = []
    private let undoLimit = 20

    var canUndoDocument: Bool { !undoStack.isEmpty }
    var canRedoDocument: Bool { !redoStack.isEmpty }
    var documentHistoryChanged: (() -> Void)?

    private func pushUndo(_ edit: DocumentEdit) {
        undoStack.append(edit)
        if undoStack.count > undoLimit {
            let dropped = undoStack.removeFirst()
            Self.deleteBackups(of: dropped)
        }
        for old in redoStack { Self.deleteBackups(of: old) }
        redoStack.removeAll()
        documentHistoryChanged?()
    }

    /// Deletes any temporary backup files referenced by an edit record.
    static func deleteBackups(of edit: DocumentEdit) {
        if case .overwrite(_, let oldBackup, let newCopy) = edit {
            try? FileManager.default.removeItem(at: oldBackup)
            try? FileManager.default.removeItem(at: newCopy)
        }
    }

    /// Removes all undo backup files (call on startup or termination).
    static func cleanupUndoBackups() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("QuMeV-Undo", isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
    }

    /// Called when a window is closed: drops its history and removes backup files.
    func clearDocumentHistory() {
        for edit in undoStack { Self.deleteBackups(of: edit) }
        for edit in redoStack { Self.deleteBackups(of: edit) }
        undoStack.removeAll()
        redoStack.removeAll()
    }

    @discardableResult
    func undo() -> Bool {
        guard let edit = undoStack.popLast() else { return false }
        let ok = apply(edit, forward: false)
        if ok { redoStack.append(edit) }
        documentHistoryChanged?()
        return ok
    }

    @discardableResult
    func redo() -> Bool {
        guard let edit = redoStack.popLast() else { return false }
        let ok = apply(edit, forward: true)
        if ok { undoStack.append(edit) }
        documentHistoryChanged?()
        return ok
    }

    private func apply(_ edit: DocumentEdit, forward: Bool) -> Bool {
        switch edit {
        case .rotate(let url, let delta):
            let degrees = forward ? delta : -delta
            guard Self.persistRotation(to: url, deltaDegrees: degrees) else { return false }
            rotations[url] = nil
            if self.url == url { rotationPersisted?(url) }
            return true

        case .delete(let url, let trashURL, let originalIndex):
            if forward {
                do {
                    try FileManager.default.trashItem(at: url, resultingItemURL: nil)
                } catch { return false }
                if let idx = items.firstIndex(of: url) { items.remove(at: idx) }
                if self.url == url {
                    if items.isEmpty {
                        index = 0
                        self.url = nil
                        player.pause()
                        player.replaceCurrentItem(with: nil)
                    } else {
                        index = min(originalIndex, items.count - 1)
                        self.url = items[index]
                        loadCurrent()
                    }
                }
                return true
            } else {
                guard let trashURL else { return false }
                do {
                    try FileManager.default.moveItem(at: trashURL, to: url)
                } catch { return false }
                let idx = min(originalIndex, items.count)
                if !items.contains(url) { items.insert(url, at: idx) }
                index = idx
                self.url = url
                loadCurrent()
                return true
            }

        case .overwrite(let url, let oldBackup, let newCopy):
            let source = forward ? newCopy : oldBackup
            let tmp = url.deletingLastPathComponent().appendingPathComponent(".qumev-undo-\(UUID().uuidString).\(url.pathExtension)")
            do {
                try FileManager.default.copyItem(at: source, to: tmp)
                _ = try FileManager.default.replaceItemAt(url, withItemAt: tmp)
            } catch {
                try? FileManager.default.removeItem(at: tmp)
                return false
            }
            if self.url == url { rotationPersisted?(url) }
            return true
        }
    }

    /// Creates a backup copy of the file before it is overwritten, and returns a temp copy of
    /// the new content to register the edit for undo/redo. Call right before replacing the file.
    func registerOverwrite(url: URL, fileAt newFileURL: URL) -> DocumentEdit? {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("QuMeV-Undo", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let id = UUID().uuidString
        let ext = url.pathExtension
        let oldBackup = dir.appendingPathComponent("old-\(id).\(ext)")
        let newCopy = dir.appendingPathComponent("new-\(id).\(ext)")
        do {
            try FileManager.default.copyItem(at: url, to: oldBackup)
            try FileManager.default.copyItem(at: newFileURL, to: newCopy)
        } catch {
            return nil
        }
        return .overwrite(url: url, oldBackup: oldBackup, newCopy: newCopy)
    }

    func registerEdit(_ edit: DocumentEdit) {
        pushUndo(edit)
    }

    func toggleSlideshow() {
        isSlideshow.toggle()
        if isSlideshow {
            prepareSlideshowOrder()
        }
        restartSlideshowTask()
        if !isSlideshow {
            player.pause()
        }
        slideshowStateChanged?()
    }

    var slideshowStateChanged: (() -> Void)?

    private func prepareSlideshowOrder() {
        guard !items.isEmpty else { return }
        var indices = Array(items.indices)
        if slideshowShuffle {
            let currentIdx = index
            indices.removeAll { $0 == currentIdx }
            indices.shuffle()
            indices.insert(currentIdx, at: 0)
        } else if items.indices.contains(index) {
            // rotate so the current item is first
            indices = Array(indices[index...]) + Array(indices[..<index])
        }
        slideshowOrder = indices
        slideshowPosition = 0
    }

    private func resyncSlideshowPosition() {
        guard !slideshowOrder.isEmpty else { prepareSlideshowOrder(); return }
        if let pos = slideshowOrder.firstIndex(of: index), slideshowOrder.count == items.count {
            slideshowPosition = pos
        } else {
            prepareSlideshowOrder()
        }
    }

    /// Advances to the next slideshow item; returns false when the show has ended.
    private func slideshowAdvance() -> Bool {
        guard !items.isEmpty else { return false }
        if slideshowOrder.isEmpty { prepareSlideshowOrder() }
        slideshowPosition += 1
        if slideshowPosition >= slideshowOrder.count {
            if slideshowRepeat {
                slideshowPosition = 0
                if slideshowShuffle { prepareSlideshowOrder(); slideshowPosition = 0 }
            } else {
                return false
            }
        }
        guard slideshowOrder.indices.contains(slideshowPosition) else { return false }
        let target = slideshowOrder[slideshowPosition]
        guard items.indices.contains(target) else { return false }
        index = target
        url = items[index]
        loadCurrent()
        return true
    }

    func stopSlideshowIfNeeded() {
        guard isSlideshow else { return }
        isSlideshow = false
        slideshowTask?.cancel()
        slideshowTask = nil
        player.pause()
        slideshowStateChanged?()
    }

    var rotationAngle: Int {
        guard let url else { return 0 }
        return rotations[url] ?? 0
    }

    func rotate(_ degrees: Int) {
        guard let url, !isVideo else { return }
        let delta = rotations[url, default: 0] + degrees
        guard Self.persistRotation(to: url, deltaDegrees: delta) else {
            rotations[url] = Self.normalizedAngle(delta)
            return
        }
        // The file's EXIF orientation now reflects the new rotation;
        // drop the in-session overlay so the image is not rotated twice.
        rotations[url] = nil
        pushUndo(.rotate(url: url, deltaDegrees: degrees))
        rotationPersisted?(url)
    }

    var rotationPersisted: ((URL) -> Void)?

    static func normalizedAngle(_ degrees: Int) -> Int {
        ((degrees % 360) + 360) % 360
    }

    /// Rotation (in clockwise degrees) implied by an EXIF orientation value.
    static func rotationDegrees(forOrientation orientation: Int) -> Int {
        switch orientation {
        case 3, 4: return 180
        case 5, 6: return 90
        case 7, 8: return 270
        default: return 0
        }
    }

    static func orientation(forRotationDegrees degrees: Int) -> Int {
        switch normalizedAngle(degrees) {
        case 90: return 6
        case 180: return 3
        case 270: return 8
        default: return 1
        }
    }

    /// Rewrites only the EXIF orientation metadata (no re-encoding of pixels).
    @discardableResult
    private static func persistRotation(to url: URL, deltaDegrees: Int) -> Bool {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let uti = CGImageSourceGetType(source) else { return false }
        // GIF has no orientation metadata; fall back to in-memory rotation.
        if (uti as String) == "com.compuserve.gif" { return false }

        let currentOrientation: Int
        if let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let value = props[kCGImagePropertyOrientation] as? Int {
            currentOrientation = value
        } else {
            currentOrientation = 1
        }
        let newOrientation = orientation(forRotationDegrees: rotationDegrees(forOrientation: currentOrientation) + deltaDegrees)

        var props = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]) ?? [:]
        props[kCGImagePropertyOrientation] = newOrientation
        if var tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            tiff[kCGImagePropertyTIFFOrientation] = newOrientation
            props[kCGImagePropertyTIFFDictionary] = tiff
        }

        let folder = url.deletingLastPathComponent()
        let ext = url.pathExtension.isEmpty ? "tmp" : url.pathExtension
        let tempURL = folder.appendingPathComponent(".qumev-rotate-\(UUID().uuidString).\(ext)")
        guard let dest = CGImageDestinationCreateWithURL(tempURL as CFURL, uti, 1, nil) else { return false }
        CGImageDestinationAddImageFromSource(dest, source, 0, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            try? FileManager.default.removeItem(at: tempURL)
            return false
        }
        do {
            try FileManager.default.replaceItemAt(url, withItemAt: tempURL)
        } catch {
            try? FileManager.default.removeItem(at: tempURL)
            return false
        }
        return true
    }

    private func loadCurrent() {
        restartSlideshowTask()
        guard let current else { return }
        if isVideo {
            let item = AVPlayerItem(url: current)
            player.replaceCurrentItem(with: item)
            player.play()
        } else {
            player.pause()
            player.replaceCurrentItem(with: nil)
        }
    }

    private func restartSlideshowTask() {
        slideshowTask?.cancel()
        slideshowTask = nil
        guard isSlideshow else { return }
        resyncSlideshowPosition()
        slideshowTask = Task { [weak self] in
            await self?.runSlideshow()
        }
    }

    private func runSlideshow() async {
        while !Task.isCancelled, !items.isEmpty {
            if isVideo {
                await waitForVideoEnd()
            } else {
                try? await Task.sleep(for: .seconds(slideshowInterval))
            }
            guard !Task.isCancelled else { return }
            if !slideshowAdvance() {
                stopSlideshowIfNeeded()
                return
            }
        }
    }

    private func waitForVideoEnd() async {
        guard let item = player.currentItem else { return }
        let duration = item.duration.seconds
        guard duration.isFinite, duration > 0 else {
            try? await Task.sleep(for: .seconds(slideshowInterval))
            return
        }
        let end = CMTime(seconds: duration - 0.05, preferredTimescale: item.duration.timescale)
        while !Task.isCancelled, player.currentTime() < end,
              player.timeControlStatus != .paused {
            try? await Task.sleep(for: .seconds(0.2))
        }
        try? await Task.sleep(for: .seconds(0.5))
    }
}

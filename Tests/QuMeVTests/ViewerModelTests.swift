import Testing
import AppKit
import ImageIO
import UniformTypeIdentifiers
@testable import QuMeV

/// A temporary folder with real image files, removed on deinit.
final class TempFolder {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("QuMeVModel-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: url) }

    /// Writes a small JPEG; `padding` bytes of EXIF comment make files of different sizes.
    @discardableResult
    func jpeg(_ name: String, padding: Int = 0, modified: Date? = nil) throws -> URL {
        let file = url.appendingPathComponent(name)
        let ctx = CGContext(data: nil, width: 8, height: 6, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 8, height: 6))
        let dest = CGImageDestinationCreateWithURL(file as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
        var props: [CFString: Any] = [:]
        if padding > 0 {
            props[kCGImagePropertyExifDictionary] = [kCGImagePropertyExifUserComment: String(repeating: "x", count: padding)]
        }
        CGImageDestinationAddImage(dest, ctx.makeImage()!, props as CFDictionary)
        precondition(CGImageDestinationFinalize(dest))
        if let modified {
            try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: file.path)
        }
        return file
    }

    @discardableResult
    func touch(_ name: String) throws -> URL {
        let file = url.appendingPathComponent(name)
        try Data("x".utf8).write(to: file)
        return file
    }
}

@MainActor private func names(_ model: ViewerModel) -> [String] {
    model.items.map(\.lastPathComponent)
}

private func orientation(of url: URL) -> Int {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return -1 }
    return props[kCGImagePropertyOrientation] as? Int ?? 1
}

@Suite("Viewer model", .serialized)
@MainActor
struct ViewerModelTests {
    @Test func filtersByExtensionCaseInsensitivelyAndSkipsHidden() throws {
        let dir = try TempFolder()
        try dir.jpeg("a.jpg")
        try dir.jpeg("B.JPG")
        try dir.touch("clip.MOV")
        try dir.touch("notes.txt")
        try dir.touch("archive.zip")
        try dir.jpeg(".hidden.jpg")

        let model = ViewerModel()
        model.setSortOrder(.name)
        model.open(url: dir.url.appendingPathComponent("a.jpg"))
        #expect(names(model) == ["a.jpg", "B.JPG", "clip.MOV"])
    }

    @Test func openSelectsTheRequestedFile() throws {
        let dir = try TempFolder()
        try dir.jpeg("1.jpg"); try dir.jpeg("2.jpg"); try dir.jpeg("3.jpg")
        let model = ViewerModel()
        model.setSortOrder(.name)
        model.open(url: dir.url.appendingPathComponent("2.jpg"))
        #expect(model.current?.lastPathComponent == "2.jpg")
        #expect(model.positionLabel == "2 / 3")
    }

    @Test func openOnFolderWithoutMediaKeepsPreviousState() throws {
        let dir = try TempFolder()
        try dir.touch("readme.txt")
        let model = ViewerModel()
        model.open(url: dir.url.appendingPathComponent("readme.txt"))
        #expect(model.items.isEmpty)
        #expect(model.current == nil)
        #expect(model.positionLabel == "")
    }

    @Test func advanceWrapsAroundInBothDirections() throws {
        let dir = try TempFolder()
        try dir.jpeg("1.jpg"); try dir.jpeg("2.jpg"); try dir.jpeg("3.jpg")
        let model = ViewerModel()
        model.setSortOrder(.name)
        model.open(url: dir.url.appendingPathComponent("3.jpg"))

        model.advance(1)
        #expect(model.current?.lastPathComponent == "1.jpg")
        model.advance(-1)
        #expect(model.current?.lastPathComponent == "3.jpg")
        model.advance(-2)
        #expect(model.current?.lastPathComponent == "1.jpg")
        #expect(model.url == model.current)
    }

    @Test func selectIgnoresUnknownURL() throws {
        let dir = try TempFolder()
        try dir.jpeg("1.jpg"); try dir.jpeg("2.jpg")
        let model = ViewerModel()
        model.setSortOrder(.name)
        model.open(url: dir.url.appendingPathComponent("1.jpg"))
        model.select(url: dir.url.appendingPathComponent("2.jpg"))
        #expect(model.current?.lastPathComponent == "2.jpg")
        model.select(url: URL(fileURLWithPath: "/nonexistent/x.jpg"))
        #expect(model.current?.lastPathComponent == "2.jpg")
    }

    @Test func naturalNameSort() {
        let model = ViewerModel()
        model.setSortOrder(.name)
        let urls = ["img10.jpg", "img2.jpg", "img1.jpg"].map { URL(fileURLWithPath: "/tmp/\($0)") }
        #expect(model.sortURLs(urls).map(\.lastPathComponent) == ["img1.jpg", "img2.jpg", "img10.jpg"])
    }

    @Test func sortByExtensionThenName() {
        let model = ViewerModel()
        model.setSortOrder(.ext)
        let urls = ["b.png", "a.png", "c.jpg", "d.GIF"].map { URL(fileURLWithPath: "/tmp/\($0)") }
        #expect(model.sortURLs(urls).map(\.lastPathComponent) == ["d.GIF", "c.jpg", "a.png", "b.png"])
    }

    @Test func sortBySizeLargestFirst() throws {
        let dir = try TempFolder()
        let small = try dir.jpeg("small.jpg")
        let big = try dir.jpeg("big.jpg", padding: 20_000)
        let mid = try dir.jpeg("mid.jpg", padding: 5_000)
        let model = ViewerModel()
        model.setSortOrder(.size)
        #expect(model.sortURLs([small, mid, big]).map(\.lastPathComponent) == ["big.jpg", "mid.jpg", "small.jpg"])
    }

    @Test func sortByDateNewestFirst() throws {
        let dir = try TempFolder()
        let now = Date()
        let old = try dir.jpeg("old.jpg", modified: now.addingTimeInterval(-3600))
        let new = try dir.jpeg("new.jpg", modified: now)
        let model = ViewerModel()
        model.setSortOrder(.dateModified)
        #expect(model.sortURLs([old, new]).map(\.lastPathComponent) == ["new.jpg", "old.jpg"])
    }

    @Test func changingSortOrderKeepsCurrentFile() throws {
        let dir = try TempFolder()
        try dir.jpeg("a.jpg")
        try dir.jpeg("b.jpg", padding: 20_000)
        try dir.jpeg("c.jpg", padding: 5_000)
        let model = ViewerModel()
        model.setSortOrder(.name)
        model.open(url: dir.url.appendingPathComponent("c.jpg"))
        var reordered = false
        model.onItemsReordered = { reordered = true }

        model.setSortOrder(.size)
        #expect(names(model) == ["b.jpg", "c.jpg", "a.jpg"])
        #expect(model.current?.lastPathComponent == "c.jpg")
        #expect(reordered)
        model.setSortOrder(.name)
    }

    @Test func deleteMovesToTrashAndUndoRestores() throws {
        let dir = try TempFolder()
        try dir.jpeg("1.jpg"); let two = try dir.jpeg("2.jpg"); try dir.jpeg("3.jpg")
        let model = ViewerModel()
        model.setSortOrder(.name)
        model.open(url: two)

        #expect(model.deleteCurrent())
        #expect(!FileManager.default.fileExists(atPath: two.path))
        #expect(names(model) == ["1.jpg", "3.jpg"])
        #expect(model.current?.lastPathComponent == "3.jpg")
        #expect(model.canUndoDocument)

        #expect(model.undo())
        #expect(FileManager.default.fileExists(atPath: two.path))
        #expect(names(model) == ["1.jpg", "2.jpg", "3.jpg"])
        #expect(model.current?.lastPathComponent == "2.jpg")
        #expect(model.canRedoDocument)

        #expect(model.redo())
        #expect(!FileManager.default.fileExists(atPath: two.path))
        #expect(names(model) == ["1.jpg", "3.jpg"])

        // Put the file back so nothing is left in the user's Trash.
        #expect(model.undo())
        #expect(FileManager.default.fileExists(atPath: two.path))
    }

    @Test func deletingLastFileClearsSelection() throws {
        let dir = try TempFolder()
        let only = try dir.jpeg("only.jpg")
        let model = ViewerModel()
        model.open(url: only)
        #expect(model.deleteCurrent())
        #expect(model.items.isEmpty)
        #expect(model.current == nil)
        #expect(model.url == nil)
        #expect(model.undo())
        #expect(model.current?.lastPathComponent == "only.jpg")
    }

    @Test func rotateWritesExifOrientationAndUndoReverts() throws {
        let dir = try TempFolder()
        let file = try dir.jpeg("photo.jpg")
        let model = ViewerModel()
        model.open(url: file)
        #expect(orientation(of: file) == 1)

        model.rotate(90)
        #expect(orientation(of: file) == 6)
        #expect(model.rotationAngle == 0, "persisted rotation must not also be applied in memory")
        model.rotate(90)
        #expect(orientation(of: file) == 3)

        #expect(model.undo())
        #expect(orientation(of: file) == 6)
        #expect(model.undo())
        #expect(orientation(of: file) == 1)
        #expect(!model.canUndoDocument)
    }

    @Test func newEditClearsRedoStack() throws {
        let dir = try TempFolder()
        let file = try dir.jpeg("photo.jpg")
        let model = ViewerModel()
        model.open(url: file)
        model.rotate(90)
        #expect(model.undo())
        #expect(model.canRedoDocument)
        model.rotate(-90)
        #expect(!model.canRedoDocument)
        #expect(orientation(of: file) == 8)
    }
}

@Suite("Path identity")
struct PathIdentityTests {
    @Test func symlinkedPathsNameTheSameLocation() {
        #expect(ViewerModel.isSameLocation(URL(fileURLWithPath: "/var/tmp/x.jpg"), URL(fileURLWithPath: "/private/var/tmp/x.jpg")))
        #expect(ViewerModel.isSameLocation(URL(fileURLWithPath: "/tmp/a/../x.jpg"), URL(fileURLWithPath: "/tmp/x.jpg")))
        #expect(!ViewerModel.isSameLocation(URL(fileURLWithPath: "/tmp/x.jpg"), URL(fileURLWithPath: "/tmp/y.jpg")))
        #expect(!ViewerModel.isSameLocation(nil, URL(fileURLWithPath: "/tmp/x.jpg")))
    }
}

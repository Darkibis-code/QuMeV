import Testing
import AppKit
@testable import QuMeV

@Suite("Localization")
struct L10nTests {
    @Test func keyParity() {
        let en = L10n.englishKeys
        let ru = L10n.russianKeys
        #expect(en.subtracting(ru).isEmpty, "Missing RU keys: \(en.subtracting(ru))")
        #expect(ru.subtracting(en).isEmpty, "Missing EN keys: \(ru.subtracting(en))")
    }

    @Test func noEmptyValues() {
        for key in L10n.englishKeys {
            #expect(!((L10n.englishValue(key) ?? "").isEmpty), "Empty EN value for \(key)")
        }
        for key in L10n.russianKeys {
            #expect(!((L10n.russianValue(key) ?? "").isEmpty), "Empty RU value for \(key)")
        }
    }
}

@Suite("Rotation")
struct RotationTests {
    @MainActor
    @Test func normalizedAngle() {
        #expect(ViewerModel.normalizedAngle(0) == 0)
        #expect(ViewerModel.normalizedAngle(360) == 0)
        #expect(ViewerModel.normalizedAngle(-90) == 270)
        #expect(ViewerModel.normalizedAngle(450) == 90)
    }

    @MainActor
    @Test func orientationMapping() {
        #expect(ViewerModel.orientation(forRotationDegrees: 0) == 1)
        #expect(ViewerModel.orientation(forRotationDegrees: 90) == 6)
        #expect(ViewerModel.orientation(forRotationDegrees: 180) == 3)
        #expect(ViewerModel.orientation(forRotationDegrees: 270) == 8)
        #expect(ViewerModel.rotationDegrees(forOrientation: 1) == 0)
        #expect(ViewerModel.rotationDegrees(forOrientation: 6) == 90)
        #expect(ViewerModel.rotationDegrees(forOrientation: 3) == 180)
        #expect(ViewerModel.rotationDegrees(forOrientation: 8) == 270)
        for angle in [0, 90, 180, 270] {
            #expect(ViewerModel.rotationDegrees(forOrientation: ViewerModel.orientation(forRotationDegrees: angle)) == angle)
        }
    }
}

@Suite("Folder listing")
struct FolderListingTests {
    private func makeTree() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("QuMeVTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("sub"), withIntermediateDirectories: true)
        let img = NSImage(size: NSSize(width: 4, height: 4))
        img.lockFocus(); NSColor.red.setFill(); NSRect(x: 0, y: 0, width: 4, height: 4).fill(); img.unlockFocus()
        let tiff = try #require(img.tiffRepresentation)
        let rep = try #require(NSBitmapImageRep(data: tiff))
        let png = try #require(rep.representation(using: .png, properties: [:]))
        try png.write(to: root.appendingPathComponent("b.png"))
        try png.write(to: root.appendingPathComponent("a.png"))
        try png.write(to: root.appendingPathComponent("sub").appendingPathComponent("c.png"))
        try Data("hello".utf8).write(to: root.appendingPathComponent("notes.txt"))
        return root
    }

    @MainActor
    @Test func nonRecursiveListingOnlyImages() throws {
        let root = try makeTree()
        defer { try? FileManager.default.removeItem(at: root) }
        let model = ViewerModel()
        model.setSortOrder(.name)
        model.open(url: root.appendingPathComponent("a.png"))
        let names = model.items.map { $0.lastPathComponent }
        #expect(names == ["a.png", "b.png"])
        #expect(!names.contains("notes.txt"))
        #expect(!names.contains("c.png"))
    }

    @MainActor
    @Test func sortByName() throws {
        let model = ViewerModel()
        model.setSortOrder(.name)
        let a = URL(fileURLWithPath: "/tmp/a.png")
        let b = URL(fileURLWithPath: "/tmp/b.png")
        let names = model.sortURLs([b, a]).map { $0.lastPathComponent }
        #expect(names == ["a.png", "b.png"])
    }
}

@Suite("Markup renderer")
struct MarkupRendererTests {
    @Test func rectangleStrokeDrawsPixels() throws {
        let width = 100, height = 100
        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let ctx = try #require(NSGraphicsContext(bitmapImageRep: rep))
        NSGraphicsContext.saveGraphicsState()
        let cg = ctx.cgContext
        cg.translateBy(x: 0, y: CGFloat(height))
        cg.scaleBy(x: 1, y: -1)
        NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
        let stroke = MarkupStroke(
            tool: .rectangle,
            points: [NSPoint(x: 0.2, y: 0.2), NSPoint(x: 0.8, y: 0.8)],
            color: .red,
            widthFraction: 0.05
        )
        MarkupRenderer.draw([stroke], in: NSRect(x: 0, y: 0, width: width, height: height))
        NSGraphicsContext.restoreGraphicsState()

        var redPixels = 0
        for y in 0..<height {
            for x in 0..<width {
                if let c = rep.colorAt(x: x, y: y), c.redComponent > 0.5, c.greenComponent < 0.3 {
                    redPixels += 1
                }
            }
        }
        #expect(redPixels > 50)
    }
}

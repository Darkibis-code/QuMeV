import Testing
import AppKit
import ImageIO
import UniformTypeIdentifiers
@testable import QuMeV

@Suite("Image loader", .serialized)
@MainActor
struct ImageLoaderTests {
    private func writeJPEG(to url: URL, width: Int = 400, height: Int = 200, orientation: Int = 1, dpi: Int = 72) {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(CGColor(red: 0, green: 1, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
        let props: [CFString: Any] = [
            kCGImagePropertyOrientation: orientation,
            kCGImagePropertyDPIWidth: dpi,
            kCGImagePropertyDPIHeight: dpi,
        ]
        CGImageDestinationAddImage(dest, ctx.makeImage()!, props as CFDictionary)
        precondition(CGImageDestinationFinalize(dest))
    }

    private func load(_ loader: ImageLoader, _ url: URL) async -> NSImage? {
        await withCheckedContinuation { continuation in
            loader.load(url) { continuation.resume(returning: $0) }
        }
    }

    @Test(arguments: [(1, 72), (1, 300), (6, 72), (8, 300)])
    func decodedImageMatchesNSImageGeometry(orientation: Int, dpi: Int) throws {
        let dir = try TempFolder()
        let url = dir.url.appendingPathComponent("p.jpg")
        writeJPEG(to: url, orientation: orientation, dpi: dpi)

        let reference = try #require(NSImage(contentsOf: url))
        let decoded = try #require(ImageLoader.decode(url))
        #expect(decoded.size == reference.size)
        let cg = try #require(decoded.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let refCG = try #require(reference.cgImage(forProposedRect: nil, context: nil, hints: nil))
        #expect(cg.width == refCG.width)
        #expect(cg.height == refCG.height)
    }

    @Test func animatedGIFKeepsAllFrames() throws {
        let dir = try TempFolder()
        let url = dir.url.appendingPathComponent("anim.gif")
        let dest = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, 3, nil))
        for i in 0..<3 {
            let ctx = CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            ctx.setFillColor(CGColor(red: CGFloat(i) / 2, green: 0, blue: 0, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
            CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        }
        #expect(CGImageDestinationFinalize(dest))

        let image = try #require(ImageLoader.decode(url))
        let rep = try #require(image.representations.first as? NSBitmapImageRep)
        #expect((rep.value(forProperty: .frameCount) as? Int) == 3)
    }

    @Test func cachedUntilFileChanges() async throws {
        let dir = try TempFolder()
        let url = dir.url.appendingPathComponent("p.jpg")
        writeJPEG(to: url, width: 400, height: 200)
        let loader = ImageLoader()

        #expect(loader.cachedImage(for: url) == nil)
        let first = try #require(await load(loader, url))
        #expect(first.size == NSSize(width: 400, height: 200))
        #expect(loader.cachedImage(for: url) === first)

        // Rewrite the file with other dimensions and a later modification date.
        writeJPEG(to: url, width: 100, height: 300)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(5)], ofItemAtPath: url.path)
        #expect(loader.cachedImage(for: url) == nil)
        let second = try #require(await load(loader, url))
        #expect(second.size == NSSize(width: 100, height: 300))
    }

    @Test func invalidateDropsCachedImage() async throws {
        let dir = try TempFolder()
        let url = dir.url.appendingPathComponent("p.jpg")
        writeJPEG(to: url)
        let loader = ImageLoader()
        _ = await load(loader, url)
        #expect(loader.cachedImage(for: url) != nil)
        loader.invalidate(url)
        #expect(loader.cachedImage(for: url) == nil)
    }

    @Test func evictsLeastRecentlyUsed() async throws {
        let dir = try TempFolder()
        let urls = (0..<4).map { dir.url.appendingPathComponent("\($0).jpg") }
        urls.forEach { writeJPEG(to: $0, width: 20, height: 10) }
        let loader = ImageLoader(capacity: 3)

        for url in urls.prefix(3) { _ = await load(loader, url) }
        _ = loader.cachedImage(for: urls[0]) // 0 becomes most recent; 1 is now the oldest
        _ = await load(loader, urls[3])

        #expect(loader.cachedImage(for: urls[1]) == nil)
        #expect(loader.cachedImage(for: urls[0]) != nil)
        #expect(loader.cachedImage(for: urls[2]) != nil)
        #expect(loader.cachedImage(for: urls[3]) != nil)
    }

    @Test func concurrentRequestsShareOneDecode() async throws {
        let dir = try TempFolder()
        let url = dir.url.appendingPathComponent("p.jpg")
        writeJPEG(to: url)
        let loader = ImageLoader()
        async let a = load(loader, url)
        async let b = load(loader, url)
        let (imageA, imageB) = await (a, b)
        #expect(imageA != nil)
        #expect(imageA === imageB)
    }

    @Test func missingFileYieldsNil() async {
        let loader = ImageLoader()
        let image = await load(loader, URL(fileURLWithPath: "/nonexistent/\(UUID().uuidString).jpg"))
        #expect(image == nil)
    }
}

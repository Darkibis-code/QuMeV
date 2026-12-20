import Testing
import AppKit
import ImageIO
import UniformTypeIdentifiers
@testable import QuMeV

@Suite("Thumbnails")
struct ThumbnailTests {
    /// Writes a solid-color JPEG of the given size, optionally with an EXIF orientation.
    private func makeJPEG(width: Int, height: Int, orientation: UInt32? = nil) throws -> URL {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("qumev-thumb-\(UUID().uuidString).jpg")
        let dest = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        var props: [CFString: Any] = [:]
        if let orientation { props[kCGImagePropertyOrientation] = orientation }
        CGImageDestinationAddImage(dest, ctx.makeImage()!, props as CFDictionary)
        #expect(CGImageDestinationFinalize(dest))
        return url
    }

    private func thumb(_ url: URL, height: CGFloat) throws -> CGImage {
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        return try #require(ViewerViewController.downsampledImage(from: source, height: height))
    }

    @Test func landscapeIsDownsampledToRequestedHeight() throws {
        let url = try makeJPEG(width: 4000, height: 3000)
        defer { try? FileManager.default.removeItem(at: url) }
        let image = try thumb(url, height: 128)
        #expect(image.height == 128)
        #expect(image.width == 171) // 4000/3000 * 128, rounded up
    }

    @Test func portraitIsDownsampledToRequestedHeight() throws {
        let url = try makeJPEG(width: 3000, height: 4000)
        defer { try? FileManager.default.removeItem(at: url) }
        let image = try thumb(url, height: 128)
        #expect(image.height == 128)
        #expect(image.width == 96)
    }

    @Test func exifOrientationIsApplied() throws {
        // Stored landscape, EXIF 6 = rotate 90° CW: must display as portrait.
        let url = try makeJPEG(width: 4000, height: 3000, orientation: 6)
        defer { try? FileManager.default.removeItem(at: url) }
        let image = try thumb(url, height: 128)
        #expect(image.height == 128)
        #expect(image.width < image.height)
    }

    @Test func panoramaWidthIsCapped() throws {
        let url = try makeJPEG(width: 8000, height: 500)
        defer { try? FileManager.default.removeItem(at: url) }
        let image = try thumb(url, height: 128)
        #expect(max(image.width, image.height) <= 128 * 4)
    }
}

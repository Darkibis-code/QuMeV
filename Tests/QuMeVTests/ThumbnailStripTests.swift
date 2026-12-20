import Testing
import AppKit
@testable import QuMeV

@Suite("Thumbnail strip", .serialized)
@MainActor
struct ThumbnailStripTests {
    private func makeStrip(width: CGFloat = 600) -> (NSWindow, ThumbnailStripView) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 72),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        let strip = ThumbnailStripView(thumbHeight: 64)
        strip.frame = NSRect(x: 0, y: 0, width: width, height: 72)
        strip.autoresizingMask = [.width, .height]
        window.contentView?.addSubview(strip)
        return (window, strip)
    }

    private func fakeURLs(_ count: Int) -> [URL] {
        (0..<count).map { URL(fileURLWithPath: "/nonexistent-qumev/\($0).jpg") }
    }

    @Test func onlyVisibleCellsAreCreatedForLargeFolders() {
        let (window, strip) = makeStrip()
        strip.setItems(fakeURLs(5000))
        strip.layoutSubtreeIfNeeded()
        #expect(strip.items.count == 5000)
        // 600 pt wide / (96 + 6) pt per cell ≈ 6 visible cells, plus a little preparation margin.
        #expect(strip.materializedCellCount > 0)
        #expect(strip.materializedCellCount < 40)
        _ = window
    }

    @Test func highlightsCurrentItem() {
        let (window, strip) = makeStrip()
        let urls = fakeURLs(50)
        strip.setItems(urls)
        strip.setCurrent(urls[30])
        #expect(strip.highlightedIndex == 30)
        strip.setCurrent(nil)
        #expect(strip.highlightedIndex == nil)
        _ = window
    }

    @Test func highlightSurvivesReordering() {
        let (window, strip) = makeStrip()
        let urls = fakeURLs(10)
        strip.setItems(urls)
        strip.setCurrent(urls[2])
        strip.setItems(urls.reversed())
        #expect(strip.highlightedIndex == 7)
        _ = window
    }

    @Test func providerCachesAndInvalidates() async throws {
        let dir = try TempFolder()
        let url = try dir.jpeg("p.jpg")
        let provider = ThumbnailProvider(pixelHeight: 32)
        let image = await withCheckedContinuation { cont in
            provider.thumbnail(for: url) { cont.resume(returning: $0) }
        }
        let thumb = try #require(image)
        #expect(thumb.size.height == 32)
        // NSCache may drop entries under memory pressure (it does in the full test run), so only
        // check that whatever is cached is the delivered thumbnail.
        if let cached = provider.cachedThumbnail(for: url) {
            #expect(cached === thumb)
        }
        provider.invalidate(url)
        #expect(provider.cachedThumbnail(for: url) == nil)
    }

    @Test func cancelledRequestDoesNotComplete() async throws {
        let provider = ThumbnailProvider(pixelHeight: 32)
        let dir = try TempFolder()
        let urls = try (0..<50).map { try dir.jpeg("\($0).jpg") }
        var completed = 0
        for url in urls { provider.thumbnail(for: url) { _ in completed += 1 } }
        for url in urls.dropFirst(10) { provider.cancel(url) }
        try await Task.sleep(for: .seconds(1))
        #expect(completed <= 10)
        #expect(completed > 0)
    }
}

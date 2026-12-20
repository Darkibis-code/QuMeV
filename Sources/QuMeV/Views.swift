import AppKit
import AVKit
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

// MARK: - Key handling

final class ZoomableImageView: NSImageView {
    override var isFlipped: Bool { true }
}

final class KeyCatcher: NSView {
    weak var viewerController: ViewerViewController?

    override var acceptsFirstResponder: Bool { true }

    override func layout() {
        super.layout()
        viewerController?.contentAreaDidResize()
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        registerForDraggedTypes([.fileURL])
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        droppedURLs(from: sender).isEmpty ? [] : .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = droppedURLs(from: sender)
        guard !urls.isEmpty else { return false }
        viewerController?.handleDroppedURLs(urls)
        return true
    }

    private func droppedURLs(from sender: NSDraggingInfo) -> [URL] {
        guard let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                                               options: [.urlReadingFileURLsOnly: true]) as? [URL] else { return [] }
        return urls.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    override func keyDown(with event: NSEvent) {
        guard let controller = viewerController else { super.keyDown(with: event); return }
        guard !event.modifierFlags.contains(.command) else { super.keyDown(with: event); return }
        switch event.keyCode {
        case 123: // left arrow
            controller.model.advance(-1)
        case 124: // right arrow
            controller.model.advance(1)
        case 49: // space
            controller.toggleSlideshow(nil)
        case 51, 117: // backspace, forward delete
            controller.deleteCurrent(nil)
        default:
            super.keyDown(with: event)
        }
    }
}


/// Scroll view whose vertical wheel input scrolls horizontally (used for the preview strip).
final class HorizontalScrollView: NSScrollView {
    override func scrollWheel(with event: NSEvent) {
        let deltaX = event.scrollingDeltaX
        let deltaY = event.scrollingDeltaY
        guard deltaY != 0, abs(deltaY) > abs(deltaX) else {
            super.scrollWheel(with: event)
            return
        }
        let clip = contentView
        let maxX = max(0, (documentView?.frame.width ?? 0) - clip.bounds.width)
        guard maxX > 0 else { return }
        let newX = min(max(0, clip.bounds.origin.x - deltaY), maxX)
        clip.scroll(to: NSPoint(x: newX, y: clip.bounds.origin.y))
        reflectScrolledClipView(clip)
    }
}

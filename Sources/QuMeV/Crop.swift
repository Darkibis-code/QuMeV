import AppKit

/// Overlay for interactive cropping of the displayed image.
/// Coordinates are normalized (0..1) relative to the image bounds (top-left origin).
final class CropOverlayView: NSView {
    override var isFlipped: Bool { true }

    var selection: NSRect = NSRect(x: 0, y: 0, width: 1, height: 1) {
        didSet {
            needsDisplay = true
            onSelectionChanged?(selection)
        }
    }

    var onSelectionChanged: ((NSRect) -> Void)?
    weak var controller: ViewerViewController?

    private var dragStart: NSPoint?
    private enum DragMode { case new, move, resize(anchor: NSPoint) }
    private var dragMode: DragMode = .new
    private var moveStart: NSRect = .zero
    private var movePoint: NSPoint = .zero

    private func selectionRectInView() -> NSRect {
        NSRect(x: selection.minX * bounds.width, y: selection.minY * bounds.height,
               width: selection.width * bounds.width, height: selection.height * bounds.height)
    }

    private func cornerPoints(_ r: NSRect) -> [NSPoint] {
        [NSPoint(x: r.minX, y: r.minY), NSPoint(x: r.maxX, y: r.minY),
         NSPoint(x: r.maxX, y: r.maxY), NSPoint(x: r.minX, y: r.maxY)]
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let sel = NSRect(
            x: selection.minX * bounds.width,
            y: selection.minY * bounds.height,
            width: selection.width * bounds.width,
            height: selection.height * bounds.height
        )
        // Dim everything outside the selection
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.45).cgColor)
        ctx.fill(bounds)
        ctx.clear(sel)

        // Selection border
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.setLineWidth(2)
        ctx.stroke(sel)

        // Handles
        let handleSize: CGFloat = 8
        for p in [NSPoint(x: sel.minX, y: sel.minY), NSPoint(x: sel.maxX, y: sel.minY),
                  NSPoint(x: sel.minX, y: sel.maxY), NSPoint(x: sel.maxX, y: sel.maxY)] {
            let r = NSRect(x: p.x - handleSize / 2, y: p.y - handleSize / 2, width: handleSize, height: handleSize)
            ctx.setFillColor(NSColor.white.cgColor)
            ctx.fill(r)
            ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.6).cgColor)
            ctx.setLineWidth(1)
            ctx.stroke(r)
        }
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let sel = selectionRectInView()
        let corners = cornerPoints(sel)
        let tolerance: CGFloat = 10
        if let idx = corners.firstIndex(where: { hypot($0.x - p.x, $0.y - p.y) <= tolerance }) {
            let opposite = corners[(idx + 2) % 4]
            dragMode = .resize(anchor: opposite)
            return
        }
        if sel.contains(p) {
            dragMode = .move
            moveStart = selection
            movePoint = p
            return
        }
        dragMode = .new
        dragStart = p
    }

    override func mouseDragged(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let bw = max(bounds.width, 1), bh = max(bounds.height, 1)
        switch dragMode {
        case .new:
            guard let start = dragStart else { return }
            let x0 = min(start.x, p.x) / bw
            let y0 = min(start.y, p.y) / bh
            let w = abs(p.x - start.x) / bw
            let h = abs(p.y - start.y) / bh
            selection = NSRect(x: x0, y: y0, width: w, height: h).intersection(NSRect(x: 0, y: 0, width: 1, height: 1))
        case .resize(let anchor):
            let x0 = min(anchor.x, p.x) / bw
            let y0 = min(anchor.y, p.y) / bh
            let w = abs(p.x - anchor.x) / bw
            let h = abs(p.y - anchor.y) / bh
            selection = NSRect(x: x0, y: y0, width: w, height: h).intersection(NSRect(x: 0, y: 0, width: 1, height: 1))
        case .move:
            let dx = (p.x - movePoint.x) / bw
            let dy = (p.y - movePoint.y) / bh
            var r = moveStart.offsetBy(dx: dx, dy: dy)
            r.origin.x = min(max(0, r.origin.x), 1 - r.width)
            r.origin.y = min(max(0, r.origin.y), 1 - r.height)
            selection = r
        }
    }

    override func mouseUp(with event: NSEvent) {
        dragStart = nil
    }

    override func resetCursorRects() {
        let sel = selectionRectInView()
        for c in cornerPoints(sel) {
            addCursorRect(NSRect(x: c.x - 8, y: c.y - 8, width: 16, height: 16), cursor: .crosshair)
        }
        if sel.width > 16, sel.height > 16 {
            addCursorRect(sel.insetBy(dx: 8, dy: 8), cursor: .openHand)
        }
        addCursorRect(bounds, cursor: .crosshair)
    }

    func invalidateCursor() {
        window?.invalidateCursorRects(for: self)
    }

}

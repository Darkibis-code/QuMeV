import AppKit

enum MarkupTool: Int, CaseIterable {
    case draw, line, arrow, rectangle, ellipse, text, loupe

    var symbolName: String {
        switch self {
        case .draw: return "pencil.tip"
        case .line: return "line.diagonal"
        case .arrow: return "arrow.up.right"
        case .rectangle: return "rectangle"
        case .ellipse: return "circle"
        case .text: return "textformat"
        case .loupe: return "magnifyingglass"
        }
    }

    var label: String {
        switch self {
        case .draw: return "Draw"
        case .line: return "Line"
        case .arrow: return "Arrow"
        case .rectangle: return "Rectangle"
        case .ellipse: return "Ellipse"
        case .text: return "Text"
        case .loupe: return "Loupe"
        }
    }

    var localizationKey: String {
        switch self {
        case .draw: return "draw"
        case .line: return "line"
        case .arrow: return "arrow"
        case .rectangle: return "rectangle"
        case .ellipse: return "ellipse"
        case .text: return "text"
        case .loupe: return "loupe"
        }
    }
}

struct MarkupStroke {
    var tool: MarkupTool
    var points: [NSPoint]
    var color: NSColor
    var widthFraction: CGFloat
    var text: String = ""
    var fontName: String = NSFont.systemFont(ofSize: 12, weight: .semibold).fontName
    var fontSizeFraction: CGFloat = 0.05
}

enum MarkupRenderer {
    /// Draws strokes into the current graphics context (expected to be flipped: top-left origin).
    static func draw(_ strokes: [MarkupStroke], in rect: NSRect) {
        for stroke in strokes {
            draw(stroke, in: rect)
        }
    }

    static func draw(_ stroke: MarkupStroke, in rect: NSRect) {
        guard !stroke.points.isEmpty else { return }
        let pts = stroke.points.map { NSPoint(x: rect.minX + $0.x * rect.width, y: rect.minY + $0.y * rect.height) }
        let lineWidth = max(1, stroke.widthFraction * rect.width)
        stroke.color.setStroke()
        stroke.color.setFill()

        switch stroke.tool {
        case .draw:
            guard pts.count > 1 else {
                let r = NSRect(x: pts[0].x - lineWidth / 2, y: pts[0].y - lineWidth / 2, width: lineWidth, height: lineWidth)
                NSBezierPath(ovalIn: r).fill()
                return
            }
            let path = NSBezierPath()
            path.lineWidth = lineWidth
            path.lineJoinStyle = .round
            path.lineCapStyle = .round
            path.move(to: pts[0])
            for p in pts.dropFirst() { path.line(to: p) }
            path.stroke()

        case .line:
            guard pts.count > 1 else { return }
            let path = NSBezierPath()
            path.lineWidth = lineWidth
            path.lineCapStyle = .round
            path.move(to: pts[0])
            path.line(to: pts[pts.count - 1])
            path.stroke()

        case .arrow:
            guard pts.count > 1 else { return }
            let start = pts[0]
            let end = pts[pts.count - 1]
            let path = NSBezierPath()
            path.lineWidth = lineWidth
            path.lineCapStyle = .round
            path.move(to: start)
            path.line(to: end)
            path.stroke()
            let angle = atan2(end.y - start.y, end.x - start.x)
            let headLength = max(8, lineWidth * 4)
            let spread: CGFloat = .pi / 7
            let head = NSBezierPath()
            head.lineWidth = lineWidth
            head.lineCapStyle = .round
            head.move(to: NSPoint(x: end.x - headLength * cos(angle - spread), y: end.y - headLength * sin(angle - spread)))
            head.line(to: end)
            head.line(to: NSPoint(x: end.x - headLength * cos(angle + spread), y: end.y - headLength * sin(angle + spread)))
            head.stroke()

        case .rectangle:
            guard pts.count > 1 else { return }
            let r = normalizedRect(pts[0], pts[pts.count - 1])
            let path = NSBezierPath(rect: r)
            path.lineWidth = lineWidth
            path.stroke()

        case .ellipse:
            guard pts.count > 1 else { return }
            let r = normalizedRect(pts[0], pts[pts.count - 1])
            let path = NSBezierPath(ovalIn: r)
            path.lineWidth = lineWidth
            path.stroke()

        case .text:
            let text = stroke.text as NSString
            let fontSize = max(6, stroke.fontSizeFraction * rect.width)
            let font = NSFont(name: stroke.fontName, size: fontSize) ?? NSFont.systemFont(ofSize: fontSize, weight: .semibold)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: stroke.color,
            ]
            let size = text.size(withAttributes: attrs)
            let origin = NSPoint(x: pts[0].x, y: pts[0].y - size.height)
            text.draw(at: origin, withAttributes: attrs)

        case .loupe:
            break
        }
    }

    private static func normalizedRect(_ a: NSPoint, _ b: NSPoint) -> NSRect {
        NSRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
    }
}

/// Transparent overlay placed on top of the displayed image; stores strokes in normalized
/// image coordinates so they survive zooming and panning.
final class MarkupCanvasView: NSView {
    override var isFlipped: Bool { true }

    var strokes: [MarkupStroke] = [] {
        didSet {
            needsDisplay = true
            onChange?()
        }
    }
    var activeTool: MarkupTool = .draw
    var strokeColor: NSColor = .systemRed
    var textColor: NSColor = .systemRed {
        didSet { textField?.textColor = textColor }
    }
    var lineWidth: CGFloat = 3
    var onChange: (() -> Void)?

    private var currentStroke: MarkupStroke?
    private var editingTextIndex: Int?
    private var draggingTextIndex: Int?
    private var draggingTextStart: NSPoint?
    private var draggingTextOrigin: NSPoint?
    private var undoStack: [[MarkupStroke]] = []
    private var redoStack: [[MarkupStroke]] = []
    private var textField: NSTextField?
    private var textOrigin: NSPoint = .zero
    private var trackingArea: NSTrackingArea?
    var onLoupeZoom: ((CGFloat, NSPoint) -> Void)?
    var onLoupePan: ((CGSize) -> Void)?

    private var loupeDragStart: NSPoint?
    private var loupeDragLast: NSPoint?
    private var loupeDidPan = false

    var isEditingText: Bool { textField != nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    private func snapshot() {
        undoStack.append(strokes)
        redoStack.removeAll()
        onChange?()
    }

    func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(strokes)
        strokes = previous
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(strokes)
        strokes = next
    }

    /// Replaces strokes without recording an undo step (used when loading a file).
    func resetStrokes(_ newStrokes: [MarkupStroke]) {
        undoStack.removeAll()
        redoStack.removeAll()
        strokes = newStrokes
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.setLineCap(.round)
        MarkupRenderer.draw(strokes, in: bounds)
        if let currentStroke {
            // while drawing, extend the freehand stroke with the last point
            MarkupRenderer.draw(currentStroke, in: bounds)
        }
    }

    private func textStrokeRect(_ stroke: MarkupStroke) -> NSRect? {
        guard stroke.tool == .text, let origin = stroke.points.first else { return nil }
        let fontSize = max(6, stroke.fontSizeFraction * bounds.width)
        let font = NSFont(name: stroke.fontName, size: fontSize) ?? NSFont.systemFont(ofSize: fontSize, weight: .semibold)
        let size = (stroke.text as NSString).size(withAttributes: [.font: font])
        let x = origin.x * bounds.width
        let y = origin.y * bounds.height
        return NSRect(x: x - 4, y: y - size.height - 4, width: size.width + 8, height: size.height + 8)
    }

    private func hitTestText(at point: NSPoint) -> Int? {
        for idx in strokes.indices.reversed() {
            if let rect = textStrokeRect(strokes[idx]), rect.contains(point) {
                return idx
            }
        }
        return nil
    }

    private func normalized(_ point: NSPoint) -> NSPoint {
        NSPoint(x: point.x / max(bounds.width, 1), y: point.y / max(bounds.height, 1))
    }

    override func mouseMoved(with event: NSEvent) {
        guard activeTool == .loupe else { return }
        loupePoint = convert(event.locationInWindow, from: nil)
    }

    private var loupePoint: NSPoint?

    override func scrollWheel(with event: NSEvent) {
        guard activeTool == .loupe else {
            super.scrollWheel(with: event)
            return
        }
        let delta = event.scrollingDeltaY
        guard delta != 0 else { return }
        let factor = pow(1.01, delta)
        let point = loupePoint ?? convert(event.locationInWindow, from: nil)
        onLoupeZoom?(factor, point)
    }

    func setActiveTool(_ tool: MarkupTool) {
        activeTool = tool
        window?.acceptsMouseMovedEvents = tool == .loupe
        if tool == .loupe {
            window?.invalidateCursorRects(for: self)
            NSCursor.crosshair.set()
        } else {
            loupePoint = nil
            loupeDragStart = nil
            loupeDragLast = nil
            loupeDidPan = false
            window?.invalidateCursorRects(for: self)
            NSCursor.arrow.set()
        }
    }

    override func resetCursorRects() {
        if activeTool == .loupe {
            addCursorRect(bounds, cursor: .crosshair)
        }
    }

    override func mouseDown(with event: NSEvent) {
        if textField != nil {
            commitInlineText()
        }
        let p = convert(event.locationInWindow, from: nil)
        let n = normalized(p)
        if activeTool == .loupe {
            loupePoint = p
            loupeDragStart = p
            loupeDragLast = p
            loupeDidPan = false
            return
        }
        if activeTool != .loupe, let idx = hitTestText(at: p) {
            if event.clickCount >= 2 {
                beginEditingExistingText(at: idx)
            } else {
                draggingTextIndex = idx
                draggingTextStart = p
                draggingTextOrigin = strokes[idx].points.first ?? .zero
                snapshot()
            }
            return
        }
        if activeTool == .text {
            beginInlineText(at: n)
            return
        }
        var stroke = MarkupStroke(
            tool: activeTool,
            points: [n],
            color: strokeColor,
            widthFraction: lineWidth / max(bounds.width, 1)
        )
        if activeTool == .draw {
            currentStroke = stroke
        } else {
            currentStroke = stroke
        }
        needsDisplay = true
    }

    override func rightMouseDown(with event: NSEvent) {
        if activeTool == .loupe {
            let p = convert(event.locationInWindow, from: nil)
            loupePoint = p
            loupeDragStart = nil
            loupeDragLast = nil
            loupeDidPan = false
            onLoupeZoom?(1 / 1.10, p)
            return
        }
        super.rightMouseDown(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        if activeTool == .loupe {
            let p = convert(event.locationInWindow, from: nil)
            loupePoint = p
            if let start = loupeDragStart, let last = loupeDragLast {
                let movedFromStart = hypot(p.x - start.x, p.y - start.y)
                if movedFromStart > 3 { loupeDidPan = true }
                if loupeDidPan, movedFromStart >= 3 {
                    onLoupePan?(CGSize(width: p.x - last.x, height: p.y - last.y))
                    loupeDragLast = p
                }
            }
            return
        }
        let p = convert(event.locationInWindow, from: nil)
        if let idx = draggingTextIndex, strokes.indices.contains(idx), let start = draggingTextStart, let origin = draggingTextOrigin {
            let dx = (p.x - start.x) / max(bounds.width, 1)
            let dy = (p.y - start.y) / max(bounds.height, 1)
            strokes[idx].points[0] = NSPoint(x: min(max(0, origin.x + dx), 1), y: min(max(0, origin.y + dy), 1))
            return
        }
        guard var stroke = currentStroke else { return }
        let n = normalized(p)
        if stroke.tool == .draw {
            stroke.points.append(n)
        } else {
            if stroke.points.count == 1 {
                stroke.points.append(n)
            } else {
                stroke.points[stroke.points.count - 1] = n
            }
        }
        currentStroke = stroke
        needsDisplay = true
    }

    override func rightMouseUp(with event: NSEvent) {
        if activeTool == .loupe { return }
        super.rightMouseUp(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        if activeTool == .loupe {
            if !loupeDidPan {
                let p = convert(event.locationInWindow, from: nil)
                onLoupeZoom?(1.10, p)
            }
            loupeDragStart = nil
            loupeDragLast = nil
            loupeDidPan = false
            return
        }
        if draggingTextIndex != nil {
            draggingTextIndex = nil
            draggingTextStart = nil
            draggingTextOrigin = nil
            onChange?()
            return
        }
        guard let stroke = currentStroke else { return }
        currentStroke = nil
        if stroke.points.count >= 1 {
            snapshot()
            strokes = strokes + [stroke]
        }
        needsDisplay = true
    }

    func addStroke(_ stroke: MarkupStroke) {
        snapshot()
        strokes = strokes + [stroke]
    }

    // Don't let clicks be swallowed as navigation when markup is active.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: - Inline text editing (transparent overlay like Preview)

    var textFontName: String = NSFont.systemFont(ofSize: 12, weight: .semibold).fontName
    var textPointSize: CGFloat = 24 {
        didSet { (textField as? MarkupTextField)?.font = textFont; (textField as? MarkupTextField)?.onTextChanged?() }
    }
    private var pendingTextSizeFraction: CGFloat = 0.05

    private var textFontSize: CGFloat { max(8, textPointSize) }

    private var textFont: NSFont {
        NSFont(name: textFontName, size: textFontSize) ?? NSFont.systemFont(ofSize: textFontSize, weight: .semibold)
    }

    private func beginEditingExistingText(at idx: Int) {
        guard strokes.indices.contains(idx) else { return }
        let existing = strokes[idx]
        editingTextIndex = idx
        textFontName = existing.fontName
        let pointSize = max(8, existing.fontSizeFraction * bounds.width)
        textPointSize = pointSize
        textColor = existing.color
        let origin = existing.points.first ?? .zero
        let p = NSPoint(x: origin.x * bounds.width, y: origin.y * bounds.height)
        textOrigin = origin
        pendingTextSizeFraction = existing.fontSizeFraction
        let field = MarkupTextField(frame: NSRect(x: p.x, y: p.y - pointSize - 4, width: 120, height: pointSize + 8))
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.backgroundColor = .clear
        field.focusRingType = .none
        field.textColor = textColor
        field.font = textFont
        field.onCommit = { [weak self] in self?.commitInlineText() }
        field.onCancel = { [weak self] in self?.cancelInlineText() }
        field.onTextChanged = { [weak self, weak field] in
            guard let self, let field else { return }
            let sample = field.stringValue.isEmpty ? " " : field.stringValue
            let width = max(60, sample.size(withAttributes: [.font: field.font as Any]).width + 16)
            var frame = field.frame
            frame.size.width = width
            field.frame = frame
            self.needsDisplay = true
        }
        addSubview(field)
        textField = field
        field.stringValue = existing.text
        window?.makeFirstResponder(field)
        field.currentEditor()?.selectedRange = NSRange(location: field.stringValue.count, length: 0)
        needsDisplay = true
    }

    private func beginInlineText(at normalizedPoint: NSPoint) {
        editingTextIndex = nil
        let p = NSPoint(x: normalizedPoint.x * bounds.width, y: normalizedPoint.y * bounds.height)
        textOrigin = normalizedPoint
        pendingTextSizeFraction = max(0.0001, textPointSize / max(bounds.width, 1))
        let field = MarkupTextField(frame: NSRect(x: p.x, y: p.y - textFontSize - 4, width: 120, height: textFontSize + 8))
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.backgroundColor = .clear
        field.focusRingType = .none
        field.textColor = textColor
        field.font = textFont
        field.onCommit = { [weak self] in self?.commitInlineText() }
        field.onCancel = { [weak self] in self?.cancelInlineText() }
        field.onTextChanged = { [weak self, weak field] in
            guard let self, let field else { return }
            let sample = field.stringValue.isEmpty ? " " : field.stringValue
            let width = max(60, sample.size(withAttributes: [.font: field.font as Any]).width + 16)
            var frame = field.frame
            frame.size.width = width
            field.frame = frame
            self.needsDisplay = true
        }
        addSubview(field)
        textField = field
        field.stringValue = ""
        window?.makeFirstResponder(field)
        needsDisplay = true
    }

    func commitInlineText() {
        guard let field = textField else { return }
        let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        textField = nil
        field.removeFromSuperview()
        window?.makeFirstResponder(superview?.window?.contentView)
        if let idx = editingTextIndex, strokes.indices.contains(idx) {
            if text.isEmpty {
                snapshot()
                strokes.remove(at: idx)
            } else {
                snapshot()
                strokes[idx].text = text
                strokes[idx].color = textColor
                strokes[idx].fontName = textFontName
                strokes[idx].fontSizeFraction = pendingTextSizeFraction
            }
            editingTextIndex = nil
            onChange?()
        } else if !text.isEmpty {
            let stroke = MarkupStroke(
                tool: .text,
                points: [textOrigin],
                color: textColor,
                widthFraction: lineWidth / max(bounds.width, 1),
                text: text,
                fontName: textFontName,
                fontSizeFraction: pendingTextSizeFraction
            )
            addStroke(stroke)
        }
        needsDisplay = true
    }

    func cancelInlineText() {
        editingTextIndex = nil
        guard let field = textField else { return }
        textField = nil
        field.removeFromSuperview()
        window?.makeFirstResponder(superview?.window?.contentView)
        needsDisplay = true
    }
}

/// Markup tool button. The selected tool gets an accent-coloured background and a white icon;
/// a bezel style cannot show this on recent macOS (bezelColor is ignored), so the button is
/// borderless and draws its background in its layer.
final class MarkupToolButton: NSButton {
    var isCurrent = false {
        didSet {
            state = isCurrent ? .on : .off
            applyColors()
        }
    }

    convenience init(title: String, target: AnyObject?, action: Selector?) {
        self.init(frame: .zero)
        self.title = title
        self.target = target
        self.action = action
        setButtonType(.toggle)
        isBordered = false
        wantsLayer = true
        layer?.cornerRadius = 6
        applyColors()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColors()
    }

    private func applyColors() {
        // CGColors are resolved once, so resolve them in this view's light/dark appearance.
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = (isCurrent ? NSColor.controlAccentColor : NSColor.quaternaryLabelColor).cgColor
        }
        contentTintColor = isCurrent ? .white : .labelColor
    }
}

final class MarkupTextField: NSTextField {
    var onCommit: (() -> Void)?
    var onCancel: (() -> Void)?
    var onTextChanged: (() -> Void)?

    override func textDidChange(_ notification: Notification) {
        super.textDidChange(notification)
        onTextChanged?()
    }

    // Return and Escape are handled by the field editor (an NSTextView), not by this text field,
    // so overriding insertNewline/cancelOperation here never ran and Return did not add the text.
    // The field editor reports its commands to its delegate, which is this text field.
    @objc func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.insertNewline(_:)):
            onCommit?()
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            onCancel?()
            return true
        default:
            return false
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.keyCode == 53 {
            onCancel?()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

extension NSImage {
    /// Flattens the image (already oriented) and strokes into a new CGImage at full pixel resolution.
    func flattened(with strokes: [MarkupStroke]) -> CGImage? {
        guard let source = cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let width = source.width
        let height = source.height
        guard width > 0, height > 0 else { return nil }
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return nil }

        guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        let cg = ctx.cgContext

        // Draw the source image upright in the bitmap (context origin is bottom-left).
        cg.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))

        // Draw markup in top-left-origin space, matching the canvas view.
        cg.saveGState()
        cg.translateBy(x: 0, y: CGFloat(height))
        cg.scaleBy(x: 1, y: -1)
        NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
        MarkupRenderer.draw(strokes, in: NSRect(x: 0, y: 0, width: width, height: height))
        cg.restoreGState()
        NSGraphicsContext.current = ctx

        NSGraphicsContext.restoreGraphicsState()
        return rep.cgImage
    }
}



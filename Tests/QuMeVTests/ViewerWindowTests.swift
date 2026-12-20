import Testing
import AppKit
@testable import QuMeV

/// Drives a real viewer window: layout of the bars, and markup routed through hit-testing.
@Suite("Viewer window", .serialized)
@MainActor
struct ViewerWindowTests {
    private func makeViewer(previewVisible: Bool = true) async throws -> (NSWindow, ViewerViewController, TempFolder) {
        let dir = try TempFolder()
        let file = try dir.jpeg("photo.jpg")
        try dir.jpeg("second.jpg")
        let controller = ViewerViewController()
        controller.isPreviewVisible = previewVisible
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 750),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.contentViewController = controller
        window.orderFront(nil)
        controller.model.open(url: file)
        for _ in 0..<100 where controller.currentImage == nil {
            try await Task.sleep(for: .milliseconds(20))
        }
        window.layoutIfNeeded()
        return (window, controller, dir)
    }

    /// The view that a click at the centre of `view` reaches.
    private func hitView(_ window: NSWindow, _ point: NSPoint) -> NSView? {
        // The window's frame view has no superview, so its hitTest takes window coordinates.
        window.contentView?.superview?.hitTest(point)
    }

    private func center(_ view: NSView) -> NSPoint {
        view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
    }

    private func mouse(_ window: NSWindow, _ type: NSEvent.EventType, _ point: NSPoint) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                           windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    @Test func barsAndMarkupInAViewerWindow() async throws {
        let (window, vc, dir) = try await makeViewer(previewVisible: true)
        defer { window.orderOut(nil); _ = dir }

        // The strip is visible right after opening (it used to need two clicks to appear).
        #expect(!vc.previewPanel.isHidden)
        #expect(vc.previewPanel.frame.height > 0)
        #expect(vc.thumbnailStrip.materializedCellCount == 2)
        vc.togglePreview(nil)
        #expect(vc.previewPanel.isHidden)
        vc.togglePreview(nil)
        #expect(!vc.previewPanel.isHidden)

        // Markup: a click on a tool reaches its button and selects it; dragging on the photo draws.
        vc.toggleMarkup(nil)
        window.layoutIfNeeded()
        #expect(!vc.markupPanel.isHidden)
        let rectangle = try #require(vc.markupToolButtons[.rectangle])
        let hitButton = hitView(window, center(rectangle))
        #expect(hitButton === rectangle, "a click on the tool must reach its button")
        // Send the button's own action rather than performClick: performClick pumps the event loop,
        // which stops the test runner's main run loop and ends the process early.
        let action = try #require(rectangle.action)
        #expect(NSApp.sendAction(action, to: rectangle.target, from: rectangle))
        #expect(vc.canvas.activeTool == .rectangle)

        let canvas = vc.canvas
        let start = canvas.convert(NSPoint(x: canvas.bounds.width * 0.3, y: canvas.bounds.height * 0.3), to: nil)
        let end = canvas.convert(NSPoint(x: canvas.bounds.width * 0.6, y: canvas.bounds.height * 0.6), to: nil)
        let target = try #require(hitView(window, start))
        #expect(target === canvas, "a click on the photo must reach the markup canvas")
        target.mouseDown(with: mouse(window, .leftMouseDown, start))
        target.mouseDragged(with: mouse(window, .leftMouseDragged, end))
        target.mouseUp(with: mouse(window, .leftMouseUp, end))
        #expect(canvas.strokes.count == 1)
        #expect(canvas.strokes.first?.tool == .rectangle)

        // Only the selected tool is highlighted.
        #expect(vc.markupToolButtons[.rectangle]?.isCurrent == true)
        #expect(vc.markupToolButtons.filter { $0.value.isCurrent }.count == 1)

        // One colour well drives shapes and text.
        vc.colorWell.color = .systemBlue
        vc.markupColorChanged(vc.colorWell)
        #expect(canvas.strokeColor == .systemBlue)
        #expect(canvas.textColor == .systemBlue)

        // Text: click with the text tool, type, press Return -> the text is added.
        vc.selectMarkupTool(.text)
        #expect(vc.markupToolButtons[.text]?.isCurrent == true)
        let textPoint = canvas.convert(NSPoint(x: canvas.bounds.width * 0.5, y: canvas.bounds.height * 0.2), to: nil)
        canvas.mouseDown(with: mouse(window, .leftMouseDown, textPoint))
        #expect(canvas.isEditingText)
        let field = try #require(canvas.subviews.compactMap { $0 as? MarkupTextField }.first)
        field.stringValue = "Hello"
        let returnKey = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                                      timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                                      characters: "\r", charactersIgnoringModifiers: "\r",
                                                      isARepeat: false, keyCode: 36))
        #expect(vc.handleKey(returnKey))
        #expect(!canvas.isEditingText)
        #expect(canvas.strokes.last?.tool == .text)
        #expect(canvas.strokes.last?.text == "Hello")
        #expect(canvas.strokes.last?.color == .systemBlue)

        // Keys typed into the font size field belong to the field: Backspace must not delete the
        // photo and the arrow keys must not flip to another one.
        let shown = try #require(vc.model.current)
        #expect(window.makeFirstResponder(vc.fontSizeCombo))
        #expect(window.firstResponder is NSText)
        for (chars, code) in [("\u{7f}", UInt16(51)), ("\u{f702}", UInt16(123)), (" ", UInt16(49))] {
            let key = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                    windowNumber: window.windowNumber, context: nil, characters: chars,
                                                    charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code))
            #expect(!vc.handleKey(key), "key \(code) must go to the text field")
        }
        #expect(FileManager.default.fileExists(atPath: shown.path))
        #expect(vc.model.current == shown)
        #expect(vc.fontSizeCombo.frame.width >= 70)

        // The largest values fit in their fields next to the arrow button (they used to be clipped).
        for (combo, widest) in [(vc.intervalCombo, "3600"), (vc.fontSizeCombo, "500")] {
            let saved = combo.stringValue
            combo.stringValue = widest
            let needed = try #require(combo.cell).cellSize.width
            #expect(needed <= combo.frame.width, "\(widest) needs \(needed) pt, field is \(combo.frame.width) pt")
            combo.stringValue = saved
        }
    }
}

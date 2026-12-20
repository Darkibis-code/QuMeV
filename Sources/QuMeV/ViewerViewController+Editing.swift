import AppKit
import AVKit
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

extension ViewerViewController {
    // MARK: - Markup

    /// Preset colours of the markup palette; the colour well after them picks any other colour.
    static let markupPalette: [NSColor] = [.systemRed, .systemYellow, .systemGreen, .systemBlue, .white, .black]

    func buildMarkupPanel() {
        var tools: [NSView] = []
        for tool in MarkupTool.allCases {
            let button = MarkupToolButton(title: "", target: self, action: #selector(markupToolSelected(_:)))
            button.tag = tool.rawValue
            button.image = NSImage(systemSymbolName: tool.symbolName, accessibilityDescription: tool.label)
            button.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
            button.imagePosition = .imageOnly
            button.translatesAutoresizingMaskIntoConstraints = false
            button.widthAnchor.constraint(equalToConstant: 30).isActive = true
            button.heightAnchor.constraint(equalToConstant: 26).isActive = true
            button.toolTip = L10n.t("action.\(tool.localizationKey)")
            button.setAccessibilityLabel(L10n.t("action.\(tool.localizationKey)"))
            markupToolButtons[tool] = button
            tools.append(button)
        }

        colorSwatches = Self.markupPalette.map { ColorSwatchButton(color: $0, target: self, action: #selector(markupSwatchSelected(_:))) }
        colorWell.target = self
        colorWell.action = #selector(markupColorChanged(_:))
        colorWell.colorWellStyle = .minimal
        colorWell.translatesAutoresizingMaskIntoConstraints = false
        colorWell.widthAnchor.constraint(equalToConstant: 30).isActive = true
        colorWell.heightAnchor.constraint(equalToConstant: 22).isActive = true
        let colors: [NSView] = colorSwatches + [colorWell]

        lineWidthSlider.target = self
        lineWidthSlider.action = #selector(markupWidthChanged(_:))
        lineWidthSlider.controlSize = .small
        lineWidthSlider.translatesAutoresizingMaskIntoConstraints = false
        lineWidthSlider.widthAnchor.constraint(equalToConstant: 80).isActive = true
        let thin = NSImageView(image: NSImage(systemSymbolName: "line.diagonal", accessibilityDescription: nil)!)
        thin.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 10, weight: .ultraLight)
        thin.contentTintColor = .secondaryLabelColor
        let thick = NSImageView(image: NSImage(systemSymbolName: "line.diagonal", accessibilityDescription: nil)!)
        thick.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 14, weight: .black)
        thick.contentTintColor = .secondaryLabelColor
        markupWidthControls.setViews([thin, lineWidthSlider, thick], in: .leading)
        markupWidthControls.spacing = 4

        fontPopup.translatesAutoresizingMaskIntoConstraints = false
        fontPopup.target = self
        fontPopup.action = #selector(markupFontChanged(_:))
        fontPopup.controlSize = .small
        fontPopup.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        fontPopup.widthAnchor.constraint(equalToConstant: 112).isActive = true
        let families = ["System"] + NSFontManager.shared.availableFontFamilies.sorted()
        fontPopup.addItems(withTitles: families)

        fontSizeCombo.translatesAutoresizingMaskIntoConstraints = false
        fontSizeCombo.controlSize = .small
        fontSizeCombo.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        fontSizeCombo.usesDataSource = false
        fontSizeCombo.completes = false
        fontSizeCombo.addItems(withObjectValues: ["12", "16", "24", "32", "48", "72"])
        fontSizeCombo.stringValue = "24"
        fontSizeCombo.delegate = self
        fontSizeCombo.target = self
        fontSizeCombo.action = #selector(markupFontSizeChanged(_:))
        fontSizeCombo.setContentCompressionResistancePriority(.required, for: .horizontal)
        // Room for three digits plus the combo box's arrow button.
        fontSizeCombo.widthAnchor.constraint(equalToConstant: 72).isActive = true
        markupTextControls.setViews([fontPopup, fontSizeCombo], in: .leading)
        markupTextControls.spacing = 6

        for button in [undoMarkupButton, redoMarkupButton] {
            button.styleAsBarButton(pointSize: 14)
            button.isEnabled = false
        }
        undoMarkupButton.target = self
        undoMarkupButton.action = #selector(undoMarkup(_:))
        redoMarkupButton.target = self
        redoMarkupButton.action = #selector(redoMarkup(_:))

        clearMarkupButton.target = self
        clearMarkupButton.action = #selector(markupClear(_:))
        clearMarkupButton.styleAsBarButton(pointSize: 14)
        doneMarkupButton.target = self
        doneMarkupButton.action = #selector(markupDone(_:))
        doneMarkupButton.styleAsBarButton(pointSize: 18)
        doneMarkupButton.contentTintColor = .controlAccentColor

        // Groups: tools | colours | line width or font | undo, redo | clear, done.
        let groups: [[NSView]] = [tools, colors, [markupWidthControls, markupTextControls], [undoMarkupButton, redoMarkupButton], [clearMarkupButton, doneMarkupButton]]
        for (index, group) in groups.enumerated() {
            if index > 0 { markupPanel.addArrangedSubview(PanelDivider()) }
            group.forEach { markupPanel.addArrangedSubview($0) }
        }
        // In a narrow window: undo/redo first (⌘Z / ⇧⌘Z), then the presets (the colour well stays).
        markupPanel.dropWhenNarrow([undoMarkupButton, redoMarkupButton], priority: 400)
        markupPanel.dropWhenNarrow(colorSwatches, priority: 300)

        colorWell.color = canvas.strokeColor
        canvas.textColor = canvas.strokeColor
        updateSwatchSelection()
        lineWidthSlider.doubleValue = Double(canvas.lineWidth)
        selectMarkupTool(.draw)
    }

    func selectMarkupTool(_ tool: MarkupTool) {
        canvas.commitInlineText()
        canvas.setActiveTool(tool)
        loupeButton.state = (tool == .loupe) ? .on : .off; updateToggleTints()
        updateMarkupToolHighlight()
    }

    func updateMarkupToolHighlight() {
        for (tool, button) in markupToolButtons {
            button.isCurrent = tool == canvas.activeTool
        }
        // Text has no line width and shapes have no font: show only what the tool uses.
        let showText = canvas.activeTool == .text
        markupTextControls.isHidden = !showText
        markupWidthControls.isHidden = showText
    }

    @objc func markupSwatchSelected(_ sender: ColorSwatchButton) {
        colorWell.color = sender.swatchColor
        markupColorChanged(colorWell)
    }

    /// Rings the preset that matches the current colour (none for a custom colour).
    func updateSwatchSelection() {
        let current = colorWell.color.usingColorSpace(.sRGB)
        for swatch in colorSwatches {
            let preset = swatch.swatchColor.usingColorSpace(.sRGB)
            swatch.isCurrent = current != nil && preset != nil && Self.colorsMatch(current!, preset!)
        }
    }

    static func colorsMatch(_ a: NSColor, _ b: NSColor) -> Bool {
        abs(a.redComponent - b.redComponent) < 0.01 && abs(a.greenComponent - b.greenComponent) < 0.01
            && abs(a.blueComponent - b.blueComponent) < 0.01 && abs(a.alphaComponent - b.alphaComponent) < 0.01
    }

    @objc func markupToolSelected(_ sender: NSButton) {
        guard let tool = MarkupTool(rawValue: sender.tag) else { return }
        selectMarkupTool(tool)
    }

    @objc func markupFontChanged(_ sender: NSPopUpButton) {
        let title = sender.titleOfSelectedItem ?? "System"
        if title == "System" {
            canvas.textFontName = NSFont.systemFont(ofSize: 12, weight: .semibold).fontName
        } else if let font = NSFont(name: title, size: 12) {
            canvas.textFontName = font.fontName
        }
    }

    @objc func markupFontSizeChanged(_ sender: NSComboBox) {
        applyFontSizeText()
    }

    func applyFontSizeText() {
        guard let size = Int(fontSizeCombo.stringValue), size >= 4, size <= 500 else {
            NSSound.beep()
            fontSizeCombo.stringValue = String(Int(canvas.textPointSize))
            return
        }
        canvas.textPointSize = CGFloat(size)
    }

    /// One colour for both shapes and text.
    @objc func markupColorChanged(_ sender: NSColorWell) {
        canvas.strokeColor = sender.color
        canvas.textColor = sender.color
        updateSwatchSelection()
    }

    @objc func markupWidthChanged(_ sender: NSSlider) {
        canvas.lineWidth = CGFloat(sender.doubleValue)
    }

    @objc func toggleLoupe(_ sender: Any?) {
        guard model.url != nil, !model.isVideo else { return }
        if canvas.activeTool == .loupe && !canvas.isHidden {
            exitLoupe()
        } else {
            canvas.isHidden = false
            canvas.setActiveTool(.loupe)
            clickGesture?.isEnabled = false
            loupeButton.state = .on; updateToggleTints()
        }
        view.window?.makeFirstResponder(view)
    }

    func exitLoupe() {
        loupeButton.state = .off; updateToggleTints()
        canvas.setActiveTool(.draw)
        selectMarkupTool(.draw)
        if !isMarkupVisible {
            canvas.isHidden = true
            clickGesture?.isEnabled = !model.isVideo
        }
    }

    @objc func toggleMarkup(_ sender: Any?) {
        guard model.url != nil, !model.isVideo else { return }
        isMarkupVisible.toggle()
        layoutBars()
        markupToggleButton.state = isMarkupVisible ? .on : .off
        markupToggleButton.refreshToggleTint()
        canvas.isHidden = !isMarkupVisible
        clickGesture?.isEnabled = !isMarkupVisible && !model.isVideo
        if !isMarkupVisible {
            canvas.setActiveTool(.draw)
            loupeButton.state = .off; updateToggleTints()
        }
        view.window?.layoutIfNeeded()
        if isMarkupVisible {
            view.window?.makeFirstResponder(view)
        }
    }

    @objc func markupClear(_ sender: Any?) {
        canvas.resetStrokes([])
        updateMarkupHistoryButtons()
        saveAnnotationsInMemory()
    }

    @objc func undoMarkup(_ sender: Any?) {
        if isMarkupVisible, canvas.canUndo {
            canvas.undo()
            saveAnnotationsInMemory()
            updateMarkupHistoryButtons()
            return
        }
        let hadDocumentUndo = model.canUndoDocument
        if model.undo() {
            _ = hadDocumentUndo
            refresh()
        }
    }

    @objc func redoMarkup(_ sender: Any?) {
        if isMarkupVisible, canvas.canRedo {
            canvas.redo()
            saveAnnotationsInMemory()
            updateMarkupHistoryButtons()
            return
        }
        if model.redo() {
            refresh()
        }
    }

    func updateMarkupHistoryButtons() {
        undoMarkupButton.isEnabled = canvas.canUndo
        redoMarkupButton.isEnabled = canvas.canRedo
    }

    @objc func markupDone(_ sender: Any?) {
        // Text still being typed is part of the markup: commit it before flattening.
        canvas.commitInlineText()
        let strokes = canvas.strokes
        guard let url = model.url, let image = currentImage else { return }
        guard !strokes.isEmpty else {
            toggleMarkup(nil)
            return
        }
        guard let flattened = image.flattened(with: strokes) else {
            NSSound.beep()
            return
        }
        guard overwriteFile(url, with: flattened) else {
            NSSound.beep()
            return
        }
        annotations[url] = nil
        canvas.resetStrokes([])
        updateMarkupHistoryButtons()
        thumbnailStrip.invalidate(url)
        toggleMarkup(nil)
        refresh()
    }

    /// Writes a new image over `url`, keeping a backup so the edit can be undone/redone.
    @discardableResult
    func overwriteFile(_ url: URL, with cgImage: CGImage, uti overrideUTI: String? = nil, quality: Double? = nil) -> Bool {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let uti = overrideUTI ?? (CGImageSourceGetType(source) as String?) else { return false }
        let folder = url.deletingLastPathComponent()
        let ext = url.pathExtension.isEmpty ? "tmp" : url.pathExtension
        let tempURL = folder.appendingPathComponent(".qumev-edit-\(UUID().uuidString).\(ext)")
        guard let dest = CGImageDestinationCreateWithURL(tempURL as CFURL, uti as CFString, 1, nil) else { return false }
        var options: [CFString: Any] = [:]
        if (uti as String) == "public.jpeg" {
            options[kCGImageDestinationLossyCompressionQuality] = quality ?? 0.95
        }
        CGImageDestinationAddImage(dest, cgImage, options as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            try? FileManager.default.removeItem(at: tempURL)
            return false
        }

        // Prepare undo record (backup of the old file + copy of the new one)
        let editRecord = model.registerOverwrite(url: url, fileAt: tempURL)

        do {
            _ = try FileManager.default.replaceItemAt(url, withItemAt: tempURL)
        } catch {
            try? FileManager.default.removeItem(at: tempURL)
            return false
        }
        if let editRecord { model.registerEdit(editRecord) }
        thumbnailStrip.invalidate(url)
        return true
    }

    func saveAnnotationsInMemory() {
        guard let url = model.url else { return }
        annotations[url] = canvas.strokes
    }

    // MARK: - Export

    @objc func exportAs(_ sender: NSMenuItem) {
        guard let url = model.url, let image = currentImage,
              let ext = sender.representedObject as? String else { return }
        let panel = NSSavePanel()
        let base = url.deletingPathExtension().lastPathComponent
        panel.nameFieldStringValue = "\(base).\(ext)"
        panel.allowedContentTypes = ext == "jpeg" ? [.jpeg] : (ext == "png" ? [.png] : [.heic])
        panel.canCreateDirectories = true

        var qualitySlider: NSSlider?
        if ext == "jpeg" {
            let accessory = NSStackView()
            accessory.orientation = .horizontal
            accessory.spacing = 8
            let label = NSTextField(labelWithString: L10n.t("export.quality"))
            let slider = NSSlider(value: exportQuality, minValue: 0.1, maxValue: 1.0, target: nil, action: nil)
            slider.frame = NSRect(x: 0, y: 0, width: 160, height: 22)
            slider.translatesAutoresizingMaskIntoConstraints = false
            slider.widthAnchor.constraint(equalToConstant: 160).isActive = true
            accessory.addArrangedSubview(label)
            accessory.addArrangedSubview(slider)
            accessory.edgeInsets = NSEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
            panel.accessoryView = accessory
            qualitySlider = slider
        }
        guard panel.runModal() == .OK, let destURL = panel.url else { return }
        if let qualitySlider { exportQuality = qualitySlider.doubleValue }

        let cg = image.flattened(with: (isMarkupVisible ? canvas.strokes : annotations[url] ?? []))
            ?? image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        guard let cgImage = cg else { return }
        let uti = ext == "jpeg" ? "public.jpeg" : (ext == "png" ? "public.png" : "public.heic")
        guard let dest = CGImageDestinationCreateWithURL(destURL as CFURL, uti as CFString, 1, nil) else {
            NSSound.beep()
            return
        }
        var options: [CFString: Any] = [:]
        if ext == "jpeg" {
            options[kCGImageDestinationLossyCompressionQuality] = exportQuality
        }
        CGImageDestinationAddImage(dest, cgImage, options as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            NSSound.beep()
            return
        }
    }

    // MARK: - Crop

    @objc func beginCrop(_ sender: Any?) {
        guard model.url != nil, !model.isVideo, !isCropping else { return }
        isCropping = true
        cropTargetURL = model.url
        cropOverlay.selection = NSRect(x: 0.05, y: 0.05, width: 0.9, height: 0.9)
        cropOverlay.isHidden = false
        canvas.isHidden = true
        clickGesture?.isEnabled = false
        cropOverlay.frame = imageView.bounds
        cropOverlay.needsDisplay = true
        updateCropHint()
    }

    func cropTouchBegan() {
        // no-op hook for future use
    }

    func updateCropHint() {
        // Crop hint is shown through the window title while cropping.
        guard isCropping else { return }
        var dims = ""
        if let image = currentImage, let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            let w = Int((cropOverlay.selection.width * CGFloat(cg.width)).rounded())
            let h = Int((cropOverlay.selection.height * CGFloat(cg.height)).rounded())
            dims = " (\(w) × \(h))"
        }
        view.window?.title = "\(model.url?.lastPathComponent ?? "") — \(L10n.t("hint.crop"))\(dims)"
    }

    func endCrop(apply: Bool) {
        guard isCropping else { return }
        isCropping = false
        let selection = cropOverlay.selection
        cropOverlay.isHidden = true
        clickGesture?.isEnabled = !model.isVideo
        view.window?.title = model.url?.lastPathComponent ?? L10n.t("app.name")
        guard apply, selection.width > 0.005, selection.height > 0.005 else { return }
        guard let url = model.url, let image = currentImage,
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        let pxW = CGFloat(cgImage.width)
        let pxH = CGFloat(cgImage.height)
        var rect = CGRect(
            x: (selection.minX * pxW).rounded(),
            y: (selection.minY * pxH).rounded(),
            width: (selection.width * pxW).rounded(),
            height: (selection.height * pxH).rounded()
        )
        rect = rect.intersection(CGRect(x: 0, y: 0, width: pxW, height: pxH))
        guard rect.width >= 1, rect.height >= 1, let cropped = cgImage.cropping(to: rect) else { return }
        guard overwriteFile(url, with: cropped) else {
            NSSound.beep()
            return
        }
        refresh()
    }
}

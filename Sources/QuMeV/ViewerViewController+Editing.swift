import AppKit
import AVKit
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

extension ViewerViewController {
    // MARK: - Markup

    func buildMarkupPanel() {
        var views: [NSView] = []
        for tool in MarkupTool.allCases {
            let button = NSButton(title: "", target: self, action: #selector(markupToolSelected(_:)))
            button.setButtonType(.toggle)
            button.bezelStyle = .texturedRounded
            button.tag = tool.rawValue
            button.image = NSImage(systemSymbolName: tool.symbolName, accessibilityDescription: tool.label)
            button.imagePosition = .imageOnly
            button.translatesAutoresizingMaskIntoConstraints = false
            button.widthAnchor.constraint(equalToConstant: 34).isActive = true
            button.heightAnchor.constraint(equalToConstant: 26).isActive = true
            button.toolTip = L10n.t("action.\(tool.localizationKey)")
            button.setAccessibilityLabel(L10n.t("action.\(tool.localizationKey)"))
            markupToolButtons[tool] = button
            views.append(button)
        }
        views.append(NSView())

        fontPopup.translatesAutoresizingMaskIntoConstraints = false
        fontPopup.target = self
        fontPopup.action = #selector(markupFontChanged(_:))
        fontPopup.widthAnchor.constraint(equalToConstant: 140).isActive = true
        let families = ["System"] + NSFontManager.shared.availableFontFamilies.sorted()
        fontPopup.addItems(withTitles: families)

        fontSizeCombo.translatesAutoresizingMaskIntoConstraints = false
        fontSizeCombo.usesDataSource = false
        fontSizeCombo.completes = false
        fontSizeCombo.addItems(withObjectValues: ["12", "16", "24", "32", "48", "72"])
        fontSizeCombo.stringValue = "24"
        fontSizeCombo.delegate = self
        fontSizeCombo.target = self
        fontSizeCombo.action = #selector(markupFontSizeChanged(_:))
        fontSizeCombo.setContentCompressionResistancePriority(.required, for: .horizontal)
        fontSizeCombo.widthAnchor.constraint(equalToConstant: 48).isActive = true

        views.append(fontPopup)
        views.append(fontSizeCombo)

        colorWell.target = self
        colorWell.action = #selector(markupColorChanged(_:))
        colorWell.translatesAutoresizingMaskIntoConstraints = false
        colorWell.widthAnchor.constraint(equalToConstant: 32).isActive = true
        colorWell.heightAnchor.constraint(equalToConstant: 22).isActive = true

        textColorWell.target = self
        textColorWell.action = #selector(markupTextColorChanged(_:))
        textColorWell.translatesAutoresizingMaskIntoConstraints = false
        textColorWell.widthAnchor.constraint(equalToConstant: 32).isActive = true
        textColorWell.heightAnchor.constraint(equalToConstant: 22).isActive = true

        lineWidthSlider.target = self
        lineWidthSlider.action = #selector(markupWidthChanged(_:))
        lineWidthSlider.translatesAutoresizingMaskIntoConstraints = false
        lineWidthSlider.widthAnchor.constraint(equalToConstant: 90).isActive = true

        for button in [undoMarkupButton, redoMarkupButton] {
            button.isBordered = false
            button.translatesAutoresizingMaskIntoConstraints = false
            button.isEnabled = false
        }
        undoMarkupButton.target = self
        undoMarkupButton.action = #selector(undoMarkup(_:))
        redoMarkupButton.target = self
        redoMarkupButton.action = #selector(redoMarkup(_:))

        clearMarkupButton.target = self
        clearMarkupButton.action = #selector(markupClear(_:))
        clearMarkupButton.bezelStyle = .rounded
        doneMarkupButton.target = self
        doneMarkupButton.action = #selector(markupDone(_:))
        doneMarkupButton.bezelStyle = .rounded

        views.append(colorWell)
        views.append(textColorWell)
        views.append(lineWidthSlider)
        views.append(undoMarkupButton)
        views.append(redoMarkupButton)
        views.append(clearMarkupButton)
        views.append(doneMarkupButton)

        for view in views {
            markupPanel.addArrangedSubview(view)
        }

        colorWell.color = canvas.strokeColor
        textColorWell.color = canvas.textColor
        lineWidthSlider.doubleValue = Double(canvas.lineWidth)
        selectMarkupTool(.draw)
    }

    func selectMarkupTool(_ tool: MarkupTool) {
        canvas.setActiveTool(tool)
        loupeButton.state = (tool == .loupe) ? .on : .off
        for (t, button) in markupToolButtons {
            let selected = t == tool
            button.state = selected ? .on : .off
            button.bezelColor = selected ? .controlAccentColor : nil
            button.contentTintColor = selected ? .white : .labelColor
        }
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

    @objc func markupColorChanged(_ sender: NSColorWell) {
        canvas.strokeColor = sender.color
    }

    @objc func markupTextColorChanged(_ sender: NSColorWell) {
        canvas.textColor = sender.color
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
            loupeButton.state = .on
        }
        view.window?.makeFirstResponder(view)
    }

    func exitLoupe() {
        loupeButton.state = .off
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
        canvas.isHidden = !isMarkupVisible
        clickGesture?.isEnabled = !isMarkupVisible && !model.isVideo
        if !isMarkupVisible {
            canvas.setActiveTool(.draw)
            loupeButton.state = .off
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

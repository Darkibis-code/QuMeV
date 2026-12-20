import AppKit
import AVKit
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

extension ViewerViewController {
    // MARK: - Inspector

    @objc func showInfo(_ sender: Any?) {
        guard let url = model.url else { return }
        if let existing = infoPopover, existing.isShown {
            existing.performClose(nil)
            infoPopover = nil
            return
        }
        let anchor: NSView = (sender as? NSView) ?? infoButton
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = makeInfoViewController(for: url)
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .maxY)
        infoPopover = popover
    }

    func makeInfoViewController(for url: URL) -> NSViewController {
        let rows = fileInfoRows(for: url)
        let grid = NSStackView()
        grid.orientation = .vertical
        grid.alignment = .leading
        grid.spacing = 6
        grid.edgeInsets = NSEdgeInsets(top: 12, left: 14, bottom: 12, right: 14)

        for (key, value) in rows {
            let keyLabel = NSTextField(labelWithString: key)
            keyLabel.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
            keyLabel.textColor = .secondaryLabelColor
            let valueLabel = NSTextField(labelWithString: value)
            valueLabel.font = NSFont.systemFont(ofSize: 12)
            valueLabel.lineBreakMode = .byTruncatingMiddle
            valueLabel.maximumNumberOfLines = 3
            valueLabel.preferredMaxLayoutWidth = 320
            let row = NSStackView(views: [keyLabel, valueLabel])
            row.orientation = .vertical
            row.alignment = .leading
            row.spacing = 1
            grid.addArrangedSubview(row)
        }

        let controller = NSViewController()
        controller.view = grid
        return controller
    }

    func fileInfoRows(for url: URL) -> [(String, String)] {
        var rows: [(String, String)] = []
        rows.append((L10n.t("info.name"), url.lastPathComponent))

        let ext = url.pathExtension
        let kind: String
        if let type = UTType(filenameExtension: ext) {
            kind = type.localizedDescription ?? ext.uppercased()
        } else {
            kind = ext.uppercased()
        }
        rows.append((L10n.t("info.kind"), kind))

        if let source = CGImageSourceCreateWithURL(url as CFURL, nil) {
            if let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
                if let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int {
                    rows.append((L10n.t("info.dimensions"), "\(w) × \(h)"))
                }
                if let colorModel = props[kCGImagePropertyColorModel] as? String {
                    rows.append((L10n.t("info.colorModel"), colorModel))
                }
                if let depth = props[kCGImagePropertyDepth] as? Int {
                    rows.append((L10n.t("info.depth"), "\(depth) bits"))
                }
            }
        } else if model.isVideo, let asset = try? AVURLAsset(url: url) {
            if let track = asset.tracks(withMediaType: .video).first {
                let size = track.naturalSize.applying(track.preferredTransform)
                rows.append((L10n.t("info.dimensions"), "\(Int(abs(size.width))) × \(Int(abs(size.height)))"))
                rows.append((L10n.t("info.fps"), String(format: "%.2f", track.nominalFrameRate)))
            }
            let duration = asset.duration.seconds
            if duration.isFinite {
                rows.append((L10n.t("info.duration"), String(format: "%.1f s", duration)))
            }
        }

        if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path) {
            if let size = attrs[.size] as? NSNumber {
                rows.append((L10n.t("info.fileSize"), ByteCountFormatter.string(fromByteCount: size.int64Value, countStyle: .file)))
            }
            if let created = attrs[.creationDate] as? Date {
                rows.append((L10n.t("info.created"), Self.dateFormatter.string(from: created)))
            }
            if let modified = attrs[.modificationDate] as? Date {
                rows.append((L10n.t("info.modified"), Self.dateFormatter.string(from: modified)))
            }
        }
        rows.append((L10n.t("info.path"), url.deletingLastPathComponent().path))
        return rows
    }

    static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }()

    func handleDroppedURLs(_ urls: [URL]) {
        if let appDelegate = NSApp.delegate as? AppDelegate {
            appDelegate.routeDroppedURLs(urls, from: self)
        } else if let url = urls.first {
            model.open(url: url)
        }
    }

    // MARK: - File actions

    @objc func revealInFinder(_ sender: Any?) {
        guard let url = model.url else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    @objc func openWithApplication(_ sender: Any?) {
        guard let url = model.url else { return }
        let alert = NSAlert()
        alert.messageText = L10n.t("alert.openWithTitle")
        alert.informativeText = L10n.t("alert.openWithMessage")
        alert.addButton(withTitle: L10n.t("alert.ok"))
        alert.addButton(withTitle: L10n.t("alert.cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.message = L10n.t("alert.openWithMessage")
        guard panel.runModal() == .OK, let appURL = panel.url else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.open([url], withApplicationAt: appURL, configuration: config, completionHandler: nil)
    }

    // MARK: - Context menu

    @objc func copyPath(_ sender: Any?) {
        guard let url = model.url else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.path, forType: .string)
    }

    @objc func copyName(_ sender: Any?) {
        guard let url = model.url else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.lastPathComponent, forType: .string)
    }

    @objc func copyCurrentImage(_ sender: Any?) {
        guard let image = currentImage else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([image])
    }

    @objc func toggleFullScreen(_ sender: Any?) {
        view.window?.toggleFullScreen(nil)
    }

    func handleFullScreenMouseMove() {
        guard fullScreenBarsHidden, let window = view.window, window.styleMask.contains(.fullScreen) else { return }
        guard eventInsideWindow(window) else { return }
        setFullScreenBars(hidden: false)
        let token = UUID()
        barsHideToken = token
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            guard let self, self.barsHideToken == token, let w = self.view.window, w.styleMask.contains(.fullScreen) else { return }
            self.setFullScreenBars(hidden: true)
        }
    }

    func eventInsideWindow(_ window: NSWindow) -> Bool {
        let p = NSEvent.mouseLocation
        let frame = window.frame
        return frame.contains(p)
    }

    func setFullScreenBars(hidden: Bool) {
        fullScreenBarsHidden = hidden
        layoutBars()
    }

    func layoutBars() {
        let previewShown = isPreviewVisible && !fullScreenBarsHidden
        let markupShown = isMarkupVisible && !fullScreenBarsHidden
        previewPanel.isHidden = !previewShown
        previewHeightConstraint.constant = previewShown ? thumbHeight + 8 : 0
        markupPanel.isHidden = !markupShown
        markupHeightConstraint.constant = markupShown ? 32 : 0
        barView.isHidden = fullScreenBarsHidden
        barHeightConstraint.constant = fullScreenBarsHidden ? 0 : 28
        view.needsLayout = true
        view.layoutSubtreeIfNeeded()
        applyZoomLayout()
    }

    // MARK: - Sort

    @objc func setSortOrder(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let order = ViewerModel.SortOrder(rawValue: raw) else { return }
        model.setSortOrder(order)
    }

    @objc func openPanel(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.image, .movie]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.open(url: url)
    }

    @objc func previous(_ sender: Any?) {
        model.advance(-1)
    }

    @objc func next(_ sender: Any?) {
        model.advance(1)
    }

    @objc func toggleSlideshow(_ sender: Any?) {
        model.toggleSlideshow()
        view.window?.makeFirstResponder(view)
        refresh()
    }

    @objc func rotateLeft(_ sender: Any?) {
        model.rotate(-90)
        refresh()
    }

    @objc func rotateRight(_ sender: Any?) {
        model.rotate(90)
        refresh()
    }

    @objc func deleteCurrent(_ sender: Any?) {
        guard model.url != nil else { return }
        let alert = NSAlert()
        alert.messageText = L10n.t("alert.deleteTitle")
        alert.informativeText = String(format: L10n.t("alert.deleteText"), model.url?.lastPathComponent ?? "")
        alert.addButton(withTitle: L10n.t("alert.deleteButton"))
        alert.addButton(withTitle: L10n.t("alert.cancel"))
        alert.beginSheetModal(for: view.window!) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            self?.model.deleteCurrent()
            self?.refresh()
        }
    }

    @objc func intervalEdited(_ sender: NSComboBox) {
        applyIntervalText()
    }

    func syncIntervalField() {
        let seconds = model.slideshowInterval
        intervalCombo.stringValue = String(Int(seconds))
    }

    @objc func setIntervalFromMenu(_ sender: NSMenuItem) {
        model.slideshowInterval = TimeInterval(sender.tag)
    }

    @objc func setCustomInterval(_ sender: Any?) {
        let alert = NSAlert()
        alert.messageText = L10n.t("alert.intervalTitle")
        alert.informativeText = L10n.t("alert.intervalMessage")
        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 120, height: 24))
        input.stringValue = String(format: "%.0f", model.slideshowInterval)
        alert.accessoryView = input
        alert.addButton(withTitle: L10n.t("alert.ok"))
        alert.addButton(withTitle: L10n.t("alert.cancel"))
        alert.window.initialFirstResponder = input
        guard let window = view.window else { return }
        alert.beginSheetModal(for: window) { response in
            guard response == .alertFirstButtonReturn else { return }
            guard let seconds = Int(input.stringValue.filter { $0.isNumber }),
                  seconds >= 1, seconds <= 3600 else {
                NSSound.beep()
                return
            }
            self.model.slideshowInterval = TimeInterval(seconds)
        }
    }
}

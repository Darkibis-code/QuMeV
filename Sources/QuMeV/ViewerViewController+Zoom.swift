import AppKit
import AVKit
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

extension ViewerViewController {
    // MARK: - Zoom

    override func viewDidLayout() {
        super.viewDidLayout()
        applyZoomLayout()
    }

    func contentAreaDidResize() {
        applyZoomLayout()
    }

    func applyZoomLayout() {
        guard let image = currentImage else { return }
        let containerSize = scrollView.contentView.bounds.size
        guard containerSize.width > 0, containerSize.height > 0 else { return }

        let imageSize = image.size
        guard imageSize.width > 0, imageSize.height > 0 else { return }

        let baseSize: NSSize
        switch fitMode {
        case .fit:
            let scale = min(containerSize.width / imageSize.width, containerSize.height / imageSize.height)
            baseSize = NSSize(width: imageSize.width * scale, height: imageSize.height * scale)
        case .actual:
            baseSize = imageSize
        }

        let size = NSSize(width: baseSize.width * zoomScale, height: baseSize.height * zoomScale)
        let docSize = NSSize(
            width: max(containerSize.width, size.width),
            height: max(containerSize.height, size.height)
        )
        documentView.frame = NSRect(origin: .zero, size: docSize)
        imageView.frame = NSRect(
            x: (docSize.width - size.width) / 2,
            y: (docSize.height - size.height) / 2,
            width: size.width,
            height: size.height
        )
        imageView.imageScaling = .scaleProportionallyUpOrDown
        let percent = Int((size.width / max(imageSize.width, 1) * 100).rounded())
        let text = "\(percent)%"
        if zoomLabel.stringValue != text { zoomLabel.stringValue = text }
    }

    func zoomBy(_ factor: CGFloat) {
        let clipView = scrollView.contentView
        let containerSize = clipView.bounds.size
        zoomAt(factor: factor, anchorInContainer: NSPoint(x: containerSize.width / 2, y: containerSize.height / 2))
    }

    /// Zooms keeping the given point (in scroll container coordinates) fixed on screen.
    func zoomAt(factor: CGFloat, anchorInContainer: NSPoint?) {
        guard currentImage != nil else { return }
        let clipView = scrollView.contentView
        let containerSize = clipView.bounds.size
        guard containerSize.width > 0, containerSize.height > 0 else { return }
        let anchor = anchorInContainer ?? NSPoint(x: containerSize.width / 2, y: containerSize.height / 2)

        let oldImageFrame = imageView.frame
        let oldOrigin = clipView.bounds.origin
        let anchorInContainer = anchor
        let anchorInDoc = NSPoint(x: oldOrigin.x + anchorInContainer.x, y: oldOrigin.y + anchorInContainer.y)
        let relX = (anchorInDoc.x - oldImageFrame.minX) / max(oldImageFrame.width, 1)
        let relY = (anchorInDoc.y - oldImageFrame.minY) / max(oldImageFrame.height, 1)

        zoomScale *= factor
        applyZoomLayout()

        let newImageFrame = imageView.frame
        let newAnchorInDoc = NSPoint(
            x: newImageFrame.minX + relX * newImageFrame.width,
            y: newImageFrame.minY + relY * newImageFrame.height
        )
        let newScrollOrigin = NSPoint(
            x: max(0, min(newAnchorInDoc.x - anchorInContainer.x, documentView.frame.width - containerSize.width)),
            y: max(0, min(newAnchorInDoc.y - anchorInContainer.y, documentView.frame.height - containerSize.height))
        )
        clipView.scroll(to: newScrollOrigin)
        scrollView.reflectScrolledClipView(clipView)
    }

    var zoomStep: CGFloat {
        let step = UserDefaults.standard.double(forKey: "ZoomStepPercent")
        let percent = step > 0 ? step : 15
        return 1 + CGFloat(percent) / 100
    }

    @objc func zoomIn(_ sender: Any?) {
        zoomBy(zoomStep)
    }

    @objc func zoomOut(_ sender: Any?) {
        zoomBy(1 / zoomStep)
    }

    @objc func actualSize(_ sender: Any?) {
        guard currentImage != nil else { return }
        if fitMode == .actual {
            fitMode = savedFitMode
            zoomScale = savedZoomScale
            applyZoomLayout()
            let clipView = scrollView.contentView
            clipView.scroll(to: savedScrollOrigin)
            scrollView.reflectScrolledClipView(clipView)
            return
        }
        savedFitMode = fitMode
        savedZoomScale = zoomScale
        savedScrollOrigin = scrollView.contentView.bounds.origin
        fitMode = .actual
        zoomScale = 1
        applyZoomLayout()
        let clipView = scrollView.contentView
        let containerSize = clipView.bounds.size
        let imageSize = imageView.frame.size
        let origin = NSPoint(
            x: max(0, (imageSize.width - containerSize.width) / 2),
            y: max(0, (imageSize.height - containerSize.height) / 2)
        )
        clipView.scroll(to: origin)
        scrollView.reflectScrolledClipView(clipView)
    }

    // MARK: - Preview strip

    @objc func togglePreview(_ sender: Any?) {
        isPreviewVisible.toggle()
        layoutBars()
        if isPreviewVisible {
            thumbnailStrip.setItems(model.items)
            thumbnailStrip.setCurrent(model.current)
            thumbnailStrip.revealCurrent()
        }
    }
}

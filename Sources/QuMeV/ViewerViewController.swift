import AppKit
import AVKit
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

// MARK: - View controller

final class ViewerViewController: NSViewController {
    static let minimumWindowSize = NSSize(width: 640, height: 480)

    let model = ViewerModel()

    let mediaContainer = BackdropView()
    let scrollView = NSScrollView()
    let documentView = NSView()
    let imageView = ZoomableImageView()
    let playerView = AVPlayerView()
    let zoomInButton = NSButton(image: NSImage(systemSymbolName: "plus.magnifyingglass", accessibilityDescription: "Zoom In")!, target: nil, action: nil)
    let actualSizeButton = NSButton(image: NSImage(systemSymbolName: "1.magnifyingglass", accessibilityDescription: "Actual Size")!, target: nil, action: nil)
    let zoomOutButton = NSButton(image: NSImage(systemSymbolName: "minus.magnifyingglass", accessibilityDescription: "Zoom Out")!, target: nil, action: nil)
    let zoomLabel = NSTextField(labelWithString: "")
    let videoTimeLabel = NSTextField(labelWithString: "")
    let slideshowProgress = NSProgressIndicator()
    enum FitMode { case fit, actual }
    var fitMode: FitMode = .fit
    var savedFitMode: FitMode = .fit
    var savedZoomScale: CGFloat = 1
    var savedScrollOrigin: NSPoint = .zero
    let emptyState = NSButton(title: "Open Media…", target: nil, action: nil)
    let prevButton = NSButton(image: NSImage(systemSymbolName: "chevron.left", accessibilityDescription: "Previous")!, target: nil, action: nil)
    let nextButton = NSButton(image: NSImage(systemSymbolName: "chevron.right", accessibilityDescription: "Next")!, target: nil, action: nil)
    let positionLabel = NSTextField(labelWithString: "")
    let nameLabel = NSTextField(labelWithString: "")
    let slideshowButton = NSButton(image: NSImage(systemSymbolName: "play.fill", accessibilityDescription: "Slideshow")!, target: nil, action: nil)
    let rotateLeftButton = NSButton(image: NSImage(systemSymbolName: "rotate.left", accessibilityDescription: "Rotate Left")!, target: nil, action: nil)
    let rotateRightButton = NSButton(image: NSImage(systemSymbolName: "rotate.right", accessibilityDescription: "Rotate Right")!, target: nil, action: nil)
    let previewToggleButton = NSButton(image: NSImage(systemSymbolName: "photo.on.rectangle.angled", accessibilityDescription: "Toggle Preview")!, target: nil, action: nil)
    let deleteButton = NSButton(image: NSImage(systemSymbolName: "trash", accessibilityDescription: "Delete")!, target: nil, action: nil)
    let markupToggleButton = NSButton(image: NSImage(systemSymbolName: "pencil.tip.crop.circle", accessibilityDescription: "Markup")!, target: nil, action: nil)
    let infoButton = NSButton(image: NSImage(systemSymbolName: "info.circle", accessibilityDescription: "Inspector")!, target: nil, action: nil)
    let loupeButton = NSButton(image: NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "Loupe")!, target: nil, action: nil)
    let intervalCombo = NSComboBox()

    let canvas = MarkupCanvasView()
    let cropOverlay = CropOverlayView()
    var isCropping = false
    var cropTargetURL: URL?
    let cropHint = NSTextField(labelWithString: "")
    /// Markup palette (tools, colours, text options), floating at the top in `markupGlass`.
    let markupPanel = NSStackView()
    let markupGlass = GlassPanel(cornerRadius: 16)
    /// Font controls in the markup palette, shown only for the text tool.
    let markupTextControls = NSStackView()
    var colorSwatches: [ColorSwatchButton] = []
    /// Line width controls; the text tool shows the font controls in their place.
    let markupWidthControls = NSStackView()
    var isMarkupVisible = false
    var annotations: [URL: [MarkupStroke]] = [:]
    var markupToolButtons: [MarkupTool: MarkupToolButton] = [:]
    let colorWell = NSColorWell()
    let lineWidthSlider = NSSlider(value: 3, minValue: 1, maxValue: 20, target: nil, action: nil)
    let undoMarkupButton = NSButton(image: NSImage(systemSymbolName: "arrow.uturn.backward", accessibilityDescription: "Undo")!, target: nil, action: nil)
    let redoMarkupButton = NSButton(image: NSImage(systemSymbolName: "arrow.uturn.forward", accessibilityDescription: "Redo")!, target: nil, action: nil)
    let fontPopup = NSPopUpButton()
    let fontSizeCombo = NSComboBox()
    let clearMarkupButton = NSButton(image: NSImage(systemSymbolName: "eraser", accessibilityDescription: "Clear")!, target: nil, action: nil)
    let doneMarkupButton = NSButton(image: NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: "Done")!, target: nil, action: nil)
    var languageObserver: NSObjectProtocol?
    var clickGesture: NSClickGestureRecognizer?
    var infoPopover: NSPopover?
    weak var playerSingleClick: NSClickGestureRecognizer?
    weak var imageDoubleClickGesture: NSClickGestureRecognizer?
    var exportQuality: Double = 0.92
    var timeObserverToken: Any?
    var progressTask: Task<Void, Never>?
    var progressValue: Double = 0
    var magnifyStartZoom: CGFloat = 1
    var isPinching = false
    var rotateAccumulated: CGFloat = 0
    weak var playerDoubleClick: NSClickGestureRecognizer?

    /// Main controls, in a glass capsule floating at the bottom of the window.
    let barView = NSStackView()
    let controlPanel = GlassPanel(cornerRadius: 18)
    /// Thumbnail strip, in a glass panel floating above the controls.
    let previewPanel = GlassPanel(cornerRadius: 14)
    lazy var thumbnailStrip = ThumbnailStripView(thumbHeight: thumbHeight)
    var previewWidthConstraint: NSLayoutConstraint!
    /// Top and bottom edges of the photo/video area: it ends where the panels begin, so they
    /// never cover the picture. [scroll view, player view].
    var mediaTopConstraints: [NSLayoutConstraint] = []
    var mediaBottomConstraints: [NSLayoutConstraint] = []
    static let controlPanelHeight: CGFloat = 40
    static let markupPanelHeight: CGFloat = 38
    /// Space between the window edge, the panels and the photo.
    static let panelMargin: CGFloat = 10
    let thumbHeight: CGFloat = 56

    var urlObservation: NSKeyValueObservation?
    var intervalObservation: NSKeyValueObservation?
    var keyMonitor: Any?
    var swipeMonitor: Any?
    var isPreviewVisible = UserDefaults.standard.object(forKey: "PreviewVisibleDefault") == nil ? true : UserDefaults.standard.bool(forKey: "PreviewVisibleDefault")
    var currentImage: NSImage?
    var displayedURL: URL?
    let imageLoader = ImageLoader()
    var lastRefreshURL: URL?
    var zoomScale: CGFloat = 1
    var fullScreenObservers: [NSObjectProtocol] = []
    /// The floating controls are faded out after the mouse rests (they return when it moves).
    var chromeHidden = false
    var mouseMoveMonitor: Any?
    var barsHideToken: UUID?

    override func loadView() {
        let root = KeyCatcher(frame: NSRect(x: 0, y: 0, width: 1100, height: 750))
        root.viewerController = self

        mediaContainer.translatesAutoresizingMaskIntoConstraints = false

        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.animates = true
        imageView.translatesAutoresizingMaskIntoConstraints = true
        imageView.autoresizingMask = []

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = Chrome.backdrop
        scrollView.borderType = .noBorder
        // Zoom maths uses the clip view's bounds; no automatic title bar insets.
        scrollView.automaticallyAdjustsContentInsets = false
        documentView.translatesAutoresizingMaskIntoConstraints = true
        documentView.autoresizingMask = []
        documentView.addSubview(imageView)
        scrollView.documentView = documentView
        scrollView.allowsMagnification = false
        scrollView.autoresizesSubviews = false

        cropOverlay.translatesAutoresizingMaskIntoConstraints = true
        cropOverlay.autoresizingMask = [.width, .height]
        cropOverlay.isHidden = true
        cropOverlay.controller = self
        imageView.addSubview(cropOverlay)
        cropOverlay.onSelectionChanged = { [weak self] _ in
            self?.updateCropHint()
            self?.cropOverlay.invalidateCursor()
        }

        canvas.translatesAutoresizingMaskIntoConstraints = true
        canvas.autoresizingMask = [.width, .height]
        canvas.isHidden = true
        imageView.addSubview(canvas)
        canvas.onLoupeZoom = { [weak self] factor, pointInCanvas in
            guard let self, !self.isPinching else { return }
            let clipView = self.scrollView.contentView
            // canvas is flipped (top-left origin) and matches imageView bounds;
            // convert through documentView coordinates, then make anchor relative to visible rect
            let docPoint = self.imageView.convert(pointInCanvas, to: self.documentView)
            let anchor = NSPoint(
                x: docPoint.x - clipView.bounds.origin.x,
                y: docPoint.y - clipView.bounds.origin.y
            )
            self.zoomAt(factor: factor, anchorInContainer: anchor)
        }
        canvas.onLoupePan = { [weak self] delta in
            guard let self else { return }
            let clipView = self.scrollView.contentView
            let origin = clipView.bounds.origin
            // canvas drag right/down -> content follows cursor
            var newOrigin = NSPoint(x: origin.x - delta.width, y: origin.y + delta.height)
            let maxX = max(0, self.documentView.frame.width - clipView.bounds.width)
            let maxY = max(0, self.documentView.frame.height - clipView.bounds.height)
            newOrigin.x = min(max(0, newOrigin.x), maxX)
            newOrigin.y = min(max(0, newOrigin.y), maxY)
            clipView.scroll(to: newOrigin)
            self.scrollView.reflectScrolledClipView(clipView)
        }

        zoomInButton.target = self
        zoomInButton.action = #selector(zoomIn(_:))
        actualSizeButton.target = self
        actualSizeButton.action = #selector(actualSize(_:))
        zoomOutButton.target = self
        zoomOutButton.action = #selector(zoomOut(_:))
        zoomInButton.isEnabled = false
        actualSizeButton.isEnabled = false
        zoomOutButton.isEnabled = false

        playerView.controlsStyle = .default
        playerView.player = model.player
        playerView.translatesAutoresizingMaskIntoConstraints = false
        let playerClick = NSClickGestureRecognizer(target: self, action: #selector(playerClicked(_:)))
        playerClick.numberOfClicksRequired = 1
        playerClick.delegate = self
        playerView.addGestureRecognizer(playerClick)
        let playerDoubleClick = NSClickGestureRecognizer(target: self, action: #selector(playerDoubleClicked(_:)))
        playerDoubleClick.numberOfClicksRequired = 2
        playerDoubleClick.delegate = self
        playerView.addGestureRecognizer(playerDoubleClick)
        self.playerSingleClick = playerClick
        self.playerDoubleClick = playerDoubleClick

        emptyState.bezelStyle = .push
        emptyState.controlSize = .large
        emptyState.image = NSImage(systemSymbolName: "photo.on.rectangle", accessibilityDescription: nil)
        emptyState.imagePosition = .imageLeading
        emptyState.target = self
        emptyState.action = #selector(openPanel(_:))
        emptyState.translatesAutoresizingMaskIntoConstraints = false

        for button in [prevButton, nextButton, slideshowButton, rotateLeftButton, rotateRightButton, previewToggleButton,
                       deleteButton, zoomInButton, actualSizeButton, zoomOutButton, markupToggleButton, infoButton, loupeButton] {
            button.styleAsBarButton()
        }
        prevButton.target = self
        prevButton.action = #selector(previous(_:))
        nextButton.target = self
        nextButton.action = #selector(next(_:))
        slideshowButton.target = self
        slideshowButton.action = #selector(toggleSlideshow(_:))
        rotateLeftButton.target = self
        rotateLeftButton.action = #selector(rotateLeft(_:))
        rotateRightButton.target = self
        rotateRightButton.action = #selector(rotateRight(_:))
        previewToggleButton.target = self
        previewToggleButton.action = #selector(togglePreview(_:))
        deleteButton.target = self
        deleteButton.action = #selector(deleteCurrent(_:))
        prevButton.isEnabled = false
        nextButton.isEnabled = false
        rotateLeftButton.isEnabled = false
        rotateRightButton.isEnabled = false
        previewToggleButton.isEnabled = false
        deleteButton.isEnabled = false
        previewToggleButton.setButtonType(.toggle)

        positionLabel.translatesAutoresizingMaskIntoConstraints = false
        positionLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        positionLabel.alignment = .center
        positionLabel.setContentHuggingPriority(.required, for: .horizontal)
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        nameLabel.lineBreakMode = .byTruncatingMiddle

        intervalCombo.translatesAutoresizingMaskIntoConstraints = false
        intervalCombo.controlSize = .small
        intervalCombo.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        intervalCombo.usesDataSource = false
        intervalCombo.completes = false
        intervalCombo.intercellSpacing = NSSize(width: 0, height: 6)
        intervalCombo.addItems(withObjectValues: ["3", "5", "10"])
        intervalCombo.stringValue = String(Int(model.slideshowInterval))
        intervalCombo.delegate = self
        intervalCombo.target = self
        intervalCombo.action = #selector(intervalEdited(_:))
        intervalCombo.setContentCompressionResistancePriority(.required, for: .horizontal)
        intervalCombo.setContentHuggingPriority(.required, for: .horizontal)

        videoTimeLabel.translatesAutoresizingMaskIntoConstraints = false
        videoTimeLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        videoTimeLabel.textColor = .secondaryLabelColor
        slideshowProgress.translatesAutoresizingMaskIntoConstraints = false
        slideshowProgress.isIndeterminate = false
        slideshowProgress.minValue = 0
        slideshowProgress.maxValue = 1
        slideshowProgress.controlSize = .small
        slideshowProgress.style = .bar
        slideshowProgress.isHidden = true
        slideshowProgress.widthAnchor.constraint(equalToConstant: 80).isActive = true
        zoomLabel.translatesAutoresizingMaskIntoConstraints = false
        zoomLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        zoomLabel.textColor = .secondaryLabelColor
        zoomLabel.alignment = .right
        zoomLabel.alignment = .center
        zoomLabel.setContentHuggingPriority(.required, for: .horizontal)
        // Groups: navigation | rotation | zoom | slideshow / video | strip, markup, info, delete.
        let groups: [[NSView]] = [
            [prevButton, positionLabel, nextButton],
            [rotateLeftButton, rotateRightButton],
            [zoomOutButton, zoomLabel, zoomInButton, actualSizeButton, loupeButton],
            [slideshowButton, intervalCombo, slideshowProgress, videoTimeLabel],
            [previewToggleButton, markupToggleButton, infoButton, deleteButton],
        ]
        for (index, group) in groups.enumerated() {
            if index > 0 { barView.addArrangedSubview(PanelDivider()) }
            group.forEach { barView.addArrangedSubview($0) }
        }
        // In a narrow window the stack drops these first (they have menu items and shortcuts).
        barView.dropWhenNarrow([loupeButton, actualSizeButton], priority: 400)
        barView.dropWhenNarrow([rotateLeftButton, rotateRightButton], priority: 300)
        barView.orientation = .horizontal
        barView.alignment = .centerY
        barView.spacing = 6
        barView.translatesAutoresizingMaskIntoConstraints = false
        barView.setHuggingPriority(.required, for: .horizontal)
        markupToggleButton.target = self
        markupToggleButton.action = #selector(toggleMarkup(_:))
        infoButton.target = self
        infoButton.action = #selector(showInfo(_:))
        loupeButton.target = self
        loupeButton.action = #selector(toggleLoupe(_:))
        markupToggleButton.isEnabled = false
        infoButton.isEnabled = false
        loupeButton.isEnabled = false
        markupToggleButton.setButtonType(.toggle)
        loupeButton.setButtonType(.toggle)

        buildMarkupPanel()

        thumbnailStrip.translatesAutoresizingMaskIntoConstraints = false
        thumbnailStrip.onSelect = { [weak self] url in
            self?.model.select(url: url)
        }

        // The photo fills the whole window (also under the transparent title bar); the controls
        // float over it in glass panels.
        root.addSubview(mediaContainer)
        root.addSubview(previewPanel)
        root.addSubview(markupGlass)
        root.addSubview(controlPanel)
        mediaContainer.addSubview(scrollView)
        mediaContainer.addSubview(playerView)
        mediaContainer.addSubview(emptyState)
        previewPanel.contentView.addSubview(thumbnailStrip)
        controlPanel.contentView.addSubview(barView)
        markupGlass.contentView.addSubview(markupPanel)

        previewPanel.isHidden = true
        markupGlass.isHidden = true

        markupPanel.translatesAutoresizingMaskIntoConstraints = false
        markupPanel.orientation = .horizontal
        markupPanel.alignment = .centerY
        markupPanel.spacing = 6

        mediaTopConstraints = [scrollView, playerView].map { $0.topAnchor.constraint(equalTo: root.safeAreaLayoutGuide.topAnchor) }
        mediaBottomConstraints = [scrollView, playerView].map { $0.bottomAnchor.constraint(equalTo: mediaContainer.bottomAnchor) }
        // Thumbnail cells are 1.5 × thumbHeight wide with 6 pt gaps and 8 pt insets on each side.
        previewWidthConstraint = previewPanel.widthAnchor.constraint(equalToConstant: 200)
        // Below windowSizeStayPut (500): a long folder must not stretch the window, only fill it.
        previewWidthConstraint.priority = NSLayoutConstraint.Priority(490)

        NSLayoutConstraint.activate([
            mediaContainer.topAnchor.constraint(equalTo: root.topAnchor),
            mediaContainer.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            mediaContainer.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            mediaContainer.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            controlPanel.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            controlPanel.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -Self.panelMargin),
            controlPanel.leadingAnchor.constraint(greaterThanOrEqualTo: root.leadingAnchor, constant: 12),
            controlPanel.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -12),
            controlPanel.contentView.heightAnchor.constraint(equalToConstant: Self.controlPanelHeight),
            barView.centerYAnchor.constraint(equalTo: controlPanel.contentView.centerYAnchor),
            barView.leadingAnchor.constraint(equalTo: controlPanel.contentView.leadingAnchor, constant: 14),
            barView.trailingAnchor.constraint(equalTo: controlPanel.contentView.trailingAnchor, constant: -14),

            previewPanel.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            previewPanel.bottomAnchor.constraint(equalTo: controlPanel.topAnchor, constant: -Self.panelMargin),
            previewPanel.leadingAnchor.constraint(greaterThanOrEqualTo: root.leadingAnchor, constant: 12),
            previewPanel.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -12),
            previewPanel.heightAnchor.constraint(equalToConstant: thumbHeight + 8),
            previewWidthConstraint,
            thumbnailStrip.topAnchor.constraint(equalTo: previewPanel.contentView.topAnchor),
            thumbnailStrip.bottomAnchor.constraint(equalTo: previewPanel.contentView.bottomAnchor),
            thumbnailStrip.leadingAnchor.constraint(equalTo: previewPanel.contentView.leadingAnchor),
            thumbnailStrip.trailingAnchor.constraint(equalTo: previewPanel.contentView.trailingAnchor),

            markupGlass.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            markupGlass.topAnchor.constraint(equalTo: root.safeAreaLayoutGuide.topAnchor, constant: Self.panelMargin),
            markupGlass.leadingAnchor.constraint(greaterThanOrEqualTo: root.leadingAnchor, constant: 12),
            markupGlass.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -12),
            markupGlass.contentView.heightAnchor.constraint(equalToConstant: Self.markupPanelHeight),
            markupPanel.centerYAnchor.constraint(equalTo: markupGlass.contentView.centerYAnchor),
            markupPanel.leadingAnchor.constraint(equalTo: markupGlass.contentView.leadingAnchor, constant: 10),
            markupPanel.trailingAnchor.constraint(equalTo: markupGlass.contentView.trailingAnchor, constant: -10),

            // Up to 4 digits (1–3600 s) plus the combo box's arrow button.
            intervalCombo.widthAnchor.constraint(equalToConstant: 80),

            // Below the transparent title bar, so the file name stays readable over the backdrop.
            mediaTopConstraints[0],
            mediaBottomConstraints[0],
            scrollView.leadingAnchor.constraint(equalTo: mediaContainer.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: mediaContainer.trailingAnchor),

            mediaTopConstraints[1],
            mediaBottomConstraints[1],
            playerView.leadingAnchor.constraint(equalTo: mediaContainer.leadingAnchor),
            playerView.trailingAnchor.constraint(equalTo: mediaContainer.trailingAnchor),

            emptyState.centerXAnchor.constraint(equalTo: mediaContainer.centerXAnchor),
            emptyState.centerYAnchor.constraint(equalTo: mediaContainer.centerYAnchor),
        ])

        view = root

        mediaContainer.layer?.masksToBounds = true

        let contextMenu = NSMenu()
        contextMenu.delegate = self
        mediaContainer.menu = contextMenu

        model.thumbnailCleared = { [weak self] url in
            self?.imageLoader.invalidate(url)
            self?.thumbnailStrip.invalidate(url)
        }
        model.slideshowStateChanged = { [weak self] in
            self?.refresh()
            self?.restartSlideshowProgress()
        }
        model.onItemsReordered = { [weak self] in
            self?.refresh()
        }
        model.rotationPersisted = { [weak self] url in
            self?.imageLoader.invalidate(url)
            self?.thumbnailStrip.invalidate(url)
            self?.refresh()
        }

        let magnify = NSMagnificationGestureRecognizer(target: self, action: #selector(mediaMagnified(_:)))
        mediaContainer.addGestureRecognizer(magnify)
        let rotate = NSRotationGestureRecognizer(target: self, action: #selector(mediaRotated(_:)))
        mediaContainer.addGestureRecognizer(rotate)

        let clickGesture = NSClickGestureRecognizer(target: self, action: #selector(mediaClicked(_:)))
        clickGesture.numberOfClicksRequired = 1
        clickGesture.delegate = self
        mediaContainer.addGestureRecognizer(clickGesture)
        self.clickGesture = clickGesture
        let imageDoubleClick = NSClickGestureRecognizer(target: self, action: #selector(mediaDoubleClicked(_:)))
        imageDoubleClick.numberOfClicksRequired = 2
        imageDoubleClick.delegate = self
        mediaContainer.addGestureRecognizer(imageDoubleClick)
        self.imageDoubleClickGesture = imageDoubleClick

        timeObserverToken = model.player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) { [weak self] time in
            Task { @MainActor in self?.updateVideoTime(time) }
        }

        urlObservation = model.observe(\.url, options: [.initial]) { [weak self] _, _ in
            Task { @MainActor in self?.refresh() }
        }
        intervalObservation = model.observe(\.slideshowInterval, options: [.initial]) { [weak self] _, change in
            guard change.newValue != nil else { return }
            Task { @MainActor in self?.syncIntervalField() }
        }

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.handleKey(event) else { return event }
            return nil
        }
        swipeMonitor = NSEvent.addLocalMonitorForEvents(matching: .swipe) { [weak self] event in
            guard let self, self.handleSwipe(event) else { return event }
            return nil
        }

        canvas.onChange = { [weak self] in
            self?.updateMarkupHistoryButtons()
            self?.saveAnnotationsInMemory()
        }

        mouseMoveMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .scrollWheel]) { [weak self] event in
            self?.handleMouseActivity()
            return event
        }
        languageObserver = NotificationCenter.default.addObserver(forName: L10n.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.applyLocalization() }
        }
        applyLocalization()
    }

    func applyLocalization() {
        emptyState.title = L10n.t("action.openMedia")
        prevButton.toolTip = L10n.t("action.previous")
        nextButton.toolTip = L10n.t("action.next")
        rotateLeftButton.toolTip = L10n.t("action.rotateLeft")
        rotateRightButton.toolTip = L10n.t("action.rotateRight")
        zoomInButton.toolTip = L10n.t("action.zoomIn")
        zoomOutButton.toolTip = L10n.t("action.zoomOut")
        actualSizeButton.toolTip = L10n.t("action.actualSize")
        previewToggleButton.toolTip = L10n.t("action.togglePreview")
        deleteButton.toolTip = L10n.t("action.delete")
        markupToggleButton.toolTip = L10n.t("action.markup")
        infoButton.toolTip = L10n.t("action.info")
        loupeButton.toolTip = L10n.t("action.loupe")
        slideshowButton.toolTip = L10n.t("action.slideshow")
        intervalCombo.toolTip = L10n.t("action.interval")
        for (tool, button) in markupToolButtons {
            button.toolTip = L10n.t("action.\(tool.localizationKey)")
            button.setAccessibilityLabel(L10n.t("action.\(tool.localizationKey)"))
        }
        colorWell.toolTip = L10n.t("action.color")
        fontPopup.toolTip = L10n.t("action.font")
        fontSizeCombo.toolTip = L10n.t("action.fontSize")
        lineWidthSlider.toolTip = L10n.t("action.lineWidth")
        undoMarkupButton.toolTip = L10n.t("action.undo")
        redoMarkupButton.toolTip = L10n.t("action.redo")
        clearMarkupButton.setAccessibilityLabel(L10n.t("action.clear"))
        clearMarkupButton.toolTip = L10n.t("action.clear")
        doneMarkupButton.setAccessibilityLabel(L10n.t("action.done"))
        doneMarkupButton.toolTip = L10n.t("action.done")
        view.window?.title = model.url?.lastPathComponent ?? L10n.t("app.name")
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        view.window?.makeFirstResponder(view)
        handleMouseActivity()
        if fullScreenObservers.isEmpty, let window = view.window {
            let enter = NotificationCenter.default.addObserver(forName: NSWindow.didEnterFullScreenNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.handleMouseActivity() }
            }
            let exit = NotificationCenter.default.addObserver(forName: NSWindow.didExitFullScreenNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.barsHideToken = nil
                    self.chromeHidden = false
                    self.layoutBars()
                }
            }
            fullScreenObservers = [enter, exit]
        }
    }

    deinit {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
        if let swipeMonitor {
            NSEvent.removeMonitor(swipeMonitor)
        }
        if let timeObserverToken {
            model.player.removeTimeObserver(timeObserverToken)
        }
        progressTask?.cancel()
        if let mouseMoveMonitor {
            NSEvent.removeMonitor(mouseMoveMonitor)
        }
        if let languageObserver {
            NotificationCenter.default.removeObserver(languageObserver)
        }
        for observer in fullScreenObservers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    func handleSwipe(_ event: NSEvent) -> Bool {
        guard let window = view.window, event.window === window else { return false }
        guard model.url != nil, !isCropping, !isMarkupVisible else { return false }
        if model.isVideo {
            let locationInPlayer = playerView.convert(event.locationInWindow, from: nil)
            if playerView.bounds.contains(locationInPlayer) {
                return false
            }
        }
        if event.deltaX < 0 {
            model.advance(1)
        } else if event.deltaX > 0 {
            model.advance(-1)
        }
        return true
    }

    func handleKey(_ event: NSEvent) -> Bool {
        if event.modifierFlags.contains(.command) {
            if event.keyCode == 12 && !event.modifierFlags.contains(.shift) && !event.modifierFlags.contains(.option) && !event.modifierFlags.contains(.control) {
                NSApp.terminate(nil)
                return true
            }
            if event.keyCode == 13 && !event.modifierFlags.contains(.shift) && !event.modifierFlags.contains(.option) && !event.modifierFlags.contains(.control) {
                view.window?.performClose(nil)
                return true
            }
            return false
        }
        guard let window = view.window, event.window === window || event.window == nil else { return false }
        if canvas.isEditingText {
            if event.keyCode == 53 {
                canvas.cancelInlineText()
                return true
            }
            if event.keyCode == 36 || event.keyCode == 76 { // return / keypad enter: add the text
                canvas.commitInlineText()
                return true
            }
            return false
        }
        // Typing in a text field (font size, slideshow interval, …): every key belongs to the
        // field. Without this, Backspace in the font size field deleted the photo, and the arrow
        // keys and Space flipped photos / started the slideshow.
        if window.firstResponder is NSText {
            return false
        }
        if isVideoFullScreen() {
            switch event.keyCode {
            case 123:
                seekVideo(by: -5)
                return true
            case 124:
                seekVideo(by: 5)
                return true
            case 49:
                toggleVideoPlayback()
                return true
            default:
                break
            }
        }
        if isCropping {
            switch event.keyCode {
            case 36, 76: // return / keypad enter
                endCrop(apply: true)
                return true
            case 53: // escape
                endCrop(apply: false)
                return true
            case 123, 124:
                return true
            default:
                return false
            }
        }
        switch event.keyCode {
        case 123:
            model.advance(-1)
            return true
        case 124:
            model.advance(1)
            return true
        case 49:
            toggleSlideshow(nil)
            return true
        case 51, 117:
            deleteCurrent(nil)
            return true
        case 53: // escape
            if canvas.isEditingText {
                canvas.cancelInlineText()
                return true
            }
            if isMarkupVisible {
                toggleMarkup(nil)
                return true
            }
            return false
        default:
            break
        }
        if intervalCombo.currentEditor() != nil || fontSizeCombo.currentEditor() != nil || canvas.isEditingText {
            return false
        }
        switch event.charactersIgnoringModifiers?.lowercased() ?? "" {
        case "+", "=":
            if model.url != nil && !model.isVideo { zoomIn(nil); return true }
        case "-", "_":
            if model.url != nil && !model.isVideo { zoomOut(nil); return true }
        case "0":
            if model.url != nil && !model.isVideo { actualSize(nil); return true }
        case "r":
            if model.url != nil && !model.isVideo && !event.modifierFlags.contains(.shift) { rotateRight(nil); return true }
        case "l":
            if model.url != nil && !model.isVideo { rotateLeft(nil); return true }
        case "i":
            if model.url != nil { showInfo(nil); return true }
        default:
            break
        }
        return false
    }
}

extension ViewerViewController: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard model.url != nil else { return }
        menu.addItem(withTitle: L10n.t("menu.revealInFinder"), action: #selector(revealInFinder(_:)), keyEquivalent: "")
        menu.addItem(withTitle: L10n.t("menu.openWith"), action: #selector(openWithApplication(_:)), keyEquivalent: "")
        menu.addItem(.separator())
        if currentImage != nil {
            menu.addItem(withTitle: L10n.t("menu.copyImage"), action: #selector(copyCurrentImage(_:)), keyEquivalent: "")
        }
        menu.addItem(withTitle: L10n.t("menu.copyPath"), action: #selector(copyPath(_:)), keyEquivalent: "")
        menu.addItem(withTitle: L10n.t("menu.copyName"), action: #selector(copyName(_:)), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: L10n.t("menu.delete"), action: #selector(deleteCurrent(_:)), keyEquivalent: "")
    }
}

extension ViewerViewController: NSGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: NSGestureRecognizer, shouldAttemptToRecognizeWith event: NSEvent) -> Bool {
        if gestureRecognizer.view === playerView { return model.isVideo }
        return canvas.isHidden && !model.isVideo
    }

    func gestureRecognizer(_ gestureRecognizer: NSGestureRecognizer, shouldRequireFailureOf otherGestureRecognizer: NSGestureRecognizer) -> Bool {
        if gestureRecognizer === playerSingleClick && otherGestureRecognizer === playerDoubleClick {
            return true
        }
        if gestureRecognizer === clickGesture && otherGestureRecognizer === imageDoubleClickGesture {
            return true
        }
        return false
    }
}

extension ViewerViewController: NSComboBoxDelegate {
    func controlTextDidChange(_ obj: Notification) {
        if let combo = obj.object as? NSComboBox, combo === fontSizeCombo {
            let filtered = fontSizeCombo.stringValue.filter { $0.isNumber }
            if filtered != fontSizeCombo.stringValue {
                fontSizeCombo.stringValue = filtered
            }
            return
        }
        guard obj.object as? NSComboBox === intervalCombo else { return }
        let filtered = intervalCombo.stringValue.filter { $0.isNumber }
        if filtered != intervalCombo.stringValue {
            let cursor = intervalCombo.currentEditor()?.selectedRange.lowerBound ?? filtered.count
            intervalCombo.stringValue = filtered
            if let editor = intervalCombo.currentEditor() {
                editor.selectedRange = NSRange(location: min(cursor, filtered.count), length: 0)
            }
        }
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        if let combo = obj.object as? NSComboBox, combo === fontSizeCombo {
            applyFontSizeText()
            view.window?.makeFirstResponder(view)
            return
        }
        guard obj.object as? NSComboBox === intervalCombo else { return }
        applyIntervalText()
        view.window?.makeFirstResponder(view)
    }

    func comboBoxSelectionDidChange(_ notification: Notification) {
        if let combo = notification.object as? NSComboBox, combo === fontSizeCombo,
           combo.indexOfSelectedItem >= 0 {
            applyFontSizeText()
            view.window?.makeFirstResponder(view)
            return
        }
        guard let combo = notification.object as? NSComboBox, combo === intervalCombo,
              combo.indexOfSelectedItem >= 0 else { return }
        applyIntervalText()
        view.window?.makeFirstResponder(view)
    }

    func applyIntervalText() {
        let text = intervalCombo.stringValue
        guard let seconds = Int(text), seconds >= 1, seconds <= 3600 else {
            NSSound.beep()
            syncIntervalField()
            return
        }
        model.slideshowInterval = TimeInterval(seconds)
    }

    func rotatedImage(_ image: NSImage, degrees: Int) -> NSImage {
        let normalized = ((degrees % 360) + 360) % 360
        guard normalized != 0 else { return image }

        // Work in pixel space of the largest bitmap representation to avoid quality loss.
        var pixelWidth = 0
        var pixelHeight = 0
        var cgImage: CGImage?
        if let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            pixelWidth = cg.width
            pixelHeight = cg.height
            cgImage = cg
        } else {
            let size = image.size
            let scale = image.representations.map { CGFloat(max($0.pixelsWide, 1)) / max($0.size.width, 1) }.max() ?? 1
            pixelWidth = Int((size.width * scale).rounded())
            pixelHeight = Int((size.height * scale).rounded())
        }
        guard pixelWidth > 0, pixelHeight > 0 else { return image }

        let swapped = normalized == 90 || normalized == 270
        let outWidth = swapped ? pixelHeight : pixelWidth
        let outHeight = swapped ? pixelWidth : pixelHeight

        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: outWidth,
            pixelsHigh: outHeight,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return image }

        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high

        let transform = NSAffineTransform()
        transform.translateX(by: CGFloat(outWidth) / 2, yBy: CGFloat(outHeight) / 2)
        transform.rotate(byDegrees: CGFloat(-normalized))
        transform.translateX(by: -CGFloat(pixelWidth) / 2, yBy: -CGFloat(pixelHeight) / 2)
        transform.concat()

        if let cgImage {
            let source = NSImage(cgImage: cgImage, size: NSSize(width: pixelWidth, height: pixelHeight))
            source.draw(in: NSRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight), from: .zero, operation: .copy, fraction: 1.0, respectFlipped: false, hints: nil)
        } else {
            image.draw(in: NSRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight), from: .zero, operation: .copy, fraction: 1.0, respectFlipped: false, hints: nil)
        }

        let result = NSImage(size: NSSize(width: outWidth, height: outHeight))
        result.addRepresentation(rep)
        return result
    }

    func isVideoFullScreen() -> Bool {
        guard model.isVideo, let window = view.window else { return false }
        return window.styleMask.contains(.fullScreen)
    }

    func seekVideo(by seconds: Double) {
        guard model.isVideo else { return }
        let player = model.player
        guard let item = player.currentItem else { return }
        let duration = item.duration.seconds
        let current = player.currentTime().seconds
        guard current.isFinite else { return }
        var target = current + seconds
        if duration.isFinite {
            target = min(max(0, target), max(0, duration - 0.05))
        } else {
            target = max(0, target)
        }
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func toggleVideoPlayback() {
        guard model.isVideo else { return }
        let player = model.player
        if player.timeControlStatus == .paused || player.rate == 0 {
            player.play()
        } else {
            player.pause()
        }
    }

    func isPlayerControlHit(_ gesture: NSClickGestureRecognizer) -> Bool {
        let point = gesture.location(in: playerView)
        guard let hit = playerView.hitTest(point) else { return false }
        var view: NSView? = hit
        while let v = view {
            if v is NSControl { return true }
            let name = String(describing: type(of: v))
            if name.contains("Controls") || name.contains("Scrubber") || name.contains("TimeCode") { return true }
            if v === playerView { break }
            view = v.superview
        }
        return false
    }

    @objc func playerClicked(_ gesture: NSClickGestureRecognizer) {
        guard model.isVideo else { return }
        if isPlayerControlHit(gesture) { return }
        let player = model.player
        if player.rate == 0 || player.timeControlStatus == .paused {
            if let item = player.currentItem, item.duration.seconds.isFinite,
               player.currentTime().seconds >= item.duration.seconds - 0.1 {
                player.seek(to: .zero)
            }
            player.play()
        } else {
            player.pause()
        }
    }

    @objc func playerDoubleClicked(_ gesture: NSClickGestureRecognizer) {
        guard model.isVideo else { return }
        if isPlayerControlHit(gesture) { return }
        view.window?.toggleFullScreen(nil)
    }

    @objc func mediaDoubleClicked(_ gesture: NSClickGestureRecognizer) {
        guard model.url != nil, !model.isVideo else { return }
        view.window?.toggleFullScreen(nil)
    }

    @objc func mediaMagnified(_ gesture: NSMagnificationGestureRecognizer) {
        guard currentImage != nil, !model.isVideo else { return }
        switch gesture.state {
        case .began:
            isPinching = true
            magnifyStartZoom = zoomScale
        case .changed:
            let target = magnifyStartZoom * max(0.1, 1 + gesture.magnification)
            guard target > 0 else { break }
            let point = gesture.location(in: mediaContainer)
            let clipView = scrollView.contentView
            let anchor = NSPoint(x: point.x, y: clipView.bounds.height - point.y)
            let delta = target / max(zoomScale, 0.0001)
            zoomAt(factor: delta, anchorInContainer: anchor)
        case .ended, .cancelled, .failed:
            isPinching = false
        default:
            break
        }
    }

    @objc func mediaRotated(_ gesture: NSRotationGestureRecognizer) {
        guard model.url != nil, !model.isVideo, !isCropping else { return }
        switch gesture.state {
        case .changed:
            rotateAccumulated += gesture.rotation
        case .ended:
            let steps = Int((rotateAccumulated / (.pi / 2)).rounded())
            rotateAccumulated = 0
            if steps != 0 {
                model.rotate(steps * 90)
                refresh()
            }
        case .cancelled, .failed:
            rotateAccumulated = 0
        default:
            break
        }
    }

    @objc func mediaClicked(_ gesture: NSClickGestureRecognizer) {
        guard model.url != nil, !model.isVideo else { return }
        let location = gesture.location(in: mediaContainer)
        if location.x < mediaContainer.bounds.midX {
            model.advance(-1)
        } else {
            model.advance(1)
        }
    }

    func updateVideoTime(_ time: CMTime) {
        guard model.isVideo, let item = model.player.currentItem else {
            if !videoTimeLabel.stringValue.isEmpty { videoTimeLabel.stringValue = "" }
            return
        }
        let total = item.duration.seconds
        let current = time.seconds
        guard current.isFinite, total.isFinite, total > 0 else { return }
        if let track = item.asset.tracks(withMediaType: .video).first, track.naturalSize != .zero {
            let text = String(format: "%@ / %@", Self.formatTime(current), Self.formatTime(total))
            if videoTimeLabel.stringValue != text { videoTimeLabel.stringValue = text }
        } else {
            let text = String(format: "%@ / %@", Self.formatTime(current), Self.formatTime(total))
            if videoTimeLabel.stringValue != text { videoTimeLabel.stringValue = text }
        }
        // update slideshow progress during video playback as well
        if model.isSlideshow { progressValue = min(1, max(0, current / total)) }
    }

    static func formatTime(_ seconds: Double) -> String {
        let s = Int(seconds.rounded(.down))
        let m = s / 60
        let sec = s % 60
        if m >= 60 {
            return String(format: "%d:%02d:%02d", m / 60, m % 60, sec)
        }
        return String(format: "%d:%02d", m, sec)
    }

    func updateSlideshowProgressUI() {
        slideshowProgress.isHidden = !model.isSlideshow
        slideshowProgress.doubleValue = progressValue
    }

    func restartSlideshowProgress() {
        progressTask?.cancel()
        progressTask = nil
        progressValue = 0
        updateSlideshowProgressUI()
        guard model.isSlideshow else { return }
        let interval = model.slideshowInterval
        progressTask = Task { [weak self] in
            let step = 0.1
            var elapsed = 0.0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(step))
                guard let self, !Task.isCancelled else { return }
                if self.model.isVideo { elapsed = 0 }
                elapsed += step
                self.progressValue = min(1, elapsed / max(interval, 0.1))
                self.updateSlideshowProgressUI()
                if elapsed >= interval { elapsed = 0 }
            }
        }
    }

    func refresh() {
        let url = model.url
        if isCropping && (url == nil || model.isVideo || url != cropTargetURL) {
            endCrop(apply: false)
        }
        emptyState.isHidden = url != nil
        scrollView.isHidden = url == nil || model.isVideo
        playerView.isHidden = url == nil || !model.isVideo
        prevButton.isEnabled = url != nil
        nextButton.isEnabled = url != nil
        slideshowButton.isEnabled = url != nil
        previewToggleButton.isEnabled = url != nil
        deleteButton.isEnabled = url != nil
        rotateLeftButton.isEnabled = url != nil && !model.isVideo
        rotateRightButton.isEnabled = url != nil && !model.isVideo
        let canZoom = url != nil && !model.isVideo
        zoomInButton.isEnabled = canZoom
        zoomOutButton.isEnabled = canZoom
        actualSizeButton.isEnabled = canZoom
        markupToggleButton.isEnabled = canZoom
        infoButton.isEnabled = url != nil
        loupeButton.isEnabled = canZoom
        if !canZoom && !canvas.isHidden && canvas.activeTool == .loupe && !isMarkupVisible {
            exitLoupe()
        }
        if !canZoom && isMarkupVisible {
            isMarkupVisible = false
            markupToggleButton.state = .off
            canvas.isHidden = true
        }
        // Panels depend on the item kind (video) and count (strip); keep them in step.
        layoutBars()
        clickGesture?.isEnabled = canZoom && canvas.isHidden

        if let url, !model.isVideo {
            if let image = imageLoader.cachedImage(for: url) {
                display(image, for: url)
            } else {
                // Decode in the background. Until it arrives, the previous picture stays on screen,
                // but currentImage is cleared so edits/export can never apply it to the new file.
                currentImage = nil
                zoomLabel.stringValue = ""
                imageLoader.load(url) { [weak self] image in
                    guard let self, let image, self.model.url == url, !self.model.isVideo else { return }
                    self.display(image, for: url)
                }
            }
            prefetchNeighbours()
        } else {
            currentImage = nil
            imageView.image = nil
            zoomLabel.stringValue = ""
        }
        canvas.resetStrokes(url.flatMap { annotations[$0] } ?? [])
        updateMarkupHistoryButtons()
        if let url {
            AppDelegate.noteRecent(url)
            UserDefaults.standard.set(url.path, forKey: "LastViewedFile")
        }
        positionLabel.stringValue = model.positionLabel
        nameLabel.stringValue = url?.lastPathComponent ?? ""
        view.window?.title = url?.lastPathComponent ?? L10n.t("app.name")
        slideshowButton.image = NSImage(systemSymbolName: model.isSlideshow ? "pause.fill" : "play.fill", accessibilityDescription: "Slideshow")
        if !model.isVideo { videoTimeLabel.stringValue = "" }
        if lastRefreshURL != url {
            lastRefreshURL = url
            restartSlideshowProgress()
        } else {
            updateSlideshowProgressUI()
        }
        if thumbnailStrip.setItems(model.items) {
            // The bars' visibility is applied here on the first load of a folder (the panels start
            // hidden), as the previous strip implementation did.
            layoutBars()
        }
        thumbnailStrip.setCurrent(model.current)
    }

    func display(_ image: NSImage, for url: URL) {
        let rotated = rotatedImage(image, degrees: model.rotationAngle)
        let previousURL = displayedURL
        currentImage = rotated
        imageView.image = rotated
        fitMode = .fit
        zoomScale = 1
        scrollView.contentView.scroll(to: .zero)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        applyZoomLayout()
        if previousURL != nil, previousURL != url, model.slideshowTransition {
            // crossfade for photo to photo navigation
            imageView.wantsLayer = true
            imageView.alphaValue = 0.25
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = model.isSlideshow ? 0.4 : 0.14
                imageView.animator().alphaValue = 1.0
            }
        } else {
            imageView.alphaValue = 1.0
        }
        displayedURL = url
    }

    /// Decodes the previous and next photos ahead of time so arrow-key navigation is instant.
    func prefetchNeighbours() {
        let items = model.items
        guard items.count > 1 else { return }
        let index = model.index
        // Plain loop: the equivalent map/filter chain is too slow to type-check for Xcode 16.
        var neighbours: [URL] = []
        for offset in [1, -1] {
            let i = (index + offset + items.count) % items.count
            guard i != index else { continue }
            let url = items[i]
            if !ViewerModel.videoExtensions.contains(url.pathExtension.lowercased()) { neighbours.append(url) }
        }
        imageLoader.prefetch(neighbours)
    }
}

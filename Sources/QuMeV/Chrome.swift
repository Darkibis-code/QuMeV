import AppKit

// Visual building blocks of the viewer window: glass panels floating over the photo, the
// adaptive backdrop behind it, toolbar buttons and colour swatches.

enum Chrome {
    /// Backdrop around the photo: light grey in light mode, near-black in dark mode.
    static let backdrop = NSColor(name: "QuMeVBackdrop") { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(white: 0.09, alpha: 1)
            : NSColor(white: 0.93, alpha: 1)
    }

    /// Delay before the floating controls hide when the mouse stops moving.
    static let autoHideDelay: TimeInterval = 2.5
    static let fadeDuration: TimeInterval = 0.25
}

/// A rounded panel with a frosted background: Liquid Glass on macOS 26, a blurred material
/// on earlier systems. Put the panel's controls into `contentView`.
final class GlassPanel: NSView {
    /// Forces the pre-macOS 26 material (window snapshots cannot render Liquid Glass).
    static var useLegacyMaterial = false

    let contentView = NSView()

    init(cornerRadius: CGFloat) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        contentView.translatesAutoresizingMaskIntoConstraints = false

        let background: NSView
        // NSGlassEffectView is in the macOS 26 SDK (Swift 6.2+); older Xcode builds use the material.
        #if compiler(>=6.2)
        if #available(macOS 26.0, *), !Self.useLegacyMaterial {
            let glass = NSGlassEffectView()
            glass.cornerRadius = cornerRadius
            glass.contentView = contentView
            background = glass
        } else {
            background = Self.makeMaterial(cornerRadius: cornerRadius, content: contentView)
        }
        #else
        background = Self.makeMaterial(cornerRadius: cornerRadius, content: contentView)
        #endif
        background.translatesAutoresizingMaskIntoConstraints = false
        addSubview(background)
        NSLayoutConstraint.activate([
            background.topAnchor.constraint(equalTo: topAnchor),
            background.bottomAnchor.constraint(equalTo: bottomAnchor),
            background.leadingAnchor.constraint(equalTo: leadingAnchor),
            background.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        // A soft shadow lifts the panel off the photo.
        wantsLayer = true
        let lift = NSShadow()
        lift.shadowColor = NSColor.black.withAlphaComponent(0.2)
        lift.shadowBlurRadius = 12
        lift.shadowOffset = NSSize(width: 0, height: -2)
        shadow = lift
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Blurred material with rounded corners, for systems (or SDKs) without Liquid Glass.
    private static func makeMaterial(cornerRadius: CGFloat, content: NSView) -> NSView {
        let blur = NSVisualEffectView()
        blur.material = .popover
        blur.blendingMode = .withinWindow
        blur.state = .active
        blur.wantsLayer = true
        blur.layer?.cornerRadius = cornerRadius
        blur.layer?.masksToBounds = true
        blur.addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: blur.topAnchor),
            content.bottomAnchor.constraint(equalTo: blur.bottomAnchor),
            content.leadingAnchor.constraint(equalTo: blur.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: blur.trailingAnchor),
        ])
        return blur
    }

    /// Fades the panel in or out. A hidden panel does not take clicks.
    func setShown(_ shown: Bool, animated: Bool) {
        if shown {
            if !isHidden && alphaValue == 1 { return }
            isHidden = false
            guard animated else { alphaValue = 1; return }
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = Chrome.fadeDuration
                animator().alphaValue = 1
            }
        } else {
            if isHidden { return }
            guard animated else { alphaValue = 0; isHidden = true; return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = Chrome.fadeDuration
                animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                // Only hide if nothing asked to show it again during the fade.
                if let self, self.alphaValue == 0 { self.isHidden = true }
            })
        }
    }

    var isShown: Bool { !isHidden && alphaValue > 0 }
}

/// The photo's backdrop; its colour follows light/dark mode.
final class BackdropView: NSView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = Chrome.backdrop.cgColor
    }
}

extension NSButton {
    /// Borderless SF Symbol button for the floating panels. Toggle buttons show their "on" state
    /// in the accent colour.
    func styleAsBarButton(pointSize: CGFloat = 15) {
        isBordered = false
        imagePosition = .imageOnly
        symbolConfiguration = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .regular)
        contentTintColor = .labelColor
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: 30).isActive = true
        heightAnchor.constraint(equalToConstant: 28).isActive = true
    }

    /// Updates the tint of a toggle bar button from its state.
    func refreshToggleTint() {
        contentTintColor = state == .on ? .controlAccentColor : .labelColor
    }
}

extension NSStackView {
    /// Lets the stack detach these views (lowest priority first) when it is constrained narrower
    /// than its content, instead of clipping. The divider in front of a group goes with it.
    func dropWhenNarrow(_ views: [NSView], priority: Float) {
        // Below windowSizeStayPut (500): a full panel must drop views, not widen the window.
        setClippingResistancePriority(NSLayoutConstraint.Priority(450), for: .horizontal)
        let level = NSStackView.VisibilityPriority(rawValue: priority)
        for view in views {
            setVisibilityPriority(level, for: view)
        }
        if let first = views.first, let index = arrangedSubviews.firstIndex(of: first), index > 0,
           let divider = arrangedSubviews[index - 1] as? PanelDivider {
            setVisibilityPriority(level, for: divider)
        }
    }
}

/// Thin vertical divider between groups of controls in a panel.
final class PanelDivider: NSBox {
    init() {
        super.init(frame: .zero)
        boxType = .separator
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: 18).isActive = true
        widthAnchor.constraint(equalToConstant: 1).isActive = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

/// Round colour chip of the markup palette; the selected chip gets a ring.
final class ColorSwatchButton: NSButton {
    let swatchColor: NSColor
    var isCurrent = false { didSet { needsDisplay = true } }

    init(color: NSColor, target: AnyObject?, action: Selector?) {
        swatchColor = color
        super.init(frame: .zero)
        self.target = target
        self.action = action
        title = ""
        isBordered = false
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: 22).isActive = true
        heightAnchor.constraint(equalToConstant: 22).isActive = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ dirtyRect: NSRect) {
        let chip = bounds.insetBy(dx: 4, dy: 4)
        swatchColor.setFill()
        NSBezierPath(ovalIn: chip).fill()
        NSColor.black.withAlphaComponent(0.15).setStroke()
        let edge = NSBezierPath(ovalIn: chip.insetBy(dx: 0.5, dy: 0.5))
        edge.lineWidth = 1
        edge.stroke()
        if isCurrent {
            NSColor.controlAccentColor.setStroke()
            let ring = NSBezierPath(ovalIn: bounds.insetBy(dx: 1, dy: 1))
            ring.lineWidth = 2
            ring.stroke()
        }
    }
}

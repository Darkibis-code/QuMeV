import AppKit
import CoreGraphics

let silhouettePath = URL(fileURLWithPath: CommandLine.arguments.first.map { ($0 as NSString).deletingLastPathComponent } ?? ".")
    .appendingPathComponent("tools/icon_bg.png").path
let silhouetteImage: CGImage? = {
    let candidates = [
        silhouettePath,
        URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("tools/icon_bg.png").path,
    ]
    for p in candidates {
        if let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: p) as CFURL, nil),
           let img = CGImageSourceCreateImageAtIndex(src, 0, nil) { return img }
    }
    return nil
}()

func renderIcon(size: Int) -> CGImage {
    let s = CGFloat(size)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                        space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    // macOS-style rounded square (Big Sur proportions)
    let margin = s * 0.098
    let rect = CGRect(x: margin, y: margin, width: s - margin * 2, height: s - margin * 2)
    let radius = rect.width * 0.225
    let shape = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    // Soft drop shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.012), blur: s * 0.035,
                  color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.35))
    ctx.addPath(shape)
    ctx.setFillColor(CGColor(red: 0.12, green: 0.13, blue: 0.18, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    // Background gradient (deep indigo -> teal)
    ctx.saveGState()
    ctx.addPath(shape)
    ctx.clip()
    let bgColors = [
        CGColor(red: 0.16, green: 0.19, blue: 0.42, alpha: 1),
        CGColor(red: 0.08, green: 0.30, blue: 0.45, alpha: 1),
        CGColor(red: 0.05, green: 0.45, blue: 0.52, alpha: 1),
    ] as CFArray
    let bgGrad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0, 0.55, 1])!
    ctx.drawLinearGradient(bgGrad, start: CGPoint(x: rect.minX, y: rect.maxY), end: CGPoint(x: rect.maxX, y: rect.minY), options: [])
    ctx.restoreGState()

    // Inner light bezel
    ctx.saveGState()
    ctx.addPath(shape)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.18))
    ctx.setLineWidth(max(1, s * 0.008))
    ctx.strokePath()
    ctx.restoreGState()

    // Photo card (stacked two cards for depth)
    func photoCard(offset: CGSize, rotation: CGFloat, alpha: CGFloat, gradientShift: CGFloat) {
        ctx.saveGState()
        ctx.addPath(shape)
        ctx.clip()
        let cardW = rect.width * 0.60
        let cardH = rect.height * 0.50
        let cardRect = CGRect(x: rect.midX - cardW / 2 + offset.width,
                              y: rect.midY - cardH / 2 + offset.height + rect.height * 0.03,
                              width: cardW, height: cardH)
        ctx.translateBy(x: cardRect.midX, y: cardRect.midY)
        ctx.rotate(by: rotation)
        ctx.translateBy(x: -cardRect.midX, y: -cardRect.midY)

        // shadow
        ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.008), blur: s * 0.02,
                      color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.45))
        let cardPath = CGPath(roundedRect: cardRect, cornerWidth: cardRect.width * 0.09, cornerHeight: cardRect.width * 0.09, transform: nil)
        ctx.addPath(cardPath)
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: alpha))
        ctx.fillPath()
        ctx.setShadow(offset: .zero, blur: 0, color: nil)

        // photo region inside card (gradient "sky + hills")
        let pad = cardRect.width * 0.06
        let inner = cardRect.insetBy(dx: pad, dy: pad)
        let innerPath = CGPath(roundedRect: inner, cornerWidth: inner.width * 0.07, cornerHeight: inner.width * 0.07, transform: nil)
        ctx.saveGState()
        ctx.addPath(innerPath)
        ctx.clip()

        let skyTop = CGColor(red: 0.30 + 0.1 * gradientShift, green: 0.55, blue: 0.95, alpha: 1)
        let skyBottom = CGColor(red: 0.98, green: 0.62 + 0.05 * gradientShift, blue: 0.42, alpha: 1)
        let skyGrad = CGGradient(colorsSpace: colorSpace, colors: [skyTop, skyBottom] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(skyGrad, start: CGPoint(x: inner.midX, y: inner.maxY), end: CGPoint(x: inner.midX, y: inner.minY), options: [])

        // sun
        let sunR = inner.width * 0.11
        ctx.setFillColor(CGColor(red: 1, green: 0.95, blue: 0.75, alpha: 0.95))
        ctx.fillEllipse(in: CGRect(x: inner.minX + inner.width * 0.20 - sunR, y: inner.maxY - inner.height * 0.30 - sunR, width: sunR * 2, height: sunR * 2))

        // hills: two bezier hills
        func hill(baseY: CGFloat, amplitude: CGFloat, color: CGColor) {
            ctx.saveGState()
            ctx.setFillColor(color)
            let path = CGMutablePath()
            path.move(to: CGPoint(x: inner.minX, y: inner.minY))
            path.addLine(to: CGPoint(x: inner.minX, y: baseY))
            path.addCurve(to: CGPoint(x: inner.maxX, y: baseY + amplitude * 0.2),
                          control1: CGPoint(x: inner.minX + inner.width * 0.35, y: baseY + amplitude),
                          control2: CGPoint(x: inner.minX + inner.width * 0.65, y: baseY - amplitude * 0.5))
            path.addLine(to: CGPoint(x: inner.maxX, y: inner.minY))
            path.closeSubpath()
            ctx.addPath(path)
            ctx.fillPath()
            ctx.restoreGState()
        }
        hill(baseY: inner.minY + inner.height * 0.42, amplitude: inner.height * 0.30,
             color: CGColor(red: 0.10, green: 0.45, blue: 0.40, alpha: 0.95))
        hill(baseY: inner.minY + inner.height * 0.28, amplitude: inner.height * 0.22,
             color: CGColor(red: 0.06, green: 0.33, blue: 0.32, alpha: 1))
        ctx.restoreGState()
        ctx.restoreGState()
    }

    // back card, slightly rotated and dimmed
    photoCard(offset: CGSize(width: rect.width * 0.06, height: rect.height * 0.07), rotation: -0.10, alpha: 0.55, gradientShift: 0.0)
    // front card
    photoCard(offset: CGSize(width: -rect.width * 0.02, height: -rect.height * 0.02), rotation: 0.045, alpha: 1.0, gradientShift: 1.0)

    // Play button badge (circle with triangle) bottom-right
    let badgeRadius = rect.width * 0.115
    let badgeCenter = CGPoint(x: rect.maxX - rect.width * 0.20, y: rect.minY + rect.height * 0.22)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.006), blur: s * 0.018,
                  color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.5))
    ctx.setFillColor(CGColor(red: 0.96, green: 0.98, blue: 1, alpha: 1))
    ctx.fillEllipse(in: CGRect(x: badgeCenter.x - badgeRadius, y: badgeCenter.y - badgeRadius, width: badgeRadius * 2, height: badgeRadius * 2))
    ctx.restoreGState()

    // play triangle
    let triPath = CGMutablePath()
    let tri = badgeRadius * 0.55
    triPath.move(to: CGPoint(x: badgeCenter.x - tri * 0.55, y: badgeCenter.y + tri * 0.9))
    triPath.addLine(to: CGPoint(x: badgeCenter.x - tri * 0.55, y: badgeCenter.y - tri * 0.9))
    triPath.addLine(to: CGPoint(x: badgeCenter.x + tri * 0.95, y: badgeCenter.y))
    triPath.closeSubpath()
    ctx.addPath(triPath)
    ctx.setFillColor(CGColor(red: 0.10, green: 0.32, blue: 0.62, alpha: 1))
    ctx.fillPath()

    // Silhouette overlay on top of everything so it stays visible
    if let silhouette = silhouetteImage {
        ctx.saveGState()
        ctx.addPath(shape)
        ctx.clip()
        let iw = CGFloat(silhouette.width), ih = CGFloat(silhouette.height)
        let scale = min(rect.width / iw, rect.height / ih) * 1.08
        let dw = iw * scale, dh = ih * scale
        let target = CGRect(x: rect.midX - dw / 2, y: rect.midY - dh / 2, width: dw, height: dh)
        ctx.interpolationQuality = .high
        ctx.setBlendMode(.normal)
        ctx.setAlpha(0.72)
        ctx.draw(silhouette, in: target)
        ctx.setAlpha(1)
        ctx.setBlendMode(.normal)
        ctx.restoreGState()
    }

    return ctx.makeImage()!
}

func pngData(_ image: CGImage) -> Data {
    let rep = NSBitmapImageRep(cgImage: image)
    return rep.representation(using: .png, properties: [:])!
}

let targetDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."
let sizes: [(String, Int)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32),
    ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256),
    ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]
for (name, size) in sizes {
    let img = renderIcon(size: size)
    let path = (targetDir as NSString).appendingPathComponent(name + ".png")
    try! pngData(img).write(to: URL(fileURLWithPath: path))
    print("wrote", path)
}

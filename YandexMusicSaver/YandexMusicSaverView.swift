import AppKit
import ScreenSaver

/// Album covers drifting through a dark space, in the spirit of the classic iTunes artwork saver.
/// Each instance (one per display) keeps its own tiles. Decoded images are shared.
@objc(YandexMusicSaverView)
public final class YandexMusicSaverView: ScreenSaverView {
    private struct Tile {
        var x: CGFloat
        var y: CGFloat
        var z: CGFloat
        var speed: CGFloat
        var phase: CGFloat
        var imageIndex: Int
        /// Pre-scaled bitmap, shadow included, matched to the screen's pixel grid.
        var sprite: CGImage
        var pointSide: CGFloat
    }

    private enum Space {
        static let focalX: CGFloat = 0.46
        static let focalY: CGFloat = 0.40
        static let sizeFactor: CGFloat = 0.52
        static let nearZ: CGFloat = 1.32
        static let farZ: CGFloat = 4.35
    }

    private var images: [CoverImage] = []
    private var tiles: [Tile] = []
    private var didLoad = false
    private var placedSize: NSSize = .zero
    private var lastTimestamp: TimeInterval = 0
    private var elapsed: CGFloat = 0
    private var sheetController: ConfigureSheetController?

    public override init?(frame: NSRect, isPreview: Bool) {
        super.init(frame: frame, isPreview: isPreview)
        configureView()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        configureView()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func configureView() {
        animationTimeInterval = 1.0 / 30.0
        wantsLayer = false
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(preferencesChanged),
            name: SaverPreferences.didChangeNotification,
            object: nil
        )
    }

    public override var hasConfigureSheet: Bool { true }

    public override var configureSheet: NSWindow? {
        if sheetController == nil {
            sheetController = ConfigureSheetController()
        }
        if sheetController?.window.isVisible != true {
            sheetController?.reloadFromDefaults()
        }
        return sheetController?.window
    }

    public override var isOpaque: Bool { true }

    public override func startAnimation() {
        reloadArtwork(force: false)
        tiles.removeAll()
        placedSize = .zero
        lastTimestamp = 0
        elapsed = 0
        super.startAnimation()
    }

    public override func stopAnimation() {
        super.stopAnimation()
        lastTimestamp = 0
    }

    public override func animateOneFrame() {
        guard bounds.width > 2, bounds.height > 2 else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if lastTimestamp == 0 { lastTimestamp = now }
        let dt = min(0.05, max(0, now - lastTimestamp))
        lastTimestamp = now
        elapsed += CGFloat(dt)

        layoutTilesIfNeeded()
        step(dt: CGFloat(dt))
        needsDisplay = true
    }

    public override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill()
        bounds.fill()

        if !didLoad {
            reloadArtwork(force: false)
        }
        layoutTilesIfNeeded()

        guard !images.isEmpty else {
            drawEmptyState()
            return
        }

        for tile in tiles {
            draw(tile, elapsed: elapsed)
        }
    }

    @objc private func preferencesChanged() {
        ArtworkLibrary.shared.invalidate()
        didLoad = false
        tiles.removeAll()
        placedSize = .zero
        reloadArtwork(force: true)
        layoutTilesIfNeeded()
        needsDisplay = true
    }

    private var imageLimit: Int { isPreview ? 18 : 48 }
    private var thumbnailPixelSize: Int { isPreview ? 220 : 640 }

    private var desiredTileCount: Int {
        if isPreview { return 11 }
        let area = bounds.width * bounds.height
        if area < 100 { return 18 }
        return min(58, max(24, Int(area / 46_000)))
    }

    private func reloadArtwork(force: Bool) {
        if didLoad && !force { return }
        images = ArtworkLibrary.shared.images(limit: imageLimit, maxPixel: thumbnailPixelSize)
        didLoad = true
    }

    private func layoutTilesIfNeeded() {
        guard !images.isEmpty, bounds.width > 2, bounds.height > 2 else { return }
        let sizeChanged = abs(placedSize.width - bounds.width) > 48 || abs(placedSize.height - bounds.height) > 48
        guard tiles.isEmpty || sizeChanged else { return }

        let count = desiredTileCount
        let aspect = bounds.width / max(bounds.height, 1)
        let cols = max(4, Int(ceil(sqrt(Double(count) * aspect))))
        let rows = max(3, Int(ceil(Double(count) / Double(cols))))
        var bag = Array(images.indices).shuffled()
        tiles = []
        tiles.reserveCapacity(count)

        var placed = 0
        for row in 0..<rows {
            for col in 0..<cols {
                if placed >= count { break }
                let z = CGFloat.random(in: Space.nearZ...Space.farZ)
                let u = (CGFloat(col) + 0.5) / CGFloat(cols) + CGFloat.random(in: -0.07...0.07)
                let v = (CGFloat(row) + 0.5) / CGFloat(rows) + CGFloat.random(in: -0.07...0.07)
                let x = (min(1, max(0, u)) * 2 - 1) * horizontalLimit(z: z) * 0.88
                let y = (min(1, max(0, v)) * 2 - 1) * verticalLimit(z: z) * 0.82
                if bag.isEmpty { bag = Array(images.indices).shuffled() }
                let imageIndex = bag.removeLast()
                let minSide = min(bounds.width, bounds.height)
                let coverSide = min(minSide * 0.46, minSide * Space.sizeFactor / z)
                let sprite = makeSprite(from: images[imageIndex].image, coverSide: coverSide)
                tiles.append(Tile(
                    x: x,
                    y: y,
                    z: z,
                    speed: CGFloat.random(in: 0.038...0.072),
                    phase: CGFloat.random(in: 0...(2 * .pi)),
                    imageIndex: imageIndex,
                    sprite: sprite.image,
                    pointSide: sprite.pointSide
                ))
                placed += 1
            }
        }
        tiles.sort { $0.z > $1.z }
        placedSize = bounds.size
    }

    private func step(dt: CGFloat) {
        guard dt > 0 else { return }
        for index in tiles.indices {
            tiles[index].x -= tiles[index].speed * dt
            let limit = horizontalLimit(z: tiles[index].z)
            if tiles[index].x < -limit {
                tiles[index].x = limit
            } else if tiles[index].x > limit {
                tiles[index].x = -limit
            }
        }
    }

    private func draw(_ tile: Tile, elapsed: CGFloat) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let side = tile.pointSide
        guard side >= 18 else { return }

        let bob = sin(elapsed * 0.32 + tile.phase) * side * 0.03
        let centerX = bounds.midX + (tile.x / tile.z) * bounds.width * Space.focalX
        let centerY = bounds.midY + (tile.y / tile.z) * bounds.height * Space.focalY + bob
        let rect = CGRect(x: centerX - side / 2, y: centerY - side / 2, width: side, height: side)

        let edge = abs(tile.x) / max(horizontalLimit(z: tile.z), 0.001)
        let edgeFade: CGFloat = edge > 0.82 ? max(0, 1 - (edge - 0.82) / 0.22) : 1
        let depth = (tile.z - Space.nearZ) / (Space.farZ - Space.nearZ)
        let alpha = (1 - depth * 0.34) * edgeFade
        guard alpha > 0.04 else { return }

        ctx.saveGState()
        ctx.setAlpha(alpha)
        ctx.interpolationQuality = .none
        ctx.draw(tile.sprite, in: rect)
        ctx.restoreGState()
    }

    /// Rasterizes one cover at its on-screen pixel size, including the drop shadow.
    private func makeSprite(from image: CGImage, coverSide: CGFloat) -> (image: CGImage, pointSide: CGFloat) {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        let coverPixels = max(24, Int((coverSide * scale).rounded()))
        let pad = max(6, coverPixels / 14)
        let pixels = coverPixels + pad * 2
        guard let context = CGContext(
            data: nil,
            width: pixels,
            height: pixels,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return (image, coverSide)
        }
        context.interpolationQuality = .medium
        let cover = CGRect(x: pad, y: pad, width: coverPixels, height: coverPixels)
        context.setShadow(
            offset: CGSize(width: CGFloat(pad) * 0.34, height: -CGFloat(pad) * 0.46),
            blur: CGFloat(pad) * 0.85,
            color: NSColor.black.withAlphaComponent(0.78).cgColor
        )
        context.draw(image, in: cover)
        context.setShadow(offset: .zero, blur: 0, color: nil)
        context.setStrokeColor(NSColor.white.withAlphaComponent(0.2).cgColor)
        context.setLineWidth(max(1, CGFloat(coverPixels) / 220))
        context.stroke(cover.insetBy(dx: 1, dy: 1))
        let sprite = context.makeImage() ?? image
        return (sprite, CGFloat(pixels) / scale)
    }

    private func drawEmptyState() {
        let text = "В Любимом нет обложек.\nОткройте коллекцию в Яндекс Музыке или выберите папку в параметрах."
        let fontSize = isPreview ? 11 : min(26, max(16, bounds.height * 0.028))
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineSpacing = fontSize * 0.28
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: fontSize, weight: .medium),
            .foregroundColor: NSColor(calibratedWhite: 0.78, alpha: 0.92),
            .paragraphStyle: paragraph
        ]
        let attributed = NSAttributedString(string: text, attributes: attributes)
        let maxWidth = min(bounds.width * 0.72, isPreview ? 260 : 680)
        let measured = attributed.boundingRect(
            with: NSSize(width: maxWidth, height: 800),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
        let rect = NSRect(
            x: bounds.midX - maxWidth / 2,
            y: bounds.midY - measured.height / 2,
            width: maxWidth,
            height: measured.height
        )
        attributed.draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading])
    }

    private func horizontalLimit(z: CGFloat) -> CGFloat {
        z * (0.62 / Space.focalX)
    }

    private func verticalLimit(z: CGFloat) -> CGFloat {
        z * (0.58 / Space.focalY)
    }
}

import AppKit
import ScreenSaver

/// A wall of album covers that fills the screen. Every so often one tile flips
/// over and shows a different cover, in the spirit of Apple's album artwork saver.
/// Each instance (one per display) keeps its own grid. Decoded images are shared.
@objc(YandexMusicSaverView)
public final class YandexMusicSaverView: ScreenSaverView {
    private struct Tile {
        var imageIndex: Int
        var incomingIndex: Int?
        /// 0 when idle, otherwise the flip progress from 0 to 1.
        var flip: CGFloat = 0
    }

    private var images: [CoverImage] = []
    private var tiles: [Tile] = []
    private var columns = 0
    private var rows = 0
    private var tileSide: CGFloat = 0
    private var gridOrigin = CGPoint.zero
    private var didLoad = false
    private var placedSize: NSSize = .zero
    private var lastTimestamp: TimeInterval = 0
    private var flipCountdown: CGFloat = 0.4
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
        flipCountdown = 0.35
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

        layoutGridIfNeeded()
        step(dt: CGFloat(dt))
        needsDisplay = true
    }

    public override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill()
        bounds.fill()

        if !didLoad {
            reloadArtwork(force: false)
        }
        layoutGridIfNeeded()

        guard !images.isEmpty else {
            drawEmptyState()
            return
        }

        for index in tiles.indices {
            draw(tile: tiles[index], at: index)
        }
    }

    @objc private func preferencesChanged() {
        ArtworkLibrary.shared.invalidate()
        didLoad = false
        tiles.removeAll()
        placedSize = .zero
        reloadArtwork(force: true)
        layoutGridIfNeeded()
        needsDisplay = true
    }

    private var imageLimit: Int { isPreview ? 36 : 160 }
    private var thumbnailPixelSize: Int { isPreview ? 220 : 480 }

    /// Roughly this many points on a side. The grid is then stretched so it covers the screen.
    private var targetTileSide: CGFloat { isPreview ? 52 : 168 }

    private var flipDuration: CGFloat { isPreview ? 0.42 : 0.58 }
    private var maxConcurrentFlips: Int { isPreview ? 1 : 3 }

    private func reloadArtwork(force: Bool) {
        if didLoad && !force { return }
        images = ArtworkLibrary.shared.images(limit: imageLimit, maxPixel: thumbnailPixelSize)
        didLoad = true
    }

    private func layoutGridIfNeeded() {
        guard !images.isEmpty, bounds.width > 2, bounds.height > 2 else { return }
        let sizeChanged = abs(placedSize.width - bounds.width) > 1 || abs(placedSize.height - bounds.height) > 1
        guard tiles.isEmpty || sizeChanged else { return }

        rows = max(2, Int((bounds.height / targetTileSide).rounded()))
        tileSide = bounds.height / CGFloat(rows)
        columns = max(2, Int(ceil(bounds.width / tileSide)))
        // Cover the width as well: a square tile sized to the height can leave a sliver.
        if CGFloat(columns) * tileSide < bounds.width {
            columns += 1
        }
        let gridWidth = CGFloat(columns) * tileSide
        let gridHeight = CGFloat(rows) * tileSide
        gridOrigin = CGPoint(
            x: (bounds.width - gridWidth) / 2,
            y: (bounds.height - gridHeight) / 2
        )

        var bag = shuffledImageIndices()
        tiles = (0..<(columns * rows)).map { _ in
            if bag.isEmpty { bag = shuffledImageIndices() }
            return Tile(imageIndex: bag.removeLast())
        }
        placedSize = bounds.size
        flipCountdown = 0.25
    }

    private func step(dt: CGFloat) {
        guard dt > 0, !tiles.isEmpty else { return }

        for index in tiles.indices where tiles[index].flip > 0 {
            tiles[index].flip += dt / flipDuration
            if tiles[index].flip >= 1 {
                if let incoming = tiles[index].incomingIndex {
                    tiles[index].imageIndex = incoming
                }
                tiles[index].incomingIndex = nil
                tiles[index].flip = 0
            }
        }

        guard images.count > 1 else { return }
        flipCountdown -= dt
        let flipping = tiles.reduce(0) { $0 + ($1.flip > 0 ? 1 : 0) }
        if flipCountdown <= 0, flipping < maxConcurrentFlips {
            startFlip()
            flipCountdown = CGFloat.random(in: isPreview ? 0.55...1.1 : 0.35...0.85)
        }
    }

    private func startFlip() {
        let idle = tiles.indices.filter { tiles[$0].flip == 0 }
        guard let tileIndex = idle.randomElement() else { return }
        let visible = Set(tiles.map(\.imageIndex))
        let unused = images.indices.filter { !visible.contains($0) }
        let pool = unused.isEmpty ? images.indices.filter { $0 != tiles[tileIndex].imageIndex } : unused
        guard let next = pool.randomElement() else { return }
        tiles[tileIndex].incomingIndex = next
        tiles[tileIndex].flip = 0.001
    }

    private func draw(tile: Tile, at index: Int) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let column = index % columns
        let row = index / columns
        let gap: CGFloat = isPreview ? 1 : 2
        let rect = CGRect(
            x: gridOrigin.x + CGFloat(column) * tileSide + gap / 2,
            y: gridOrigin.y + CGFloat(row) * tileSide + gap / 2,
            width: tileSide - gap,
            height: tileSide - gap
        )
        guard rect.width > 2, rect.height > 2 else { return }

        let imageIndex: Int
        var scaleX: CGFloat = 1
        if tile.flip > 0, let incoming = tile.incomingIndex {
            let showingIncoming = tile.flip >= 0.5
            imageIndex = showingIncoming ? incoming : tile.imageIndex
            let local = showingIncoming ? (tile.flip - 0.5) * 2 : tile.flip * 2
            scaleX = max(0.02, showingIncoming ? local : 1 - local)
        } else {
            imageIndex = tile.imageIndex
        }
        guard images.indices.contains(imageIndex) else { return }

        let width = rect.width * scaleX
        let drawRect = CGRect(
            x: rect.midX - width / 2,
            y: rect.minY,
            width: width,
            height: rect.height
        )
        ctx.saveGState()
        ctx.interpolationQuality = .medium
        ctx.draw(images[imageIndex].image, in: drawRect)
        if scaleX < 0.98 {
            ctx.setFillColor(NSColor.black.withAlphaComponent((1 - scaleX) * 0.45).cgColor)
            ctx.fill(drawRect)
        }
        ctx.restoreGState()
    }

    private func shuffledImageIndices() -> [Int] {
        Array(images.indices).shuffled()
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
}

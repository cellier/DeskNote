import CoreGraphics
import SwiftUI

/// Lazily generates and caches a seamless @2x Retina fine laid-cotton stationery paper texture tile
/// (high-frequency organic cotton tooth + whisper-subtle G. Lalo / Midori laid-paper ribs + micro-fibers).
enum PaperGrainCache {
    static let tileImage: CGImage? = makeTileImage(size: 256)

    private static func makeTileImage(size: Int) -> CGImage? {
        let bytesPerPixel = 4
        let bytesPerRow = size * bytesPerPixel
        var pixels = [UInt8](repeating: 128, count: size * bytesPerRow)

        var state: UInt64 = 0x5EED_C077_09F1_BE27
        func nextRandom() -> UInt64 {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            return state
        }

        // 1. Fine high-frequency cotton tooth + whisper-subtle horizontal laid-paper ribs
        for y in 0..<size {
            let laidRib: Int = (y % 4 == 0) ? 2 : ((y % 4 == 2) ? -1 : 0)
            for x in 0..<size {
                let r1 = Int(nextRandom() & 0xFF)
                let r2 = Int(nextRandom() & 0xFF)
                let r3 = Int(nextRandom() & 0xFF)
                let delta = ((r1 + r2 + r3) / 3 - 128) / 4
                let base = max(94, min(162, 128 + delta + laidRib))

                let fleckRoll = nextRandom() & 0x3FF
                let warmShift: Int
                let luminanceShift: Int
                if fleckRoll == 0 {
                    warmShift = 7
                    luminanceShift = -16
                } else if fleckRoll == 1 {
                    warmShift = 4
                    luminanceShift = 11
                } else {
                    warmShift = 0
                    luminanceShift = 0
                }

                let idx = y * bytesPerRow + x * bytesPerPixel
                pixels[idx] = UInt8(max(0, min(255, base + luminanceShift + warmShift)))
                pixels[idx + 1] = UInt8(max(0, min(255, base + luminanceShift + (warmShift / 2))))
                pixels[idx + 2] = UInt8(max(0, min(255, base + luminanceShift - (warmShift / 2))))
                pixels[idx + 3] = 255
            }
        }

        // 2. Seamless fine cellulose micro-fibers (wrapped modulo size for zero tiling seams)
        let fiberCount = 340
        for _ in 0..<fiberCount {
            var fx = Double(nextRandom() % UInt64(size))
            var fy = Double(nextRandom() % UInt64(size))
            let angle = (Double(nextRandom() & 0xFFFF) / 65535.0) * Double.pi * 2.0
            let dx = cos(angle)
            let dy = sin(angle)
            let length = 3 + Int(nextRandom() % 6)
            let bright = (nextRandom() & 1) == 0
            let fiberDelta = bright ? 10 : -11

            for _ in 0..<length {
                let px = ((Int(fx.rounded()) % size) + size) % size
                let py = ((Int(fy.rounded()) % size) + size) % size
                let idx = py * bytesPerRow + px * bytesPerPixel

                pixels[idx] = UInt8(max(0, min(255, Int(pixels[idx]) + fiberDelta)))
                pixels[idx + 1] = UInt8(max(0, min(255, Int(pixels[idx + 1]) + fiberDelta)))
                pixels[idx + 2] = UInt8(max(0, min(255, Int(pixels[idx + 2]) + fiberDelta - 1)))

                fx += dx
                fy += dy
            }
        }

        let data = Data(pixels)
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        return CGImage(
            width: size,
            height: size,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )
    }
}

/// Airy, photographic desk shadow beneath the rounded 16pt stationery card.
/// Responds dynamically to physical pick-up (`isDragging`) with higher desk elevation
/// while fading cleanly to alpha 0 inside `sideInset = 14pt` and `bottomInset = 16pt` at rest.
struct PhysicalPaperShadowView: View, Equatable {
    let tint: NoteTint
    let isPinnedOnTop: Bool
    var isDragging: Bool = false
    var cornerRadius: CGFloat = PaperCanvasMetrics.paperCornerRadius

    @Environment(\.colorScheme) private var colorScheme

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.tint == rhs.tint
            && lhs.isPinnedOnTop == rhs.isPinnedOnTop
            && lhs.isDragging == rhs.isDragging
            && lhs.cornerRadius == rhs.cornerRadius
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let dark = (colorScheme == .dark)

        ZStack {
            // 1. Diffused studio ambient shadow (expands & softens smoothly when picked up during drag)
            shape
                .fill(Color.black.opacity(dark ? (isDragging ? 0.36 : 0.28) : (isDragging ? 0.13 : 0.085)))
                .offset(
                    x: isDragging ? 2.2 : 1.1,
                    y: isDragging ? 7.2 : (isPinnedOnTop ? 4.0 : 4.8)
                )
                .blur(radius: isDragging ? 7.8 : 5.4)

            // 2. Subtle bottom-weighted lift shadow matching the rounded card silhouette
            shape
                .inset(by: 2.0)
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: Color.black.opacity(0.0), location: 0.0),
                            .init(color: Color.black.opacity(dark ? 0.22 : 0.085), location: 0.62),
                            .init(color: Color.black.opacity(dark ? 0.36 : 0.155), location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .offset(x: isDragging ? 1.4 : 0.7, y: isDragging ? 4.6 : 2.6)
                .blur(radius: isDragging ? 5.6 : 3.8)

            // 3. Razor-clean hairline contact occlusion directly under the card perimeter (softens on pick-up)
            shape
                .fill(Color.black.opacity(dark ? (isDragging ? 0.22 : 0.38) : (isDragging ? 0.07 : 0.13)))
                .offset(x: 0.2, y: isDragging ? 1.6 : 0.85)
                .blur(radius: isDragging ? 2.2 : 1.1)
        }
        .animation(.spring(response: 0.26, dampingFraction: 0.72), value: isDragging)
        .allowsHitTesting(false)
    }
}

/// Pure, uninterrupted luxury laid-cotton stationery card (Midori MD / G. Lalo aesthetic)
/// with 16pt continuous rounded corners, daylight warmth, fine Retina cotton-laid grain,
/// delicate pin-pressure dimple, and razor-fine 0.5pt cut-edge catchlight.
struct PaperSurfaceView: View, Equatable {
    let tint: NoteTint
    var cornerRadius: CGFloat = PaperCanvasMetrics.paperCornerRadius
    var showsPinDimple: Bool = false
    var isPinnedOnTop: Bool = true

    @Environment(\.colorScheme) private var colorScheme

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.tint == rhs.tint
            && lhs.cornerRadius == rhs.cornerRadius
            && lhs.showsPinDimple == rhs.showsPinDimple
            && lhs.isPinnedOnTop == rhs.isPinnedOnTop
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let stock = tint.paperStock(for: colorScheme)
        let dark = (colorScheme == .dark)

        ZStack {
            // 1. Opaque archival cotton stock with soft natural daylight falloff
            LinearGradient(
                stops: [
                    .init(color: stock.topLight, location: 0.0),
                    .init(color: stock.bodyMid, location: 0.52),
                    .init(color: stock.bottomShade, location: 1.0)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // 2. Subtle overhead studio illumination bloom across the upper-left paper plane
            RadialGradient(
                colors: [
                    Color.white.opacity(dark ? 0.038 : 0.22),
                    Color.clear
                ],
                center: UnitPoint(x: 0.24, y: 0.14),
                startRadius: 6,
                endRadius: 230
            )

            // 3. Cached @2x Retina fine laid-cotton paper tooth & cellulose micro-fibers
            if let grainImage = PaperGrainCache.tileImage {
                Image(decorative: grainImage, scale: 2.0)
                    .resizable(resizingMode: .tile)
                    .blendMode(dark ? .softLight : .multiply)
                    .opacity(dark ? 0.14 : 0.095)
            }

            // 4. Whisper-delicate physical pin-compression dimple beneath the push-pin flange
            if showsPinDimple {
                VStack(spacing: 0) {
                    ZStack {
                        Ellipse()
                            .fill(
                                RadialGradient(
                                    colors: [
                                        stock.dimpleShade.opacity(dark ? 0.26 : 0.10),
                                        Color.clear
                                    ],
                                    center: .center,
                                    startRadius: 0.5,
                                    endRadius: 11
                                )
                            )
                            .frame(width: 22, height: 10)

                        Ellipse()
                            .fill(Color.white.opacity(dark ? 0.04 : 0.28))
                            .frame(width: 14, height: 3)
                            .offset(y: 4.5)
                            .blur(radius: 1.4)
                    }
                    .offset(y: 3)
                    .opacity(isPinnedOnTop ? 1.0 : 0.35)

                    Spacer(minLength: 0)
                }
            }

            // 5. Razor-fine 0.5pt physical cut-edge catchlight (top/left) & whisper edge shade (bottom/right)
            shape
                .inset(by: 0.25)
                .stroke(
                    LinearGradient(
                        stops: [
                            .init(color: stock.cutEdgeHighlight.opacity(dark ? 0.36 : 0.90), location: 0.0),
                            .init(color: stock.cutEdgeHighlight.opacity(dark ? 0.10 : 0.30), location: 0.45),
                            .init(color: stock.cutEdgeShade.opacity(dark ? 0.62 : 0.58), location: 1.0)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.5
                )
        }
        .clipShape(shape)
        .allowsHitTesting(false)
    }
}

/// Complete stationery paper layer: luxury cotton-laid card + 7 scroll-locked archival paper styles
/// (`plain`, `lined`, `dotted`, `grid`, `cornell`, `checklist` Ledger, `crosshair` Hobonichi).
struct PaperPatternView: View, Equatable {
    var tint: NoteTint = .neutral
    let pattern: PaperPattern
    let topOffset: CGFloat
    var clipTop: CGFloat? = nil
    var scrollOffset: CGFloat = 0
    var cornerRadius: CGFloat = PaperCanvasMetrics.paperCornerRadius
    var showsPinDimple: Bool = true
    var isPinnedOnTop: Bool = true

    @Environment(\.colorScheme) private var colorScheme

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.tint == rhs.tint
            && lhs.pattern == rhs.pattern
            && lhs.topOffset == rhs.topOffset
            && lhs.clipTop == rhs.clipTop
            && lhs.scrollOffset == rhs.scrollOffset
            && lhs.cornerRadius == rhs.cornerRadius
            && lhs.showsPinDimple == rhs.showsPinDimple
            && lhs.isPinnedOnTop == rhs.isPinnedOnTop
    }

    private var effectiveClipTop: CGFloat {
        clipTop ?? max(topOffset - 8, 0)
    }

    var body: some View {
        let cardShape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            PaperSurfaceView(
                tint: tint,
                cornerRadius: cornerRadius,
                showsPinDimple: showsPinDimple,
                isPinnedOnTop: isPinnedOnTop
            )
            .equatable()

            patternOverlay
                .clipShape(cardShape)
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private var patternOverlay: some View {
        switch pattern {
        case .plain:
            EmptyView()

        case .lined:
            Canvas { context, size in
                let step = MarkdownStyler.lineHeight
                let ruleColor = tint.ruleInkColor(for: colorScheme)
                let marginColor = tint.marginRuleColor(for: colorScheme)
                let minClipY = effectiveClipTop
                let maxClipY = size.height - 10
                guard maxClipY > minClipY else { return }

                context.clip(to: Path(CGRect(x: 0, y: minClipY, width: size.width, height: maxClipY - minClipY)))

                let firstLineIndex = max(1, Int(ceil((minClipY - topOffset + scrollOffset) / step)))
                var rulesPath = Path()
                var lineIndex = firstLineIndex
                while true {
                    let y = floor(topOffset + CGFloat(lineIndex) * step - scrollOffset) + 0.5
                    guard y < maxClipY else { break }
                    if y >= minClipY {
                        rulesPath.move(to: CGPoint(x: 12, y: y))
                        rulesPath.addLine(to: CGPoint(x: size.width - 12, y: y))
                    }
                    lineIndex += 1
                }
                context.stroke(rulesPath, with: .color(ruleColor), lineWidth: 0.55)

                let marginX: CGFloat = 12.5
                var marginPath = Path()
                marginPath.move(to: CGPoint(x: marginX, y: minClipY))
                marginPath.addLine(to: CGPoint(x: marginX, y: maxClipY))
                context.stroke(marginPath, with: .color(marginColor), lineWidth: 0.55)
            }

        case .dotted:
            Canvas { context, size in
                let step: CGFloat = 18
                let dotColor = tint.dotInkColor(for: colorScheme)
                let dotRadius: CGFloat = 0.7
                let minClipY = effectiveClipTop
                let maxClipY = size.height - 10
                guard maxClipY > minClipY else { return }

                context.clip(to: Path(CGRect(x: 0, y: minClipY, width: size.width, height: maxClipY - minClipY)))

                let originY = topOffset + 12
                let firstRow = max(0, Int(floor((minClipY - originY + scrollOffset) / step)))
                var row = firstRow
                while true {
                    let y = floor(originY + CGFloat(row) * step - scrollOffset) + 0.5
                    guard y < maxClipY else { break }
                    if y >= minClipY {
                        var x: CGFloat = 16.5
                        while x < size.width - 12 {
                            let rect = CGRect(
                                x: x - dotRadius,
                                y: y - dotRadius,
                                width: dotRadius * 2,
                                height: dotRadius * 2
                            )
                            context.fill(Path(ellipseIn: rect), with: .color(dotColor))
                            x += step
                        }
                    }
                    row += 1
                }
            }

        case .grid:
            Canvas { context, size in
                let step: CGFloat = 18
                let majorColor = tint.ruleInkColor(for: colorScheme)
                let minorColor = majorColor.opacity(0.65)

                let minX: CGFloat = 12
                let maxX: CGFloat = size.width - 12
                let minClipY = effectiveClipTop
                let maxClipY = size.height - 10
                guard maxX > minX, maxClipY > minClipY else { return }

                context.clip(to: Path(CGRect(x: 0, y: minClipY, width: size.width, height: maxClipY - minClipY)))

                var minorPath = Path()
                var majorPath = Path()

                var col = 0
                var x = floor(minX + 4) + 0.5
                while x < maxX {
                    if col % 4 == 0 {
                        majorPath.move(to: CGPoint(x: x, y: minClipY))
                        majorPath.addLine(to: CGPoint(x: x, y: maxClipY))
                    } else {
                        minorPath.move(to: CGPoint(x: x, y: minClipY))
                        minorPath.addLine(to: CGPoint(x: x, y: maxClipY))
                    }
                    x += step
                    col += 1
                }

                let firstRow = max(0, Int(floor((minClipY - topOffset + scrollOffset) / step)))
                var row = firstRow
                while true {
                    let y = floor(topOffset + CGFloat(row) * step - scrollOffset) + 0.5
                    guard y < maxClipY else { break }
                    if y >= minClipY {
                        if row % 4 == 0 {
                            majorPath.move(to: CGPoint(x: minX, y: y))
                            majorPath.addLine(to: CGPoint(x: maxX, y: y))
                        } else {
                            minorPath.move(to: CGPoint(x: minX, y: y))
                            minorPath.addLine(to: CGPoint(x: maxX, y: y))
                        }
                    }
                    row += 1
                }

                context.stroke(minorPath, with: .color(minorColor), lineWidth: 0.5)
                context.stroke(majorPath, with: .color(majorColor), lineWidth: 0.6)
            }

        case .cornell:
            Canvas { context, size in
                let step = MarkdownStyler.lineHeight
                let ruleColor = tint.ruleInkColor(for: colorScheme)
                let accentRuleColor = tint.marginRuleColor(for: colorScheme)
                let minClipY = effectiveClipTop
                let maxClipY = size.height - 10
                guard maxClipY > minClipY else { return }

                context.clip(to: Path(CGRect(x: 0, y: minClipY, width: size.width, height: maxClipY - minClipY)))

                // Header divider sits directly beneath line 0 (scroll-locked with the title)
                let headerRuleY = floor(topOffset + step - scrollOffset) + 0.5
                let cueColumnX = floor(min(max(size.width * 0.27, 58), 84)) + 0.5

                // 22pt horizontal archival rules
                let firstLineIndex = max(1, Int(ceil((minClipY - topOffset + scrollOffset) / step)))
                var rulesPath = Path()
                var lineIndex = firstLineIndex
                while true {
                    let y = floor(topOffset + CGFloat(lineIndex) * step - scrollOffset) + 0.5
                    guard y < maxClipY else { break }
                    if y >= minClipY && lineIndex > 1 {
                        rulesPath.move(to: CGPoint(x: 12, y: y))
                        rulesPath.addLine(to: CGPoint(x: size.width - 12, y: y))
                    }
                    lineIndex += 1
                }
                context.stroke(rulesPath, with: .color(ruleColor), lineWidth: 0.55)

                // Classic Cornell double top header rule beneath title line
                if headerRuleY >= minClipY && headerRuleY < maxClipY {
                    var headerPath = Path()
                    headerPath.move(to: CGPoint(x: 12, y: headerRuleY))
                    headerPath.addLine(to: CGPoint(x: size.width - 12, y: headerRuleY))
                    headerPath.move(to: CGPoint(x: 12, y: headerRuleY + 2.5))
                    headerPath.addLine(to: CGPoint(x: size.width - 12, y: headerRuleY + 2.5))
                    context.stroke(headerPath, with: .color(accentRuleColor), lineWidth: 0.65)
                }

                // Vertical Cornell cue-column divider running downward from the header rule
                let cueStartY = max(minClipY, headerRuleY + 2.5)
                if maxClipY > cueStartY {
                    var cuePath = Path()
                    cuePath.move(to: CGPoint(x: cueColumnX, y: cueStartY))
                    cuePath.addLine(to: CGPoint(x: cueColumnX, y: maxClipY))
                    context.stroke(cuePath, with: .color(accentRuleColor), lineWidth: 0.65)
                }
            }

        case .checklist:
            // Refined vintage double-line accounting / ledger paper
            Canvas { context, size in
                let step = MarkdownStyler.lineHeight
                let ruleColor = tint.ruleInkColor(for: colorScheme)
                let accentColor = tint.marginRuleColor(for: colorScheme)
                let minClipY = effectiveClipTop
                let maxClipY = size.height - 10
                guard maxClipY > minClipY else { return }

                context.clip(to: Path(CGRect(x: 0, y: minClipY, width: size.width, height: maxClipY - minClipY)))

                // 22pt horizontal ledger rules (every 5th line subtly emphasized)
                let firstLineIndex = max(1, Int(ceil((minClipY - topOffset + scrollOffset) / step)))
                var standardRules = Path()
                var emphasisRules = Path()
                var lineIndex = firstLineIndex
                while true {
                    let y = floor(topOffset + CGFloat(lineIndex) * step - scrollOffset) + 0.5
                    guard y < maxClipY else { break }
                    if y >= minClipY {
                        if lineIndex % 5 == 0 {
                            emphasisRules.move(to: CGPoint(x: 12, y: y))
                            emphasisRules.addLine(to: CGPoint(x: size.width - 12, y: y))
                        } else {
                            standardRules.move(to: CGPoint(x: 12, y: y))
                            standardRules.addLine(to: CGPoint(x: size.width - 12, y: y))
                        }
                    }
                    lineIndex += 1
                }
                context.stroke(standardRules, with: .color(ruleColor), lineWidth: 0.55)
                context.stroke(emphasisRules, with: .color(ruleColor.opacity(1.0)), lineWidth: 0.85)

                // Classic double vertical ledger column on left & subtle index column on right
                var ledgerColumns = Path()
                ledgerColumns.move(to: CGPoint(x: 11.5, y: minClipY))
                ledgerColumns.addLine(to: CGPoint(x: 11.5, y: maxClipY))
                ledgerColumns.move(to: CGPoint(x: 14.0, y: minClipY))
                ledgerColumns.addLine(to: CGPoint(x: 14.0, y: maxClipY))

                if size.width > 180 {
                    let rightColX = floor(size.width - 46) + 0.5
                    ledgerColumns.move(to: CGPoint(x: rightColX, y: minClipY))
                    ledgerColumns.addLine(to: CGPoint(x: rightColX, y: maxClipY))
                    ledgerColumns.move(to: CGPoint(x: rightColX + 2.5, y: minClipY))
                    ledgerColumns.addLine(to: CGPoint(x: rightColX + 2.5, y: maxClipY))
                }
                context.stroke(ledgerColumns, with: .color(accentColor), lineWidth: 0.55)
            }

        case .crosshair:
            // Japanese Hobonichi-inspired tiny `+` crosshair micro-grid
            Canvas { context, size in
                let step: CGFloat = 18
                let inkColor = tint.dotInkColor(for: colorScheme)
                let arm: CGFloat = 2.0
                let minClipY = effectiveClipTop
                let maxClipY = size.height - 10
                guard maxClipY > minClipY else { return }

                context.clip(to: Path(CGRect(x: 0, y: minClipY, width: size.width, height: maxClipY - minClipY)))

                var path = Path()
                let originY = topOffset + 12
                let firstRow = max(0, Int(floor((minClipY - originY + scrollOffset) / step)))
                var row = firstRow
                while true {
                    let y = floor(originY + CGFloat(row) * step - scrollOffset) + 0.5
                    guard y < maxClipY else { break }
                    if y >= minClipY {
                        var x: CGFloat = 16.5
                        while x < size.width - 12 {
                            path.move(to: CGPoint(x: x - arm, y: y))
                            path.addLine(to: CGPoint(x: x + arm, y: y))
                            path.move(to: CGPoint(x: x, y: y - arm))
                            path.addLine(to: CGPoint(x: x, y: y + arm))
                            x += step
                        }
                    }
                    row += 1
                }
                context.stroke(path, with: .color(inkColor), lineWidth: 0.55)
            }
        }
    }
}

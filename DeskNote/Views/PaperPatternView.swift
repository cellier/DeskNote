import CoreGraphics
import SwiftUI

// MARK: - Deterministic Seed Helper

enum PaperShapeSeed {
    static func from(_ uuid: UUID) -> UInt64 {
        let bytes = withUnsafeBytes(of: uuid.uuid) { Array($0) }
        return bytes.reduce(UInt64(0x9E37_79B9_7F4A_7C15)) { acc, byte in
            (acc ^ UInt64(byte)) &* 0x1000_0000_01B3
        }
    }
}

// MARK: - Custom Tactile Paper Shapes (12 Styles, Real Punch Holes & Deckle Edges)

struct PaperCardShape: Shape, Equatable {
    let style: PaperStyle
    var cornerRadius: CGFloat = PaperCanvasMetrics.paperCornerRadius
    var seed: UInt64 = 0x5EED_CAFE

    func path(in rect: CGRect) -> Path {
        guard rect.width > 8, rect.height > 8 else {
            return Path(roundedRect: rect, cornerRadius: min(cornerRadius, rect.width / 2, rect.height / 2))
        }

        switch style {
        case .rounded:
            return RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).path(in: rect)

        case .sharp:
            return RoundedRectangle(cornerRadius: 2.5, style: .continuous).path(in: rect)

        case .watercolor:
            return RoundedRectangle(cornerRadius: 10, style: .continuous).path(in: rect)

        case .linen:
            return RoundedRectangle(cornerRadius: 6, style: .continuous).path(in: rect)

        case .stacked:
            return RoundedRectangle(cornerRadius: 12, style: .continuous).path(in: rect)

        case .kraft:
            return makeOrganicCutPath(in: rect, inset: 1.0, amplitude: 0.75, step: 7.0)

        case .deckle:
            return makeDecklePath(in: rect, allSides: true)

        case .tornBottom:
            return makeDecklePath(in: rect, allSides: false)

        case .perforated:
            return makePerforatedPadPath(in: rect)

        case .looseLeaf:
            return makeLooseLeafPath(in: rect)

        case .scalloped:
            return makeScallopedStampPath(in: rect)

        case .ticket:
            return makeNotchedTicketPath(in: rect)

        case .gingham:
            return RoundedRectangle(cornerRadius: 8, style: .continuous).path(in: rect)

        case .stitched:
            return RoundedRectangle(cornerRadius: 12, style: .continuous).path(in: rect)

        case .collage:
            return makeDecklePath(in: rect, allSides: true)

        case .spiral:
            return makeSpiralTearPath(in: rect)
        }
    }

    /// True when the path uses even-odd fill to punch real transparent binder holes.
    var usesEvenOddFill: Bool {
        style == .looseLeaf || style == .perforated
    }

    // MARK: - Procedural Edge Builders

    private func makeDecklePath(in rect: CGRect, allSides: Bool) -> Path {
        var rng = seed ^ 0xA5A5_1234_9876_5432
        func nextUnit() -> CGFloat {
            rng ^= rng << 13
            rng ^= rng >> 7
            rng ^= rng << 17
            return CGFloat(rng & 0xFFFF) / 65535.0
        }

        let inset: CGFloat = allSides ? 3.2 : 0.0
        let bottomInset: CGFloat = 4.0
        let minX = rect.minX + inset
        let maxX = rect.maxX - inset
        let minY = rect.minY + (allSides ? inset : 0)
        let maxY = rect.maxY - bottomInset

        func buildTornSegment(
            from start: CGPoint,
            to end: CGPoint,
            normal: CGPoint,
            amplitude: CGFloat,
            step: CGFloat
        ) -> [CGPoint] {
            let dx = end.x - start.x
            let dy = end.y - start.y
            let length = max(1, hypot(dx, dy))
            let count = max(6, Int((length / step).rounded()))
            let phase1 = nextUnit() * .pi * 2
            let phase2 = nextUnit() * .pi * 2
            var pts: [CGPoint] = []
            pts.reserveCapacity(count)

            for i in 1..<count {
                let t = CGFloat(i) / CGFloat(count)
                let bx = start.x + dx * t
                let by = start.y + dy * t
                // Organic multi-frequency paper tear + micro-fiber jitter
                let wave1 = sin(t * .pi * 5.0 + phase1) * (amplitude * 0.42)
                let wave2 = sin(t * .pi * 13.0 + phase2) * (amplitude * 0.24)
                let jitter = (nextUnit() - 0.5) * (amplitude * 0.92)
                let envelope = sin(t * .pi) * 0.35 + 0.65
                let offset = (wave1 + wave2 + jitter) * envelope
                pts.append(CGPoint(x: bx + normal.x * offset, y: by + normal.y * offset))
            }
            return pts
        }

        var path = Path()
        let tl = CGPoint(x: minX, y: minY)
        let tr = CGPoint(x: maxX, y: minY)
        let br = CGPoint(x: maxX, y: maxY)
        let bl = CGPoint(x: minX, y: maxY)

        if allSides {
            path.move(to: tl)
            for pt in buildTornSegment(from: tl, to: tr, normal: CGPoint(x: 0, y: -1), amplitude: 2.6, step: 3.4) {
                path.addLine(to: pt)
            }
            path.addLine(to: tr)
            for pt in buildTornSegment(from: tr, to: br, normal: CGPoint(x: 1, y: 0), amplitude: 2.6, step: 3.4) {
                path.addLine(to: pt)
            }
            path.addLine(to: br)
            for pt in buildTornSegment(from: br, to: bl, normal: CGPoint(x: 0, y: 1), amplitude: 2.8, step: 3.4) {
                path.addLine(to: pt)
            }
            path.addLine(to: bl)
            for pt in buildTornSegment(from: bl, to: tl, normal: CGPoint(x: -1, y: 0), amplitude: 2.6, step: 3.4) {
                path.addLine(to: pt)
            }
            path.closeSubpath()
        } else {
            // Crisp top & sides (4pt top corners) with hand-torn bottom edge
            let r: CGFloat = 4
            path.move(to: CGPoint(x: minX, y: minY + r))
            path.addQuadCurve(to: CGPoint(x: minX + r, y: minY), control: CGPoint(x: minX, y: minY))
            path.addLine(to: CGPoint(x: maxX - r, y: minY))
            path.addQuadCurve(to: CGPoint(x: maxX, y: minY + r), control: CGPoint(x: maxX, y: minY))
            path.addLine(to: br)
            for pt in buildTornSegment(from: br, to: bl, normal: CGPoint(x: 0, y: 1), amplitude: 3.6, step: 3.2) {
                path.addLine(to: pt)
            }
            path.addLine(to: bl)
            path.closeSubpath()
        }
        return path
    }

    private func makeOrganicCutPath(in rect: CGRect, inset: CGFloat, amplitude: CGFloat, step: CGFloat) -> Path {
        var rng = seed ^ 0x33C3_99B9_7711_4201
        func nextSigned() -> CGFloat {
            rng ^= rng << 13
            rng ^= rng >> 7
            rng ^= rng << 17
            return (CGFloat(rng & 0xFFFF) / 65535.0) - 0.5
        }

        let r = rect.insetBy(dx: inset, dy: inset)
        var path = Path()
        let corners = [
            CGPoint(x: r.minX, y: r.minY),
            CGPoint(x: r.maxX, y: r.minY),
            CGPoint(x: r.maxX, y: r.maxY),
            CGPoint(x: r.minX, y: r.maxY)
        ]
        let normals = [
            CGPoint(x: 0, y: -1),
            CGPoint(x: 1, y: 0),
            CGPoint(x: 0, y: 1),
            CGPoint(x: -1, y: 0)
        ]

        path.move(to: corners[0])
        for edgeIdx in 0..<4 {
            let start = corners[edgeIdx]
            let end = corners[(edgeIdx + 1) % 4]
            let normal = normals[edgeIdx]
            let len = hypot(end.x - start.x, end.y - start.y)
            let count = max(4, Int((len / step).rounded()))
            for i in 1..<count {
                let t = CGFloat(i) / CGFloat(count)
                let offset = nextSigned() * amplitude * 2.0
                path.addLine(to: CGPoint(
                    x: start.x + (end.x - start.x) * t + normal.x * offset,
                    y: start.y + (end.y - start.y) * t + normal.y * offset
                ))
            }
            path.addLine(to: end)
        }
        path.closeSubpath()
        return path
    }

    private func makePerforatedPadPath(in rect: CGRect) -> Path {
        var path = RoundedRectangle(cornerRadius: 4, style: .continuous).path(in: rect)

        // Row of spiral/perforation punch holes along the top edge (even-odd cutouts)
        let holeRadius: CGFloat = 3.2
        let spacing: CGFloat = 15.0
        let holeY = rect.minY + 9.5
        let startX = rect.minX + 14.0
        let endX = rect.maxX - 14.0
        let span = endX - startX
        guard span > holeRadius * 2 else { return path }

        let count = max(3, Int(floor(span / spacing)) + 1)
        let actualStep = count > 1 ? span / CGFloat(count - 1) : 0
        for i in 0..<count {
            let cx = startX + CGFloat(i) * actualStep
            let holeRect = CGRect(
                x: cx - holeRadius,
                y: holeY - holeRadius,
                width: holeRadius * 2,
                height: holeRadius * 2
            )
            path.addEllipse(in: holeRect)
        }
        return path
    }

    private func makeLooseLeafPath(in rect: CGRect) -> Path {
        var path = RoundedRectangle(cornerRadius: 4, style: .continuous).path(in: rect)

        // Classic loose-leaf binder punch holes down the left margin (even-odd cutouts)
        let holeRadius: CGFloat = 4.4
        let holeX = rect.minX + 13.5
        let minY = rect.minY + 34.0
        let maxY = rect.maxY - 26.0
        let span = maxY - minY
        guard span > 20 else { return path }

        let holeCount = max(3, min(6, Int((span / 46.0).rounded()) + 1))
        let step = holeCount > 1 ? span / CGFloat(holeCount - 1) : 0
        for i in 0..<holeCount {
            let cy = minY + CGFloat(i) * step
            let holeRect = CGRect(
                x: holeX - holeRadius,
                y: cy - holeRadius,
                width: holeRadius * 2,
                height: holeRadius * 2
            )
            path.addEllipse(in: holeRect)
        }
        return path
    }

    private func makeScallopedStampPath(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: 1.5, dy: 1.5)
        let toothPitch: CGFloat = 11.5
        let notchRadius: CGFloat = 3.2

        let hCount = max(4, Int((r.width / toothPitch).rounded()))
        let vCount = max(4, Int((r.height / toothPitch).rounded()))
        let hStep = r.width / CGFloat(hCount)
        let vStep = r.height / CGFloat(vCount)

        var path = Path()
        path.move(to: CGPoint(x: r.minX, y: r.minY))

        // Top edge (left -> right): inward semicircular stamp notches
        for i in 0..<hCount {
            let x0 = r.minX + CGFloat(i) * hStep
            let midX = x0 + hStep * 0.5
            let nr = min(notchRadius, hStep * 0.34)
            path.addLine(to: CGPoint(x: midX - nr, y: r.minY))
            path.addArc(
                center: CGPoint(x: midX, y: r.minY),
                radius: nr,
                startAngle: .degrees(180),
                endAngle: .degrees(0),
                clockwise: true
            )
            path.addLine(to: CGPoint(x: x0 + hStep, y: r.minY))
        }

        // Right edge (top -> bottom)
        for i in 0..<vCount {
            let y0 = r.minY + CGFloat(i) * vStep
            let midY = y0 + vStep * 0.5
            let nr = min(notchRadius, vStep * 0.34)
            path.addLine(to: CGPoint(x: r.maxX, y: midY - nr))
            path.addArc(
                center: CGPoint(x: r.maxX, y: midY),
                radius: nr,
                startAngle: .degrees(270),
                endAngle: .degrees(90),
                clockwise: true
            )
            path.addLine(to: CGPoint(x: r.maxX, y: y0 + vStep))
        }

        // Bottom edge (right -> left)
        for i in 0..<hCount {
            let x0 = r.maxX - CGFloat(i) * hStep
            let midX = x0 - hStep * 0.5
            let nr = min(notchRadius, hStep * 0.34)
            path.addLine(to: CGPoint(x: midX + nr, y: r.maxY))
            path.addArc(
                center: CGPoint(x: midX, y: r.maxY),
                radius: nr,
                startAngle: .degrees(0),
                endAngle: .degrees(180),
                clockwise: true
            )
            path.addLine(to: CGPoint(x: x0 - hStep, y: r.maxY))
        }

        // Left edge (bottom -> top)
        for i in 0..<vCount {
            let y0 = r.maxY - CGFloat(i) * vStep
            let midY = y0 - vStep * 0.5
            let nr = min(notchRadius, vStep * 0.34)
            path.addLine(to: CGPoint(x: r.minX, y: midY + nr))
            path.addArc(
                center: CGPoint(x: r.minX, y: midY),
                radius: nr,
                startAngle: .degrees(90),
                endAngle: .degrees(270),
                clockwise: true
            )
            path.addLine(to: CGPoint(x: r.minX, y: y0 - vStep))
        }

        path.closeSubpath()
        return path
    }

    private func makeNotchedTicketPath(in rect: CGRect) -> Path {
        let nr = min(11.0, min(rect.width, rect.height) * 0.16)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + nr, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - nr, y: rect.minY))
        path.addArc(
            center: CGPoint(x: rect.maxX, y: rect.minY),
            radius: nr,
            startAngle: .degrees(180),
            endAngle: .degrees(90),
            clockwise: true
        )
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - nr))
        path.addArc(
            center: CGPoint(x: rect.maxX, y: rect.maxY),
            radius: nr,
            startAngle: .degrees(270),
            endAngle: .degrees(180),
            clockwise: true
        )
        path.addLine(to: CGPoint(x: rect.minX + nr, y: rect.maxY))
        path.addArc(
            center: CGPoint(x: rect.minX, y: rect.maxY),
            radius: nr,
            startAngle: .degrees(0),
            endAngle: .degrees(270),
            clockwise: true
        )
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + nr))
        path.addArc(
            center: CGPoint(x: rect.minX, y: rect.minY),
            radius: nr,
            startAngle: .degrees(90),
            endAngle: .degrees(0),
            clockwise: true
        )
        path.closeSubpath()
        return path
    }

    private func makeSpiralTearPath(in rect: CGRect) -> Path {
        // Authentic spiral-notebook half-moon notched tear-off edge along the left side
        let r: CGFloat = 5
        let notchPitch: CGFloat = 13.5
        let notchRadius: CGFloat = 3.6
        let minY = rect.minY + 14.0
        let maxY = rect.maxY - 14.0
        let span = max(0, maxY - minY)
        let count = max(3, Int((span / notchPitch).rounded()))
        let step = count > 0 ? span / CGFloat(count) : notchPitch

        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + r), control: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - r, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))

        // Left edge going bottom -> top with inward semicircular spiral tear notches
        for i in stride(from: count - 1, through: 0, by: -1) {
            let cy = minY + (CGFloat(i) + 0.5) * step
            let nr = min(notchRadius, step * 0.34)
            path.addLine(to: CGPoint(x: rect.minX, y: cy + nr))
            path.addArc(
                center: CGPoint(x: rect.minX, y: cy),
                radius: nr,
                startAngle: .degrees(90),
                endAngle: .degrees(270),
                clockwise: true
            )
        }
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        path.closeSubpath()
        return path
    }
}

// MARK: - Procedural @2x Retina Paper Texture Cache (6 Tactile Materials)

enum PaperGrainCache {
    static let tileImage: CGImage? = tile(for: .laidCotton)

    private static let lock = NSLock()
    private static var tiles: [PaperTextureKind: CGImage] = [:]

    static func tile(for kind: PaperTextureKind) -> CGImage? {
        lock.lock()
        if let existing = tiles[kind] {
            lock.unlock()
            return existing
        }
        lock.unlock()

        guard let generated = makeTileImage(for: kind, size: 256) else { return nil }
        lock.lock()
        tiles[kind] = generated
        lock.unlock()
        return generated
    }

    private static func makeTileImage(for kind: PaperTextureKind, size: Int) -> CGImage? {
        let bytesPerPixel = 4
        let bytesPerRow = size * bytesPerPixel
        var pixels = [UInt8](repeating: 128, count: size * bytesPerRow)

        var state: UInt64 = {
            switch kind {
            case .laidCotton: return 0x5EED_C077_09F1_BE27
            case .smoothArchival: return 0x1122_3344_5566_7788
            case .coldPressWatercolor: return 0xC01D_92E5_5A7E_2C01
            case .recycledKraft: return 0x42AF_7F1B_E234_5678
            case .linenWeave: return 0x114E_4EAE_8822_9911
            case .vellumParchment: return 0x7E11_00AA_55FF_1234
            }
        }()

        func nextRandom() -> UInt64 {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            return state
        }

        switch kind {
        case .laidCotton:
            fillLaidCotton(pixels: &pixels, size: size, bytesPerRow: bytesPerRow, nextRandom: nextRandom)

        case .smoothArchival:
            for y in 0..<size {
                for x in 0..<size {
                    let r1 = Int(nextRandom() & 0xFF)
                    let r2 = Int(nextRandom() & 0xFF)
                    let delta = ((r1 + r2) / 2 - 128) / 10
                    let v = UInt8(max(114, min(142, 128 + delta)))
                    let idx = y * bytesPerRow + x * bytesPerPixel
                    pixels[idx] = v
                    pixels[idx + 1] = v
                    pixels[idx + 2] = v
                    pixels[idx + 3] = 255
                }
            }

        case .coldPressWatercolor:
            // Two-octave organic tileable value noise simulating 300gsm cold-press cotton rag dimples
            let coarseSize = 32
            let medSize = 64
            var coarse = [Double](repeating: 0, count: coarseSize * coarseSize)
            var med = [Double](repeating: 0, count: medSize * medSize)
            for i in coarse.indices { coarse[i] = Double(nextRandom() & 0xFF) / 255.0 - 0.5 }
            for i in med.indices { med[i] = Double(nextRandom() & 0xFF) / 255.0 - 0.5 }

            func sampleGrid(_ grid: [Double], gridSize: Int, x: Int, y: Int) -> Double {
                let fx = (Double(x) / Double(size)) * Double(gridSize)
                let fy = (Double(y) / Double(size)) * Double(gridSize)
                let x0 = Int(floor(fx)) % gridSize
                let y0 = Int(floor(fy)) % gridSize
                let x1 = (x0 + 1) % gridSize
                let y1 = (y0 + 1) % gridSize
                let tx = fx - floor(fx)
                let ty = fy - floor(fy)
                let sx = tx * tx * (3 - 2 * tx)
                let sy = ty * ty * (3 - 2 * ty)
                let a = grid[y0 * gridSize + x0]
                let b = grid[y0 * gridSize + x1]
                let c = grid[y1 * gridSize + x0]
                let d = grid[y1 * gridSize + x1]
                return (a + (b - a) * sx) * (1 - sy) + (c + (d - c) * sx) * sy
            }

            for y in 0..<size {
                for x in 0..<size {
                    let n1 = sampleGrid(coarse, gridSize: coarseSize, x: x, y: y) * 34.0
                    let n2 = sampleGrid(med, gridSize: medSize, x: x, y: y) * 20.0
                    let fine = Double(Int(nextRandom() & 0xFF) - 128) / 14.0
                    let base = Int((128.0 + n1 + n2 + fine).rounded())
                    let idx = y * bytesPerRow + x * bytesPerPixel
                    pixels[idx] = UInt8(max(78, min(178, base + 2)))
                    pixels[idx + 1] = UInt8(max(78, min(178, base + 1)))
                    pixels[idx + 2] = UInt8(max(78, min(178, base - 2)))
                    pixels[idx + 3] = 255
                }
            }

        case .recycledKraft:
            for y in 0..<size {
                for x in 0..<size {
                    let r1 = Int(nextRandom() & 0xFF)
                    let r2 = Int(nextRandom() & 0xFF)
                    let delta = ((r1 + r2) / 2 - 128) / 3
                    var base = max(84, min(168, 128 + delta))
                    var warm = 4
                    let fleck = nextRandom() & 0xFF
                    if fleck == 0 {
                        base -= 36
                        warm = 10
                    } else if fleck == 1 || fleck == 2 {
                        base -= 22
                        warm = 6
                    } else if fleck == 3 {
                        base += 18
                        warm = 8
                    }
                    let idx = y * bytesPerRow + x * bytesPerPixel
                    pixels[idx] = UInt8(max(0, min(255, base + warm)))
                    pixels[idx + 1] = UInt8(max(0, min(255, base + warm / 2)))
                    pixels[idx + 2] = UInt8(max(0, min(255, base - warm)))
                    pixels[idx + 3] = 255
                }
            }
            // Longer recycled cellulose fibers
            for _ in 0..<520 {
                var fx = Double(nextRandom() % UInt64(size))
                var fy = Double(nextRandom() % UInt64(size))
                let angle = (Double(nextRandom() & 0xFFFF) / 65535.0) * Double.pi * 2.0
                let dx = cos(angle)
                let dy = sin(angle)
                let length = 5 + Int(nextRandom() % 11)
                let darkFiber = (nextRandom() % 3) != 0
                let delta = darkFiber ? -18 : 14
                for _ in 0..<length {
                    let px = ((Int(fx.rounded()) % size) + size) % size
                    let py = ((Int(fy.rounded()) % size) + size) % size
                    let idx = py * bytesPerRow + px * bytesPerPixel
                    pixels[idx] = UInt8(max(0, min(255, Int(pixels[idx]) + delta)))
                    pixels[idx + 1] = UInt8(max(0, min(255, Int(pixels[idx + 1]) + delta - 1)))
                    pixels[idx + 2] = UInt8(max(0, min(255, Int(pixels[idx + 2]) + delta - 3)))
                    fx += dx
                    fy += dy
                }
            }

        case .linenWeave:
            for y in 0..<size {
                let hThread = (y % 4 == 0) ? 10 : ((y % 4 == 2) ? -6 : 0)
                for x in 0..<size {
                    let vThread = (x % 4 == 0) ? 10 : ((x % 4 == 2) ? -6 : 0)
                    let overUnder = (((x / 4) + (y / 4)) % 2 == 0) ? hThread : vThread
                    let noise = (Int(nextRandom() & 0xFF) - 128) / 14
                    let v = UInt8(max(96, min(160, 128 + overUnder + noise)))
                    let idx = y * bytesPerRow + x * bytesPerPixel
                    pixels[idx] = v
                    pixels[idx + 1] = v
                    pixels[idx + 2] = v
                    pixels[idx + 3] = 255
                }
            }

        case .vellumParchment:
            let cloudSize = 16
            var clouds = [Double](repeating: 0, count: cloudSize * cloudSize)
            for i in clouds.indices { clouds[i] = Double(nextRandom() & 0xFF) / 255.0 - 0.5 }
            for y in 0..<size {
                for x in 0..<size {
                    let fx = (Double(x) / Double(size)) * Double(cloudSize)
                    let fy = (Double(y) / Double(size)) * Double(cloudSize)
                    let x0 = Int(floor(fx)) % cloudSize
                    let y0 = Int(floor(fy)) % cloudSize
                    let x1 = (x0 + 1) % cloudSize
                    let y1 = (y0 + 1) % cloudSize
                    let tx = fx - floor(fx)
                    let ty = fy - floor(fy)
                    let sx = tx * tx * (3 - 2 * tx)
                    let sy = ty * ty * (3 - 2 * ty)
                    let a = clouds[y0 * cloudSize + x0]
                    let b = clouds[y0 * cloudSize + x1]
                    let c = clouds[y1 * cloudSize + x0]
                    let d = clouds[y1 * cloudSize + x1]
                    let cloud = ((a + (b - a) * sx) * (1 - sy) + (c + (d - c) * sx) * sy) * 26.0
                    let fine = Double(Int(nextRandom() & 0xFF) - 128) / 18.0
                    let base = Int((128.0 + cloud + fine).rounded())
                    let idx = y * bytesPerRow + x * bytesPerPixel
                    pixels[idx] = UInt8(max(96, min(160, base + 2)))
                    pixels[idx + 1] = UInt8(max(96, min(160, base + 1)))
                    pixels[idx + 2] = UInt8(max(96, min(160, base - 2)))
                    pixels[idx + 3] = 255
                }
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

    private static func fillLaidCotton(
        pixels: inout [UInt8],
        size: Int,
        bytesPerRow: Int,
        nextRandom: () -> UInt64
    ) {
        let bytesPerPixel = 4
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
    }
}

// MARK: - Photographic Multi-Layer Desk Shadow (+ Stacked Pad Sheet)

struct PhysicalPaperShadowView: View, Equatable {
    let tint: NoteTint
    let isPinnedOnTop: Bool
    var isDragging: Bool = false
    var cornerRadius: CGFloat = PaperCanvasMetrics.paperCornerRadius
    var paperStyle: PaperStyle = .rounded
    var shapeSeed: UInt64 = 0x5EED_CAFE

    @Environment(\.colorScheme) private var colorScheme

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.tint == rhs.tint
            && lhs.isPinnedOnTop == rhs.isPinnedOnTop
            && lhs.isDragging == rhs.isDragging
            && lhs.cornerRadius == rhs.cornerRadius
            && lhs.paperStyle == rhs.paperStyle
            && lhs.shapeSeed == rhs.shapeSeed
    }

    var body: some View {
        let shape = PaperCardShape(style: paperStyle, cornerRadius: cornerRadius, seed: shapeSeed)
        let fillStyle = FillStyle(eoFill: shape.usesEvenOddFill)
        let dark = (colorScheme == .dark)
        let stock = tint.paperStock(for: colorScheme)

        ZStack {
            // 1. Diffused studio ambient shadow
            shape
                .fill(Color.black.opacity(dark ? (isDragging ? 0.34 : 0.26) : (isDragging ? 0.13 : 0.085)), style: fillStyle)
                .offset(
                    x: isDragging ? 2.0 : 1.0,
                    y: isDragging ? 6.8 : (isPinnedOnTop ? 3.8 : 4.8)
                )
                .blur(radius: isDragging ? 6.8 : 5.0)

            // 2. Bottom-weighted lift shadow
            shape
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: Color.black.opacity(0.0), location: 0.0),
                            .init(color: Color.black.opacity(dark ? 0.20 : 0.08), location: 0.62),
                            .init(color: Color.black.opacity(dark ? 0.34 : 0.15), location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    style: fillStyle
                )
                .offset(x: isDragging ? 1.2 : 0.6, y: isDragging ? 4.2 : 2.4)
                .blur(radius: isDragging ? 4.8 : 3.4)

            // 3. Crisp contact occlusion directly under the card silhouette
            shape
                .fill(Color.black.opacity(dark ? (isDragging ? 0.20 : 0.36) : (isDragging ? 0.065 : 0.13)), style: fillStyle)
                .offset(x: 0.2, y: isDragging ? 1.4 : 0.8)
                .blur(radius: isDragging ? 2.0 : 1.1)

            // 4. Optional subtle peeking second sheet for `.stacked` sticky pad or `.collage` layered grid backing
            if paperStyle == .stacked {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(stock.bottomShade)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(stock.cutEdgeShade.opacity(dark ? 0.55 : 0.65), lineWidth: 0.6)
                    )
                    .rotationEffect(.degrees(2.4), anchor: .center)
                    .offset(x: 2.5, y: 2.5)
                    .shadow(color: Color.black.opacity(dark ? 0.35 : 0.10), radius: 2.5, x: 1, y: 2)
            } else if paperStyle == .collage {
                let backingFill = (dark || tint.prefersLightInk)
                    ? Color(red: 0.24, green: 0.22, blue: 0.20)
                    : Color(red: 0.945, green: 0.922, blue: 0.875)
                let gridStroke = (dark || tint.prefersLightInk)
                    ? Color.white.opacity(0.10)
                    : Color(red: 0.45, green: 0.38, blue: 0.28).opacity(0.14)
                ZStack {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(backingFill)
                    Canvas { context, size in
                        var p = Path()
                        var x: CGFloat = 10
                        while x < size.width {
                            p.move(to: CGPoint(x: x, y: 0))
                            p.addLine(to: CGPoint(x: x, y: size.height))
                            x += 12
                        }
                        var y: CGFloat = 10
                        while y < size.height {
                            p.move(to: CGPoint(x: 0, y: y))
                            p.addLine(to: CGPoint(x: size.width, y: y))
                            y += 12
                        }
                        context.stroke(p, with: .color(gridStroke), lineWidth: 0.5)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .stroke(stock.cutEdgeShade.opacity(dark ? 0.55 : 0.65), lineWidth: 0.6)
                }
                .rotationEffect(.degrees(-2.6), anchor: .center)
                .offset(x: -3.2, y: 3.0)
                .shadow(color: Color.black.opacity(dark ? 0.38 : 0.12), radius: 2.8, x: 1, y: 2)
            }
        }
        .animation(.spring(response: 0.36, dampingFraction: 0.72), value: isPinnedOnTop)
        .animation(.spring(response: 0.28, dampingFraction: 0.74), value: isDragging)
        .allowsHitTesting(false)
    }
}

// MARK: - Tactile Paper Surface (12 Paper Styles × 6 Procedural Retina Textures)

struct PaperSurfaceView: View, Equatable {
    let tint: NoteTint
    var cornerRadius: CGFloat = PaperCanvasMetrics.paperCornerRadius
    var paperStyle: PaperStyle = .rounded
    var shapeSeed: UInt64 = 0x5EED_CAFE
    var showsPinDimple: Bool = false
    var isPinnedOnTop: Bool = true

    @Environment(\.colorScheme) private var colorScheme

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.tint == rhs.tint
            && lhs.cornerRadius == rhs.cornerRadius
            && lhs.paperStyle == rhs.paperStyle
            && lhs.shapeSeed == rhs.shapeSeed
            && lhs.showsPinDimple == rhs.showsPinDimple
            && lhs.isPinnedOnTop == rhs.isPinnedOnTop
    }

    var body: some View {
        let shape = PaperCardShape(style: paperStyle, cornerRadius: cornerRadius, seed: shapeSeed)
        let clipStyle = FillStyle(eoFill: shape.usesEvenOddFill)
        let stock = tint.paperStock(for: colorScheme)
        let dark = (colorScheme == .dark) || tint.prefersLightInk
        let textureKind = paperStyle.textureKind

        ZStack {
            // 1. Opaque archival paper stock with soft natural daylight falloff
            LinearGradient(
                stops: [
                    .init(color: stock.topLight, location: 0.0),
                    .init(color: stock.bodyMid, location: 0.52),
                    .init(color: stock.bottomShade, location: 1.0)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // 2. Subtle warm raw-kraft wash for Kraft / Vintage Ticket stock
            if paperStyle == .kraft || paperStyle == .ticket {
                Color(red: 0.62, green: 0.48, blue: 0.30)
                    .opacity(dark ? 0.16 : 0.13)
                    .blendMode(.multiply)
            }

            // 3. Subtle overhead studio illumination bloom across the upper-left paper plane
            RadialGradient(
                colors: [
                    Color.white.opacity(dark ? 0.038 : 0.22),
                    Color.clear
                ],
                center: UnitPoint(x: 0.24, y: 0.14),
                startRadius: 6,
                endRadius: 230
            )

            // 4. Cached @2x Retina procedural paper texture tailored to PaperStyle
            if let grainImage = PaperGrainCache.tile(for: textureKind) {
                let grainOpacity: Double = {
                    switch textureKind {
                    case .smoothArchival: return dark ? 0.08 : 0.055
                    case .laidCotton: return dark ? 0.14 : 0.095
                    case .coldPressWatercolor: return dark ? 0.24 : 0.175
                    case .recycledKraft: return dark ? 0.26 : 0.20
                    case .linenWeave: return dark ? 0.18 : 0.135
                    case .vellumParchment: return dark ? 0.18 : 0.13
                    }
                }()

                Image(decorative: grainImage, scale: 2.0)
                    .resizable(resizingMode: .tile)
                    .blendMode(dark ? .softLight : .multiply)
                    .opacity(grainOpacity)
            }

            // 5. Style-specific physical stationery details (loose-leaf red margin, vintage ticket frame)
            styleDetailsOverlay(stock: stock, dark: dark)

            // 6. Whisper-delicate physical pin-compression dimple beneath the push-pin flange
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
                    .animation(.spring(response: 0.36, dampingFraction: 0.72), value: isPinnedOnTop)

                    Spacer(minLength: 0)
                }
            }

            // 7. Physical cut-edge catchlight & deckle fiber highlight
            if paperStyle == .deckle || paperStyle == .tornBottom || paperStyle == .collage {
                shape
                    .stroke(
                        LinearGradient(
                            stops: [
                                .init(color: stock.cutEdgeHighlight.opacity(dark ? 0.32 : 0.92), location: 0.0),
                                .init(color: stock.cutEdgeShade.opacity(dark ? 0.50 : 0.45), location: 1.0)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.1
                    )
            } else {
                shape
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
                        lineWidth: 0.65
                    )
            }
        }
        .clipShape(shape, style: clipStyle)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func styleDetailsOverlay(stock: PaperStockPalette, dark: Bool) -> some View {
        switch paperStyle {
        case .looseLeaf:
            // Classic vertical crimson binder margin line right of the punched holes
            GeometryReader { geo in
                let marginX: CGFloat = 27.5
                Path { p in
                    p.move(to: CGPoint(x: marginX, y: 0))
                    p.addLine(to: CGPoint(x: marginX, y: geo.size.height))
                }
                .stroke(tint.marginRuleColor(for: colorScheme).opacity(1.35), lineWidth: 0.75)
            }

        case .ticket:
            // Delicate vintage ticket double inner border
            GeometryReader { geo in
                let insetRect = CGRect(origin: .zero, size: geo.size).insetBy(dx: 7.5, dy: 7.5)
                if insetRect.width > 12, insetRect.height > 12 {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .stroke(
                            tint.ruleInkColor(for: colorScheme).opacity(dark ? 1.5 : 1.25),
                            style: StrokeStyle(lineWidth: 0.7, dash: [4, 2.5])
                        )
                        .frame(width: insetRect.width, height: insetRect.height)
                        .position(x: geo.size.width / 2, y: geo.size.height / 2)
                }
            }

        case .gingham:
            // Soft woven archival gingham/tartan plaid harmonized to NoteTint
            Canvas { context, size in
                let pitch: CGFloat = 22.0
                let bandWidth: CGFloat = 11.0
                let bandColor = dark
                    ? Color.white.opacity(0.055)
                    : stock.cutEdgeShade.opacity(0.24)
                let fineLineColor = dark
                    ? Color.white.opacity(0.085)
                    : stock.dimpleShade.opacity(0.11)

                var x: CGFloat = 0
                while x < size.width {
                    context.fill(Path(CGRect(x: x, y: 0, width: bandWidth, height: size.height)), with: .color(bandColor))
                    var line = Path()
                    line.move(to: CGPoint(x: x + bandWidth * 0.5, y: 0))
                    line.addLine(to: CGPoint(x: x + bandWidth * 0.5, y: size.height))
                    context.stroke(line, with: .color(fineLineColor), lineWidth: 0.5)
                    x += pitch
                }
                var y: CGFloat = 0
                while y < size.height {
                    context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: bandWidth)), with: .color(bandColor))
                    var line = Path()
                    line.move(to: CGPoint(x: 0, y: y + bandWidth * 0.5))
                    line.addLine(to: CGPoint(x: size.width, y: y + bandWidth * 0.5))
                    context.stroke(line, with: .color(fineLineColor), lineWidth: 0.5)
                    y += pitch
                }
            }

        case .stitched:
            // Delicate hand-stitched dashed thread border inset 8pt from all edges
            GeometryReader { geo in
                let insetRect = CGRect(origin: .zero, size: geo.size).insetBy(dx: 8.0, dy: 8.0)
                if insetRect.width > 16, insetRect.height > 16 {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(
                            dark ? Color.white.opacity(0.24) : stock.dimpleShade.opacity(0.32),
                            style: StrokeStyle(lineWidth: 0.9, lineCap: .round, dash: [4.5, 3.2])
                        )
                        .frame(width: insetRect.width, height: insetRect.height)
                        .position(x: geo.size.width / 2, y: geo.size.height / 2)
                }
            }

        default:
            EmptyView()
        }
    }
}

// MARK: - Complete Stationery Paper Layer (Surface + 7 Scroll-Locked Rulings)

struct PaperPatternView: View, Equatable {
    var tint: NoteTint = .neutral
    let pattern: PaperPattern
    var paperStyle: PaperStyle = .rounded
    var shapeSeed: UInt64 = 0x5EED_CAFE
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
            && lhs.paperStyle == rhs.paperStyle
            && lhs.shapeSeed == rhs.shapeSeed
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

    private var leadingRuleInset: CGFloat {
        12 + paperStyle.extraLeadingContentInset
    }

    var body: some View {
        let cardShape = PaperCardShape(style: paperStyle, cornerRadius: cornerRadius, seed: shapeSeed)
        let clipStyle = FillStyle(eoFill: cardShape.usesEvenOddFill)

        ZStack {
            PaperSurfaceView(
                tint: tint,
                cornerRadius: cornerRadius,
                paperStyle: paperStyle,
                shapeSeed: shapeSeed,
                showsPinDimple: showsPinDimple,
                isPinnedOnTop: isPinnedOnTop
            )
            .equatable()

            patternOverlay
                .clipShape(cardShape, style: clipStyle)
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private var patternOverlay: some View {
        let minX = leadingRuleInset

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
                        rulesPath.move(to: CGPoint(x: minX, y: y))
                        rulesPath.addLine(to: CGPoint(x: size.width - 12, y: y))
                    }
                    lineIndex += 1
                }
                context.stroke(rulesPath, with: .color(ruleColor), lineWidth: 0.55)

                if paperStyle != .looseLeaf {
                    let marginX = minX + 0.5
                    var marginPath = Path()
                    marginPath.move(to: CGPoint(x: marginX, y: minClipY))
                    marginPath.addLine(to: CGPoint(x: marginX, y: maxClipY))
                    context.stroke(marginPath, with: .color(marginColor), lineWidth: 0.55)
                }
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
                        var x: CGFloat = minX + 4.5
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

                let headerRuleY = floor(topOffset + step - scrollOffset) + 0.5
                let cueColumnX = floor(min(max(size.width * 0.27, 58 + paperStyle.extraLeadingContentInset), 94)) + 0.5

                let firstLineIndex = max(1, Int(ceil((minClipY - topOffset + scrollOffset) / step)))
                var rulesPath = Path()
                var lineIndex = firstLineIndex
                while true {
                    let y = floor(topOffset + CGFloat(lineIndex) * step - scrollOffset) + 0.5
                    guard y < maxClipY else { break }
                    if y >= minClipY && lineIndex > 1 {
                        rulesPath.move(to: CGPoint(x: minX, y: y))
                        rulesPath.addLine(to: CGPoint(x: size.width - 12, y: y))
                    }
                    lineIndex += 1
                }
                context.stroke(rulesPath, with: .color(ruleColor), lineWidth: 0.55)

                if headerRuleY >= minClipY && headerRuleY < maxClipY {
                    var headerPath = Path()
                    headerPath.move(to: CGPoint(x: minX, y: headerRuleY))
                    headerPath.addLine(to: CGPoint(x: size.width - 12, y: headerRuleY))
                    headerPath.move(to: CGPoint(x: minX, y: headerRuleY + 2.5))
                    headerPath.addLine(to: CGPoint(x: size.width - 12, y: headerRuleY + 2.5))
                    context.stroke(headerPath, with: .color(accentRuleColor), lineWidth: 0.65)
                }

                let cueStartY = max(minClipY, headerRuleY + 2.5)
                if maxClipY > cueStartY {
                    var cuePath = Path()
                    cuePath.move(to: CGPoint(x: cueColumnX, y: cueStartY))
                    cuePath.addLine(to: CGPoint(x: cueColumnX, y: maxClipY))
                    context.stroke(cuePath, with: .color(accentRuleColor), lineWidth: 0.65)
                }
            }

        case .checklist:
            Canvas { context, size in
                let step = MarkdownStyler.lineHeight
                let ruleColor = tint.ruleInkColor(for: colorScheme)
                let accentColor = tint.marginRuleColor(for: colorScheme)
                let minClipY = effectiveClipTop
                let maxClipY = size.height - 10
                guard maxClipY > minClipY else { return }

                context.clip(to: Path(CGRect(x: 0, y: minClipY, width: size.width, height: maxClipY - minClipY)))

                let firstLineIndex = max(1, Int(ceil((minClipY - topOffset + scrollOffset) / step)))
                var standardRules = Path()
                var emphasisRules = Path()
                var lineIndex = firstLineIndex
                while true {
                    let y = floor(topOffset + CGFloat(lineIndex) * step - scrollOffset) + 0.5
                    guard y < maxClipY else { break }
                    if y >= minClipY {
                        if lineIndex % 5 == 0 {
                            emphasisRules.move(to: CGPoint(x: minX, y: y))
                            emphasisRules.addLine(to: CGPoint(x: size.width - 12, y: y))
                        } else {
                            standardRules.move(to: CGPoint(x: minX, y: y))
                            standardRules.addLine(to: CGPoint(x: size.width - 12, y: y))
                        }
                    }
                    lineIndex += 1
                }
                context.stroke(standardRules, with: .color(ruleColor), lineWidth: 0.55)
                context.stroke(emphasisRules, with: .color(ruleColor.opacity(1.0)), lineWidth: 0.85)

                var ledgerColumns = Path()
                ledgerColumns.move(to: CGPoint(x: minX - 0.5, y: minClipY))
                ledgerColumns.addLine(to: CGPoint(x: minX - 0.5, y: maxClipY))
                ledgerColumns.move(to: CGPoint(x: minX + 2.0, y: minClipY))
                ledgerColumns.addLine(to: CGPoint(x: minX + 2.0, y: maxClipY))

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
                        var x: CGFloat = minX + 4.5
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

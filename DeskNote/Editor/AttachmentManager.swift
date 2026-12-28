import AppKit
import Foundation

enum AttachmentManager {
    static let urlPrefix = "attachment://"

    private static let supportedImageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "webp", "heic", "tiff", "tif", "bmp"
    ]

    private static let imageAttachmentRegex = try! NSRegularExpression(
        pattern: #"!\[([^\]]*)\]\(attachment://([^\)\s]+)\)"#
    )

    private static let imageCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 64
        return cache
    }()

    static var attachmentsDirectoryURL: URL {
        if let customPath = ProcessInfo.processInfo.environment["DESKNOTE_STORAGE_PATH"], !customPath.isEmpty {
            return URL(fileURLWithPath: customPath)
                .deletingLastPathComponent()
                .appendingPathComponent("Attachments", isDirectory: true)
        }

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return appSupport
            .appendingPathComponent("DeskNote", isDirectory: true)
            .appendingPathComponent("Attachments", isDirectory: true)
    }

    static func url(for filename: String) -> URL {
        let safeName = (filename as NSString).lastPathComponent
        return attachmentsDirectoryURL.appendingPathComponent(safeName, isDirectory: false)
    }

    static func isSupportedImageFileURL(_ url: URL) -> Bool {
        guard url.isFileURL else { return false }
        return supportedImageExtensions.contains(url.pathExtension.lowercased())
    }

    @discardableResult
    static func saveImage(_ image: NSImage, maxPixelWidth: CGFloat = 1600) -> String? {
        guard let cgImage = cgImage(from: image) else { return nil }
        let preparedCG = downscaleIfNeeded(cgImage, maxPixelWidth: maxPixelWidth)

        let rep = NSBitmapImageRep(cgImage: preparedCG)
        rep.size = NSSize(width: preparedCG.width, height: preparedCG.height)
        guard let pngData = rep.representation(using: .png, properties: [:]) else { return nil }

        let directory = attachmentsDirectoryURL
        do {
            if !FileManager.default.fileExists(atPath: directory.path) {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            }
            let filename = "\(UUID().uuidString.lowercased()).png"
            let fileURL = directory.appendingPathComponent(filename, isDirectory: false)
            try pngData.write(to: fileURL, options: .atomic)

            let cached = NSImage(cgImage: preparedCG, size: NSSize(width: preparedCG.width, height: preparedCG.height))
            imageCache.setObject(cached, forKey: fileURL.path as NSString)
            return filename
        } catch {
            return nil
        }
    }

    static func saveImageFile(at fileURL: URL) -> String? {
        guard isSupportedImageFileURL(fileURL), let image = NSImage(contentsOf: fileURL) else {
            return nil
        }
        return saveImage(image)
    }

    static func loadImage(named filename: String) -> NSImage? {
        let fileURL = url(for: filename)
        let cacheKey = fileURL.path as NSString
        if let cached = imageCache.object(forKey: cacheKey) {
            return cached
        }
        guard FileManager.default.fileExists(atPath: fileURL.path),
              let loaded = NSImage(contentsOf: fileURL) else {
            return nil
        }
        imageCache.setObject(loaded, forKey: cacheKey)
        return loaded
    }

    static func referencedFilenames(in markdown: String) -> Set<String> {
        let nsText = markdown as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        var names = Set<String>()
        for match in imageAttachmentRegex.matches(in: markdown, range: fullRange) {
            let rawName = nsText.substring(with: match.range(at: 2))
            let safeName = (rawName as NSString).lastPathComponent
            if !safeName.isEmpty {
                names.insert(safeName)
            }
        }
        return names
    }

    static func attachmentMatches(in markdown: String) -> [(range: NSRange, altText: String, filename: String)] {
        let nsText = markdown as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        return imageAttachmentRegex.matches(in: markdown, range: fullRange).map { match in
            let alt = nsText.substring(with: match.range(at: 1))
            let rawName = nsText.substring(with: match.range(at: 2))
            let safeName = (rawName as NSString).lastPathComponent
            return (match.range, alt.isEmpty ? "image" : alt, safeName)
        }
    }

    /// Renders a tactile archival Polaroid instant-film print with warm white borders,
    /// signature wide bottom chin, recessed photo bevel, subtle deterministic tilt, soft drop shadow,
    /// and a miniature translucent tape strip sticking it onto the sticky note.
    static func polaroidThumbnail(
        for image: NSImage,
        seedKey: String = "",
        maxWidth: CGFloat,
        maxHeight: CGFloat = 188
    ) -> NSImage {
        let sideBorder: CGFloat = 8
        let topBorder: CGFloat = 8
        let bottomChin: CGFloat = 24
        let shadowPadX: CGFloat = 10
        let shadowPadTop: CGFloat = 10
        let shadowPadBottom: CGFloat = 12

        let maxPhotoW = max(56, floor(maxWidth - sideBorder * 2 - shadowPadX * 2))
        let maxPhotoH = max(44, floor(maxHeight - topBorder - bottomChin - shadowPadTop - shadowPadBottom))

        let sourceSize: NSSize
        if let cg = cgImage(from: image), cg.width > 0, cg.height > 0 {
            sourceSize = NSSize(width: CGFloat(cg.width), height: CGFloat(cg.height))
        } else if image.size.width > 0, image.size.height > 0 {
            sourceSize = image.size
        } else {
            sourceSize = NSSize(width: maxPhotoW, height: maxPhotoW)
        }

        let widthRatio = maxPhotoW / sourceSize.width
        let heightRatio = maxPhotoH / sourceSize.height
        let scale = min(1.0, min(widthRatio, heightRatio))
        let photoSize = NSSize(
            width: max(40, round(sourceSize.width * scale)),
            height: max(36, round(sourceSize.height * scale))
        )

        let cardSize = NSSize(
            width: photoSize.width + sideBorder * 2,
            height: photoSize.height + topBorder + bottomChin
        )
        let canvasSize = NSSize(
            width: cardSize.width + shadowPadX * 2,
            height: cardSize.height + shadowPadTop + shadowPadBottom
        )

        // Subtle deterministic organic tilt (-2.0° ... +2.0°)
        let tiltDegrees: CGFloat = {
            var h: UInt64 = 0x517C_C1B7_2722_0A95
            for b in seedKey.utf8 {
                h = (h ^ UInt64(b)) &* 0x1000_0000_01B3
            }
            let sign: CGFloat = (h & 1) == 0 ? 1.0 : -1.0
            let unit = CGFloat((h >> 8) & 0xFF) / 255.0
            return sign * (0.8 + unit * 1.2)
        }()

        let rendered = NSImage(size: canvasSize, flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            NSGraphicsContext.current?.imageInterpolation = .high

            let center = CGPoint(x: rect.midX, y: rect.midY)
            let cardOrigin = CGPoint(
                x: -cardSize.width / 2,
                y: -cardSize.height / 2
            )
            let cardRect = CGRect(origin: cardOrigin, size: cardSize)

            ctx.saveGState()
            ctx.translateBy(x: center.x, y: center.y)
            ctx.rotate(by: tiltDegrees * .pi / 180.0)

            // 1. Photographic drop shadow beneath the Polaroid card
            ctx.saveGState()
            ctx.setShadow(
                offset: CGSize(width: 1.0, height: -2.6),
                blur: 5.5,
                color: NSColor.black.withAlphaComponent(0.24).cgColor
            )
            let cardPath = NSBezierPath(roundedRect: cardRect, xRadius: 2.5, yRadius: 2.5)
            NSColor(srgbRed: 0.978, green: 0.970, blue: 0.950, alpha: 1.0).setFill()
            cardPath.fill()
            ctx.restoreGState()

            // 2. Warm Polaroid archival card gradient
            if let gradient = NSGradient(
                starting: NSColor(srgbRed: 0.992, green: 0.986, blue: 0.970, alpha: 1.0),
                ending: NSColor(srgbRed: 0.954, green: 0.942, blue: 0.916, alpha: 1.0)
            ) {
                gradient.draw(in: cardPath, angle: -85)
            }

            // Crisp card hairline border
            NSColor(srgbRed: 0.72, green: 0.69, blue: 0.63, alpha: 0.45).setStroke()
            cardPath.lineWidth = 0.6
            cardPath.stroke()

            // 3. Recessed glossy photo well (bottomChin sits at bottom in non-flipped AppKit coordinates)
            let photoRect = CGRect(
                x: cardRect.minX + sideBorder,
                y: cardRect.minY + bottomChin,
                width: photoSize.width,
                height: photoSize.height
            )
            let photoClip = NSBezierPath(roundedRect: photoRect, xRadius: 1.2, yRadius: 1.2)
            ctx.saveGState()
            photoClip.addClip()
            image.draw(in: photoRect, from: .zero, operation: .sourceOver, fraction: 1.0)

            // Subtle glossy Polaroid sheen across upper-left of print
            if let sheen = NSGradient(
                colorsAndLocations:
                    (NSColor.white.withAlphaComponent(0.14), 0.0),
                    (NSColor.white.withAlphaComponent(0.03), 0.35),
                    (NSColor.clear, 0.60)
            ) {
                sheen.draw(in: photoRect, angle: -45)
            }
            ctx.restoreGState()

            // Subtle inner recessed bezel around the photo print
            NSColor.black.withAlphaComponent(0.18).setStroke()
            photoClip.lineWidth = 0.65
            photoClip.stroke()

            // 4. Delicate miniature frosted tape strip holding the Polaroid onto the note
            let tapeW = min(38.0, max(24.0, cardSize.width * 0.28))
            let tapeH: CGFloat = 10.5
            let tapeRect = CGRect(
                x: -tapeW / 2,
                y: cardRect.maxY - tapeH * 0.52,
                width: tapeW,
                height: tapeH
            )
            ctx.saveGState()
            ctx.translateBy(x: tapeRect.midX, y: tapeRect.midY)
            ctx.rotate(by: -tiltDegrees * 0.7 * .pi / 180.0)
            let localTape = CGRect(x: -tapeW / 2, y: -tapeH / 2, width: tapeW, height: tapeH)
            let tapePath = NSBezierPath(roundedRect: localTape, xRadius: 1.0, yRadius: 1.0)
            NSColor(srgbRed: 0.96, green: 0.95, blue: 0.90, alpha: 0.58).setFill()
            tapePath.fill()
            NSColor.white.withAlphaComponent(0.65).setStroke()
            tapePath.lineWidth = 0.5
            tapePath.stroke()
            ctx.restoreGState()

            ctx.restoreGState()
            return true
        }
        return rendered
    }

    /// Renders a crisp @2x Retina aspect-fit rounded-corner thumbnail sized cleanly to fit inside a sticky note.
    static func roundedThumbnail(
        for image: NSImage,
        maxWidth: CGFloat,
        maxHeight: CGFloat = 160,
        cornerRadius: CGFloat = 8
    ) -> NSImage {
        let clampedMaxW = max(64, floor(maxWidth))
        let clampedMaxH = max(48, floor(maxHeight))

        let sourceSize: NSSize
        if let cg = cgImage(from: image), cg.width > 0, cg.height > 0 {
            // Treat high-DPI screenshots (>600px) cleanly while preserving aspect ratio
            sourceSize = NSSize(width: CGFloat(cg.width), height: CGFloat(cg.height))
        } else if image.size.width > 0, image.size.height > 0 {
            sourceSize = image.size
        } else {
            sourceSize = NSSize(width: clampedMaxW, height: 100)
        }

        let widthRatio = clampedMaxW / sourceSize.width
        let heightRatio = clampedMaxH / sourceSize.height
        let scale = min(1.0, min(widthRatio, heightRatio))
        let targetSize = NSSize(
            width: max(24, round(sourceSize.width * scale)),
            height: max(24, round(sourceSize.height * scale))
        )

        let rendered = NSImage(size: targetSize, flipped: false) { rect in
            NSGraphicsContext.current?.imageInterpolation = .high
            let clipPath = NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius)
            clipPath.addClip()
            image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1.0)

            // Subtle archival hairline frame around pasted image
            let borderPath = NSBezierPath(
                roundedRect: rect.insetBy(dx: 0.5, dy: 0.5),
                xRadius: max(1, cornerRadius - 0.5),
                yRadius: max(1, cornerRadius - 0.5)
            )
            borderPath.lineWidth = 0.75
            NSColor.labelColor.withAlphaComponent(0.12).setStroke()
            borderPath.stroke()
            return true
        }
        return rendered
    }

    // MARK: - Private Helpers

    private static func cgImage(from image: NSImage) -> CGImage? {
        if let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            return cg
        }
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else {
            return nil
        }
        return rep.cgImage
    }

    private static func downscaleIfNeeded(_ cgImage: CGImage, maxPixelWidth: CGFloat) -> CGImage {
        let srcW = CGFloat(cgImage.width)
        let srcH = CGFloat(cgImage.height)
        guard srcW > maxPixelWidth, srcW > 0, srcH > 0 else {
            return cgImage
        }

        let scale = maxPixelWidth / srcW
        let dstW = max(1, Int(round(srcW * scale)))
        let dstH = max(1, Int(round(srcH * scale)))
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

        guard let ctx = CGContext(
            data: nil,
            width: dstW,
            height: dstH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return cgImage
        }
        ctx.interpolationQuality = .high
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: dstW, height: dstH))
        return ctx.makeImage() ?? cgImage
    }
}

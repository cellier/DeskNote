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

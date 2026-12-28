import CoreGraphics
import Foundation
import Observation

@Observable
@MainActor
final class PanelInteractionState {
    var isDragging: Bool = false
    var dragTiltDegrees: Double = 0
    var isDrawingMode: Bool = false
}

struct NoteFrame: Codable, Equatable, Sendable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double

    init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    init(_ rect: CGRect) {
        self.x = rect.origin.x
        self.y = rect.origin.y
        self.width = rect.size.width
        self.height = rect.size.height
    }

    var cgRect: CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }
}

enum DockedEdge: String, Codable, Sendable {
    case left
    case right
    case top
}

struct Note: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var content: String
    var isPinned: Bool
    var frame: NoteFrame?
    var tint: NoteTint
    var paperPattern: PaperPattern
    var paperStyle: PaperStyle
    var fastener: NoteFastener
    var restingTiltDegrees: Double
    var drawingFilename: String?
    var isAlwaysOnTop: Bool
    var dockedEdge: DockedEdge?
    var undockedFrame: NoteFrame?
    let createdAt: Date
    var updatedAt: Date

    private enum CodingKeys: String, CodingKey {
        case id
        case content
        case isPinned
        case frame
        case tint
        case paperPattern
        case paperStyle
        case fastener
        case restingTiltDegrees
        case drawingFilename
        case isAlwaysOnTop
        case dockedEdge
        case undockedFrame
        case createdAt
        case updatedAt
    }

    init(
        id: UUID = UUID(),
        content: String = "",
        isPinned: Bool = true,
        frame: NoteFrame? = nil,
        tint: NoteTint = .neutral,
        paperPattern: PaperPattern = .plain,
        paperStyle: PaperStyle = .rounded,
        fastener: NoteFastener = .pin,
        restingTiltDegrees: Double? = nil,
        drawingFilename: String? = nil,
        isAlwaysOnTop: Bool = true,
        dockedEdge: DockedEdge? = nil,
        undockedFrame: NoteFrame? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.content = content
        self.isPinned = isPinned
        self.frame = frame
        self.tint = tint
        self.paperPattern = paperPattern
        self.paperStyle = paperStyle
        self.fastener = fastener
        self.restingTiltDegrees = Self.clampedRestingTilt(restingTiltDegrees ?? Self.naturalRestingTilt(for: id))
        self.drawingFilename = drawingFilename
        self.isAlwaysOnTop = isAlwaysOnTop
        self.dockedEdge = dockedEdge
        self.undockedFrame = undockedFrame
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        content = try container.decode(String.self, forKey: .content)
        isPinned = try container.decodeIfPresent(Bool.self, forKey: .isPinned) ?? true
        frame = try container.decodeIfPresent(NoteFrame.self, forKey: .frame)
        tint = try container.decodeIfPresent(NoteTint.self, forKey: .tint) ?? .neutral
        paperPattern = try container.decodeIfPresent(PaperPattern.self, forKey: .paperPattern) ?? .plain
        paperStyle = try container.decodeIfPresent(PaperStyle.self, forKey: .paperStyle) ?? .rounded
        fastener = try container.decodeIfPresent(NoteFastener.self, forKey: .fastener) ?? .pin
        if let decodedTilt = try container.decodeIfPresent(Double.self, forKey: .restingTiltDegrees) {
            restingTiltDegrees = Self.clampedRestingTilt(decodedTilt)
        } else {
            restingTiltDegrees = Self.naturalRestingTilt(for: id)
        }
        drawingFilename = try container.decodeIfPresent(String.self, forKey: .drawingFilename)
        isAlwaysOnTop = try container.decodeIfPresent(Bool.self, forKey: .isAlwaysOnTop) ?? true
        dockedEdge = try container.decodeIfPresent(DockedEdge.self, forKey: .dockedEdge)
        undockedFrame = try container.decodeIfPresent(NoteFrame.self, forKey: .undockedFrame)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
    }

    /// Generates a subtle, organic, real-world resting tilt angle in [-2.1°, -0.7°] ∪ [0.7°, 2.1°]
    /// deterministically from a UUID so notes feel hand-placed without impairing readability.
    static func naturalRestingTilt(for id: UUID) -> Double {
        let bytes = withUnsafeBytes(of: id.uuid) { Array($0) }
        let hash = bytes.reduce(UInt64(0x9E37_79B9_7F4A_7C15)) { acc, byte in
            (acc ^ UInt64(byte)) &* 0x1000_0000_01B3
        }
        let sign: Double = (hash & 1) == 0 ? 1.0 : -1.0
        let unit = Double((hash >> 8) & 0xFFFF) / 65535.0
        let magnitude = 0.7 + unit * 1.4 // 0.7° ... 2.1°
        return (sign * magnitude * 100.0).rounded() / 100.0
    }

    static func clampedRestingTilt(_ degrees: Double) -> Double {
        max(-2.5, min(2.5, degrees))
    }

    /// Clean single-line summary extracted from the first non-empty line,
    /// stripping leading Markdown markers so list rows stay scannable.
    var titleSummary: String {
        for rawLine in content.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            let cleaned = Self.stripLeadingMarkdown(from: trimmed)
            if !cleaned.isEmpty {
                return cleaned
            }
        }
        return "Untitled note"
    }

    private static func stripLeadingMarkdown(from line: String) -> String {
        var text = line

        // Headings: #, ##, ###
        if let range = text.range(of: #"^#{1,6}\s+"#, options: .regularExpression) {
            text.removeSubrange(range)
        }

        // Todo checkboxes: - [ ] / - [x] / * [ ]
        if let range = text.range(of: #"^[-*+]\s+\[[ xX]\]\s*"#, options: .regularExpression) {
            text.removeSubrange(range)
        } else if let range = text.range(of: #"^[-*+]\s+"#, options: .regularExpression) {
            // Unordered list bullet
            text.removeSubrange(range)
        } else if let range = text.range(of: #"^\d+\.\s+"#, options: .regularExpression) {
            // Ordered list number
            text.removeSubrange(range)
        }

        return text.trimmingCharacters(in: .whitespaces)
    }
}

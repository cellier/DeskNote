import AppKit
import Metal
import SceneKit
import SwiftUI

/// Offscreen SceneKit Metal PBR renderer that synthesizes and caches studio-lit 3D push-pin sprites
/// once per `NoteTint` (plus a shared aligned brushed-steel needle sprite) using real lathe-turned 3D geometry,
/// dual-lobe clearcoat lacquer, brushed metal PBR materials, and a procedural studio softbox environment dome.
/// Rendering the body and needle in the exact same seated camera coordinate space enables 120fps continuous
/// SwiftUI spring interpolation between seated and lifted/unpinned poses with zero bitmap-swap jump.
private enum PushPinPBRSpriteCache {
    struct SpritePair {
        let body: NSImage
        let needle: NSImage
    }

    private static let lock = NSLock()
    private static var bodyCache: [NoteTint: NSImage] = [:]
    private static var cachedNeedle: NSImage?
    private static let studioEnvMap: CGImage? = makeStudioSoftboxEnvironmentMap(width: 512, height: 256)

    /// Logical sprite dimensions in points (rendered @3x = 168×168px with 4x MSAA for razor-crisp Retina edges).
    static let spritePointSize = NSSize(width: 56, height: 56)

    static func sprites(for tint: NoteTint) -> SpritePair? {
        lock.lock()
        let existingBody = bodyCache[tint]
        let existingNeedle = cachedNeedle
        lock.unlock()

        if let existingBody, let existingNeedle {
            return SpritePair(body: existingBody, needle: existingNeedle)
        }

        let body = existingBody ?? renderSprite(node: buildPinBodyNode(for: tint))
        let needle = existingNeedle ?? renderSprite(node: buildNeedleNode())
        guard let body, let needle else { return nil }

        lock.lock()
        bodyCache[tint] = body
        cachedNeedle = needle
        lock.unlock()
        return SpritePair(body: body, needle: needle)
    }

    private static func renderSprite(node: SCNNode) -> NSImage? {
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }

        let scene = SCNScene()
        scene.background.contents = NSColor.clear

        if let envMap = studioEnvMap {
            scene.lightingEnvironment.contents = envMap
            scene.lightingEnvironment.intensity = 1.65
        }

        // 1. Studio Camera — 24° architectural telephoto lens at elevated ~35° 3/4 view
        let cameraNode = SCNNode()
        let camera = SCNCamera()
        camera.fieldOfView = 24.0
        camera.zNear = 0.5
        camera.zFar = 40.0
        cameraNode.camera = camera
        cameraNode.position = SCNVector3(0.0, 5.10, 7.15)
        cameraNode.look(at: SCNVector3(0.0, 0.72, 0.0))
        scene.rootNode.addChildNode(cameraNode)

        // 2. Three-Point Product-Photography Studio Lights
        let keyLightNode = SCNNode()
        let keyLight = SCNLight()
        keyLight.type = .directional
        keyLight.intensity = 1050
        keyLight.color = NSColor(srgbRed: 1.0, green: 0.99, blue: 0.96, alpha: 1.0)
        keyLightNode.light = keyLight
        keyLightNode.position = SCNVector3(-4.5, 7.5, 5.5)
        keyLightNode.look(at: SCNVector3(0, 0.8, 0))
        scene.rootNode.addChildNode(keyLightNode)

        let fillLightNode = SCNNode()
        let fillLight = SCNLight()
        fillLight.type = .directional
        fillLight.intensity = 340
        fillLight.color = NSColor(srgbRed: 0.93, green: 0.96, blue: 1.0, alpha: 1.0)
        fillLightNode.light = fillLight
        fillLightNode.position = SCNVector3(5.2, 2.8, 4.8)
        fillLightNode.look(at: SCNVector3(0, 0.7, 0))
        scene.rootNode.addChildNode(fillLightNode)

        let bounceLightNode = SCNNode()
        let bounceLight = SCNLight()
        bounceLight.type = .directional
        bounceLight.intensity = 280
        bounceLight.color = NSColor(srgbRed: 1.0, green: 0.95, blue: 0.86, alpha: 1.0)
        bounceLightNode.light = bounceLight
        bounceLightNode.position = SCNVector3(0.8, -4.2, 3.4)
        bounceLightNode.look(at: SCNVector3(0, 0.9, 0))
        scene.rootNode.addChildNode(bounceLightNode)

        // 3. Sculpted 3D Lathe-Turned Push-Pin Node
        scene.rootNode.addChildNode(node)

        // 4. Offscreen Metal SCNRenderer snapshot @3x (168×168px) with 4x MSAA
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = scene
        renderer.pointOfView = cameraNode
        renderer.autoenablesDefaultLighting = false

        let pixelSize = CGSize(width: spritePointSize.width * 3.0, height: spritePointSize.height * 3.0)
        let image = renderer.snapshot(atTime: 0, with: pixelSize, antialiasingMode: .multisampling4X)
        image.size = spritePointSize
        return image
    }

    private static func buildPinBodyNode(for tint: NoteTint) -> SCNNode {
        let root = SCNNode()
        let spec = tint.pinPalette.pbr

        let metalMaterial = SCNMaterial()
        metalMaterial.lightingModel = .physicallyBased
        metalMaterial.diffuse.contents = NSColor(
            srgbRed: spec.metalRed,
            green: spec.metalGreen,
            blue: spec.metalBlue,
            alpha: 1.0
        )
        metalMaterial.metalness.contents = NSNumber(value: 0.95)
        metalMaterial.roughness.contents = NSNumber(value: Float(spec.metalRoughness))

        let crownMaterial = SCNMaterial()
        crownMaterial.lightingModel = .physicallyBased
        crownMaterial.diffuse.contents = NSColor(
            srgbRed: spec.crownRed,
            green: spec.crownGreen,
            blue: spec.crownBlue,
            alpha: 1.0
        )
        crownMaterial.metalness.contents = NSNumber(value: Float(spec.crownMetalness))
        crownMaterial.roughness.contents = NSNumber(value: Float(spec.crownRoughness))
        crownMaterial.clearCoat.contents = NSNumber(value: Float(spec.crownClearCoat))
        crownMaterial.clearCoatRoughness.contents = NSNumber(value: 0.06)

        // 1. Turned Metal Base Flange + Slim Concave Waist + Chamfered Bezel Cup
        let metalProfile: [(Float, Float)] = [
            (0.02, 0.00),
            (0.31, 0.00),
            (0.365, 0.025),
            (0.375, 0.085),
            (0.345, 0.130),
            (0.245, 0.165),
            (0.168, 0.250),
            (0.138, 0.430),
            (0.132, 0.620),
            (0.162, 0.665),
            (0.164, 0.715),
            (0.136, 0.755),
            (0.162, 0.900),
            (0.245, 1.055),
            (0.415, 1.185),
            (0.535, 1.275),
            (0.555, 1.335),
            (0.548, 1.395),
            (0.515, 1.430),
            (0.495, 1.420)
        ]
        let metalGeo = makeLatheGeometry(profile: metalProfile, radialSegments: 72)
        metalGeo.materials = [metalMaterial]
        root.addChildNode(SCNNode(geometry: metalGeo))

        // 2. Inlaid Smooth Elliptical Domed Crown
        var crownProfile: [(Float, Float)] = []
        let domeSteps = 22
        let domeRadius: Float = 0.505
        let domeBaseY: Float = 1.408
        let domeHeight: Float = 0.255
        for i in 0...domeSteps {
            let t = Float(i) / Float(domeSteps)
            let angle = t * (Float.pi * 0.5)
            let r = max(0.001, domeRadius * cos(angle))
            let y = domeBaseY + domeHeight * sin(angle)
            crownProfile.append((r, y))
        }
        let crownGeo = makeLatheGeometry(profile: crownProfile, radialSegments: 72)
        crownGeo.materials = [crownMaterial]
        root.addChildNode(SCNNode(geometry: crownGeo))

        return root
    }

    private static func buildNeedleNode() -> SCNNode {
        let root = SCNNode()
        let steelMaterial = SCNMaterial()
        steelMaterial.lightingModel = .physicallyBased
        steelMaterial.diffuse.contents = NSColor(srgbRed: 0.90, green: 0.92, blue: 0.95, alpha: 1.0)
        steelMaterial.metalness.contents = NSNumber(value: 0.98)
        steelMaterial.roughness.contents = NSNumber(value: 0.14)

        let needleProfile: [(Float, Float)] = [
            (0.005, -0.86),
            (0.016, -0.66),
            (0.046, -0.12),
            (0.060, 0.04)
        ]
        let needleGeo = makeLatheGeometry(profile: needleProfile, radialSegments: 36)
        needleGeo.materials = [steelMaterial]
        root.addChildNode(SCNNode(geometry: needleGeo))
        return root
    }

    private static func makeLatheGeometry(
        profile: [(Float, Float)],
        radialSegments: Int
    ) -> SCNGeometry {
        let rows = profile.count
        let cols = radialSegments + 1

        var vertices: [SCNVector3] = []
        var normals: [SCNVector3] = []
        vertices.reserveCapacity(rows * cols)
        normals.reserveCapacity(rows * cols)

        var profileNormals: [(Float, Float)] = []
        profileNormals.reserveCapacity(rows)
        for i in 0..<rows {
            let prev = profile[max(0, i - 1)]
            let next = profile[min(rows - 1, i + 1)]
            let dr = next.0 - prev.0
            let dy = next.1 - prev.1
            var nr = dy
            var ny = -dr
            let len = max(0.0001, hypot(nr, ny))
            nr /= len
            ny /= len
            profileNormals.append((nr, ny))
        }

        for i in 0..<rows {
            let (r, y) = profile[i]
            let (nr, ny) = profileNormals[i]
            for j in 0..<cols {
                let theta = (Float(j) / Float(radialSegments)) * Float.pi * 2.0
                let c = cos(theta)
                let s = sin(theta)
                vertices.append(SCNVector3(r * c, y, r * s))
                normals.append(SCNVector3(nr * c, ny, nr * s))
            }
        }

        var indices: [UInt32] = []
        indices.reserveCapacity((rows - 1) * radialSegments * 6)
        for i in 0..<(rows - 1) {
            for j in 0..<radialSegments {
                let a = UInt32(i * cols + j)
                let b = UInt32((i + 1) * cols + j)
                let c = UInt32(i * cols + (j + 1))
                let d = UInt32((i + 1) * cols + (j + 1))
                indices.append(a)
                indices.append(b)
                indices.append(c)

                indices.append(b)
                indices.append(d)
                indices.append(c)
            }
        }

        let vertexSource = SCNGeometrySource(vertices: vertices)
        let normalSource = SCNGeometrySource(normals: normals)
        let element = SCNGeometryElement(indices: indices, primitiveType: .triangles)
        return SCNGeometry(sources: [vertexSource, normalSource], elements: [element])
    }

    private static func makeStudioSoftboxEnvironmentMap(width: Int, height: Int) -> CGImage? {
        let bytesPerPixel = 4
        let bytesPerRow = width * bytesPerPixel
        var pixels = [UInt8](repeating: 0, count: height * bytesPerRow)

        func smoothstep(_ edge0: Double, _ edge1: Double, _ x: Double) -> Double {
            let t = max(0.0, min(1.0, (x - edge0) / (edge1 - edge0)))
            return t * t * (3.0 - 2.0 * t)
        }

        for y in 0..<height {
            let v = Double(y) / Double(height - 1)
            for x in 0..<width {
                let u = Double(x) / Double(width - 1)

                var r: Double
                var g: Double
                var b: Double
                if v < 0.54 {
                    let t = v / 0.54
                    r = 0.14 + 0.14 * t
                    g = 0.14 + 0.14 * t
                    b = 0.16 + 0.14 * t
                } else {
                    let t = (v - 0.54) / 0.46
                    r = 0.28 + 0.58 * t
                    g = 0.28 + 0.54 * t
                    b = 0.30 + 0.44 * t
                }

                let sbU = smoothstep(0.14, 0.21, u) * (1.0 - smoothstep(0.41, 0.49, u))
                let sbV = smoothstep(0.08, 0.16, v) * (1.0 - smoothstep(0.36, 0.44, v))
                let mainSoftbox = sbU * sbV
                r += mainSoftbox * 1.15
                g += mainSoftbox * 1.13
                b += mainSoftbox * 1.08

                let rimU = smoothstep(0.68, 0.72, u) * (1.0 - smoothstep(0.77, 0.81, u))
                let rimV = smoothstep(0.14, 0.22, v) * (1.0 - smoothstep(0.58, 0.68, v))
                let rimStrip = rimU * rimV
                r += rimStrip * 0.88
                g += rimStrip * 0.92
                b += rimStrip * 0.98

                let zenith = 1.0 - smoothstep(0.0, 0.18, v)
                r += zenith * 0.42
                g += zenith * 0.42
                b += zenith * 0.44

                let idx = y * bytesPerRow + x * bytesPerPixel
                pixels[idx] = UInt8(max(0, min(255, Int((r * 255.0).rounded()))))
                pixels[idx + 1] = UInt8(max(0, min(255, Int((g * 255.0).rounded()))))
                pixels[idx + 2] = UInt8(max(0, min(255, Int((b * 255.0).rounded()))))
                pixels[idx + 3] = 255
            }
        }

        let data = Data(pixels)
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }
}

/// Interactive SceneKit PBR 3D luxury push-pin straddling and protruding ABOVE the paper's top edge
/// (`PaperCanvasMetrics.topInset`) into transparent desktop space.
/// Smoothly interpolates lift height, 3D tilt, scale, shadow offset/blur, pinhole opacity, and needle reveal
/// over a single cohesive spring so pickup, drag, drop, and click feel like physical hardware.
struct PushPinView: View, Equatable {
    let isPinnedOnTop: Bool
    let tint: NoteTint
    var isDraggingNote: Bool = false
    let onToggleAlwaysOnTop: () -> Void

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    static let canvasWidth: CGFloat = 96
    static let canvasHeight: CGFloat = 112

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.isPinnedOnTop == rhs.isPinnedOnTop
            && lhs.tint == rhs.tint
            && lhs.isDraggingNote == rhs.isDraggingNote
    }

    var body: some View {
        Button {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            withAnimation(.spring(response: 0.34, dampingFraction: 0.68)) {
                onToggleAlwaysOnTop()
            }
        } label: {
            Color.clear
                .frame(width: 32, height: 40)
        }
        .buttonStyle(
            SceneKitPushPinButtonStyle(
                isPinnedOnTop: isPinnedOnTop,
                isHovered: isHovered,
                isDraggingNote: isDraggingNote,
                tint: tint,
                colorScheme: colorScheme
            )
        )
        .onHover { hovering in
            withAnimation(.spring(response: 0.24, dampingFraction: 0.76)) {
                isHovered = hovering
            }
        }
        .help(isPinnedOnTop ? "Unpin from top" : "Pin on top")
        .accessibilityLabel(isPinnedOnTop ? "Unpin from top" : "Pin on top")
        .accessibilityValue(isPinnedOnTop ? "Pinned on top" : "Not pinned on top")
    }
}

private struct SceneKitPushPinButtonStyle: ButtonStyle {
    let isPinnedOnTop: Bool
    let isHovered: Bool
    let isDraggingNote: Bool
    let tint: NoteTint
    let colorScheme: ColorScheme

    func makeBody(configuration: Configuration) -> some View {
        let isPressed = configuration.isPressed
        let targetLift: CGFloat = {
            if isDraggingNote {
                return 1.12
            }
            if isPinnedOnTop {
                return isPressed ? -0.14 : 0.0
            } else {
                return isPressed ? 0.60 : 1.0
            }
        }()

        AnimatedPushPinHardwareView(
            liftProgress: targetLift,
            hoverProgress: (isHovered && !isDraggingNote) ? 1.0 : 0.0,
            pressProgress: isPressed ? 1.0 : 0.0,
            tint: tint,
            colorScheme: colorScheme
        )
        .frame(width: PushPinView.canvasWidth, height: PushPinView.canvasHeight, alignment: .top)
        .contentShape(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .path(in: CGRect(x: 28, y: PaperCanvasMetrics.topInset - 32, width: 32, height: 40))
        )
        .animation(.spring(response: 0.34, dampingFraction: 0.68), value: targetLift)
        .animation(.spring(response: 0.24, dampingFraction: 0.74), value: isHovered)
        .animation(.spring(response: 0.16, dampingFraction: 0.72), value: isPressed)
    }
}

private struct AnimatedPushPinHardwareView: View, Animatable {
    var liftProgress: CGFloat
    var hoverProgress: CGFloat
    var pressProgress: CGFloat
    let tint: NoteTint
    let colorScheme: ColorScheme

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(liftProgress, AnimatablePair(hoverProgress, pressProgress)) }
        set {
            liftProgress = newValue.first
            hoverProgress = newValue.second.first
            pressProgress = newValue.second.second
        }
    }

    private var paperTopY: CGFloat { PaperCanvasMetrics.topInset }
    private var pinholeY: CGFloat { PaperCanvasMetrics.topInset + 8.0 }

    var body: some View {
        let positiveLift = max(0, liftProgress)
        let clampedLift = max(0, min(1.25, positiveLift))

        ZStack(alignment: .top) {
            // 1. Paper-plane shadows + pinhole impression (masked cleanly to paper region y >= paperTopY)
            ZStack(alignment: .top) {
                photographicPaperShadow(lift: liftProgress, positiveLift: clampedLift)
                pinholeImpression(lift: clampedLift)
            }
            .frame(width: PushPinView.canvasWidth, height: PushPinView.canvasHeight, alignment: .top)
            .mask(
                VStack(spacing: 0) {
                    Color.clear.frame(height: paperTopY)
                    Color.black
                }
            )
            .allowsHitTesting(false)

            // 2. Continuously interpolated 3D PBR push-pin body + emerging brushed-steel needle
            pinVisual3D(lift: liftProgress, positiveLift: clampedLift)
                .frame(width: PushPinView.canvasWidth, height: PushPinView.canvasHeight, alignment: .top)
        }
    }

    private func pinholeImpression(lift: CGFloat) -> some View {
        let dark = (colorScheme == .dark)
        let pinholeOpacity = 0.16 + 0.79 * min(1.0, lift)
        return ZStack {
            Ellipse()
                .fill(Color.white.opacity(dark ? 0.12 : 0.60))
                .frame(width: 3.6, height: 2.3)
                .offset(x: 0.45, y: pinholeY - 0.6)

            Ellipse()
                .fill(Color.black.opacity(dark ? 0.78 : 0.46))
                .frame(width: 2.5, height: 1.6)
                .offset(x: 0.0, y: pinholeY - 0.9)
        }
        .opacity(Double(pinholeOpacity))
    }

    private func photographicPaperShadow(lift: CGFloat, positiveLift: CGFloat) -> some View {
        let dark = (colorScheme == .dark)
        let contactAlpha = max(0.0, 1.0 - positiveLift * 1.35)
        let stemWidth = max(2.0, 4.4 - positiveLift * 2.1)
        let crownOpacity = dark
            ? max(0.16, 0.34 - Double(positiveLift) * 0.09)
            : max(0.07, 0.15 - Double(positiveLift) * 0.04)

        return ZStack(alignment: .top) {
            // Flange contact occlusion (fades out smoothly as pin lifts off paper)
            Ellipse()
                .fill(Color.black.opacity(dark ? 0.56 : 0.28))
                .frame(width: 12.0 + positiveLift * 2.0, height: 6.4 + positiveLift * 1.0)
                .offset(x: 0.9 + positiveLift * 0.8, y: pinholeY - 3.0 + positiveLift * 0.8)
                .blur(radius: 1.1 + positiveLift * 1.4)
                .opacity(Double(contactAlpha))

            // Stem / emerging needle shadow
            Capsule()
                .fill(
                    LinearGradient(
                        colors: [
                            Color.black.opacity(dark ? 0.32 : 0.15),
                            Color.black.opacity(dark ? 0.08 : 0.035)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: stemWidth, height: 11.5 + positiveLift * 7.8)
                .rotationEffect(.degrees(-44))
                .offset(
                    x: 4.8 + positiveLift * 3.2,
                    y: pinholeY - 1.4 + positiveLift * 2.6
                )
                .blur(radius: 1.7 + positiveLift * 1.4)

            // Crown directional cast shadow
            Ellipse()
                .fill(Color.black.opacity(crownOpacity))
                .frame(
                    width: 16.0 + positiveLift * 3.2,
                    height: 11.4 + positiveLift * 1.6
                )
                .rotationEffect(.degrees(16))
                .offset(
                    x: 9.0 + lift * 5.2,
                    y: pinholeY + 3.0 + lift * 5.2
                )
                .blur(radius: 3.3 + positiveLift * 2.5)

            // Soft outer penumbra
            Ellipse()
                .fill(Color.black.opacity(dark ? 0.14 : 0.055))
                .frame(
                    width: 20.5 + positiveLift * 3.8,
                    height: 14.0 + positiveLift * 1.8
                )
                .rotationEffect(.degrees(16))
                .offset(
                    x: 10.4 + lift * 6.0,
                    y: pinholeY + 4.0 + lift * 5.8
                )
                .blur(radius: 5.8 + positiveLift * 2.2)
        }
    }

    @ViewBuilder
    private func pinVisual3D(lift: CGFloat, positiveLift: CGFloat) -> some View {
        // Seated flange base (y ≈ 38 in 56pt sprite) lands cleanly on pinholeY;
        // ~1.14x sculptural scale gives tactile hardware presence while keeping generous headroom in topInset = 48pt.
        let spriteBaseY: CGFloat = pinholeY - 38.0
        let liftOffsetX: CGFloat = -2.6 * lift
        let liftOffsetY: CGFloat = -8.2 * lift
        let scale: CGFloat = 1.14 * (1.0 - 0.035 * pressProgress) * (1.0 + 0.038 * hoverProgress) * (1.0 + 0.032 * positiveLift)
        let tilt2D: Double = Double(10.5 * lift) - Double(2.0 * hoverProgress)
        let tilt3D: Double = Double(13.5 * positiveLift) + Double(7.2 * hoverProgress)
        let needleRevealOpacity = Double(max(0.0, min(1.0, positiveLift * 2.2)))

        if let sprites = PushPinPBRSpriteCache.sprites(for: tint) {
            ZStack(alignment: .top) {
                // Emerging brushed-steel needle (clipped cleanly at the pinhole plane so it slides out of the paper!)
                if needleRevealOpacity > 0.005 {
                    Image(nsImage: sprites.needle)
                        .interpolation(.high)
                        .frame(
                            width: PushPinPBRSpriteCache.spritePointSize.width,
                            height: PushPinPBRSpriteCache.spritePointSize.height
                        )
                        .offset(x: liftOffsetX, y: spriteBaseY + liftOffsetY)
                        .scaleEffect(scale, anchor: UnitPoint(x: 0.5, y: 0.62))
                        .rotationEffect(.degrees(tilt2D), anchor: UnitPoint(x: 0.5, y: 0.68))
                        .rotation3DEffect(
                            .degrees(tilt3D),
                            axis: (x: 0.74, y: -0.44, z: 0.14),
                            anchor: UnitPoint(x: 0.5, y: 0.56),
                            perspective: 0.45
                        )
                        .opacity(needleRevealOpacity)
                        .mask(
                            VStack(spacing: 0) {
                                Color.black.frame(height: pinholeY + 1.5)
                                Color.clear
                            }
                        )
                }

                // Lathe-turned 3D metal flange + clearcoat lacquer crown
                Image(nsImage: sprites.body)
                    .interpolation(.high)
                    .frame(
                        width: PushPinPBRSpriteCache.spritePointSize.width,
                        height: PushPinPBRSpriteCache.spritePointSize.height
                    )
                    .offset(x: liftOffsetX, y: spriteBaseY + liftOffsetY)
                    .scaleEffect(scale, anchor: UnitPoint(x: 0.5, y: 0.62))
                    .rotationEffect(.degrees(tilt2D), anchor: UnitPoint(x: 0.5, y: 0.68))
                    .rotation3DEffect(
                        .degrees(tilt3D),
                        axis: (x: 0.74, y: -0.44, z: 0.14),
                        anchor: UnitPoint(x: 0.5, y: 0.56),
                        perspective: 0.45
                    )
                    .brightness(Double(0.035 * hoverProgress))
            }
        } else {
            headlessFallbackPin(lift: lift, positiveLift: positiveLift)
        }
    }

    private func headlessFallbackPin(lift: CGFloat, positiveLift: CGFloat) -> some View {
        let palette = tint.pinPalette
        return ZStack(alignment: .top) {
            Rectangle()
                .fill(Color(white: 0.78))
                .frame(width: 1.5, height: 8)
                .offset(y: pinholeY - 2)
                .opacity(Double(min(1.0, positiveLift * 2.0)))
            Ellipse()
                .fill(palette.midtone)
                .frame(width: 16, height: 13.5)
                .overlay(
                    Ellipse()
                        .strokeBorder(Color.white.opacity(0.65), lineWidth: 0.6)
                )
                .offset(y: paperTopY - 15)
        }
        .offset(y: -5.5 * lift)
    }
}

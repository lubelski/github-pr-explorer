import CoreGraphics
import Foundation

/// Draws the app icon's artwork: white shapes on a clear background, one image per layer of
/// the Icon Composer file. `scripts/render-icon.sh` turns them into `Resources/AppIcon.icon`,
/// and the system adds the background, the rounded shape, and the glass.
///
/// The subject is a pair of inspection glasses: eyeglass frames with a small magnifying loupe
/// on a short arm that flips down in front of one eye, the kind a quality control inspector or
/// a watchmaker wears. Someone inspecting closely, which is what the app does for pull
/// requests. There are four candidates, and `shipped` is the one in the app. The file is
/// compiled on its own by `scripts/render-icon.sh`, so it uses CoreGraphics only.
///
/// Where white meets white on one layer, a thin gap is cut with the clear blend mode, so the
/// loupe stays apart from the lens behind it. Strokes are heavy, at least 40 of the 1024
/// canvas pixels, so each part still reads at 32 px.
public enum AppIconDrawing {
    /// The side of the square canvas, in pixels. Icon Composer's canvas for a Mac icon.
    public static let canvas: CGFloat = 1024

    /// The design in `Resources/AppIcon.icon`.
    public static let shipped = Design.frontWithLoupe

    public enum Design: Int, CaseIterable, Sendable {
        /// The glasses from the front, with one loupe flipped down over the right lens. The
        /// shipped design.
        case frontWithLoupe = 1
        /// The glasses from the side, the loupe swung out in front on its arm.
        case sideWithLoupe = 2
        /// The glasses above, and their loupe below, large, with a pull request mark inside.
        case loupeShowingPullRequest = 3
        /// A close crop of one lens of the frame, with the loupe flipped down in front of it.
        case oneLensAndLoupe = 4

        public var title: String {
            switch self {
            case .frontWithLoupe: "Front view"
            case .sideWithLoupe: "Side view"
            case .loupeShowingPullRequest: "Pull request loupe"
            case .oneLensAndLoupe: "One lens close up"
            }
        }

        /// The background gradient, top color first, as sRGB components. A deep indigo, apart
        /// from the green of github-pr-watch-menubar and the teal of mac-os-agent.
        public var gradient: (top: [CGFloat], bottom: [CGFloat]) {
            ([0.40, 0.42, 0.96], [0.15, 0.12, 0.50])
        }

        /// The layers, front first, as Icon Composer lists them.
        public var layers: [Layer] {
            switch self {
            case .frontWithLoupe:
                [Layer(name: "loupe", draw: AppIconDrawing.frontLoupe),
                 Layer(name: "glasses", draw: AppIconDrawing.frontGlasses)]
            case .sideWithLoupe:
                [Layer(name: "loupe", draw: AppIconDrawing.sideLoupe),
                 Layer(name: "glasses", draw: AppIconDrawing.sideGlasses)]
            case .loupeShowingPullRequest:
                [Layer(name: "mark", draw: { AppIconDrawing.pullRequestMark(in: $0, center: AppIconDrawing.bigLoupeCenter, size: 236, weight: 1.45) }),
                 Layer(name: "loupe", draw: AppIconDrawing.bigLoupe),
                 Layer(name: "glasses", draw: AppIconDrawing.smallGlasses)]
            case .oneLensAndLoupe:
                [Layer(name: "loupe", draw: AppIconDrawing.cropLoupe),
                 Layer(name: "lens", draw: AppIconDrawing.croppedLens)]
            }
        }
    }

    /// One layer of the icon: a name for its image, and a routine that draws it in white on a
    /// clear, canvas-sized context with y pointing up.
    public struct Layer: Sendable {
        public let name: String
        public let draw: @Sendable (CGContext) -> Void
    }

    static let white = CGColor(red: 1, green: 1, blue: 1, alpha: 1)

    // MARK: Shared parts

    static func circle(_ c: CGPoint, _ r: CGFloat) -> CGRect {
        CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
    }

    static func begin(_ context: CGContext, width: CGFloat) {
        context.setFillColor(white)
        context.setStrokeColor(white)
        context.setLineWidth(width)
        context.setLineCap(.round)
        context.setLineJoin(.round)
    }

    /// Clears a disc, to cut a gap where a part in front crosses a part behind it on one layer.
    static func clear(_ context: CGContext, _ c: CGPoint, _ r: CGFloat) {
        context.saveGState()
        context.setBlendMode(.clear)
        context.fillEllipse(in: circle(c, r))
        context.restoreGState()
    }

    /// A loupe seen from the front: a thick ring, the barrel's rim, around its clear glass.
    static func loupeFace(in context: CGContext, center c: CGPoint, radius r: CGFloat, rim: CGFloat) {
        context.saveGState()
        context.setFillColor(white)
        context.fillEllipse(in: circle(c, r))
        context.setBlendMode(.clear)
        context.fillEllipse(in: circle(c, r - rim))
        context.restoreGState()
    }

    /// The pull request mark, drawn in a square `size` wide around `center`: the base branch
    /// as a line between two dots on the left, and on the right the head's dot with a line
    /// that rises and turns left into an arrow, toward the base. `weight` thickens the lines
    /// and dots for small sizes.
    static func pullRequestMark(in context: CGContext, center: CGPoint, size: CGFloat, weight: CGFloat) {
        let u = size / 512
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: center.x + (x - 256) * u, y: center.y + (y - 256) * u)
        }
        let line = 46 * u * weight
        let dot = 58 * u * weight
        begin(context, width: line)
        // The base branch.
        context.move(to: p(112, 70))
        context.addLine(to: p(112, 442))
        // The head: up from its dot, around the corner, and left to the arrow.
        context.move(to: p(400, 70))
        context.addLine(to: p(400, 330))
        context.addQuadCurve(to: p(300, 430), control: p(400, 430))
        context.addLine(to: p(240, 430))
        // The arrowhead.
        let head = 62 * u * max(1, weight * 0.85)
        context.move(to: CGPoint(x: p(240, 430).x + head, y: p(240, 430).y + head))
        context.addLine(to: p(240, 430))
        context.addLine(to: CGPoint(x: p(240, 430).x + head, y: p(240, 430).y - head))
        context.strokePath()
        for c in [p(112, 70), p(112, 442), p(400, 70)] {
            context.fillEllipse(in: circle(c, dot))
        }
    }

    // MARK: Design 1, the glasses from the front

    /// The lenses sit a little above the canvas's middle, so that with the loupe below and to
    /// the right the whole drawing is centered.
    static let frontLeft = CGPoint(x: 346, y: 516)
    static let frontRight = CGPoint(x: 678, y: 516)
    static let frontLensRadius: CGFloat = 140
    /// The loupe, in front of the right lens and off toward its outer lower side, so it breaks
    /// the lens's outline. About two thirds of the lens's diameter.
    static let frontLoupeCenter = CGPoint(x: 706, y: 430)
    static let frontLoupeRadius: CGFloat = 96
    /// Where the loupe's arm is hinged: on the top of the right lens's rim, toward the outside.
    static let frontHinge = CGPoint(x: 678 + 140 * cos(CGFloat.pi * 0.34), y: 516 + 140 * sin(CGFloat.pi * 0.34))

    @Sendable static func frontGlasses(_ context: CGContext) {
        let r = frontLensRadius
        begin(context, width: 70)
        context.strokeEllipse(in: circle(frontLeft, r))
        context.strokeEllipse(in: circle(frontRight, r))
        // The bridge, arching between the lenses.
        context.move(to: CGPoint(x: frontLeft.x + r - 8, y: frontLeft.y + 44))
        context.addQuadCurve(to: CGPoint(x: frontRight.x - r + 8, y: frontRight.y + 44),
                             control: CGPoint(x: 512, y: frontLeft.y + 112))
        // The temples' ends, out to each side.
        context.move(to: CGPoint(x: frontLeft.x - r, y: frontLeft.y + 64))
        context.addLine(to: CGPoint(x: 200, y: frontLeft.y + 88))
        context.move(to: CGPoint(x: frontRight.x + r, y: frontRight.y + 64))
        context.addLine(to: CGPoint(x: 824, y: frontRight.y + 88))
        context.strokePath()
        // A gap around the loupe and its arm, which sit in front.
        clear(context, frontLoupeCenter, frontLoupeRadius + 20)
        context.saveGState()
        context.setBlendMode(.clear)
        context.setLineWidth(40 + 36)
        context.move(to: frontLoupeCenter)
        context.addLine(to: frontHinge)
        context.strokePath()
        context.restoreGState()
    }

    @Sendable static func frontLoupe(_ context: CGContext) {
        loupeFace(in: context, center: frontLoupeCenter, radius: frontLoupeRadius, rim: 58)
        // The arm, from the barrel up to the hinge on the frame.
        begin(context, width: 40)
        let a = atan2(frontHinge.y - frontLoupeCenter.y, frontHinge.x - frontLoupeCenter.x)
        context.move(to: CGPoint(x: frontLoupeCenter.x + (frontLoupeRadius - 10) * cos(a),
                                 y: frontLoupeCenter.y + (frontLoupeRadius - 10) * sin(a)))
        context.addLine(to: frontHinge)
        context.strokePath()
        // The hinge, a knuckle on the rim.
        context.fillEllipse(in: circle(frontHinge, 44))
    }

    // MARK: Design 2, the glasses from the side

    /// The front of the frame, seen edge on, and where the loupe's arm is hinged on its top.
    static let sideFrameX: CGFloat = 400
    static let sideHinge = CGPoint(x: 400, y: 676)

    @Sendable static func sideGlasses(_ context: CGContext) {
        begin(context, width: 70)
        // The lens, edge on: a tall narrow rim.
        context.strokeEllipse(in: CGRect(x: sideFrameX - 52, y: 340, width: 104, height: 300))
        // The temple, back to the ear, and its hook down behind it.
        context.move(to: CGPoint(x: sideFrameX + 52, y: 590))
        context.addLine(to: CGPoint(x: 700, y: 590))
        context.addQuadCurve(to: CGPoint(x: 820, y: 410), control: CGPoint(x: 820, y: 590))
        context.strokePath()
    }

    @Sendable static func sideLoupe(_ context: CGContext) {
        begin(context, width: 52)
        // The arm, from the hinge on the frame's top, forward and down to the barrel.
        context.move(to: sideHinge)
        context.addLine(to: CGPoint(x: 250, y: 676))
        context.addLine(to: CGPoint(x: 250, y: 560))
        context.strokePath()
        // The barrel, a short tube pointing at the eye, flaring to a wide front rim.
        let barrel = CGMutablePath()
        barrel.move(to: CGPoint(x: 330, y: 440))
        barrel.addLine(to: CGPoint(x: 330, y: 530))
        barrel.addLine(to: CGPoint(x: 220, y: 556))
        barrel.addLine(to: CGPoint(x: 220, y: 414))
        barrel.closeSubpath()
        context.addPath(barrel)
        context.fillPath()
        // Its front rim, a lens seen edge on, like the frame's.
        context.addPath(CGPath(roundedRect: CGRect(x: 176, y: 380, width: 52, height: 210), cornerWidth: 26, cornerHeight: 40, transform: nil))
        context.fillPath()
        context.fillEllipse(in: circle(sideHinge, 36))
    }

    // MARK: Design 3, the loupe on a pull request

    static let smallLeft = CGPoint(x: 360, y: 724)
    static let smallRight = CGPoint(x: 600, y: 724)
    static let smallLensRadius: CGFloat = 92
    static let bigLoupeCenter = CGPoint(x: 560, y: 392)
    static let bigLoupeRadius: CGFloat = 188

    @Sendable static func smallGlasses(_ context: CGContext) {
        let r = smallLensRadius
        begin(context, width: 64)
        context.strokeEllipse(in: circle(smallLeft, r))
        context.strokeEllipse(in: circle(smallRight, r))
        context.move(to: CGPoint(x: smallLeft.x + r - 4, y: smallLeft.y + 24))
        context.addQuadCurve(to: CGPoint(x: smallRight.x - r + 4, y: smallRight.y + 24),
                             control: CGPoint(x: (smallLeft.x + smallRight.x) / 2, y: smallLeft.y + 84))
        context.move(to: CGPoint(x: smallLeft.x - r, y: smallLeft.y + 40))
        context.addLine(to: CGPoint(x: 200, y: smallLeft.y + 64))
        context.move(to: CGPoint(x: smallRight.x + r, y: smallRight.y + 40))
        context.addLine(to: CGPoint(x: 820, y: smallRight.y + 64))
        context.strokePath()
    }

    @Sendable static func bigLoupe(_ context: CGContext) {
        begin(context, width: 66)
        context.strokeEllipse(in: circle(bigLoupeCenter, bigLoupeRadius))
        // The arm, from the top of the loupe's rim up to the right lens, where it is hinged.
        let top = CGPoint(x: bigLoupeCenter.x + 40, y: bigLoupeCenter.y + bigLoupeRadius + 20)
        context.setLineWidth(52)
        context.move(to: top)
        context.addLine(to: CGPoint(x: smallRight.x + 10, y: smallRight.y - smallLensRadius - 4))
        context.strokePath()
    }

    // MARK: Design 4, one lens up close, with the loupe in front

    static let cropLensCenter = CGPoint(x: 480, y: 480)
    static let cropLensRadius: CGFloat = 236
    static let cropLoupeCenter = CGPoint(x: 590, y: 380)
    static let cropLoupeRadius: CGFloat = 150
    /// Where the loupe's arm is hinged: on the lens's rim, up and to the outside.
    static let cropHinge = CGPoint(x: 480 + 236 * cos(CGFloat.pi / 4), y: 480 + 236 * sin(CGFloat.pi / 4))

    @Sendable static func croppedLens(_ context: CGContext) {
        let c = cropLensCenter, r = cropLensRadius
        begin(context, width: 80)
        context.strokeEllipse(in: circle(c, r))
        // The bridge, leaving the lens to the left, toward the other eye.
        context.move(to: CGPoint(x: c.x - r * 0.92, y: c.y + r * 0.4))
        context.addLine(to: CGPoint(x: 206, y: c.y + r * 0.5))
        // The temple's end, to the right.
        context.move(to: CGPoint(x: c.x + r * 0.96, y: c.y + r * 0.3))
        context.addLine(to: CGPoint(x: 820, y: c.y + r * 0.42))
        context.strokePath()
        // A gap around the loupe and its arm, which sit in front.
        clear(context, cropLoupeCenter, cropLoupeRadius + 34)
        context.saveGState()
        context.setBlendMode(.clear)
        context.setLineWidth(52 + 64)
        context.move(to: cropLoupeCenter)
        context.addLine(to: cropHinge)
        context.strokePath()
        context.restoreGState()
    }

    @Sendable static func cropLoupe(_ context: CGContext) {
        loupeFace(in: context, center: cropLoupeCenter, radius: cropLoupeRadius, rim: 70)
        // The arm, from the barrel up to the hinge on the lens's rim.
        begin(context, width: 52)
        let a = atan2(cropHinge.y - cropLoupeCenter.y, cropHinge.x - cropLoupeCenter.x)
        context.move(to: CGPoint(x: cropLoupeCenter.x + (cropLoupeRadius - 10) * cos(a),
                                 y: cropLoupeCenter.y + (cropLoupeRadius - 10) * sin(a)))
        context.addLine(to: cropHinge)
        context.strokePath()
        context.fillEllipse(in: circle(cropHinge, 58))
    }

    // MARK: Output

    /// Draws one layer on a clear canvas.
    public static func image(of layer: Layer) -> CGImage? {
        let size = Int(canvas)
        guard let context = CGContext(
            data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        layer.draw(context)
        return context.makeImage()
    }

    /// The Icon Composer file's `icon.json` for a design, naming each layer's image as
    /// `<name>.png`.
    public static func iconJSON(for design: Design) -> String {
        func color(_ c: [CGFloat]) -> String {
            "srgb:" + (c + [1]).map { String(format: "%.5f", Double($0)) }.joined(separator: ",")
        }
        let layers = design.layers.map {
            """
                    {
                      "image-name" : "\($0.name).png",
                      "name" : "\($0.name)"
                    }
            """
        }.joined(separator: ",\n")
        return """
        {
          "fill" : {
            "linear-gradient" : [
              "\(color(design.gradient.top))",
              "\(color(design.gradient.bottom))"
            ]
          },
          "groups" : [
            {
              "layers" : [
        \(layers)
              ],
              "shadow" : {
                "kind" : "neutral",
                "opacity" : 0.5
              },
              "translucency" : {
                "enabled" : false,
                "value" : 0.5
              }
            }
          ],
          "supported-platforms" : {
            "squares" : [
              "macOS"
            ]
          }
        }

        """
    }
}

import CoreGraphics
import simd

/// Where a point of the photo ends up once it's turned, straightened, cropped
/// and framed, and back: what's held on the photo as it's shown is kept as a
/// place in the photo itself, so a new crop doesn't move it.
///
/// Points go from 0 to 1, from the top left. The steps are the darkroom's.
public struct Placement: Equatable, Sendable {
    /// How far a perspective at 100 pulls a side, of its length.
    public static let furthestTilt = 0.22
    /// The frame's widest, of the photo's long side.
    public static let widestFrame = 0.25

    private var onward = matrix_identity_double3x3
    private var back = matrix_identity_double3x3
    /// What the frame goes around, of all that's shown.
    private var inside = Crop.whole

    /// - Parameter aspect: the photo's width over its height, standing upright.
    public init(_ edits: Edits, aspect: Double) {
        // In units of the photo's height, up to the end.
        var size = SIMD2(aspect, 1.0)
        onward = Self.scale(size)
        if let layer = edits[.crop], !layer.isHidden {
            for _ in 0..<layer.crop.turns {
                // With the clock: the left goes to the top, the top to the right.
                onward = double3x3(rows: [SIMD3(0, -1, size.y), SIMD3(1, 0, 0), SIMD3(0, 0, 1)]) * onward
                size = SIMD2(size.y, size.x)
            }
            let tilt = layer.amount(.vertical) * Self.furthestTilt * size.x, swing = layer.amount(.horizontal) * Self.furthestTilt * size.y
            if tilt != 0 || swing != 0 {
                onward = Self.corners(topLeft: SIMD2(-max(tilt, 0), -max(-swing, 0)), topRight: SIMD2(size.x + max(tilt, 0), -max(swing, 0)),
                                      bottomRight: SIMD2(size.x + max(-tilt, 0), size.y + max(swing, 0)), bottomLeft: SIMD2(-max(-tilt, 0), size.y + max(-swing, 0)))
                    * Self.scale(1 / size) * onward
            }
            let angle = layer[.straighten] * .pi / 180
            if angle != 0 {
                let c = cos(angle), s = sin(angle), grown = max((size.x * abs(c) + size.y * abs(s)) / size.x, (size.x * abs(s) + size.y * abs(c)) / size.y)
                onward = Self.move(size / 2) * double3x3(rows: [SIMD3(c, -s, 0) * grown, SIMD3(s, c, 0) * grown, SIMD3(0, 0, 1)]) * Self.move(-size / 2) * onward
            }
            let rect = layer.crop.rect
            onward = Self.move(SIMD2(-rect.minX, -rect.minY) * size) * onward
            size *= SIMD2(rect.width, rect.height)
        }
        if let layer = edits[.frame], !layer.isHidden, layer.choice > 0 {
            let width = size.max() * layer.amount(.width) * Self.widestFrame
            onward = Self.move(SIMD2(width, width)) * onward
            inside = CGRect(x: width / (size.x + 2 * width), y: width / (size.y + 2 * width), width: size.x / (size.x + 2 * width), height: size.y / (size.y + 2 * width))
            size += 2 * width
        }
        onward = Self.scale(1 / size) * onward
        back = onward.inverse
    }

    /// Where a point of the photo is shown: past 0 or 1 when it's cut away.
    public func shown(_ point: CGPoint) -> CGPoint { Self.apply(onward, point) }
    /// Which point of the photo is shown there.
    public func photo(_ point: CGPoint) -> CGPoint { Self.apply(back, point) }

    /// The same, and `nil` over the frame or past the picture: the photo may go
    /// on under there, cut away, but it isn't what's seen.
    public func seen(at point: CGPoint) -> CGPoint? { inside.contains(point) ? photo(point) : nil }

    private static func apply(_ matrix: double3x3, _ point: CGPoint) -> CGPoint {
        let to = matrix * SIMD3(point.x, point.y, 1)
        return CGPoint(x: to.x / to.z, y: to.y / to.z)
    }

    private static func scale(_ by: SIMD2<Double>) -> double3x3 { double3x3(diagonal: SIMD3(by.x, by.y, 1)) }
    private static func move(_ by: SIMD2<Double>) -> double3x3 { double3x3(rows: [SIMD3(1, 0, by.x), SIMD3(0, 1, by.y), SIMD3(0, 0, 1)]) }

    /// From a square of 1 to any four corners, as perspective does it.
    private static func corners(topLeft a: SIMD2<Double>, topRight b: SIMD2<Double>, bottomRight c: SIMD2<Double>, bottomLeft d: SIMD2<Double>) -> double3x3 {
        let one = b - c, two = d - c, sum = a - b + c - d, whole = one.x * two.y - two.x * one.y
        let g = (sum.x * two.y - two.x * sum.y) / whole, h = (one.x * sum.y - sum.x * one.y) / whole
        return double3x3(rows: [SIMD3(b.x - a.x + g * b.x, d.x - a.x + h * d.x, a.x), SIMD3(b.y - a.y + g * b.y, d.y - a.y + h * d.y, a.y), SIMD3(g, h, 1)])
    }
}

import CoreImage
import TsubomiCore

/// Draws masks as grey pictures: white where the layer applies.
///
/// Painting only ever lightens and erasing only darkens, to the brush's
/// strength and no further, so going over a place twice in a stroke does
/// nothing more, and a stroke that grew can be drawn over itself.
struct MaskPainter {
    /// On the long side. A brush's edge is soft, so it needn't be the photo's.
    static let side: CGFloat = 1536
    /// Between dabs, of their radius.
    private static let spacing: CGFloat = 0.2

    private struct Drawn {
        var strokes: [Stroke]
        var canvas: CGContext
    }

    private struct Key: Hashable { var layer: Layer.ID, isOverAll: Bool }
    private var drawn: [Key: Drawn] = [:]

    mutating func forget() { drawn = [:] }

    /// Over a photo standing at the origin.
    ///
    /// The strokes don't know what shapes are under them, so those can be
    /// dragged about without drawing them again.
    mutating func mask(for layer: Layer, of photo: CGSize, over extent: CGRect) -> CIImage? {
        guard !layer.mask.shapes.isEmpty else { return strokes(of: layer, isOverAll: false, photo, extent) }
        let under = Kernels.shared.mask(layer.mask.shapes, over: extent)
        guard let under, !layer.mask.strokes.isEmpty, let least = strokes(of: layer, isOverAll: false, photo, extent), let most = strokes(of: layer, isOverAll: true, photo, extent) else { return under }
        return Kernels.shared.painted(under, least: least, most: most)
    }

    /// Over nothing, or over a layer that's everywhere. The canvas goes by the
    /// file's size and not by `extent`, or a preview and a close-up a pixel
    /// apart would each start it over.
    private mutating func strokes(of layer: Layer, isOverAll: Bool, _ photo: CGSize, _ extent: CGRect) -> CIImage? {
        let key = Key(layer: layer.id, isOverAll: isOverAll), strokes = layer.mask.strokes
        let scale = Self.side / max(photo.width, photo.height)
        let width = max(1, Int((photo.width * scale).rounded())), height = max(1, Int((photo.height * scale).rounded()))
        var kept = drawn[key]
        if kept?.canvas.width != width || kept?.canvas.height != height || !Self.goesOn(from: kept?.strokes ?? [], to: strokes) { kept = nil }
        guard var kept = kept ?? Self.blank(width, height, isOverAll ? 1 : 0) else { return nil }
        for (index, stroke) in strokes.enumerated() where index >= kept.strokes.count || stroke != kept.strokes[index] {
            let done = index < kept.strokes.count ? kept.strokes[index].points.count : 0
            Self.draw(stroke, from: max(0, done - 1), on: kept.canvas)
        }
        kept.strokes = strokes
        drawn[key] = kept
        guard let image = kept.canvas.makeImage() else { return nil }
        return CIImage(cgImage: image)
            .transformed(by: CGAffineTransform(scaleX: extent.width / CGFloat(width), y: extent.height / CGFloat(height)))
            .clampedToExtent().cropped(to: extent)
    }

    /// The same strokes, with more at the end or the last one longer.
    private static func goesOn(from old: [Stroke], to new: [Stroke]) -> Bool {
        guard let last = old.last else { return true }
        guard new.count >= old.count, new.prefix(old.count - 1) == old.dropLast() else { return false }
        var grown = new[old.count - 1]
        guard grown.points.starts(with: last.points) else { return false }
        grown.points = last.points
        return grown == last
    }

    private static func blank(_ width: Int, _ height: Int, _ grey: CGFloat) -> Drawn? {
        guard let canvas = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                     space: CGColorSpace(name: CGColorSpace.linearGray)!, bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        canvas.setFillColor(gray: grey, alpha: 1)
        canvas.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return Drawn(strokes: [], canvas: canvas)
    }

    private static func draw(_ stroke: Stroke, from start: Int, on canvas: CGContext) {
        let size = CGSize(width: canvas.width, height: canvas.height)
        let radius = max(1, stroke.radius * max(size.width, size.height))
        // Falls off as an S and not a line, or its edge shows as a ring.
        let stops: [CGFloat] = [0, 0.25, 0.5, 0.75, 1], inner = min(1 - stroke.softness, 0.97)
        let colors = stops.map { stop in
            let left = 1 - stop * stop * (3 - 2 * stop)
            return CGColor(gray: stroke.isErasing ? 1 - left * stroke.strength : left * stroke.strength, alpha: 1)
        }
        guard let dab = CGGradient(colorsSpace: canvas.colorSpace, colors: colors as CFArray, locations: stops.map { inner + $0 * (1 - inner) }) else { return }
        canvas.setBlendMode(stroke.isErasing ? .darken : .lighten)
        var last: CGPoint?
        for point in stroke.points.dropFirst(start).map({ CGPoint(x: $0.x * size.width, y: (1 - $0.y) * size.height) }) {
            let from = last ?? point
            let steps = max(1, Int((hypot(point.x - from.x, point.y - from.y) / (radius * spacing)).rounded(.up)))
            for step in 1...steps {
                let t = CGFloat(step) / CGFloat(steps)
                let center = CGPoint(x: from.x + (point.x - from.x) * t, y: from.y + (point.y - from.y) * t)
                canvas.drawRadialGradient(dab, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
            }
            last = point
        }
    }
}

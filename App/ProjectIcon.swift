import AppKit

/// A project's own icon: the edited photo, with the app's on a corner to tell
/// it from a photo.
///
/// It's set on the file, as by pasting one in its Info window, since the
/// Finder leaves apps' own thumbnails off until they're turned on in System
/// Settings.
enum ProjectIcon {
    /// In pixels: macOS makes the smaller ones from it. The next size up would
    /// weigh more than the preview.
    private nonisolated static let side: CGFloat = 512

    static func of(_ picture: Data) async -> CGImage? {
        var whole = CGRect(x: 0, y: 0, width: side / 2, height: side / 2)
        guard let badge = NSApp.applicationIconImage.cgImage(forProposedRect: &whole, context: nil, hints: nil) else { return nil }
        return await draw(picture, badge)
    }

    @concurrent private nonisolated static func draw(_ picture: Data, _ badge: CGImage) async -> CGImage? {
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: side * 2] as CFDictionary
        guard let source = CGImageSourceCreateWithData(picture as CFData, nil), let photo = CGImageSourceCreateThumbnailAtIndex(source, 0, options),
              let canvas = CGContext(data: nil, width: Int(side), height: Int(side), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.displayP3)!,
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        canvas.interpolationQuality = .high
        // Room for the shadow, and for the badge to come out of the corner.
        let margin = side * 0.05, scale = (side - margin * 2) / CGFloat(max(photo.width, photo.height)), size = CGSize(width: CGFloat(photo.width) * scale, height: CGFloat(photo.height) * scale)
        let frame = CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height)
        let corners = CGPath(roundedRect: frame, cornerWidth: side * 0.02, cornerHeight: side * 0.02, transform: nil)
        canvas.saveGState()
        canvas.setShadow(offset: CGSize(width: 0, height: -side * 0.008), blur: side * 0.025, color: CGColor(gray: 0, alpha: 0.4))
        canvas.addPath(corners)
        canvas.setFillColor(CGColor(gray: 0.5, alpha: 1))
        canvas.fillPath()
        canvas.restoreGState()
        canvas.saveGState()
        canvas.addPath(corners)
        canvas.clip()
        canvas.draw(photo, in: frame)
        canvas.restoreGState()
        // Of the photo's shorter side, so it doesn't hide a wide one.
        let width = min(side * 0.38, min(size.width, size.height) * 0.7)
        canvas.draw(badge, in: CGRect(x: frame.maxX + margin - width, y: frame.minY - margin, width: width, height: width))
        return canvas.makeImage()
    }
}

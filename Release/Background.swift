import SwiftUI

// The disk image's background: ginkgo leaves fallen along the bottom, a few
// still in the air, and an arrow from Tsubomi to Applications. Compiled and
// run by make-dmg.sh, which places the icons on the same grid.
//
//     Background <leaf.svg> <out.png> <scale>

private struct Page: View {
    static let size = CGSize(width: 640, height: 380)
    static let iconY = 150.0
    static let paper = Color(red: 0xEF / 255, green: 0xEA / 255, blue: 0xDC / 255)
    /// The icon's own two.
    static let light = Color(.displayP3, red: 0.965, green: 0.781, blue: 0.273), dark = Color(.displayP3, red: 0.842, green: 0.497, blue: 0.180)

    struct Fallen { var x, y, side, angle, depth: Double }
    let leaf: Image

    /// The same ones each time: a new release isn't a new page.
    static let leaves: [Fallen] = {
        var state: UInt64 = 0x7375626F6D69
        func random(_ range: ClosedRange<Double>) -> Double {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return range.lowerBound + Double(state >> 33) / Double(1 << 31) * (range.upperBound - range.lowerBound)
        }
        var all: [Fallen] = []
        // On the ground, the further ones first: higher, smaller and paler.
        for (count, y, side, depth) in [(17, 316.0, 26.0, 0.45), (14, 340, 36, 0.7), (12, 368, 48, 1)] {
            let room = (size.width + 40) / Double(count)
            for i in 0..<count {
                let x = (Double(i) + random(0.1...0.9)) * room - 20
                all.append(Fallen(x: x, y: y + random(-9...9), side: side * random(0.85...1.15), angle: random(0...360), depth: depth))
            }
        }
        // In the air, clear of the two icons.
        for (x, y, side) in [(58.0, 62.0, 20.0), (322, 58, 16), (586, 84, 22), (276, 246, 18), (398, 262, 22), (36, 226, 16), (606, 236, 17)] {
            all.append(Fallen(x: x, y: y, side: side, angle: random(0...360), depth: 0.6))
        }
        return all
    }()

    var body: some View {
        ZStack(alignment: .topLeading) {
            Self.paper
            ForEach(Array(Self.leaves.enumerated()), id: \.offset) { _, fallen in
                LinearGradient(colors: [Self.light, Self.dark], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .mask { leaf.resizable().scaledToFit() }
                    .frame(width: fallen.side, height: fallen.side)
                    .rotationEffect(.degrees(fallen.angle))
                    .shadow(color: .black.opacity(0.14), radius: fallen.side * 0.05, y: fallen.side * 0.04)
                    .opacity(fallen.depth)
                    .position(x: fallen.x, y: fallen.y)
            }
            Path { path in
                path.move(to: CGPoint(x: 0, y: 9)); path.addLine(to: CGPoint(x: 44, y: 9))
                path.move(to: CGPoint(x: 35, y: 0)); path.addLine(to: CGPoint(x: 44, y: 9)); path.addLine(to: CGPoint(x: 35, y: 18))
            }
            .stroke(Self.dark.opacity(0.8), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            .frame(width: 44, height: 18)
            .position(x: Self.size.width / 2, y: Self.iconY)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .clipped()
    }
}

@main
struct Background {
    @MainActor static func main() throws {
        let args = CommandLine.arguments
        guard args.count == 4, let leaf = NSImage(contentsOfFile: args[1]), let scale = Double(args[3]) else {
            FileHandle.standardError.write(Data("usage: Background <leaf.svg> <out.png> <scale>\n".utf8))
            exit(2)
        }
        let renderer = ImageRenderer(content: Page(leaf: Image(nsImage: leaf)))
        renderer.scale = scale
        guard let image = renderer.cgImage else { exit(1) }
        let rep = NSBitmapImageRep(cgImage: image)
        // Finder sizes the background by its DPI: 72 for 1x, 144 for 2x.
        rep.size = Page.size
        try rep.representation(using: .png, properties: [:])!.write(to: URL(filePath: args[2]))
    }
}

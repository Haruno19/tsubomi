import SwiftUI
import TsubomiCore

enum Tune {
    static let open = Animation.spring(response: 0.3, dampingFraction: 0.9)
    static let hover = Animation.easeOut(duration: 0.1)
    static let background = Animation.smooth(duration: 0.3)

    /// A held arrow, or a few presses in a row, are one undo.
    static let sameTouch: TimeInterval = 0.8
    static let noticeStays = Duration.seconds(5)
    static let tintPause = Duration.seconds(2)
    /// With Shift an arrow goes this many steps.
    static let bigStep = 10.0
    /// Of a curve, from black to white.
    static let toneStep = 0.01

    static let window = CGSize(width: 1240, height: 800)
    static let leastWindow = CGSize(width: 860, height: 560)
    static let layersWidth: CGFloat = 212
    static let settingsWidth: CGFloat = 256
    /// What a setting is dragged along: the panel without its edges and the row's.
    static let settingLine: CGFloat = settingsWidth - 2 * (8 + 10)
    static let filmRow: CGFloat = 26
    static let layerHeight: CGFloat = 44
    static let layersInset: CGFloat = 8
    /// How far a layer is pushed aside before letting go does something, and
    /// how far two fingers go before it's known which way they're going.
    static let pushReach: CGFloat = 64
    static let leastPush: CGFloat = 3
    /// How far three fingers go to choose another setting, in points on the
    /// trackpad: about a centimeter. And how long after them a scroll is still
    /// taken for the last two being lifted.
    static let flickReach = 28.0
    static let flickPause: TimeInterval = 0.15
    /// Of the dots a hidden layer's mark is made of: from one to the next, and
    /// how much of that each fills. Any finer, and on a screen that isn't
    /// Retina they run together.
    static let dotPitch: CGFloat = 3
    static let dotSize: CGFloat = 0.72
    static let toolWidth: CGFloat = 92
    static let wheel: CGFloat = 104
    /// How near a curve's point takes hold of it.
    static let pointReach: CGFloat = 13
    /// What marks the tone under the pointer on a curve, smaller than a point,
    /// and the room for its number, up to 100.
    static let toneMark: CGFloat = 6
    static let toneNumber: CGFloat = 24
    static let paneRadius: CGFloat = 16

    /// As tall as the title bar, so the traffic lights are in its middle.
    static let strip: CGFloat = 40
    /// Where the traffic lights end, and some air.
    static let pastLights: CGFloat = 84
    static let dockedTools: CGFloat = 42
    static let floatingTools: CGFloat = 62
    /// From the window's edge to the floating strip and toolbar, which go
    /// from side to side, and to the panels between them.
    static let barInset: CGFloat = 6
    static let panelInset: CGFloat = 14
    /// Around the photo when it just fits.
    static let dockedMargin: CGFloat = 24
    static let floatingMargin: CGFloat = 14

    /// How much more push it takes to leave a stop: 0.08 is an 8% pinch.
    static let stopHold: CGFloat = 0.08
    /// How much of a setting's line its zero holds, in points, and each of its
    /// marks: enough to be felt, and to be left without meaning to stop.
    static let zeroHold: CGFloat = 10
    static let markHold: CGFloat = 5
    /// The most it shrinks past all in view before it springs back.
    static let give: CGFloat = 0.1
    static let zoomStep: CGFloat = 0.25
    static let wheelNotch: CGFloat = 0.1
    /// Of zoom, for a point scrolled with ⌘.
    static let scrollZoom: CGFloat = 0.006
    /// Into a stop, and back from too small.
    static let settle = Animation.spring(response: 0.2, dampingFraction: 0.9)
    static let letGo = Animation.spring(response: 0.32, dampingFraction: 0.72)
    /// Drawn around what's in view close up, so a small move shows no edge.
    static let closeUpMargin: CGFloat = 0.08

    /// The brush on screen, in points: at 0, and how much more at 100. On
    /// screen and not on the photo, so closer means finer.
    static let leastBrush: CGFloat = 4
    static let brushReach: CGFloat = 120
    static let centerHandle: CGFloat = 22
    /// A circular mask's radius, of the photo's long side.
    static let leastCircle = 0.01
    /// How far a drag goes before it draws a mask's shape: a click that slips
    /// would leave one too small to see.
    static let leastDrag: CGFloat = 6
    /// How near a crop's corner or side takes hold of it.
    static let handleReach: CGFloat = 18
}

/// The window is all black or all white: panels follow the background, so
/// there's one thing to switch and not two.
struct Palette: Equatable {
    var isBlack = true
    var background: Color { isBlack ? Color(0x000000) : Color(0xFFFFFF) }
    var surface: Color { isBlack ? Color(0x191817) : Color(0xF8F6F2) }
    var ink: Color { isBlack ? Color(0xECE8DF) : Color(0x25221E) }
    var dim: Color { isBlack ? Color(0xA39D91) : Color(0x6F695E) }
    var faint: Color { ink.opacity(0.34) }
    var rule: Color { ink.opacity(isBlack ? 0.12 : 0.1) }
    var wash: Color { ink.opacity(isBlack ? 0.07 : 0.055) }
    var track: Color { ink.opacity(isBlack ? 0.17 : 0.14) }
    /// Of a histogram's colors: quieter than the curve over it, where all three
    /// lie on one another too.
    var hill: Double { isBlack ? 0.2 : 0.16 }
    /// Ochre. On white the lighter one couldn't be read. The same two are in
    /// the assets, for what macOS draws.
    var accent: Color { isBlack ? Color(0xD9A441) : Color(0x8F6414) }
    /// Of a curve's line. As with the accent, darker on white.
    func color(of channel: Curve.Channel) -> Color {
        switch channel {
        case .all: ink
        case .luminance: dim
        case .red: isBlack ? Color(0xE8705C) : Color(0xB23A28)
        case .green: isBlack ? Color(0x7CBF74) : Color(0x3B7A35)
        case .blue: isBlack ? Color(0x6E9CEB) : Color(0x2C5DB8)
        }
    }
}

extension Color {
    init(_ hex: UInt32) { self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255) }
}

extension EnvironmentValues {
    @Entry var palette = Palette()
}

extension Font {
    static func kanji(_ size: CGFloat) -> Font { .custom("Hiragino Mincho ProN", fixedSize: size) }
}

extension Tool {
    var symbol: String {
        switch self {
        case .raw: "camera.aperture"
        case .crop: "crop.rotate"
        case .adjust: "slider.horizontal.3"
        case .curves: "point.bottomleft.forward.to.point.topright.scurvepath"
        case .details: "triangle.lefthalf.filled"
        case .color: "paintpalette"
        case .film: "film"
        case .vignette: "smallcircle.filled.circle"
        case .frame: "square.inset.filled"
        }
    }
}

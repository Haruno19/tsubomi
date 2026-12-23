import SwiftUI

// MARK: - Tuning

enum Tune {
    static let open = Animation.spring(response: 0.3, dampingFraction: 0.9)
    static let hover = Animation.easeOut(duration: 0.1)
    static let background = Animation.smooth(duration: 0.3)
    /// A held arrow, or a few presses in a row, are one undo.
    static let sameTouch: TimeInterval = 0.8
    static let usualGrain = 25.0

    static let window = CGSize(width: 1240, height: 800)
    static let layersWidth: CGFloat = 212
    static let settingsWidth: CGFloat = 256
    static let layerHeight: CGFloat = 44
    static let toolWidth: CGFloat = 92
    /// As tall as the title bar, so the traffic lights are in its middle.
    static let strip: CGFloat = 40
    /// Floating, it's a thinner card around them.
    static let stripInset: CGFloat = 6
    /// Where the traffic lights end, and some air.
    static let pastLights: CGFloat = 84
    static let panelInset: CGFloat = 14
    static let floatingTools: CGFloat = 62
    /// Around the photo when it just fits.
    static let margin: CGFloat = 24
    static let floatingMargin: CGFloat = 14

    /// How much more push it takes to leave a stop: 0.08 is an 8% pinch.
    static let stopHold: CGFloat = 0.08
    /// The most it shrinks past all in view before it springs back.
    static let give: CGFloat = 0.1
    static let zoomStep: CGFloat = 0.25
    static let wheelNotch: CGFloat = 0.1
    /// Into a stop, and back from too small.
    static let settle = Animation.spring(response: 0.2, dampingFraction: 0.9)
    static let letGo = Animation.spring(response: 0.32, dampingFraction: 0.72)
    static let paneRadius: CGFloat = 16
    static let wheel: CGFloat = 104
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
    /// Plum blossom.
    var accent: Color { isBlack ? Color(0xE48BA2) : Color(0xB9476A) }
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

// MARK: - Pieces

/// A tool's kanji or its icon, set to look the same size.
struct Mark: View {
    let tool: Tool
    let marks: Marks
    let size: CGFloat

    var body: some View {
        switch marks {
        case .kanji: Text(tool.kanji).font(.kanji(size))
        case .icons: Image(systemName: tool.symbol).font(.system(size: size * 0.78))
        }
    }
}

/// Only its icon until the pointer is on it. `hold` is for what lasts as long as the press.
struct QuietButton: View {
    let symbol: String
    let help: String
    var isEnabled = true
    var hold: ((Bool) -> Void)?
    var action: () -> Void = {}

    var body: some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 13, weight: .medium)) }
            .buttonStyle(Quiet(hold: hold))
            .disabled(!isEnabled)
            .help(help)
            .accessibilityLabel(help)
    }

    private struct Quiet: ButtonStyle {
        let hold: ((Bool) -> Void)?
        @Environment(\.palette) private var palette
        @Environment(\.isEnabled) private var isEnabled
        @State private var isHovered = false

        func makeBody(configuration: Configuration) -> some View {
            let isLit = isEnabled && (isHovered || configuration.isPressed)
            configuration.label
                .frame(width: 30, height: 24)
                .background(isLit ? palette.wash : .clear, in: .rect(cornerRadius: 7, style: .continuous))
                .contentShape(.rect)
                .foregroundStyle(isLit ? palette.ink : palette.dim)
                .opacity(isEnabled ? 1 : 0.35)
                .onHover { inside in withAnimation(Tune.hover) { isHovered = inside } }
                .onChange(of: configuration.isPressed) { _, isPressed in hold?(isPressed) }
        }
    }
}

/// Drags something past its neighbours, all of one size.
struct Reorder: ViewModifier {
    let axis: Axis
    let pitch: CGFloat
    /// Towards the end is positive; `false` when there's nowhere to go.
    let move: (Int) -> Bool
    @State private var offset = CGFloat.zero
    @State private var moved = 0
    @State private var isDragging = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(isDragging ? 1.04 : 1)
            .offset(x: axis == .horizontal ? offset : 0, y: axis == .vertical ? offset : 0)
            .zIndex(isDragging ? 1 : 0)
            .simultaneousGesture(DragGesture(minimumDistance: 6, coordinateSpace: .global).onChanged { drag in
                let travel = axis == .horizontal ? drag.translation.width : drag.translation.height
                let steps = Int((travel / pitch).rounded()) - moved
                if steps != 0, move(steps.signum()) { moved += steps.signum() }
                // Where it can't go it gives a little and holds.
                let left = travel - CGFloat(moved) * pitch
                offset = min(max(left, -pitch * 0.6), pitch * 0.6)
                if !isDragging { withAnimation(Tune.hover) { isDragging = true } }
            }.onEnded { _ in
                withAnimation(Tune.open) {
                    offset = 0
                    isDragging = false
                }
                moved = 0
            })
    }
}

/// A setting: its name, its value, and a line to drag along. The whole row
/// drags, a double click puts it back.
struct DialRow: View {
    let model: Model
    let dial: Dial
    @Environment(\.palette) private var palette
    @State private var start: Double?
    @State private var width = CGFloat(200)

    private var value: Double { model.value(of: dial) }
    private var isFocused: Bool { model.focus == .dial(dial) }

    private func place(_ value: Double) -> CGFloat {
        CGFloat((value - dial.range.lowerBound) / (dial.range.upperBound - dial.range.lowerBound))
    }

    var body: some View {
        VStack(spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text(dial.name).foregroundStyle(isFocused ? palette.ink : palette.dim)
                Spacer()
                Text(dial.text(value)).monospacedDigit().foregroundStyle(value == dial.rest ? palette.faint : palette.ink)
            }
            .font(.system(size: 12.5, weight: isFocused ? .medium : .regular))
            GeometryReader { space in
                let zero = place(dial.range.lowerBound < 0 ? 0 : dial == .kelvin ? dial.rest : dial.range.lowerBound), at = place(value)
                ZStack(alignment: .leading) {
                    Capsule().fill(palette.track).frame(height: 2)
                    Capsule().fill(isFocused ? palette.accent : palette.dim)
                        .frame(width: abs(at - zero) * space.size.width, height: 2).offset(x: min(at, zero) * space.size.width)
                    Capsule().fill(isFocused ? palette.accent : palette.ink)
                        .frame(width: 4, height: 13).offset(x: at * (space.size.width - 4))
                }
                .frame(maxHeight: .infinity)
                .onAppear { width = space.size.width }
            }
            .frame(height: 13)
        }
        .padding(EdgeInsets(top: 8, leading: 10, bottom: 7, trailing: 10))
        .background(isFocused ? palette.wash : .clear, in: .rect(cornerRadius: 7, style: .continuous))
        .contentShape(.rect)
        .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
            if start == nil {
                model.focus = .dial(dial)
                start = value
            }
            guard drag.translation.width != 0 else { return }
            if !model.isPainting { model.touch(.dial(dial)) }
            model.set(dial, to: (start ?? value) + drag.translation.width / width * (dial.range.upperBound - dial.range.lowerBound))
        }.onEnded { _ in start = nil })
        .simultaneousGesture(TapGesture(count: 2).onEnded {
            if !model.isPainting { model.checkpoint() }
            model.set(dial, to: dial.rest)
        })
        .accessibilityElement()
        .accessibilityLabel(dial.name)
        .accessibilityValue(dial.text(value))
        .accessibilityAdjustableAction { model.set(dial, to: value + ($0 == .increment ? 1 : -1) * dial.step * 5) }
    }
}

/// Which colour, by direction, and how much of it, by how far from the middle.
struct Wheel: View {
    let model: Model
    let zone: Int
    let name: String
    var size = Tune.wheel
    @Environment(\.palette) private var palette

    private var tint: CGPoint { model.layer?.tints[zone] ?? .zero }
    private var isFocused: Bool { model.focus == .tint(zone) }

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().fill(AngularGradient(colors: Self.around, center: .center)).opacity(0.62)
                Circle().fill(RadialGradient(colors: [palette.surface, palette.surface.opacity(0)], center: .center, startRadius: 0, endRadius: size / 2))
                Circle().strokeBorder(isFocused ? palette.accent : palette.rule, lineWidth: isFocused ? 1.5 : 1)
                Circle().fill(palette.ink).strokeBorder(palette.surface, lineWidth: 2).frame(width: 12, height: 12)
                    .offset(x: tint.x * size / 2, y: -tint.y * size / 2)
            }
            .frame(width: size, height: size)
            .contentShape(.circle)
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                model.focus = .tint(zone)
                model.touch(.tint(zone))
                let x = (drag.location.x - size / 2) / (size / 2), y = -(drag.location.y - size / 2) / (size / 2)
                let reach = max(1, hypot(x, y))
                model.change { $0.tints[zone] = CGPoint(x: x / reach, y: y / reach) }
            })
            .simultaneousGesture(TapGesture(count: 2).onEnded { model.change { $0.tints[zone] = .zero } })
            Text(name).font(.system(size: 11.5)).foregroundStyle(isFocused ? palette.ink : palette.dim)
        }
        .accessibilityElement()
        .accessibilityLabel("\(name) tint")
    }

    /// Red to the right and round against the clock, as the kernel has it;
    /// gradients go with the clock.
    private static let around: [Color] = (0...12).map { Color(hue: 1 - Double($0) / 12, saturation: 0.75, brightness: 0.95) }
}

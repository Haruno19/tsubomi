import SwiftUI
import TsubomiCore

/// A tool's kanji or its icon, set to look the same size.
struct Mark: View {
    let tool: Tool
    let marks: Config.Marks
    let size: CGFloat
    /// For a layer that's hidden.
    var isDotted = false

    var body: some View { if isDotted { glyph.mask { Dots() } } else { glyph } }

    @ViewBuilder private var glyph: some View {
        switch marks {
        case .kanji: Text(tool.kanji).font(.kanji(size))
        case .icons: Image(systemName: tool.symbol).font(.system(size: size * 0.78))
        }
    }
}

/// Every other row half a step along, so that no line of a mark falls between
/// them, level or upright.
private struct Dots: View {
    var body: some View {
        Canvas { canvas, size in
            let side = Tune.dotPitch * Tune.dotSize
            var dots = Path()
            for row in 0...Int(size.height / Tune.dotPitch * 2) {
                for column in 0...Int(size.width / Tune.dotPitch) {
                    let x = (CGFloat(column) + (row.isMultiple(of: 2) ? 0 : 0.5)) * Tune.dotPitch, y = CGFloat(row) * Tune.dotPitch / 2
                    dots.addEllipse(in: CGRect(x: x - side / 2, y: y - side / 2, width: side, height: side))
                }
            }
            canvas.fill(dots, with: .color(.black))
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

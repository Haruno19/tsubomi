import SwiftUI
import TsubomiCore

/// The tools, in the order they were dragged into. ⌘1 is the first one there,
/// whichever it is.
struct Toolbar: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(model.tools.enumerated()), id: \.element) { index, tool in
                ToolButton(model: model, tool: tool, number: index + 1)
                    .modifier(Reorder(axis: .horizontal, pitch: Tune.toolWidth) { model.moveTool(tool, by: $0) })
            }
        }
    }
}

private struct ToolButton: View {
    let model: AppModel
    let tool: Tool
    let number: Int
    @Environment(\.palette) private var palette
    @State private var isHovered = false

    var body: some View {
        let isOpen = model.outline.open?.tool == tool
        HStack(spacing: 6) {
            Mark(tool: tool, marks: model.config.marks, size: 15)
            Text(tool.name).font(.system(size: 11.5, weight: isOpen ? .medium : .regular))
        }
        .foregroundStyle(isOpen ? palette.accent : isHovered ? palette.ink : palette.dim)
        .frame(width: Tune.toolWidth - 6, height: 30)
        .background(isHovered || isOpen ? palette.wash : .clear, in: .rect(cornerRadius: 8, style: .continuous))
        .overlay(alignment: .topTrailing) {
            if model.showsNumbers {
                Text("\(number)").font(.system(size: 10, weight: .semibold).monospacedDigit()).foregroundStyle(palette.surface)
                    .frame(width: 16, height: 16).background(palette.ink, in: .circle).transition(.opacity)
            }
        }
        .frame(width: Tune.toolWidth)
        .contentShape(.rect)
        .onTapGesture { model.open(tool) }
        .onHover { inside in withAnimation(Tune.hover) { isHovered = inside } }
        .help("\(tool.name) (⌘\(number))")
        .accessibilityElement()
        .accessibilityLabel(tool.name)
        .accessibilityAddTraits(isOpen ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { model.open(tool) }
    }
}

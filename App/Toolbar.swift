import SwiftUI
import TsubomiCore

/// The tools, in the order they were dragged into. ⌘1 is the first one there,
/// whichever it is.
struct Toolbar: View {
    let model: AppModel
    var isInline = false

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(model.tools.enumerated()), id: \.element) { index, tool in
                ToolButton(model: model, tool: tool, number: index + 1, isInline: isInline)
                    .modifier(Reorder(axis: .horizontal, pitch: Tune.toolWidth) { model.moveTool(tool, by: $0) })
            }
        }
    }
}

private struct ToolButton: View {
    let model: AppModel
    let tool: Tool
    let number: Int
    let isInline: Bool
    @Environment(\.palette) private var palette
    @State private var isHovered = false

    var body: some View {
        let isOpen = model.outline.open?.tool == tool
        let layout = isInline ? AnyLayout(HStackLayout(spacing: 6)) : AnyLayout(VStackLayout(spacing: 4))
        layout {
            Mark(tool: tool, marks: model.config.marks, size: isInline ? 15 : 21).frame(height: isInline ? nil : 24)
            Text(tool.name).font(.system(size: 11.5, weight: isOpen ? .medium : .regular))
        }
        .foregroundStyle(isOpen ? palette.accent : isHovered ? palette.ink : palette.dim)
        .frame(width: Tune.toolWidth - 6, height: isInline ? 30 : 54)
        .background(isHovered || isOpen ? palette.wash : .clear, in: .rect(cornerRadius: 8, style: .continuous))
        .overlay(alignment: .topTrailing) {
            if model.showsNumbers {
                Text("\(number)").font(.system(size: 10, weight: .semibold).monospacedDigit()).foregroundStyle(palette.surface)
                    .frame(width: 16, height: 16).background(palette.ink, in: .circle).padding(isInline ? 0 : 5).transition(.opacity)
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

import SwiftUI
import TsubomiCore

/// What's done to the photo. The last is on top, as things lie on one another.
struct LayersView: View {
    let model: AppModel
    /// Floating, it's only as tall as the layers there are.
    var isBare = false
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(model.edits.layers.reversed()) { layer in
                LayerRow(model: model, layer: layer)
                    .modifier(Reorder(axis: .vertical, pitch: Tune.layerHeight) { model.move(layer.id, by: -$0) })
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
            if !isBare {
                Text("Original").font(.system(size: 12)).foregroundStyle(palette.faint).padding(EdgeInsets(top: 10, leading: 10, bottom: 0, trailing: 0))
                Spacer(minLength: 0)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.layersFrame = $0 }
    }
}

private struct LayerRow: View {
    let model: AppModel
    let layer: Layer
    @Environment(\.palette) private var palette
    @State private var isHovered = false

    private var isOpen: Bool { model.selected == layer.id }

    var body: some View {
        HStack(spacing: 9) {
            Mark(tool: layer.tool, marks: model.config.marks, size: 17).frame(width: 22).foregroundStyle(isOpen ? palette.accent : palette.ink)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(layer.tool.name).font(.system(size: 12.5, weight: .medium))
                    if !layer.mask.isEmpty {
                        Image(systemName: "paintbrush.pointed.fill").font(.system(size: 9)).foregroundStyle(palette.dim).help("Only where its mask is painted")
                    }
                }
                Text(layer.summary.isEmpty ? "Nothing yet" : layer.summary).font(.system(size: 11)).foregroundStyle(palette.dim).lineLimit(1)
            }
            Spacer(minLength: 0)
            if isHovered {
                Button { model.delete(layer.id) } label: { Image(systemName: "xmark").font(.system(size: 9.5, weight: .semibold)).frame(width: 18, height: 18).contentShape(.rect) }
                    .buttonStyle(.plain).foregroundStyle(palette.dim).help("Delete (⌫)")
            }
        }
        .padding(.horizontal, 8)
        .frame(height: Tune.layerHeight - 2)
        .background(isOpen || isHovered ? palette.wash : .clear, in: .rect(cornerRadius: 7, style: .continuous))
        .frame(height: Tune.layerHeight)
        .contentShape(.rect)
        .onTapGesture { model.open(layer.id) }
        .onHover { inside in withAnimation(Tune.hover) { isHovered = inside } }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.open(layer.id) }
        .accessibilityAction(named: "Delete") { model.delete(layer.id) }
    }
}

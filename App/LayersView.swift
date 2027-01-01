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
        .padding(Tune.layersInset)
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
    private var push: AppModel.Push? { model.pushed.flatMap { $0.layer == layer.id ? $0 : nil } }

    /// With the fingers as far as it matters, and then it holds back.
    private var offset: CGFloat {
        guard let by = push?.by else { return 0 }
        return by.sign == .minus ? -held(-by) : held(by)
    }

    private func held(_ by: CGFloat) -> CGFloat { min(by, Tune.pushReach) + max(by - Tune.pushReach, 0) / 4 }

    var body: some View {
        HStack(spacing: 9) {
            Mark(tool: layer.tool, marks: model.config.marks, size: 17, isDotted: layer.isHidden).frame(width: 22).foregroundStyle(isOpen ? palette.accent : layer.isHidden ? palette.dim : palette.ink)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(layer.tool.name).font(.system(size: 12.5, weight: .medium)).foregroundStyle(layer.isHidden ? palette.dim : palette.ink)
                    if !layer.mask.isEmpty {
                        Image(systemName: "paintbrush.pointed.fill").font(.system(size: 9)).foregroundStyle(palette.dim).help("Only where its mask says")
                    }
                }
                Text(layer.summary.isEmpty ? "Nothing yet" : layer.summary).font(.system(size: 11)).foregroundStyle(layer.isHidden ? palette.faint : palette.dim).lineLimit(1)
            }
            Spacer(minLength: 0)
            if isHovered, push == nil {
                Button { model.delete(layer.id) } label: { Image(systemName: "xmark").font(.system(size: 9.5, weight: .semibold)).frame(width: 18, height: 18).contentShape(.rect) }
                    .buttonStyle(.plain).foregroundStyle(palette.dim).help("Delete (⌫)")
            }
        }
        .padding(.horizontal, 8)
        .frame(height: Tune.layerHeight - 2)
        .background(isOpen || isHovered ? palette.wash : .clear, in: .rect(cornerRadius: 7, style: .continuous))
        .offset(x: offset)
        .background(alignment: offset < 0 ? .trailing : .leading) { if let push { outcome(of: push) } }
        .clipped()
        .frame(height: Tune.layerHeight)
        .contentShape(.rect)
        .onTapGesture { model.open(layer.id) }
        .onHover { inside in withAnimation(Tune.hover) { isHovered = inside } }
        .contextMenu {
            Button("Delete") { model.delete(layer.id) }
            Button("Duplicate") { model.duplicate(layer.id) }.disabled(!layer.canBeDuplicated)
            Button(layer.isHidden ? "Show" : "Hide") { model.toggleHidden(layer.id) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(layer.isHidden ? "Hidden" : "")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.open(layer.id) }
        .accessibilityAction(named: "Delete") { model.delete(layer.id) }
    }

    /// In the room it leaves: what letting go does, lit once it would.
    private func outcome(of push: AppModel.Push) -> some View {
        Image(systemName: push.by < 0 ? "trash" : "ellipsis").font(.system(size: 13, weight: .medium))
            .foregroundStyle(!push.isFar ? palette.faint : push.by < 0 ? palette.color(of: .red) : palette.accent)
            .frame(width: abs(offset)).clipped()
    }
}

import SwiftUI
import TsubomiCore

/// What the open layer is set to.
struct SettingsPanel: View {
    let model: AppModel
    /// Floating, it's only as tall as what's in it.
    var isBare = false
    @Environment(\.palette) private var palette

    var body: some View {
        if let layer = model.outline.open {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    Mark(tool: layer.tool, marks: model.config.marks, size: 25)
                    Text(layer.tool.name).font(.system(size: 17, weight: .semibold))
                    Spacer()
                    if layer.tool.isLayer { MaskButton(model: model) }
                    if layer.tool == .crop {
                        QuietButton(symbol: "rotate.left", help: "Turn counterclockwise (⇧R)", action: { model.turn(clockwise: false) })
                        QuietButton(symbol: "rotate.right", help: "Turn clockwise (R)", action: { model.turn(clockwise: true) })
                    }
                }
                .padding(EdgeInsets(top: 14, leading: 10, bottom: 12, trailing: 4))
                if model.isPainting { Brush(model: model) } else { items(of: layer) }
                if !isBare { Spacer(minLength: 0) }
            }
            .padding(EdgeInsets(top: 0, leading: 8, bottom: 8, trailing: 8))
            .id(layer.id)
        }
    }

    @ViewBuilder private func items(of layer: AppModel.Outline.Open) -> some View {
        if layer.tool == .color {
            VStack(spacing: 12) {
                Wheel(model: model, zone: .highlights)
                HStack(spacing: 16) {
                    Wheel(model: model, zone: .shadows)
                    Wheel(model: model, zone: .midtones)
                }
            }
            .frame(maxWidth: .infinity).padding(.bottom, 10)
        }
        ForEach(layer.tool.items, id: \.self) { item in
            switch item {
            case .choice: if layer.tool == .film { Films(model: model, layer: layer) } else { Choices(model: model, layer: layer) }
            case .tint: EmptyView()
            case .dial(let dial):
                if dial == .grainOpacity { section("Grain") }
                if dial == .vertical { section("Perspective") }
                DialRow(model: model, dial: dial)
                    // No frame to be wide, no film to be strong.
                    .opacity((dial == .width || dial == .strength) && layer.choice == 0 ? 0.4 : 1)
            }
        }
    }

    private func section(_ name: String) -> some View {
        Text(name).font(.system(size: 12.5, weight: .semibold)).padding(EdgeInsets(top: 16, leading: 10, bottom: 4, trailing: 0))
    }
}

/// One of a few: a crop's ratio, a frame's color.
private struct Choices: View {
    let model: AppModel
    let layer: AppModel.Outline.Open
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 1) {
            ForEach(Array(layer.tool.choices.enumerated()), id: \.offset) { index, name in
                let isChosen = index == layer.choice
                Text(label(index, name)).font(.system(size: 11.5, weight: isChosen ? .medium : .regular))
                    .foregroundStyle(isChosen ? (model.focus == .choice ? palette.accent : palette.ink) : palette.dim)
                    .padding(.horizontal, layer.tool == .crop ? 6 : 8).frame(height: 25)
                    .background(isChosen ? palette.wash : .clear, in: .rect(cornerRadius: 7, style: .continuous))
                    .contentShape(.rect)
                    .onTapGesture { model.choose(index) }
                    .help(isChosen && layer.tool == .crop && Crop.Ratio(rawValue: index)?.canTurn == true ? "Again for the other way round" : "")
                    .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(EdgeInsets(top: 0, leading: 4, bottom: 8, trailing: 0))
    }

    /// Ratios are written the way they'd be used.
    private func label(_ index: Int, _ name: String) -> String {
        guard layer.tool == .crop, let ratio = Crop.Ratio(rawValue: index) else { return name }
        let isSideways = index == layer.choice ? layer.isSideways : model.isSideways(ratio)
        return isSideways ? ratio.sidewaysName : ratio.name
    }
}

/// By name, with the code Snapseed calls them by.
private struct Films: View {
    let model: AppModel
    let layer: AppModel.Outline.Open
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(([nil] + Film.allCases).enumerated()), id: \.offset) { index, film in
                let isChosen = index == layer.choice
                Button { model.choose(index) } label: {
                    HStack {
                        Text(film?.name ?? "None").font(.system(size: 12.5, weight: isChosen ? .medium : .regular))
                            .foregroundStyle(isChosen ? (model.focus == .choice ? palette.accent : palette.ink) : palette.dim)
                        Spacer()
                        Text(film?.code ?? "").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(palette.dim)
                    }
                    .padding(.horizontal, 10).frame(height: Tune.filmRow)
                    .background(isChosen ? palette.wash : .clear, in: .rect(cornerRadius: 7, style: .continuous))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        }
        .padding(.bottom, 8)
    }
}

private struct MaskButton: View {
    let model: AppModel
    @Environment(\.palette) private var palette

    var body: some View {
        let hasMask = model.outline.open?.hasMask == true
        Button(action: model.togglePainting) {
            HStack(spacing: 5) {
                Image(systemName: hasMask || model.isPainting ? "paintbrush.pointed.fill" : "paintbrush.pointed").font(.system(size: 11))
                Text(model.isPainting ? "Done" : "Mask").font(.system(size: 12, weight: .medium))
            }
            .padding(.horizontal, 8).frame(height: 24)
            .background(model.isPainting ? palette.accent.opacity(0.18) : palette.wash, in: .rect(cornerRadius: 7, style: .continuous))
            .foregroundStyle(model.isPainting ? palette.accent : palette.dim)
        }
        .buttonStyle(.plain)
        .help("Paint where it applies (M)")
    }
}

private struct Brush: View {
    let model: AppModel
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 2) {
                mode("Paint", isErasing: false)
                mode("Erase", isErasing: true)
                Spacer()
                if model.outline.open?.hasMask == true {
                    Button("Clear", action: model.clearMask)
                    .buttonStyle(.plain).font(.system(size: 11.5)).foregroundStyle(palette.dim).padding(.trailing, 10)
                }
            }
            .padding(EdgeInsets(top: 0, leading: 2, bottom: 8, trailing: 0))
            ForEach(AppModel.brushItems, id: \.self) { item in
                if case .dial(let dial) = item { DialRow(model: model, dial: dial) }
            }
            if model.outline.open?.hasMask != true {
                Text("Brush over the photo where \(model.outline.open?.tool.name ?? "") should apply.").font(.system(size: 11.5)).foregroundStyle(palette.dim)
                    .fixedSize(horizontal: false, vertical: true).padding(10)
            }
        }
    }

    private func mode(_ name: String, isErasing: Bool) -> some View {
        let isChosen = model.isErasing == isErasing
        return Text(name).font(.system(size: 11.5, weight: isChosen ? .medium : .regular)).foregroundStyle(isChosen ? palette.ink : palette.dim)
            .padding(.horizontal, 8).frame(height: 25)
            .background(isChosen ? palette.wash : .clear, in: .rect(cornerRadius: 7, style: .continuous))
            .contentShape(.rect)
            .onTapGesture { model.isErasing = isErasing }
            .help("Paint or erase (X)")
    }
}

// MARK: - Settings

/// A setting: its name, its value, and a line to drag along. The whole row
/// drags, a double click puts it back.
private struct DialRow: View {
    let model: AppModel
    let dial: Dial
    @Environment(\.palette) private var palette
    /// Where on its line it was taken.
    @State private var start: Double?
    @State private var width = CGFloat(200)

    private var value: Double { model.value(of: dial) }
    private var rest: Double { model.isPainting ? dial.rest : model.rest(of: dial) }
    private var isFocused: Bool { model.focus == .dial(dial) }

    private var track: Track { Track(dial, rest: rest, length: width, holds: (Tune.zeroHold, Tune.markHold)) }

    private func place(_ value: Double) -> CGFloat {
        CGFloat((value - dial.range.lowerBound) / (dial.range.upperBound - dial.range.lowerBound))
    }

    /// In the middle of the handle when it's there.
    private func mark(at value: Double, height: CGFloat, in width: CGFloat) -> some View {
        Capsule().fill(palette.faint).frame(width: 1, height: height).offset(x: place(value) * (width - 4) + 1.5)
    }

    var body: some View {
        VStack(spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text(dial.name).foregroundStyle(isFocused ? palette.ink : palette.dim)
                Spacer()
                Text(dial.text(value)).monospacedDigit().foregroundStyle(value == rest ? palette.faint : palette.ink)
            }
            .font(.system(size: 12.5, weight: isFocused ? .medium : .regular))
            GeometryReader { space in
                let zero = place(dial.range.lowerBound < 0 ? 0 : dial == .kelvin ? rest : dial.range.lowerBound), at = place(value)
                ZStack(alignment: .leading) {
                    Capsule().fill(palette.track).frame(height: 2)
                    ForEach(dial.marks(rest: rest), id: \.self) { mark(at: $0, height: 5, in: space.size.width) }
                    if rest > dial.range.lowerBound, rest < dial.range.upperBound { mark(at: rest, height: 9, in: space.size.width) }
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
                start = track.place(of: value)
                model.note()
            }
            guard drag.translation.width != 0, let start else { return }
            let old = value
            model.set(dial, to: track.value(at: start + drag.translation.width))
            if value != old, track.stops(at: value) { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
        }.onEnded { _ in start = nil })
        .simultaneousGesture(TapGesture(count: 2).onEnded { model.reset(dial) })
        .accessibilityElement()
        .accessibilityLabel(dial.name)
        .accessibilityValue(dial.text(value))
        .accessibilityAdjustableAction { way in
            model.note(.dial(dial))
            model.set(dial, to: value + (way == .increment ? 1 : -1) * dial.step * 5)
        }
    }
}

/// Which color, by direction, and how much of it, by how far from the middle.
private struct Wheel: View {
    let model: AppModel
    let zone: Zone
    @Environment(\.palette) private var palette
    @State private var isHeld = false

    private let size = Tune.wheel
    private var tint: CGPoint { model.layer?[zone] ?? .zero }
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
                if !isHeld {
                    isHeld = true
                    model.focus = .tint(zone)
                    model.note()
                }
                let x = (drag.location.x - size / 2) / (size / 2), y = -(drag.location.y - size / 2) / (size / 2)
                let reach = max(1, hypot(x, y))
                model.change { $0[zone] = CGPoint(x: x / reach, y: y / reach) }
            }.onEnded { _ in isHeld = false })
            .simultaneousGesture(TapGesture(count: 2).onEnded { model.change { $0[zone] = .zero } })
            Text(zone.name).font(.system(size: 11.5)).foregroundStyle(isFocused ? palette.ink : palette.dim)
        }
        .accessibilityElement()
        .accessibilityLabel("\(zone.name) tint")
    }

    /// Red to the right and round against the clock, as the kernel has it;
    /// gradients go with the clock.
    private static let around: [Color] = (0...12).map { Color(hue: 1 - Double($0) / 12, saturation: 0.75, brightness: 0.95) }
}

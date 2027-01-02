import SwiftUI
import TsubomiCore

/// What the open layer is set to.
struct SettingsPanel: View {
    let model: AppModel
    @Environment(\.palette) private var palette

    var body: some View {
        if let layer = model.outline.open {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    Mark(tool: layer.tool, marks: model.config.marks, size: 25, isDotted: layer.isHidden)
                    Text(layer.tool.name).font(.system(size: 17, weight: .semibold))
                    Spacer()
                    if layer.tool.isLayer { MaskButton(model: model) }
                    if layer.tool == .crop {
                        QuietButton(symbol: "rotate.left", help: "Turn counterclockwise (⇧R)", action: { model.turn(clockwise: false) })
                        QuietButton(symbol: "rotate.right", help: "Turn clockwise (R)", action: { model.turn(clockwise: true) })
                    }
                }
                .padding(EdgeInsets(top: 14, leading: 10, bottom: 12, trailing: 4))
                if let hand = model.hand { MaskSettings(model: model, layer: layer, hand: hand) } else { items(of: layer) }
                Spacer(minLength: 0)
            }
            .padding(EdgeInsets(top: 0, leading: 8, bottom: 8, trailing: 8))
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.settingsFrame = $0 }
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
            case .choice:
                switch layer.tool {
                case .film: Films(model: model, layer: layer)
                case .curves: CurveGraph(model: model)
                case .raw: if let camera = model.photo?.decoder?.name { DecoderRow(model: model, layer: layer, camera: camera) }
                default: Choices(model: model, layer: layer)
                }
            case .tint, .point: EmptyView()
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
                    .fixedSize().padding(.horizontal, inset).frame(height: 25)
                    .background(isChosen ? palette.wash : .clear, in: .rect(cornerRadius: 7, style: .continuous))
                    .contentShape(.rect)
                    .onTapGesture { model.choose(index) }
                    .help(isChosen && layer.tool == .crop && Crop.Ratio(rawValue: index)?.canTurn == true ? "Again for the other way round" : "")
                    .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
                    .accessibilityAction { model.choose(index) }
            }
        }
        .padding(EdgeInsets(top: 0, leading: layer.tool == .crop ? 10 - inset : 4, bottom: 8, trailing: 0))
    }

    /// The ratios are many for one row.
    private var inset: CGFloat { layer.tool == .crop ? 4 : 8 }

    /// Ratios are written the way they'd be used.
    private func label(_ index: Int, _ name: String) -> String {
        guard layer.tool == .crop, let ratio = Crop.Ratio(rawValue: index) else { return name }
        let isSideways = index == layer.choice ? layer.isSideways : model.isSideways(ratio)
        return isSideways ? ratio.sidewaysName : ratio.name
    }
}

/// What develops a RAW file. A menu and not all of them side by side: however
/// many there come to be, and however long a camera's name, it's one row, like
/// the settings it's over.
private struct DecoderRow: View {
    let model: AppModel
    let layer: AppModel.Outline.Open
    /// Whose decoder it is, when it isn't macOS's.
    let camera: String
    @Environment(\.palette) private var palette

    private func name(of choice: Int) -> String { choice == 0 ? camera : layer.tool.choices[choice] }

    var body: some View {
        let isFocused = model.focus == .choice
        HStack(spacing: 12) {
            Text("RAW decoder").foregroundStyle(isFocused ? palette.ink : palette.dim).fixedSize()
            Spacer(minLength: 0)
            Menu {
                Picker("RAW decoder", selection: Binding { layer.choice } set: { model.choose($0) }) {
                    ForEach(layer.tool.choices.indices, id: \.self) { Text(name(of: $0)).tag($0) }
                }
                .pickerStyle(.inline).labelsHidden()
            } label: {
                HStack(spacing: 4) {
                    Text(name(of: layer.choice)).lineLimit(1).truncationMode(.middle)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).accessibilityHidden(true)
                }
                .foregroundStyle(isFocused ? palette.accent : palette.ink).contentShape(.rect)
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            .help(layer.choice == 0 ? "macOS's, with this camera's blacks put right" : "As macOS develops it")
            .accessibilityLabel("RAW decoder").accessibilityValue(name(of: layer.choice))
        }
        .font(.system(size: 12.5, weight: isFocused ? .medium : .regular))
        .padding(EdgeInsets(top: 8, leading: 10, bottom: 8, trailing: 10))
        .background(isFocused ? palette.wash : .clear, in: .rect(cornerRadius: 7, style: .continuous))
        .contentShape(.rect)
        .onTapGesture { model.focus = .choice }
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
        Button(action: model.toggleMask) {
            HStack(spacing: 5) {
                Image(systemName: hasMask || model.isMasking ? "paintbrush.pointed.fill" : "paintbrush.pointed").font(.system(size: 11))
                Text(model.isMasking ? "Done" : "Mask").font(.system(size: 12, weight: .medium))
            }
            .padding(.horizontal, 8).frame(height: 24)
            .background(model.isMasking ? palette.accent.opacity(0.18) : palette.wash, in: .rect(cornerRadius: 7, style: .continuous))
            .foregroundStyle(model.isMasking ? palette.accent : palette.dim)
        }
        .buttonStyle(.plain)
        .help("Choose where it applies (M)")
    }
}

private struct MaskSettings: View {
    let model: AppModel
    let layer: AppModel.Outline.Open
    let hand: AppModel.Hand
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 2) {
                choice("Brush", isChosen: hand == .brush, help: "Paint it (M)") { pick(.brush) }
                choice("Linear", isChosen: hand == .linear, help: "Fade it from one side to the other (L)") { pick(.linear) }
                choice("Circle", isChosen: hand == .circle, help: "Around a point, or everywhere else (C)") { pick(.circle) }
                Spacer()
                if layer.hasMask {
                    Button("Clear", action: model.clearMask)
                    .buttonStyle(.plain).font(.system(size: 11.5)).foregroundStyle(palette.dim).padding(.trailing, 10)
                }
            }
            .padding(EdgeInsets(top: 0, leading: 2, bottom: 8, trailing: 0))
            if hand == .brush || layer.shapes.contains(hand) {
                HStack(spacing: 2) {
                    ways
                    Spacer()
                    if hand != .brush {
                        Button("Delete", action: model.delete)
                            .buttonStyle(.plain).font(.system(size: 11.5)).foregroundStyle(palette.dim).padding(.trailing, 10).help("Only this one (⌫)")
                    }
                }
                .padding(EdgeInsets(top: 0, leading: 2, bottom: 8, trailing: 0))
            }
            ForEach(model.items, id: \.self) { item in
                if case .dial(let dial) = item { DialRow(model: model, dial: dial) }
            }
            if let hint {
                Text(hint).font(.system(size: 11.5)).foregroundStyle(palette.dim).fixedSize(horizontal: false, vertical: true).padding(10)
            }
        }
    }

    /// What `X` goes between.
    @ViewBuilder private var ways: some View {
        switch hand {
        case .brush:
            choice("Paint", isChosen: !model.isErasing, help: "Paint or erase (X)") { model.isErasing = false }
            choice("Erase", isChosen: model.isErasing, help: "Paint or erase (X)") { model.isErasing = true }
        case .linear:
            choice("Flip", isChosen: false, help: "Fade it the other way (X)", action: model.flipMask)
        case .circle:
            let isOutside = model.circle?.isOutside == true
            choice("Inside", isChosen: !isOutside, help: "Inside or outside (X)") { if isOutside { model.flipMask() } }
            choice("Outside", isChosen: isOutside, help: "Inside or outside (X)") { if !isOutside { model.flipMask() } }
        }
    }

    private var hint: String? {
        // Once there are two it's known.
        if layer.shapes == [hand] { return "Drag from anywhere else to add another." }
        if layer.shapes.contains(hand) { return nil }
        return switch hand {
        case .brush: layer.hasMask ? nil : "Brush over the photo where \(layer.tool.name) should apply."
        case .linear: "Drag over the photo from where \(layer.tool.name) should apply to where it shouldn't."
        case .circle: "Drag over the photo from the middle of where \(layer.tool.name) should apply."
        }
    }

    private func pick(_ new: AppModel.Hand) { if new != hand { model.mask(with: new) } }

    private func choice(_ name: String, isChosen: Bool, help: String, action: @escaping () -> Void) -> some View {
        Text(name).font(.system(size: 11.5, weight: isChosen ? .medium : .regular)).foregroundStyle(isChosen ? palette.ink : palette.dim)
            .padding(.horizontal, 8).frame(height: 25)
            .background(isChosen ? palette.wash : .clear, in: .rect(cornerRadius: 7, style: .continuous))
            .contentShape(.rect)
            .onTapGesture(perform: action)
            .help(help)
            .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction(.default, action)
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

    private var value: Double { model.value(of: dial) }
    private var rest: Double { model.rest(of: dial) }
    private var isFocused: Bool { model.focus == .dial(dial) }

    private func place(_ value: Double) -> CGFloat {
        CGFloat((value - dial.range.lowerBound) / (dial.range.upperBound - dial.range.lowerBound))
    }

    /// In the middle of the handle when it's there.
    private func mark(at value: Double, height: CGFloat) -> some View {
        Capsule().fill(palette.faint).frame(width: 1, height: height).offset(x: place(value) * (Tune.settingLine - 4) + 1.5)
    }

    var body: some View {
        VStack(spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text(dial.name).foregroundStyle(isFocused ? palette.ink : palette.dim)
                Spacer()
                Text(dial.text(value)).monospacedDigit().foregroundStyle(value == rest ? palette.faint : palette.ink)
            }
            .font(.system(size: 12.5, weight: isFocused ? .medium : .regular))
            let zero = place(dial.range.lowerBound < 0 ? 0 : dial == .kelvin ? rest : dial.range.lowerBound), at = place(value)
            ZStack(alignment: .leading) {
                Capsule().fill(palette.track).frame(height: 2)
                ForEach(dial.marks(rest: rest), id: \.self) { mark(at: $0, height: 5) }
                if rest > dial.range.lowerBound, rest < dial.range.upperBound { mark(at: rest, height: 9) }
                Capsule().fill(isFocused ? palette.accent : palette.dim)
                    .frame(width: abs(at - zero) * Tune.settingLine, height: 2).offset(x: min(at, zero) * Tune.settingLine)
                Capsule().fill(isFocused ? palette.accent : palette.ink)
                    .frame(width: 4, height: 13).offset(x: at * (Tune.settingLine - 4))
            }
            .frame(width: Tune.settingLine, height: 13)
        }
        .padding(EdgeInsets(top: 8, leading: 10, bottom: 7, trailing: 10))
        .background(isFocused ? palette.wash : .clear, in: .rect(cornerRadius: 7, style: .continuous))
        .contentShape(.rect)
        .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
            if start == nil {
                model.focus = .dial(dial)
                start = model.track(of: dial).place(of: value)
                model.note()
            }
            guard drag.translation.width != 0, let start else { return }
            model.slide(dial, to: start + drag.translation.width)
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

/// How light each tone comes out: black at the left, white at the right, and
/// lighter upwards. Pressed where it has no point, it gets one. The curves that
/// aren't chosen show behind the one that is.
private struct CurveGraph: View {
    let model: AppModel
    @Environment(\.palette) private var palette
    @State private var hold: Hold?

    private struct Hold {
        /// `nil` when there was no room for one.
        var point: Int?
        var start: CGPoint
    }

    private let side = Tune.settingLine
    private var curve: Curve { model.curve }
    private var chosen: Int? { if case .point(_, let point) = model.focus, curve.points.indices.contains(point) { point } else { nil } }

    private func place(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x * side, y: (1 - point.y) * side) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 1) {
                ForEach(Curve.Channel.allCases, id: \.self) { channel in
                    let isChosen = channel == model.channel
                    Text(channel.name).font(.system(size: 11.5, weight: isChosen ? .medium : .regular))
                        .foregroundStyle(isChosen ? (model.focus == .choice ? palette.accent : palette.ink) : palette.dim)
                        .fixedSize().padding(.horizontal, 5).frame(height: 25)
                        .background(isChosen ? palette.wash : .clear, in: .rect(cornerRadius: 7, style: .continuous))
                        .contentShape(.rect)
                        .onTapGesture { model.choose(channel) }
                        .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
                        .accessibilityAction { model.choose(channel) }
                }
            }
            .padding(.leading, -5)
            ZStack {
                Tones(model: model)
                Canvas { canvas, _ in
                    var quarters = Path()
                    for part in [0.25, 0.5, 0.75] {
                        quarters.move(to: place(CGPoint(x: part, y: 0))); quarters.addLine(to: place(CGPoint(x: part, y: 1)))
                        quarters.move(to: place(CGPoint(x: 0, y: part))); quarters.addLine(to: place(CGPoint(x: 1, y: part)))
                    }
                    canvas.stroke(quarters, with: .color(palette.rule), lineWidth: 0.5)
                    canvas.stroke(Path { $0.move(to: place(.zero)); $0.addLine(to: place(CGPoint(x: 1, y: 1))) }, with: .color(palette.track), lineWidth: 1)
                    // The one that's chosen over the others.
                    for channel in Curve.Channel.allCases.filter({ $0 != model.channel }) + [model.channel] {
                        let isChosen = channel == model.channel, curve = isChosen ? curve : model.layer?[channel] ?? Curve()
                        guard isChosen || !curve.isStraight else { continue }
                        let tones = stride(from: 0, through: side, by: 1).map { place(CGPoint(x: $0 / side, y: curve.value(at: $0 / side))) }
                        canvas.stroke(Path { $0.addLines(tones) }, with: .color(palette.color(of: channel).opacity(isChosen ? 1 : 0.7)), style: StrokeStyle(lineWidth: isChosen ? 1.5 : 1, lineJoin: .round))
                    }
                }
                Rectangle().strokeBorder(palette.rule, lineWidth: 1)
                ToneMarks(model: model)
                ForEach(curve.points.indices, id: \.self) { index in
                    Circle().fill(index == chosen ? palette.accent : palette.color(of: model.channel)).strokeBorder(palette.surface, lineWidth: 2).frame(width: 12, height: 12)
                        .accessibilityElement()
                        .accessibilityLabel("\(name(of: index)) at \(Int((curve.points[index].x * 100).rounded()))")
                        .accessibilityValue("\(Int((curve.points[index].y * 100).rounded()))")
                        .accessibilityAdjustableAction { way in
                            model.note(.point(model.channel, index))
                            model.move(index, by: CGSize(width: 0, height: (way == .increment ? 1 : -1) * Tune.toneStep * 5))
                        }
                        .position(place(curve.points[index]))
                }
            }
            .frame(width: side, height: side)
            // Its ends are right in the corners.
            .contentShape(Rectangle().inset(by: -Tune.pointReach / 2))
            .gesture(DragGesture(minimumDistance: 0).onChanged(drag).onEnded { _ in hold = nil })
            .simultaneousGesture(SpatialTapGesture(count: 2).onEnded { tap in point(near: tap.location).map(model.reset) })
            ToneText(model: model)
            HStack {
                Text(chosen.map(name) ?? "").foregroundStyle(palette.dim)
                Spacer()
                Text(chosen.map { curve.points[$0].tones } ?? "").monospacedDigit()
            }
            .font(.system(size: 12.5))
            if curve.isStraight {
                Text("Pull the line up for \([.all, .luminance].contains(model.channel) ? "lighter, down for darker" : "more \(model.channel.rawValue), down for less"). A double click takes a point away.").font(.system(size: 11.5)).foregroundStyle(palette.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(EdgeInsets(top: 4, leading: 10, bottom: 10, trailing: 10))
    }

    private func name(of index: Int) -> String { index == 0 ? "Black" : index == curve.points.count - 1 ? "White" : "Point" }

    private func point(near at: CGPoint) -> Int? {
        func distance(_ index: Int) -> CGFloat { hypot(place(curve.points[index]).x - at.x, place(curve.points[index]).y - at.y) }
        return curve.points.indices.filter { distance($0) <= Tune.pointReach }.min { distance($0) < distance($1) }
    }

    private func drag(_ drag: DragGesture.Value) {
        if hold == nil {
            let point = model.take(point(near: drag.startLocation), at: drag.startLocation.x / side)
            hold = Hold(point: point, start: point.map { curve.points[$0] } ?? .zero)
        }
        guard let hold, let point = hold.point, drag.translation != .zero else { return }
        var to = CGPoint(x: hold.start.x + drag.translation.width / side, y: hold.start.y - drag.translation.height / side)
        // It catches where the tone is as it was.
        let isCaught = !curve.isEnd(point) && abs(to.x - to.y) * side <= Tune.markHold / 2, old = curve.points[point]
        if isCaught { to.y = to.x }
        model.change { $0[model.channel].move(point, to: to) }
        if isCaught, old.x != old.y { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
    }
}

/// How much there is of each tone that goes through the chosen curve, behind
/// it. By itself, so that pulling the curve doesn't draw it again.
private struct Tones: View {
    let model: AppModel
    @Environment(\.palette) private var palette

    var body: some View {
        let histogram = model.histogram, channel = model.channel
        Canvas { canvas, size in
            for (source, heights) in histogram?.heights(for: channel) ?? [] {
                let step = size.width / CGFloat(heights.count)
                var hill = Path()
                hill.move(to: CGPoint(x: 0, y: size.height))
                for (index, height) in heights.enumerated() { hill.addLine(to: CGPoint(x: (CGFloat(index) + 0.5) * step, y: (1 - height) * size.height)) }
                hill.addLine(to: CGPoint(x: size.width, y: size.height))
                canvas.fill(hill, with: .color(palette.color(of: source).opacity(palette.hill)))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Where the tone under the pointer is on the chosen curve: each of the three
/// colors on the one they share. By itself, as what says it in numbers is, so
/// that moving over the photo doesn't draw the curves again.
private struct ToneMarks: View {
    let model: AppModel
    @Environment(\.palette) private var palette

    var body: some View {
        let tone = model.tone, channel = model.channel, curve = model.curve
        Canvas { canvas, size in
            guard let tone else { return }
            for source in channel.sources {
                let x = tone[source], at = CGPoint(x: x * size.width, y: (1 - curve.value(at: x)) * size.height), color = GraphicsContext.Shading.color(palette.color(of: source))
                canvas.stroke(Path { $0.move(to: CGPoint(x: at.x, y: size.height)); $0.addLine(to: at) }, with: color, lineWidth: 1)
                let dot = CGRect(x: at.x, y: at.y, width: 0, height: 0).insetBy(dx: -Tune.toneMark / 2, dy: -Tune.toneMark / 2)
                canvas.fill(Path(ellipseIn: dot.insetBy(dx: -1, dy: -1)), with: .color(palette.surface))
                canvas.fill(Path(ellipseIn: dot), with: color)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The color under the pointer, as the curve is given it. Its line is always
/// there, or what's below would jump as the pointer comes and goes.
private struct ToneText: View {
    let model: AppModel
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 12) {
            if let tone = model.tone {
                ForEach(Curve.Channel.all.sources + (model.channel == .luminance ? [.luminance] : []), id: \.self) { channel in
                    HStack(spacing: 4) {
                        Text(channel.name.prefix(1)).foregroundStyle(palette.color(of: channel))
                        Text("\(Int((tone[channel] * 100).rounded()))").monospacedDigit().frame(width: Tune.toneNumber, alignment: .leading)
                    }
                    .accessibilityElement()
                    .accessibilityLabel(channel.name)
                    .accessibilityValue("\(Int((tone[channel] * 100).rounded()))")
                }
            } else {
                Text(" ")
            }
        }
        .font(.system(size: 12.5))
    }
}

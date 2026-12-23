// Window: Tsubomi's window, laid out as the author drew it: layers on the
// left, the open tool's settings on the right, the tools along the bottom, a
// few buttons over the photo. View > Docked or Floating (⌥⌘1, ⌥⌘2) says
// whether the panels stand beside the photo or over it, and View > Kanji or
// Icons what marks the tools.
//
//   swift run --package-path Sketches Window [photo]
//
// The keys are the plan's: ⌘1…⌘8, arrows, Space, B, M, ⌘Z. A photo can be
// dropped on the window. The films and exporting do nothing yet, and the
// crop has no handles to drag. ⌃R is as if the photo weren't RAW.
//
// Pinch, or turn a mouse's wheel, to zoom: it catches where the photo is all
// in view, where it fills the window and at its real size. Two fingers or a
// drag move it. ⌘0 is all in view, Z its real size.
//
// WINDOW_RENDER=<folder> writes pictures of it there and quits.

import AppKit
import SwiftUI

struct Board: View {
    let model: Model

    var body: some View {
        Group {
            switch model.arrangement {
            case .docked: Docked(model: model)
            case .floating: Floating(model: model)
            }
        }
        .environment(\.palette, model.palette)
        .foregroundStyle(model.palette.ink)
        .background(model.palette.background)
        .environment(\.colorScheme, model.isBlack ? .dark : .light)
        .ignoresSafeArea()
        .dropDestination(for: URL.self) { urls, _ in
            urls.first.map(model.open)
            return !urls.isEmpty
        }
    }
}

// MARK: - The two arrangements

private struct Docked: View {
    let model: Model
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 0) {
            Strip(model: model).frame(height: Tune.strip)
            palette.rule.frame(height: 1)
            HStack(spacing: 0) {
                if model.showsLayers {
                    LayerList(model: model).frame(width: Tune.layersWidth)
                    palette.rule.frame(width: 1)
                }
                Picture(model: model)
                if model.layer != nil {
                    palette.rule.frame(width: 1)
                    SettingsPanel(model: model).frame(width: Tune.settingsWidth)
                }
            }
            palette.rule.frame(height: 1)
            Toolbar(model: model, isInline: true).frame(height: 42)
        }
    }
}

private struct Floating: View {
    let model: Model

    var body: some View {
        Picture(model: model)
            .overlay(alignment: .leading) {
                if model.showsLayers, !model.layers.isEmpty {
                    LayerList(model: model, isBare: true).modifier(Pane()).frame(width: Tune.layersWidth).fixedSize(horizontal: false, vertical: true).padding(Tune.panelInset)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }
            }
            .overlay(alignment: .trailing) {
                if model.layer != nil {
                    SettingsPanel(model: model, isBare: true).modifier(Pane()).frame(width: Tune.settingsWidth).fixedSize(horizontal: false, vertical: true).padding(Tune.panelInset)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .overlay(alignment: .bottom) { Toolbar(model: model).frame(height: Tune.floatingTools).padding(.horizontal, 8).modifier(Pane()).fixedSize().padding(Tune.panelInset) }
            .overlay(alignment: .top) {
                Strip(model: model, inset: Tune.stripInset).frame(height: Tune.strip - Tune.stripInset * 2)
                    .modifier(Pane(radius: Tune.strip / 2 - Tune.stripInset)).padding(Tune.stripInset)
            }
    }
}

private struct Pane: ViewModifier {
    var radius = Tune.paneRadius
    @Environment(\.palette) private var palette

    func body(content: Content) -> some View {
        if Delegate.isRendering {
            // Glass doesn't come out in a picture; this is about what it looks like.
            content.background { RoundedRectangle(cornerRadius: radius, style: .continuous).fill(palette.surface.opacity(0.86)).strokeBorder(palette.rule) }
        } else {
            content.glassEffect(.regular.tint(palette.surface.opacity(0.6)), in: .rect(cornerRadius: radius, style: .continuous))
        }
    }
}

// MARK: - The title strip

/// Around the traffic lights: the photo's name, and the few buttons that
/// aren't tools. The window is moved by it.
private struct Strip: View {
    let model: Model
    /// How far in from the window's edge it starts.
    var inset: CGFloat = 0
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 2) {
            Text(model.name).font(.system(size: 12.5)).foregroundStyle(palette.dim).lineLimit(1).truncationMode(.middle)
            if let percent = model.percent {
                Text("\(percent)%").font(.system(size: 12.5)).monospacedDigit().foregroundStyle(palette.faint).padding(.leading, 6).transition(.opacity)
            }
            Spacer(minLength: 12)
            QuietButton(symbol: "arrow.uturn.backward", help: "Undo (⌘Z)", isEnabled: model.canUndo, action: model.undo)
            QuietButton(symbol: "arrow.uturn.forward", help: "Redo (⇧⌘Z)", isEnabled: model.canRedo, action: model.redo)
            QuietButton(symbol: model.compare == .none ? "eye" : "eye.fill", help: "Hold to see it without edits (Space)", hold: { model.compare($0 ? .sameCrop : .none) })
            QuietButton(symbol: "circle.lefthalf.filled", help: "Black or white background (B)", action: { withAnimation(Tune.background) { model.isBlack.toggle() } })
            QuietButton(symbol: "square.and.arrow.up", help: "Export (⌘E)")
        }
        .padding(.leading, (model.isFullScreen ? Tune.panelInset + inset : Tune.pastLights) - inset)
        .padding(.trailing, 8)
        .frame(maxHeight: .infinity)
        .contentShape(.rect)
        .gesture(WindowDragGesture())
        .background(alignment: .leading) {
            // The window's own don't come out in a picture.
            if Delegate.isRendering {
                HStack(spacing: 9) { ForEach([0xFF5F57, 0xFEBC2E, 0x28C840] as [UInt32], id: \.self) { Circle().fill(Color($0)).frame(width: 14, height: 14) } }.padding(.leading, 12 - inset)
            }
        }
    }
}

// MARK: - The photo

private struct Picture: View {
    let model: Model
    @State private var isStroking = false
    @State private var dragged = CGSize.zero
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        GeometryReader { space in
            if let shown = model.shown {
                let framing = framing(in: space.size, of: shown), frame = framing.frame(of: model.place)
                ZStack {
                    Image(decorative: shown, scale: 1).resizable().interpolation(.high)
                        .frame(width: frame.width, height: frame.height)
                        .overlay { if model.layer?.tool == .crop, model.compare == .none { CropFrame() } }
                        .contentShape(.rect)
                        .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                            if !isStroking {
                                isStroking = true
                                model.startStroke()
                            }
                            model.paint(CGPoint(x: drag.location.x / frame.width, y: drag.location.y / frame.height))
                        }.onEnded { _ in isStroking = false }, isEnabled: model.isPainting)
                        .position(x: frame.midX, y: frame.midY)
                        .scaleEffect(model.give, anchor: UnitPoint(x: framing.clear.midX / space.size.width, y: framing.clear.midY / space.size.height))
                    if model.compare != .none {
                        Text(model.compare == .original ? "Original" : "Without edits").font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white)
                            .padding(.horizontal, 10).padding(.vertical, 5).background(.black.opacity(0.55), in: .capsule)
                            .position(x: framing.clear.midX, y: max(frame.minY, framing.clear.minY) + 24)
                    }
                }
                .contentShape(.rect)
                // Painting takes the drag; two fingers still move the photo then.
                .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .global).onChanged { drag in
                    model.pan(by: CGSize(width: drag.translation.width - dragged.width, height: drag.translation.height - dragged.height))
                    dragged = drag.translation
                }.onEnded { _ in dragged = .zero }, isEnabled: !model.isPainting)
                .onChange(of: framing, initial: true) { model.framing = framing }
            }
        }
        .clipped()
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.canvas = $0 }
    }

    /// The panels' sizes are known, so what they leave clear is too, before
    /// they've even finished sliding in.
    private func framing(in size: CGSize, of shown: CGImage) -> Framing {
        var framing = Framing()
        framing.canvas = CGRect(origin: .zero, size: size)
        framing.photo = CGSize(width: shown.width, height: shown.height)
        framing.actual = model.detail / displayScale
        func room(_ top: CGFloat, _ left: CGFloat, _ bottom: CGFloat, _ right: CGFloat, _ margin: CGFloat) -> CGRect {
            CGRect(x: left + margin, y: top + margin, width: max(size.width - left - right - margin * 2, 40), height: max(size.height - top - bottom - margin * 2, 40))
        }
        switch model.arrangement {
        case .docked:
            framing.open = room(0, 0, 0, 0, Tune.margin)
            framing.clear = framing.open
        case .floating:
            let strip = Tune.strip - Tune.stripInset
            framing.open = room(strip, 0, 0, 0, Tune.floatingMargin)
            framing.clear = room(strip, model.showsLayers && !model.layers.isEmpty ? Tune.panelInset + Tune.layersWidth : 0,
                                 Tune.panelInset + Tune.floatingTools, model.layer == nil ? 0 : Tune.panelInset + Tune.settingsWidth, Tune.floatingMargin)
        }
        return framing
    }
}

/// Only drawn here: in the app its corners and sides will move.
private struct CropFrame: View {
    var body: some View {
        Canvas { canvas, size in
            var thirds = Path()
            for part in [1.0 / 3, 2.0 / 3] as [CGFloat] {
                thirds.move(to: CGPoint(x: size.width * part, y: 0)); thirds.addLine(to: CGPoint(x: size.width * part, y: size.height))
                thirds.move(to: CGPoint(x: 0, y: size.height * part)); thirds.addLine(to: CGPoint(x: size.width, y: size.height * part))
            }
            canvas.stroke(thirds, with: .color(.white.opacity(0.4)), lineWidth: 0.5)
            var corners = Path()
            let arm: CGFloat = 20
            for (x, y, dx, dy) in [(0, 0, 1, 1), (size.width, 0, -1, 1), (0, size.height, 1, -1), (size.width, size.height, -1, -1)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
                corners.move(to: CGPoint(x: x + dx * arm, y: y + dy * 1.5)); corners.addLine(to: CGPoint(x: x + dx * 1.5, y: y + dy * 1.5)); corners.addLine(to: CGPoint(x: x + dx * 1.5, y: y + dy * arm))
            }
            canvas.stroke(corners, with: .color(.white), lineWidth: 3)
        }
    }
}

// MARK: - Layers

private struct LayerList: View {
    let model: Model
    var isBare = false
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The last applied is on top, as things lie on one another.
            ForEach(model.layers.reversed()) { layer in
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
    }
}

private struct LayerRow: View {
    let model: Model
    let layer: Layer
    @Environment(\.palette) private var palette
    @State private var isHovered = false

    private var isOpen: Bool { model.selected == layer.id }

    var body: some View {
        HStack(spacing: 9) {
            Mark(tool: layer.tool, marks: model.marks, size: 17).frame(width: 22).foregroundStyle(isOpen ? palette.accent : palette.ink)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(layer.tool.name).font(.system(size: 12.5, weight: .medium))
                    if !layer.strokes.isEmpty {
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
    }
}

// MARK: - Settings

private struct SettingsPanel: View {
    let model: Model
    var isBare = false
    @Environment(\.palette) private var palette

    var body: some View {
        if let layer = model.layer {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    Mark(tool: layer.tool, marks: model.marks, size: 25)
                    Text(layer.tool.name).font(.system(size: 17, weight: .semibold))
                    Spacer()
                    if layer.tool.isLayer { MaskButton(model: model) }
                }
                .padding(EdgeInsets(top: 14, leading: 10, bottom: 12, trailing: 4))
                if model.isPainting { Brush(model: model) } else { items(of: layer) }
                if !isBare { Spacer(minLength: 0) }
            }
            .padding(EdgeInsets(top: 0, leading: 8, bottom: 8, trailing: 8))
            .id(layer.id)
        }
    }

    @ViewBuilder private func items(of layer: Layer) -> some View {
        if layer.tool == .colour {
            VStack(spacing: 12) {
                Wheel(model: model, zone: 2, name: "Highlights")
                HStack(spacing: 16) {
                    Wheel(model: model, zone: 0, name: "Shadows")
                    Wheel(model: model, zone: 1, name: "Midtones")
                }
            }
            .frame(maxWidth: .infinity).padding(.bottom, 10)
        }
        ForEach(layer.tool.items, id: \.self) { item in
            switch item {
            case .choice: Choices(model: model, layer: layer)
            case .tint: EmptyView()
            case .dial(let dial):
                if dial == .grainOpacity { section("Grain") }
                if dial == .vertical { section("Perspective") }
                DialRow(model: model, dial: dial)
                    .opacity(isIdle(dial, in: layer) ? 0.4 : 1)
            }
        }
    }

    /// Has nothing to work on: no film to be strong, no frame to be wide.
    private func isIdle(_ dial: Dial, in layer: Layer) -> Bool { (dial == .strength || dial == .width) && layer.choice == 0 }

    private func section(_ name: String) -> some View {
        Text(name).font(.system(size: 12.5, weight: .semibold)).padding(EdgeInsets(top: 16, leading: 10, bottom: 4, trailing: 0))
    }
}

private struct Choices: View {
    let model: Model
    let layer: Layer
    @Environment(\.palette) private var palette

    private static let codes = ["", "KP1", "KP2", "KE1", "FS1", "FS2", "FP1", "TC1"]

    var body: some View {
        let isFocused = model.focus == .choice
        if layer.tool == .film {
            VStack(spacing: 0) {
                ForEach(Array(layer.tool.choices.enumerated()), id: \.offset) { index, name in
                    let isChosen = index == layer.choice
                    HStack {
                        Text(name).foregroundStyle(isChosen ? (isFocused ? palette.accent : palette.ink) : palette.dim)
                        Spacer()
                        Text(Self.codes[index]).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(palette.faint)
                    }
                    .font(.system(size: 12.5, weight: isChosen ? .medium : .regular))
                    .padding(.horizontal, 10).frame(height: 26)
                    .background(isChosen ? palette.wash : .clear, in: .rect(cornerRadius: 7, style: .continuous))
                    .contentShape(.rect)
                    .onTapGesture { choose(index) }
                }
            }
            .padding(.bottom, 8)
        } else {
            HStack(spacing: 2) {
                ForEach(Array(layer.tool.choices.enumerated()), id: \.offset) { index, name in
                    let isChosen = index == layer.choice
                    Text(name).font(.system(size: 11.5, weight: isChosen ? .medium : .regular))
                        .foregroundStyle(isChosen ? (isFocused ? palette.accent : palette.ink) : palette.dim)
                        .padding(.horizontal, 8).frame(height: 25)
                        .background(isChosen ? palette.wash : .clear, in: .rect(cornerRadius: 7, style: .continuous))
                        .contentShape(.rect)
                        .onTapGesture { choose(index) }
                }
            }
            .padding(EdgeInsets(top: 0, leading: 2, bottom: 8, trailing: 0))
        }
    }

    private func choose(_ index: Int) {
        model.focus = .choice
        model.choose(index)
    }
}

private struct MaskButton: View {
    let model: Model
    @Environment(\.palette) private var palette

    var body: some View {
        let hasMask = model.layer?.strokes.isEmpty == false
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
    let model: Model
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 2) {
                mode("Paint", isErasing: false)
                mode("Erase", isErasing: true)
                Spacer()
                if model.layer?.strokes.isEmpty == false {
                    Button("Clear") {
                        model.checkpoint()
                        model.change { $0.strokes = [] }
                    }
                    .buttonStyle(.plain).font(.system(size: 11.5)).foregroundStyle(palette.dim).padding(.trailing, 10)
                }
            }
            .padding(EdgeInsets(top: 0, leading: 2, bottom: 8, trailing: 0))
            ForEach(Model.brushItems, id: \.self) { item in
                if case .dial(let dial) = item { DialRow(model: model, dial: dial) }
            }
            if model.layer?.strokes.isEmpty != false {
                Text("Brush over the photo where \(model.layer?.tool.name ?? "") should apply.").font(.system(size: 11.5)).foregroundStyle(palette.dim)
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
    }
}

// MARK: - Tools

private struct Toolbar: View {
    let model: Model
    var isInline = false

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(model.tools.enumerated()), id: \.element) { index, tool in
                // Its number is kept for it while it's away.
                if tool != .raw || model.isRaw {
                    ToolButton(model: model, tool: tool, number: index + 1, isInline: isInline)
                        .modifier(Reorder(axis: .horizontal, pitch: Tune.toolWidth) { model.moveTool(tool, by: $0) })
                }
            }
        }
    }
}

private struct ToolButton: View {
    let model: Model
    let tool: Tool
    let number: Int
    let isInline: Bool
    @Environment(\.palette) private var palette
    @State private var isHovered = false

    var body: some View {
        let isOpen = model.layer?.tool == tool
        let layout = isInline ? AnyLayout(HStackLayout(spacing: 6)) : AnyLayout(VStackLayout(spacing: 4))
        layout {
            Mark(tool: tool, marks: model.marks, size: isInline ? 15 : 21).frame(height: isInline ? nil : 24)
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
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.open(tool) }
    }
}

// MARK: - The app

@main struct WindowApp: App {
    @NSApplicationDelegateAdaptor private var delegate: Delegate
    @State private var model = Model()

    init() {
        // Or AppKit takes the photo's path for a document it was asked to
        // open, and SwiftUI then makes no window.
        UserDefaults.standard.register(defaults: ["NSTreatUnknownArgumentsAsOpen": "NO"])
    }

    var body: some Scene {
        Window("Tsubomi", id: "tsubomi") {
            Board(model: model)
                .frame(minWidth: 860, minHeight: 560)
                // Empty: it's there for the room it makes around the traffic
                // lights. In full screen it comes only with the menu bar.
                .toolbar { ToolbarItem { Color.clear.frame(width: 1, height: 1) }.sharedBackgroundVisibility(.hidden) }
                .toolbar(removing: .title)
                .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
                .windowToolbarFullScreenVisibility(.onHover)
                .onAppear { delegate.start(model) }
        }
        .windowToolbarStyle(.unifiedCompact)
        .defaultSize(Tune.window)
        .commands { Menus(model: model) }
    }
}

/// On its own, so that it follows the model: written into the scene, the
/// menus keep the order and the undo they started with.
private struct Menus: Commands {
    let model: Model

    var body: some Commands {
        CommandGroup(replacing: .undoRedo) {
            Button("Undo", action: model.undo).keyboardShortcut("z").disabled(!model.canUndo)
            Button("Redo", action: model.redo).keyboardShortcut("z", modifiers: [.command, .shift]).disabled(!model.canRedo)
        }
        CommandMenu("Tools") {
            ForEach(Array(model.tools.enumerated()), id: \.element) { index, tool in
                Button(tool.name) { model.open(tool) }.keyboardShortcut(KeyEquivalent(Character("\(index + 1)"))).disabled(tool == .raw && !model.isRaw)
            }
        }
        CommandGroup(before: .sidebar) {
            Picker("Panels", selection: Binding { model.arrangement } set: { new in withAnimation(Tune.open) { model.arrangement = new } }) {
                ForEach(Array(Arrangement.allCases.enumerated()), id: \.element) { index, arrangement in
                    Text(arrangement.rawValue).tag(arrangement).keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: [.command, .option])
                }
            }
            .pickerStyle(.inline)
            Picker("Tools", selection: Binding { model.marks } set: { new in withAnimation(Tune.open) { model.marks = new } }) {
                ForEach(Marks.allCases, id: \.self) { Text($0.rawValue) }
            }
            .pickerStyle(.inline)
            Button("All in View", action: model.fit).keyboardShortcut("0")
            Button("Actual Size") { model.toggleActual() }.keyboardShortcut("z", modifiers: [])
            Button("Zoom In") { model.step(zoom: 1) }.keyboardShortcut("+")
            Button("Zoom Out") { model.step(zoom: -1) }.keyboardShortcut("-")
            Divider()
            Button(model.isBlack ? "White Background" : "Black Background") { withAnimation(Tune.background) { model.isBlack.toggle() } }.keyboardShortcut("b", modifiers: [])
            Button(model.showsLayers ? "Hide Layers" : "Show Layers") { withAnimation(Tune.open) { model.showsLayers.toggle() } }.keyboardShortcut("s", modifiers: [.command, .control])
            Button(model.isRaw ? "As if It Weren't RAW" : "As if It Were RAW") {
                withAnimation(Tune.open) { model.isRaw.toggle() }
                model.render()
            }
            .keyboardShortcut("r", modifiers: .control)
            Divider()
        }
    }
}

final class Delegate: NSObject, NSApplicationDelegate {
    static let isRendering = ProcessInfo.processInfo.environment["WINDOW_RENDER"] != nil
    private var model: Model?
    /// The photo to open with, if one was named.
    private var photo: URL? { CommandLine.arguments.dropFirst().first { !$0.hasPrefix("-") }.map { URL(filePath: $0) } }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let folder = ProcessInfo.processInfo.environment["WINDOW_RENDER"] {
            Task { await render(into: URL(filePath: folder, directoryHint: .isDirectory)); NSApp.terminate(nil) }
            return
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func start(_ model: Model) {
        guard self.model == nil, !Self.isRendering else { return }
        self.model = model
        if let photo { model.open(photo) }
        model.render()
        for name in [NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { withAnimation(Tune.open) { model.isFullScreen = name == NSWindow.didEnterFullScreenNotification } }
            }
        }
        NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged, .magnify, .smartMagnify, .scrollWheel]) { event in
            switch event.type {
            case .flagsChanged:
                withAnimation(Tune.hover) { model.showsNumbers = event.modifierFlags.contains(.command) }
                return event
            case .keyUp:
                model.release(event)
                return event
            case .keyDown:
                return model.press(event) ? nil : event
            default:
                return self.zoom(event, model) ? nil : event
            }
        }
    }

    /// A pinch zooms and two fingers move the photo. A mouse has only its
    /// wheel, so that zooms, and dragging moves; so does a pinch's worth of
    /// scrolling with ⌘. `false` when it isn't over the photo's canvas.
    private func zoom(_ event: NSEvent, _ model: Model) -> Bool {
        guard let height = event.window?.contentView?.bounds.height else { return false }
        let point = CGPoint(x: event.locationInWindow.x - model.canvas.minX, y: height - event.locationInWindow.y - model.canvas.minY)
        guard model.framing.canvas.contains(point) else { return false }
        switch event.type {
        case .magnify:
            model.zoom(by: log(max(1 + event.magnification, 0.1)), around: point)
            if event.phase == .ended || event.phase == .cancelled { model.endZoom() }
        case .smartMagnify:
            model.toggleActual(at: point)
        default:
            if event.hasPreciseScrollingDeltas, !event.modifierFlags.contains(.command) {
                model.pan(by: CGSize(width: event.scrollingDeltaX, height: event.scrollingDeltaY))
            } else if event.hasPreciseScrollingDeltas {
                model.zoom(by: event.scrollingDeltaY * 0.006, around: point)
                if event.phase == .ended || event.momentumPhase == .ended { model.endZoom() }
            } else {
                // Away from you is closer, whichever way scrolling is set to go.
                let turned = min(max(event.scrollingDeltaY, -3), 3) * (event.isDirectionInvertedFromDevice ? -1 : 1)
                withAnimation(Tune.settle) { model.zoom(by: turned * Tune.wheelNotch, around: point) }
                model.endZoom()
            }
        }
        return true
    }

    private func render(into folder: URL) async {
        let pictures: [(String, Arrangement, Marks, Bool, Tool?)] = [
            ("docked-black", .docked, .kanji, true, .film), ("docked-white", .docked, .kanji, false, .adjust), ("docked-colour", .docked, .kanji, true, .colour),
            ("docked-icons", .docked, .icons, true, .crop), ("floating-icons", .floating, .icons, false, .frame),
            ("floating-black", .floating, .kanji, true, .adjust), ("floating-white", .floating, .kanji, false, .vignette),
        ]
        for (name, arrangement, marks, isBlack, tool) in pictures {
            let model = Model()
            if let photo { model.open(photo) }
            (model.arrangement, model.marks, model.isBlack) = (arrangement, marks, isBlack)
            model.fill(opening: tool)
            await model.renderNow()
            let view = NSHostingView(rootView: Board(model: model).frame(width: Tune.window.width, height: Tune.window.height))
            view.frame = CGRect(origin: .zero, size: Tune.window)
            let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.contentView = view
            try? await Task.sleep(for: .milliseconds(400))
            view.layoutSubtreeIfNeeded()
            guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
            view.cacheDisplay(in: view.bounds, to: bitmap)
            try? bitmap.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "window-\(name).png"))
        }
    }
}

import SwiftUI
import TsubomiCore
import TsubomiImaging

struct MainView: View {
    let model: AppModel

    var body: some View {
        Group {
            switch model.config.panels {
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
    let model: AppModel
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 0) {
            Strip(model: model).frame(height: Tune.strip)
            palette.rule.frame(height: 1)
            HStack(spacing: 0) {
                if model.showsLayers, model.photo != nil {
                    LayersView(model: model).frame(width: Tune.layersWidth)
                    palette.rule.frame(width: 1)
                }
                Table(model: model, panels: .docked)
                if model.outline.open != nil {
                    palette.rule.frame(width: 1)
                    SettingsPanel(model: model).frame(width: Tune.settingsWidth)
                }
            }
            if model.photo != nil {
                palette.rule.frame(height: 1)
                Toolbar(model: model, isInline: true).frame(height: Tune.dockedTools).frame(maxWidth: .infinity)
            }
        }
    }
}

private struct Floating: View {
    let model: AppModel

    var body: some View {
        Table(model: model, panels: .floating)
            .overlay(alignment: .leading) {
                if model.showsLayers, model.outline.hasLayers {
                    LayersView(model: model, isBare: true).modifier(Pane()).frame(width: Tune.layersWidth).fixedSize(horizontal: false, vertical: true).padding(Tune.panelInset)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }
            }
            .overlay(alignment: .trailing) {
                if model.outline.open != nil {
                    SettingsPanel(model: model, isBare: true).modifier(Pane()).frame(width: Tune.settingsWidth).fixedSize(horizontal: false, vertical: true).padding(Tune.panelInset)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .overlay(alignment: .bottom) {
                if model.photo != nil {
                    Toolbar(model: model).frame(maxWidth: .infinity).frame(height: Tune.floatingTools).modifier(Pane()).padding(Tune.barInset)
                }
            }
            .overlay(alignment: .top) {
                Strip(model: model, inset: Tune.barInset).frame(height: Tune.strip - Tune.barInset * 2)
                    .modifier(Pane(radius: Tune.strip / 2 - Tune.barInset)).padding(Tune.barInset)
            }
    }
}

/// Glass, tinted enough for its text to be read over any photo.
struct Pane: ViewModifier {
    var radius = Tune.paneRadius
    @Environment(\.palette) private var palette

    func body(content: Content) -> some View {
        content.glassEffect(.regular.tint(palette.surface.opacity(palette.isBlack ? 0.6 : 0.78)), in: .rect(cornerRadius: radius, style: .continuous))
    }
}

/// What the photo lies on, or a place to put one.
private struct Table: View {
    let model: AppModel
    let panels: Config.Panels
    @Environment(\.palette) private var palette

    var body: some View {
        ZStack {
            if model.photo != nil {
                PhotoView(model: model, panels: panels)
            } else {
                Button(action: model.chooseAndOpen) {
                    VStack(spacing: 14) {
                        // Tsubomi: a bud.
                        Text("蕾").font(.kanji(64)).foregroundStyle(palette.accent)
                        Text(model.opening.map { "Opening \($0)…" } ?? "Drop a photo here, or press ⌘O").font(.system(size: 13)).foregroundStyle(palette.dim)
                    }
                    .padding(40).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .overlay(alignment: .top) {
            if let notice = model.notice {
                NoticeView(model: model, notice: notice)
                    .padding(.top, (panels == .floating ? Tune.strip : 0) + Tune.panelInset)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
    }
}

private struct NoticeView: View {
    let model: AppModel
    let notice: AppModel.Notice
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 10) {
            Text(notice.text).font(.system(size: 12.5)).fixedSize(horizontal: false, vertical: true)
            if let file = notice.file {
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([file])
                    model.dismissNotice()
                }
                .buttonStyle(.plain).font(.system(size: 12.5, weight: .medium)).foregroundStyle(palette.accent)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .frame(maxWidth: 460)
        .fixedSize(horizontal: true, vertical: false)
        .modifier(Pane(radius: 12))
        .onTapGesture(perform: model.dismissNotice)
    }
}

/// What there is to know: edits that aren't saved, and a screen that isn't
/// showing the photo's true colors. They're there to be noticed, not among the
/// buttons. By themselves, since every change asks again whether it's saved,
/// and the strip would be made anew with it.
private struct Notes: View {
    let model: AppModel

    var body: some View {
        let hasUnsaved = model.hasUnsaved, tint = model.tint
        HStack(spacing: 2) {
            if hasUnsaved {
                Note(symbol: "square.and.arrow.down.fill", help: "There are changes that aren't saved: save them (⌘S)") { Task { await model.save() } }
            }
            if tint.hasNightShift {
                Note(symbol: "moon.fill", help: "Night Shift is on: colors look warmer than they are", action: openDisplays)
            }
            if tint.hasTrueTone {
                Note(symbol: "sun.max.fill", help: "True Tone is on: colors change with the light in the room", action: openDisplays)
            }
            if hasUnsaved || tint.hasNightShift || tint.hasTrueTone { Spacer().frame(width: 10) }
        }
        .animation(Tune.hover, value: hasUnsaved)
    }

    /// Where both are turned off.
    private func openDisplays() { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension")!) }
}

private struct Note: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .medium)).foregroundStyle(palette.accent)
                .frame(width: 30, height: 24).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
        .transition(.opacity)
    }
}

// MARK: - The title strip

/// Around the traffic lights: the photo's name, and the few buttons that
/// aren't tools. The window is moved by it.
private struct Strip: View {
    let model: AppModel
    /// How far in from the window's edge it starts.
    var inset: CGFloat = 0
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 2) {
            Text(model.opening.map { "Opening \($0)…" } ?? (model.project ?? model.photo?.url)?.lastPathComponent ?? "").font(.system(size: 12.5)).foregroundStyle(palette.dim).lineLimit(1).truncationMode(.middle)
            if let percent = model.loupe.percent, model.photo != nil {
                Text("\(percent)%").font(.system(size: 12.5)).monospacedDigit().foregroundStyle(palette.faint).padding(.leading, 6)
            }
            Spacer(minLength: 12)
            Notes(model: model)
            if model.photo != nil {
                QuietButton(symbol: "arrow.uturn.backward", help: "Undo (⌘Z)", isEnabled: model.canUndo, action: model.undo)
                QuietButton(symbol: "arrow.uturn.forward", help: "Redo (⇧⌘Z)", isEnabled: model.canRedo, action: model.redo)
                QuietButton(symbol: model.look == .edited ? "eye" : "eye.fill", help: "Hold to see it without edits (Space)", hold: { model.look($0 ? .sameCrop : .edited) })
            }
            QuietButton(symbol: "circle.lefthalf.filled", help: "Black or white background (B)", action: model.toggleBackground)
            if model.photo != nil {
                QuietButton(symbol: "square.and.arrow.up", help: "Export (⌘E)", action: model.export)
            }
        }
        .padding(.leading, (model.isFullScreen ? Tune.panelInset + inset : Tune.pastLights) - inset)
        .padding(.trailing, 8)
        .frame(maxHeight: .infinity)
        .contentShape(.rect)
        .gesture(WindowDragGesture())
    }
}

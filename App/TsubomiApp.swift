import SwiftUI
import TsubomiCore

@main
struct TsubomiApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    private var model: AppModel { delegate.model }

    var body: some Scene {
        Window("Tsubomi", id: AppModel.windowID) {
            MainView(model: model)
                .frame(minWidth: Tune.leastWindow.width, minHeight: Tune.leastWindow.height)
                // Empty: it's there for the room it makes around the traffic
                // lights. In full screen it comes only with the menu bar.
                .toolbar { ToolbarItem { Color.clear.frame(width: 1, height: 1) }.sharedBackgroundVisibility(.hidden) }
                .toolbar(removing: .title)
                .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
                .windowToolbarFullScreenVisibility(.onHover)
                .onOpenURL(perform: model.open)
        }
        .windowToolbarStyle(.unifiedCompact)
        .defaultSize(Tune.window)
        .commands { Menus(model: model) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private var input: WindowInput?

    func applicationDidFinishLaunching(_ notification: Notification) { input = WindowInput(model: model) }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// The last change may still be waiting to be written.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard model.hasUnsaved else { return .terminateNow }
        Task {
            await model.save()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

/// Everything the window does has a menu item, so it can be found there with
/// its key. On its own, so that it follows the model: written into the scene,
/// the menus keep the order and the undo they started with.
private struct Menus: Commands {
    let model: AppModel

    /// Keys without ⌘ would be typed into a panel's name field.
    private var hasPhoto: Bool { model.photo != nil && !model.isAsking }

    var body: some Commands {
        CommandGroup(after: .appSettings) {
            Button("Open Configuration File", action: model.openConfigFile)
        }
        CommandGroup(replacing: .newItem) {
            Button("Open…", action: model.chooseAndOpen).keyboardShortcut("o").disabled(model.isAsking)
        }
        CommandGroup(before: .saveItem) {
            Button("Export…", action: model.export).keyboardShortcut("e").disabled(!hasPhoto)
        }
        CommandGroup(replacing: .undoRedo) {
            Button("Undo", action: model.undo).keyboardShortcut("z").disabled(!model.canUndo)
            Button("Redo", action: model.redo).keyboardShortcut("z", modifiers: [.command, .shift]).disabled(!model.canRedo)
        }
        CommandMenu("Tools") {
            ForEach(Array(model.config.tools.enumerated()), id: \.element) { index, tool in
                Button(tool.name) { model.open(tool) }.keyboardShortcut(KeyEquivalent(Character("\(index + 1)"))).disabled(!hasPhoto || tool == .raw && !model.isRaw)
            }
            Divider()
            Button(model.isPainting ? "Stop Painting Mask" : "Paint Mask", action: model.togglePainting).keyboardShortcut("m", modifiers: []).disabled(!hasPhoto || model.layer?.tool.isLayer != true)
            Button("Turn Clockwise") { model.turn(clockwise: true) }.keyboardShortcut("r", modifiers: []).disabled(!hasPhoto || model.layer?.tool != .crop)
            Button("Turn Counterclockwise") { model.turn(clockwise: false) }.keyboardShortcut("r", modifiers: .shift).disabled(!hasPhoto || model.layer?.tool != .crop)
        }
        CommandGroup(before: .sidebar) {
            Picker("Panels", selection: Binding { model.config.panels } set: { new in model.configure { $0.panels = new } }) {
                Text("Docked").tag(Config.Panels.docked).keyboardShortcut("1", modifiers: [.command, .option])
                Text("Floating").tag(Config.Panels.floating).keyboardShortcut("2", modifiers: [.command, .option])
            }
            .pickerStyle(.inline)
            Picker("Tools", selection: Binding { model.config.marks } set: { new in model.configure { $0.marks = new } }) {
                Text("Kanji").tag(Config.Marks.kanji)
                Text("Icons").tag(Config.Marks.icons)
            }
            .pickerStyle(.inline)
            Button("All in View", action: model.loupe.fit).keyboardShortcut("0").disabled(!hasPhoto)
            Button("Actual Size") { model.loupe.toggleActual() }.keyboardShortcut("z", modifiers: []).disabled(!hasPhoto)
            Button("Zoom In") { model.loupe.step(1) }.keyboardShortcut("+").disabled(!hasPhoto)
            Button("Zoom Out") { model.loupe.step(-1) }.keyboardShortcut("-").disabled(!hasPhoto)
            Divider()
            Button(model.isBlack ? "White Background" : "Black Background", action: model.toggleBackground).keyboardShortcut("b", modifiers: []).disabled(model.isAsking)
            Button(model.showsLayers ? "Hide Layers" : "Show Layers") { withAnimation(Tune.open) { model.showsLayers.toggle() } }.keyboardShortcut("s", modifiers: [.command, .control])
            Divider()
        }
    }
}

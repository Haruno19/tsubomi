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
                .background(WindowTouch(model: model))
                .onOpenURL(perform: model.open)
        }
        .windowToolbarStyle(.unifiedCompact)
        .defaultSize(Tune.window)
        .commands { Menus(model: model) }
    }
}

/// What only the window itself can do: the dot in its close button for changes
/// that aren't saved, and closing. The app goes with its window, so closing it
/// is quitting, which can still be thought better of.
private struct WindowTouch: NSViewRepresentable {
    /// Asked here and not in the scene, which every change would make anew.
    let model: AppModel

    func makeNSView(context: Context) -> Holder { Holder() }
    func updateNSView(_ holder: Holder, context: Context) { holder.hasUnsaved = model.hasUnsaved }

    final class Holder: NSView {
        var hasUnsaved = false { didSet { window?.isDocumentEdited = hasUnsaved } }

        override func viewDidMoveToWindow() {
            window?.isDocumentEdited = hasUnsaved
            // Or nobody says where the fingers are: see `WindowInput`.
            window?.contentView?.allowedTouchTypes.insert(.indirect)
            let button = window?.standardWindowButton(.closeButton)
            button?.target = NSApp
            button?.action = #selector(NSApplication.terminate)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private var input: WindowInput?

    func applicationDidFinishLaunching(_ notification: Notification) { input = WindowInput(model: model) }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// Closing the window comes here too, while it's still there to ask in:
    /// see `WindowTouch`. Logging out waits for the answer.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard model.hasUnsaved else { return .terminateNow }
        Task { sender.reply(toApplicationShouldTerminate: await model.mayLeave()) }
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
        CommandGroup(replacing: .saveItem) {
            Button("Save") { Task { await model.save() } }.keyboardShortcut("s").disabled(!hasPhoto)
            Button("Export…", action: model.export).keyboardShortcut("e").disabled(!hasPhoto)
            Divider()
            Button("Close") { NSApp.terminate(nil) }.keyboardShortcut("w")
        }
        CommandGroup(replacing: .undoRedo) {
            Button("Undo", action: model.undo).keyboardShortcut("z").disabled(!model.canUndo)
            Button("Redo", action: model.redo).keyboardShortcut("z", modifiers: [.command, .shift]).disabled(!model.canRedo)
        }
        CommandMenu("Tools") {
            ForEach(Array(model.tools.enumerated()), id: \.element) { index, tool in
                Button(tool.name) { model.open(tool) }.keyboardShortcut(KeyEquivalent(Character("\(index + 1)"))).disabled(!hasPhoto)
            }
            Divider()
            Button(model.outline.open.map { "Done with \($0.tool.name)" } ?? "Done", action: model.close).keyboardShortcut(.return, modifiers: []).disabled(!hasPhoto || model.outline.open == nil)
            Divider()
            Group {
                mask("Paint Mask", with: .brush, "m")
                mask("Linear Mask", with: .linear, "l")
                mask("Circular Mask", with: .circle, "c")
            }
            .disabled(!hasPhoto || model.outline.open?.tool.isLayer != true)
            Button(model.hand != .brush ? "Flip Mask" : model.isErasing ? "Paint with Brush" : "Erase with Brush", action: model.flipMask).keyboardShortcut("x", modifiers: []).disabled(!hasPhoto || !model.isMasking)
            Divider()
            Group {
                Button("Duplicate Layer") { model.selected.map(model.duplicate) }.keyboardShortcut("d").disabled(model.outline.open?.canBeDuplicated != true)
                Button(model.outline.open?.isHidden == true ? "Show Layer" : "Hide Layer") { model.selected.map(model.toggleHidden) }.keyboardShortcut("h", modifiers: [])
                Button(model.isShaping ? "Delete Shape" : "Delete Layer", action: model.delete).keyboardShortcut(.delete, modifiers: [])
            }
            .disabled(!hasPhoto || model.outline.open == nil)
            Divider()
            Button("Turn Clockwise") { model.turn(clockwise: true) }.keyboardShortcut("r", modifiers: []).disabled(!hasPhoto || model.outline.open?.tool != .crop)
            Button("Turn Counterclockwise") { model.turn(clockwise: false) }.keyboardShortcut("r", modifiers: .shift).disabled(!hasPhoto || model.outline.open?.tool != .crop)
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

    private func mask(_ name: String, with hand: AppModel.Hand, _ key: KeyEquivalent) -> some View {
        Button(model.hand == hand ? "Done with Mask" : name) { model.mask(with: hand) }.keyboardShortcut(key, modifiers: [])
    }
}

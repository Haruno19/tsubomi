import IOSurface
import SwiftUI
import TsubomiCore
import TsubomiImaging

/// The photo on its canvas: seen, zoomed, painted on and cropped.
struct PhotoView: View {
    let model: AppModel
    /// Its own, and not what's chosen now: as one arrangement gives way to
    /// the other both are there for a moment, and the one that's leaving
    /// mustn't say where the photo is.
    let panels: Config.Panels
    @State private var isStroking = false
    @State private var dragged = CGSize.zero
    /// Where the pointer is while painting or reading tones, on the canvas and
    /// not on the photo, which can be moved under it.
    @State private var pointer: CGPoint?
    @Environment(\.displayScale) private var displayScale

    private var loupe: Loupe { model.loupe }
    private var isCurrent: Bool { panels == model.config.panels }

    var body: some View {
        GeometryReader { space in
            if let print = model.print {
                let framing = framing(in: space.size, of: print), frame = framing.frame(of: loupe.place), closeUp = closeUp(of: print, in: frame, framing.canvas)
                ZStack {
                    picture(print, frame.size)
                        .overlay { if model.isWhole { CropFrame(model: model) } }
                        .overlay { if model.outline.open?.tool == .vignette, !model.isMasking, model.look == .edited { CenterHandle(model: model) } }
                        .overlay { if let hand = model.hand, hand != .brush, model.showsMask { ShapeFrame(model: model, hand: hand) } }
                        .contentShape(.rect)
                        .gesture(paint(on: frame), isEnabled: model.isPainting)
                        .pointerVisibility(model.isPainting ? .hidden : .automatic)
                        .position(x: frame.midX, y: frame.midY)
                        .scaleEffect(loupe.give, anchor: UnitPoint(x: framing.clear.midX / space.size.width, y: framing.clear.midY / space.size.height))
                    if model.isPainting {
                        Pointer { pointer = $0 }
                        if let pointer, frame.contains(pointer), !model.isUnderPanel(pointer) { ring.position(pointer) }
                    }
                    if isCurrent, model.readsTones { ToneReader(model: model, frame: frame, pointer: $pointer) }
                    if model.look != .edited {
                        Text(lookName).font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white)
                            .padding(.horizontal, 10).padding(.vertical, 5).background(.black.opacity(0.55), in: .capsule)
                            .position(x: framing.clear.midX, y: max(frame.minY, framing.clear.minY) + 24)
                    }
                }
                .contentShape(.rect)
                // Masking takes the drag; two fingers still move the photo then.
                .gesture(pan, isEnabled: !model.isMasking)
                .onChange(of: framing, initial: true) { if isCurrent { loupe.framing = framing } }
                .onChange(of: closeUp) { if isCurrent { model.look(closely: closeUp) } }
            }
        }
        .clipped()
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { if isCurrent { loupe.canvas = $0 } }
        .accessibilityElement()
        .accessibilityLabel(model.photo?.name ?? "Photo")
        .accessibilityAddTraits(.isImage)
    }

    private func picture(_ print: Darkroom.Print, _ size: CGSize) -> some View {
        Picture(image: print.image)
            .frame(width: size.width, height: size.height)
            .overlay(alignment: .topLeading) {
                if let closeUp = print.closeUp {
                    Picture(image: closeUp.image)
                        .frame(width: closeUp.region.width * size.width, height: closeUp.region.height * size.height)
                        .offset(x: closeUp.region.minX * size.width, y: closeUp.region.minY * size.height)
                }
            }
    }

    private var lookName: String {
        switch model.look {
        case .edited: ""
        case .without: "Without \(model.outline.open?.tool.name ?? "the layer")"
        case .sameCrop: "Without edits"
        case .original: "Original"
        }
    }

    // MARK: Gestures

    private var pan: some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .global).onChanged { drag in
            loupe.pan(by: CGSize(width: drag.translation.width - dragged.width, height: drag.translation.height - dragged.height))
            dragged = drag.translation
            // Nothing else says where it is while it drags.
            pointer = CGPoint(x: drag.location.x - loupe.canvas.minX, y: drag.location.y - loupe.canvas.minY)
        }.onEnded { _ in dragged = .zero }
    }

    private func paint(on frame: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 0).onChanged { drag in
            if !isStroking {
                isStroking = true
                model.startStroke(side: max(frame.width, frame.height))
            }
            pointer = CGPoint(x: frame.minX + drag.location.x, y: frame.minY + drag.location.y)
            model.paint(CGPoint(x: drag.location.x / frame.width, y: drag.location.y / frame.height))
        }.onEnded { _ in isStroking = false }
    }

    /// Black in white, to be seen on anything.
    private var ring: some View {
        let side = model.brushRadius * 2
        return Circle().strokeBorder(.white.opacity(0.9), lineWidth: 1.5).background { Circle().inset(by: -1).strokeBorder(.black.opacity(0.5), lineWidth: 1) }
            .frame(width: side, height: side).allowsHitTesting(false)
    }

    // MARK: Places

    /// The panels' sizes are known, so what they leave clear is too, before
    /// they've even finished sliding in.
    private func framing(in size: CGSize, of print: Darkroom.Print) -> Framing {
        var framing = Framing()
        framing.canvas = CGRect(origin: .zero, size: size)
        framing.photo = CGSize(width: print.image.width, height: print.image.height)
        framing.actual = print.size.width / CGFloat(print.image.width) / displayScale
        func room(_ top: CGFloat, _ left: CGFloat, _ bottom: CGFloat, _ right: CGFloat, _ margin: CGFloat) -> CGRect {
            CGRect(x: left + margin, y: top + margin, width: max(size.width - left - right - margin * 2, 40), height: max(size.height - top - bottom - margin * 2, 40))
        }
        switch panels {
        case .docked:
            framing.open = room(0, 0, 0, 0, Tune.dockedMargin)
            framing.clear = framing.open
        case .floating:
            // The bars go from side to side, so what's under one is hidden all
            // along; a panel only lies on a corner of the photo.
            let top = Tune.strip - Tune.barInset, bottom = Tune.barInset + Tune.floatingTools
            framing.open = room(top, 0, bottom, 0, Tune.floatingMargin)
            framing.clear = room(top, model.showsLayers && model.outline.hasLayers ? Tune.panelInset + Tune.layersWidth : 0,
                                 bottom, model.outline.open == nil ? 0 : Tune.panelInset + Tune.settingsWidth, Tune.floatingMargin)
        }
        return framing
    }

    /// What's in view, once the screen has more pixels for it than the
    /// preview and the file has them to give.
    private func closeUp(of print: Darkroom.Print, in frame: CGRect, _ canvas: CGRect) -> Darkroom.CloseUp? {
        let across = frame.width * displayScale
        guard across > CGFloat(print.image.width) * 1.02, print.size.width > CGFloat(print.image.width) * 1.01 else { return nil }
        let seen = frame.intersection(canvas.insetBy(dx: -canvas.width * Tune.closeUpMargin, dy: -canvas.height * Tune.closeUpMargin))
        guard !seen.isEmpty else { return nil }
        return .init(region: CGRect(x: (seen.minX - frame.minX) / frame.width, y: (seen.minY - frame.minY) / frame.height, width: seen.width / frame.width, height: seen.height / frame.height),
                     scale: min(1, across / print.size.width))
    }
}

/// A picture already on the graphics card, shown from there: SwiftUI's own
/// `Image` would want it back.
private struct Picture: NSViewRepresentable {
    let image: Darkroom.Picture

    func makeNSView(context: Context) -> Holder { Holder() }
    func updateNSView(_ holder: Holder, context: Context) {
        if holder.surface !== image.surface { holder.surface = image.surface }
    }

    final class Holder: NSView {
        var surface: IOSurface? { didSet { layer?.contents = surface } }

        init() {
            super.init(frame: .zero)
            wantsLayer = true
            layerContentsRedrawPolicy = .never
            layer?.contentsGravity = .resize
        }

        required init?(coder: NSCoder) { nil }
        /// The gestures are SwiftUI's.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

/// Says where the pointer is over it. SwiftUI's own hover goes quiet while the
/// pointer is hidden, as it is over the photo when painting.
private struct Pointer: NSViewRepresentable {
    let moved: (CGPoint?) -> Void

    func makeNSView(context: Context) -> Reader { Reader() }
    func updateNSView(_ reader: Reader, context: Context) { reader.moved = moved }

    final class Reader: NSView {
        var moved: (CGPoint?) -> Void = { _ in }

        init() {
            super.init(frame: .zero)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
        }

        required init?(coder: NSCoder) { nil }
        override var isFlipped: Bool { true }
        /// The gestures are SwiftUI's.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        /// Painting begins with a key, too, with the pointer there already.
        override func viewDidMoveToWindow() {
            guard let window else { return }
            Task {
                let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
                moved(bounds.contains(point) ? point : nil)
            }
        }

        override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
        override func mouseMoved(with event: NSEvent) { moved(convert(event.locationInWindow, from: nil)) }
        override func mouseExited(with event: NSEvent) { moved(nil) }
    }
}

/// Tells the model which point of the picture the pointer is on. By itself, so
/// that moving the pointer has nothing else made anew.
private struct ToneReader: View {
    let model: AppModel
    /// The photo's, on the canvas.
    let frame: CGRect
    @Binding var pointer: CGPoint?

    private var place: CGPoint? {
        guard let pointer, frame.contains(pointer), model.loupe.framing.canvas.contains(pointer), !model.isUnderPanel(pointer) else { return nil }
        return CGPoint(x: (pointer.x - frame.minX) / frame.width, y: (pointer.y - frame.minY) / frame.height)
    }

    var body: some View {
        Pointer { pointer = $0 }
            .onChange(of: place, initial: true) { model.point(at: place) }
            .onDisappear { model.point(at: nil) }
    }
}

/// Something to take hold of: white in black, to be seen on anything.
private struct Dot: View {
    let isHeld: Bool, isHovered: Bool

    var body: some View {
        Circle().fill(.white.opacity(isHeld ? 0.5 : isHovered ? 0.35 : 0.2)).strokeBorder(.white.opacity(0.95), lineWidth: 1.5)
            .background { Circle().inset(by: -1).strokeBorder(.black.opacity(0.5), lineWidth: 1) }
            .overlay { Circle().fill(.white).frame(width: 4, height: 4) }
            .frame(width: Tune.centerHandle, height: Tune.centerHandle)
    }
}

/// Where the vignette goes around, to be dragged. A double click puts it back
/// in the photo's middle.
private struct CenterHandle: View {
    let model: AppModel
    /// From the pointer to the middle of the handle, so nothing jumps.
    @State private var slip: CGSize?
    @State private var isHovered = false

    var body: some View {
        GeometryReader { space in
            // Cut away by a crop, it waits at the side it's past.
            let center = model.center ?? Layer.middle, at = CGPoint(x: min(max(center.x, 0), 1) * space.size.width, y: min(max(center.y, 0), 1) * space.size.height)
            Dot(isHeld: slip != nil, isHovered: isHovered)
                .contentShape(Circle().inset(by: -Tune.handleReach / 2))
                .onHover { isHovered = $0 }
                .pointerStyle(slip == nil ? .grabIdle : .grabActive)
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space)).onChanged { drag in
                    if slip == nil {
                        model.note()
                        slip = CGSize(width: at.x - drag.startLocation.x, height: at.y - drag.startLocation.y)
                    }
                    guard let slip, drag.translation != .zero else { return }
                    move(to: CGPoint(x: drag.location.x + slip.width, y: drag.location.y + slip.height), in: space.size)
                }.onEnded { _ in slip = nil })
                .simultaneousGesture(TapGesture(count: 2).onEnded {
                    model.note()
                    model.change { $0.center = Layer.middle }
                })
                .position(at)
        }
        .coordinateSpace(.named(Self.space))
        .accessibilityElement()
        .accessibilityLabel("Vignette's center")
    }

    private static let space = "photo"

    /// It catches in the middle of what's shown, which a crop may have moved.
    private func move(to point: CGPoint, in size: CGSize) {
        let middle = CGPoint(x: size.width / 2, y: size.height / 2), isCaught = hypot(point.x - middle.x, point.y - middle.y) <= Tune.zeroHold / 2
        let old = model.center
        model.center = isCaught ? Layer.middle : CGPoint(x: min(max(point.x / size.width, 0), 1), y: min(max(point.y / size.height, 0), 1))
        if isCaught, model.center != old { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
    }
}

/// A mask's gradients, or its circles. Each moves by its middle and is pulled
/// by its ends or its edge; from anywhere else another is drawn, inside one
/// that's there too. The photo is whole while they're shown, so its places are
/// the mask's.
private struct ShapeFrame: View {
    let model: AppModel
    let hand: AppModel.Hand
    @State private var hold: Hold?
    @State private var hovered: Handle?

    private enum Part { case from, to, edge, all }
    private struct Handle: Equatable { var shape: Int, part: Part }

    private struct Hold {
        /// `nil` for a new one.
        var part: Part?
        /// A new one has no place among the others until it's drawn.
        var index: Int?
        var start: Mask.Shape?
    }

    /// Only those of the kind that's being made, and where they are among all.
    private var shapes: [(index: Int, shape: Mask.Shape)] {
        (model.layer?.mask.shapes ?? []).enumerated().filter { AppModel.Hand($0.element) == hand }.map { ($0.offset, $0.element) }
    }

    var body: some View {
        GeometryReader { space in
            let size = space.size, shapes = shapes, chosen = model.shape
            ZStack {
                Canvas { canvas, size in
                    for (index, shape) in shapes { draw(shape, isChosen: index == chosen, on: canvas, size) }
                }
                ForEach(shapes, id: \.index) { index, shape in
                    ForEach(handles(of: shape), id: \.part) { part, place in
                        let handle = Handle(shape: index, part: part)
                        Dot(isHeld: hold?.part == part && hold?.index == index, isHovered: hovered == handle).opacity(index == chosen ? 1 : Self.faint).position(point(place, in: size))
                    }
                }
            }
            // Past the photo's sides too: an end may be right on one.
            .contentShape(Rectangle().inset(by: -Tune.handleReach))
            .onContinuousHover { phase in
                if case .active(let at) = phase { hovered = handle(at: at, in: size) } else { hovered = nil }
            }
            .pointerStyle(hold?.part != nil ? .grabActive : hold == nil && hovered != nil ? .grabIdle : .rectSelection)
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in pull(drag, in: size) }.onEnded { _ in hold = nil })
        }
        .accessibilityElement()
        .accessibilityLabel(hand == .linear ? "Linear mask" : "Circular mask")
    }

    /// Of those that aren't being set.
    private static let faint = 0.5

    private func draw(_ shape: Mask.Shape, isChosen: Bool, on canvas: GraphicsContext, _ size: CGSize) {
        var canvas = canvas
        canvas.opacity = isChosen ? 1 : Self.faint
        // Whole where all of the layer is, broken where there's none.
        func draw(_ line: Path, isWhole: Bool) {
            let dash: [CGFloat] = isWhole ? [] : [5, 4]
            canvas.stroke(line, with: .color(.black.opacity(0.45)), style: StrokeStyle(lineWidth: 3, dash: dash))
            canvas.stroke(line, with: .color(.white.opacity(0.9)), style: StrokeStyle(lineWidth: 1, dash: dash))
        }
        switch shape {
        case .linear(let linear):
            let from = point(linear.from, in: size), to = point(linear.to, in: size), length = max(hypot(to.x - from.x, to.y - from.y), 1), far = size.width + size.height
            let across = CGSize(width: -(to.y - from.y) / length * far, height: (to.x - from.x) / length * far)
            for (at, isWhole) in [(from, true), (to, false)] {
                draw(Path { $0.move(to: CGPoint(x: at.x - across.width, y: at.y - across.height)); $0.addLine(to: CGPoint(x: at.x + across.width, y: at.y + across.height)) }, isWhole: isWhole)
            }
        case .circle(let circle):
            let center = point(circle.center, in: size), radius = circle.radius * max(size.width, size.height), inner = radius * (1 - circle.softness)
            for (radius, isWhole) in [(radius, circle.isOutside), (inner, !circle.isOutside)] where radius > 0 {
                draw(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)), isWhole: isWhole)
            }
        }
    }

    private func point(_ place: CGPoint, in size: CGSize) -> CGPoint { CGPoint(x: place.x * size.width, y: place.y * size.height) }

    /// The dots. A circle's edge is taken hold of too, all along.
    private func handles(of shape: Mask.Shape) -> [(part: Part, place: CGPoint)] {
        switch shape {
        case .linear(let linear): [(.from, linear.from), (.all, CGPoint(x: (linear.from.x + linear.to.x) / 2, y: (linear.from.y + linear.to.y) / 2)), (.to, linear.to)]
        case .circle(let circle): [(.all, circle.center)]
        }
    }

    /// The nearest, so that however small a shape is, or near another, all of
    /// it can be reached.
    private func handle(at pointer: CGPoint, in size: CGSize) -> Handle? {
        var nearest: (handle: Handle, away: CGFloat)?
        for (index, shape) in shapes {
            var near = handles(of: shape).map { part, place in (part: part, away: hypot(pointer.x - place.x * size.width, pointer.y - place.y * size.height)) }
            if case .circle(let circle) = shape { near.append((.edge, abs(near[0].away - circle.radius * max(size.width, size.height)))) }
            for (part, away) in near where away <= Tune.handleReach && away < nearest?.away ?? .infinity { nearest = (Handle(shape: index, part: part), away) }
        }
        return nearest?.handle
    }

    private func pull(_ drag: DragGesture.Value, in size: CGSize) {
        if hold == nil {
            model.note()
            let handle = handle(at: drag.startLocation, in: size)
            if let handle { model.take(shape: handle.shape) }
            hold = Hold(part: handle?.part, index: handle?.shape, start: handle.flatMap { handle in shapes.first { $0.index == handle.shape }?.shape })
        }
        guard let hold, drag.translation != .zero else { return }
        if hold.index == nil, hypot(drag.translation.width, drag.translation.height) < Tune.leastDrag { return }
        let long = max(size.width, size.height)
        func place(_ at: CGPoint) -> CGPoint { CGPoint(x: min(max(at.x / size.width, 0), 1), y: min(max(at.y / size.height, 0), 1)) }
        /// From where it started, so nothing jumps, and never off the photo.
        func moved(_ start: CGPoint) -> CGPoint { place(CGPoint(x: start.x * size.width + drag.translation.width, y: start.y * size.height + drag.translation.height)) }
        func show(_ shape: Mask.Shape) { if let index = hold.index { model.put(shape, at: index) } else { self.hold?.index = model.add(shape) } }
        switch (hand, hold.part, hold.start) {
        case (.linear, .from, .linear(var linear)):
            linear.from = caught(moved(linear.from), beside: linear.to, in: size)
            show(.linear(linear))
        case (.linear, .to, .linear(var linear)):
            linear.to = caught(moved(linear.to), beside: linear.from, in: size)
            show(.linear(linear))
        case (.linear, .all, .linear(let linear)):
            // Both by as much as both can, or it would turn at the photo's edge.
            let x = min(max(drag.translation.width / size.width, -min(linear.from.x, linear.to.x)), 1 - max(linear.from.x, linear.to.x))
            let y = min(max(drag.translation.height / size.height, -min(linear.from.y, linear.to.y)), 1 - max(linear.from.y, linear.to.y))
            show(.linear(Mask.Linear(from: CGPoint(x: linear.from.x + x, y: linear.from.y + y), to: CGPoint(x: linear.to.x + x, y: linear.to.y + y))))
        case (.linear, _, _):
            let from = place(drag.startLocation)
            show(.linear(Mask.Linear(from: from, to: caught(place(drag.location), beside: from, in: size))))
        case (.circle, .all, .circle(var circle)):
            circle.center = moved(circle.center)
            show(.circle(circle))
        case (.circle, .edge, .circle(var circle)):
            let center = point(circle.center, in: size)
            func away(_ at: CGPoint) -> CGFloat { hypot(at.x - center.x, at.y - center.y) }
            circle.radius = min(max(circle.radius + (away(drag.location) - away(drag.startLocation)) / long, Tune.leastCircle), 1)
            show(.circle(circle))
        case (.circle, _, _):
            show(.circle(Mask.Circle(center: place(drag.startLocation), radius: min(max(hypot(drag.translation.width, drag.translation.height) / long, Tune.leastCircle), 1))))
        case (.brush, _, _): break
        }
    }

    /// It catches upright and level, as a horizon would have it.
    private func caught(_ place: CGPoint, beside other: CGPoint, in size: CGSize) -> CGPoint {
        let x = abs(place.x - other.x) * size.width, y = abs(place.y - other.y) * size.height, near = Tune.zeroHold / 2
        var place = place
        if x <= near, y > near { place.x = other.x } else if y <= near, x > near { place.y = other.y } else { return place }
        if let index = hold?.index, case .linear(let now) = shapes.first(where: { $0.index == index })?.shape, now.from.x != now.to.x, now.from.y != now.to.y {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        return place
    }
}

/// What's kept of the photo, to pull by its corners and sides or to slide.
private struct CropFrame: View {
    let model: AppModel
    @State private var hold: Hold?
    @State private var hovered: Crop.Handle?

    private struct Hold {
        /// `nil` for all of it.
        var handle: Crop.Handle?
        var start: CGRect
        /// From the pointer to what it took hold of, so nothing jumps.
        var slip: CGSize
    }

    private var rect: CGRect { model.layer?.crop.rect ?? Crop.whole }

    var body: some View {
        GeometryReader { space in
            let size = space.size
            Canvas { canvas, size in
                let kept = CGRect(x: rect.minX * size.width, y: rect.minY * size.height, width: rect.width * size.width, height: rect.height * size.height)
                var rest = Path(CGRect(origin: .zero, size: size))
                rest.addRect(kept)
                canvas.fill(rest, with: .color(.black.opacity(hold == nil ? 0.6 : 0.4)), style: FillStyle(eoFill: true))
                var thirds = Path()
                for part in [1 / 3.0, 2 / 3.0] {
                    thirds.move(to: CGPoint(x: kept.minX + kept.width * part, y: kept.minY)); thirds.addLine(to: CGPoint(x: kept.minX + kept.width * part, y: kept.maxY))
                    thirds.move(to: CGPoint(x: kept.minX, y: kept.minY + kept.height * part)); thirds.addLine(to: CGPoint(x: kept.maxX, y: kept.minY + kept.height * part))
                }
                canvas.stroke(thirds, with: .color(.white.opacity(hold == nil ? 0.25 : 0.5)), lineWidth: 0.5)
                canvas.stroke(Path(kept.insetBy(dx: 0.5, dy: 0.5)), with: .color(.white.opacity(0.7)), lineWidth: 1)
                let arm = min(20, kept.width / 3, kept.height / 3)
                var corners = Path()
                for (x, y, dx, dy) in [(kept.minX, kept.minY, 1, 1), (kept.maxX, kept.minY, -1, 1), (kept.minX, kept.maxY, 1, -1), (kept.maxX, kept.maxY, -1, -1)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
                    corners.move(to: CGPoint(x: x + dx * arm, y: y + dy * 1.5))
                    corners.addLine(to: CGPoint(x: x + dx * 1.5, y: y + dy * 1.5))
                    corners.addLine(to: CGPoint(x: x + dx * 1.5, y: y + dy * arm))
                }
                canvas.stroke(corners, with: .color(.white), lineWidth: 3)
            }
            // Past the photo's sides too: that's where its corners are held.
            .contentShape(Rectangle().inset(by: -Tune.handleReach))
            .onContinuousHover { phase in
                if case .active(let point) = phase { hovered = handle(at: point, in: size) } else { hovered = nil }
            }
            .pointerStyle(style)
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in pull(drag, in: size) }.onEnded { _ in hold = nil })
        }
    }

    private func handle(at point: CGPoint, in size: CGSize) -> Crop.Handle? {
        func distance(_ handle: Crop.Handle) -> CGFloat {
            let x = (handle.x < 0 ? rect.minX : rect.maxX) * size.width, y = (handle.y < 0 ? rect.minY : rect.maxY) * size.height
            let isAlong = (handle.x != 0 || (rect.minX * size.width...rect.maxX * size.width).contains(point.x)) && (handle.y != 0 || (rect.minY * size.height...rect.maxY * size.height).contains(point.y))
            return isAlong ? max(handle.x == 0 ? 0 : abs(point.x - x), handle.y == 0 ? 0 : abs(point.y - y)) : .infinity
        }
        // A corner before the sides that meet in it.
        let near = Crop.Handle.allCases.filter { distance($0) <= Tune.handleReach }
        return near.first { $0.x != 0 && $0.y != 0 } ?? near.min { distance($0) < distance($1) }
    }

    private func pull(_ drag: DragGesture.Value, in size: CGSize) {
        guard let layer = model.layer else { return }
        if hold == nil {
            model.note()
            let handle = handle(at: drag.startLocation, in: size)
            let x = handle.map { $0.x < 0 ? rect.minX : $0.x > 0 ? rect.maxX : rect.midX } ?? 0, y = handle.map { $0.y < 0 ? rect.minY : $0.y > 0 ? rect.maxY : rect.midY } ?? 0
            hold = Hold(handle: handle, start: rect, slip: CGSize(width: x - drag.startLocation.x / size.width, height: y - drag.startLocation.y / size.height))
        }
        guard let hold, drag.translation != .zero else { return }
        var crop = layer.crop
        // From where it started, or what it can't do now would add up.
        crop.rect = hold.start
        if let handle = hold.handle {
            crop.pull(handle, to: CGPoint(x: drag.location.x / size.width + hold.slip.width, y: drag.location.y / size.height + hold.slip.height), ratio: model.ratio(of: layer), aspect: model.aspect)
        } else {
            crop.move(by: CGSize(width: drag.translation.width / size.width, height: drag.translation.height / size.height))
        }
        model.change { $0.crop = crop }
    }

    private var style: PointerStyle {
        let positions: [Crop.Handle: FrameResizePosition] = [.topLeft: .topLeading, .top: .top, .topRight: .topTrailing, .right: .trailing, .bottomRight: .bottomTrailing, .bottom: .bottom, .bottomLeft: .bottomLeading, .left: .leading]
        if let position = (hold?.handle ?? hovered).flatMap({ positions[$0] }) { return .frameResize(position: position) }
        return hold == nil ? .grabIdle : .grabActive
    }
}

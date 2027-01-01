import CoreGraphics

/// What's kept of the photo, once it's been turned.
public struct Crop: Equatable, Sendable {
    /// Quarter turns, with the clock.
    public var turns = 0
    /// From 0 to 1, from the top left of the turned photo.
    public var rect = Crop.whole
    /// A ratio the other way round: 5:4 for 4:5.
    public var isSideways = false

    public static let whole = CGRect(x: 0, y: 0, width: 1, height: 1)
    /// Of the photo's side. Smaller and there'd be nothing to hold it by.
    public static let least = 0.05

    public init() {}

    public enum Ratio: Int, CaseIterable, Sendable {
        case free, original, square, fourFive, fourThree, threeTwo, sixteenNine

        public var name: String {
            switch self {
            case .free: "Free"
            case .original: "Original"
            case .square: "1:1"
            case .fourFive: "4:5"
            case .fourThree: "4:3"
            case .threeTwo: "3:2"
            case .sixteenNine: "16:9"
            }
        }

        public var canTurn: Bool { ![.free, .original, .square].contains(self) }

        /// Its name when it's the other way round.
        public var sidewaysName: String { canTurn ? name.split(separator: ":").reversed().joined(separator: ":") : name }

        /// Width over height, for a photo of ratio `aspect`; `nil` for any.
        public func value(aspect: Double, isSideways: Bool) -> Double? {
            let value: Double? = switch self {
            case .free: nil
            case .original: aspect
            case .square: 1
            case .fourFive: 4 / 5
            case .fourThree: 4 / 3
            case .threeTwo: 3 / 2
            case .sixteenNine: 16 / 9
            }
            return canTurn && isSideways ? value.map { 1 / $0 } : value
        }
    }

    /// What it's held by: a side or a corner.
    public enum Handle: CaseIterable, Sendable {
        case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left

        /// Which way it's from the middle: -1, 0 or 1.
        public var x: Int {
            switch self {
            case .topLeft, .left, .bottomLeft: -1
            case .top, .bottom: 0
            case .topRight, .right, .bottomRight: 1
            }
        }

        public var y: Int {
            switch self {
            case .topLeft, .top, .topRight: -1
            case .left, .right: 0
            case .bottomLeft, .bottom, .bottomRight: 1
            }
        }
    }

    /// The largest of a ratio around the middle of what's kept now.
    /// `aspect` is the turned photo's, here and below.
    public mutating func fit(_ ratio: Double?, aspect: Double) {
        guard let ratio else { return }
        let slope = aspect / ratio
        let size = slope > 1 ? CGSize(width: 1 / slope, height: 1) : CGSize(width: 1, height: slope)
        rect = CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height)
        move(by: .zero)
    }

    /// Slides it, stopping at the photo's sides.
    public mutating func move(by travel: CGSize) {
        rect.origin.x = min(max(rect.minX + travel.width, 0), 1 - rect.width)
        rect.origin.y = min(max(rect.minY + travel.height, 0), 1 - rect.height)
    }

    /// Pulls a side or a corner to `point`. The opposite one stays, and a
    /// ratio is kept if there is one.
    public mutating func pull(_ handle: Handle, to point: CGPoint, ratio: Double?, aspect: Double) {
        let anchor = CGPoint(x: handle.x < 0 ? rect.maxX : handle.x > 0 ? rect.minX : rect.midX,
                             y: handle.y < 0 ? rect.maxY : handle.y > 0 ? rect.minY : rect.midY)
        // From the anchor to the photo's side; both ways for a side's middle.
        func room(_ direction: Int, _ anchor: CGFloat) -> CGFloat {
            direction < 0 ? anchor : direction > 0 ? 1 - anchor : 2 * min(anchor, 1 - anchor)
        }
        let space = CGSize(width: room(handle.x, anchor.x), height: room(handle.y, anchor.y))
        var size = CGSize(width: handle.x == 0 ? rect.width : (point.x - anchor.x) * CGFloat(handle.x),
                          height: handle.y == 0 ? rect.height : (point.y - anchor.y) * CGFloat(handle.y))
        if let ratio {
            let slope = aspect / ratio
            var width = handle.x == 0 ? size.height / slope : handle.y == 0 ? size.width : max(size.width, size.height / slope)
            width = min(max(width, Self.least, Self.least / slope), space.width, space.height / slope)
            size = CGSize(width: width, height: width * slope)
        } else {
            if handle.x != 0 { size.width = min(max(size.width, Self.least), space.width) }
            if handle.y != 0 { size.height = min(max(size.height, Self.least), space.height) }
        }
        rect = CGRect(x: handle.x < 0 ? anchor.x - size.width : handle.x > 0 ? anchor.x : anchor.x - size.width / 2,
                      y: handle.y < 0 ? anchor.y - size.height : handle.y > 0 ? anchor.y : anchor.y - size.height / 2,
                      width: size.width, height: size.height)
    }

    /// Turns the photo a quarter with what's kept of it.
    public mutating func turn(clockwise: Bool) {
        turns = (turns + (clockwise ? 1 : 3)) % 4
        rect = clockwise ? CGRect(x: 1 - rect.maxY, y: rect.minX, width: rect.height, height: rect.width)
            : CGRect(x: rect.minY, y: 1 - rect.maxX, width: rect.height, height: rect.width)
        isSideways.toggle()
    }
}

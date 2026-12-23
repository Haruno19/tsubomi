import Foundation

/// What macOS is doing to the screen's colors, for whoever is judging a
/// photo's by it: Night Shift and True Tone both make everything warmer.
///
/// There's no public way to ask, so this asks the framework that System
/// Settings does, and only ever reads. If it's gone one day nothing is shown.
@Observable final class ScreenTint {
    private(set) var hasNightShift = false
    private(set) var hasTrueTone = false

    private let nightShift = client("CBBlueLightClient")
    private let trueTone = client("CBTrueToneClient")

    /// Either can be turned on from Control Center, or by the sunset, without
    /// the app hearing of it: so it looks every now and then.
    func watch() async {
        while !Task.isCancelled {
            let (night, tone) = (readNightShift(), readTrueTone())
            if night != hasNightShift { hasNightShift = night }
            if tone != hasTrueTone { hasTrueTone = tone }
            try? await Task.sleep(for: Tune.tintPause, tolerance: Tune.tintPause)
        }
    }

    private func readNightShift() -> Bool {
        // Whether it's running and whether it's on, then its schedule, in some 40 bytes.
        var status = [UInt8](repeating: 0, count: 128)
        let isRead = status.withUnsafeMutableBytes { bytes in bytes.baseAddress.flatMap { nightShift?.getBlueLightStatus?($0) } ?? false }
        return isRead && status[1] != 0
    }

    private func readTrueTone() -> Bool { trueTone?.available?() == true && trueTone?.enabled?() == true }

    private static func client(_ name: String) -> (any Client)? {
        guard dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY) != nil, let type = NSClassFromString(name) as? NSObject.Type else { return nil }
        return unsafeBitCast(type.init(), to: (any Client).self)
    }
}

/// The few methods asked for, all of which may not be there.
@objc private protocol Client {
    @objc optional func getBlueLightStatus(_ status: UnsafeMutableRawPointer) -> Bool
    @objc optional func available() -> Bool
    @objc optional func enabled() -> Bool
}

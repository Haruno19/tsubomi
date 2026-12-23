/// The films, by Snapseed's codes, since that's how the author knows them.
public enum Film: String, CaseIterable, Sendable {
    case kp1 = "KP1", kp2 = "KP2", ke2 = "KE2", fs1 = "FS1", fs2 = "FS2", fp1 = "FP1", tc1 = "TC1"

    public var code: String { rawValue }

    public var name: String {
        switch self {
        case .kp1: "Kodak Portra 400"
        case .kp2: "Kodak Portra 160"
        // Which one this is Snapseed doesn't say anywhere we've found.
        case .ke2: "Kodak KE2"
        case .fs1: "Fuji Superia 200"
        case .fs2: "Fuji Superia 800"
        case .fp1: "Fuji Pro 400h"
        case .tc1: "Technicolor"
        }
    }
}

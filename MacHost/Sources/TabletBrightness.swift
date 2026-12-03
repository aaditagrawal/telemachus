import Foundation

enum TabletBrightness {
    static let system: UInt8 = 255

    static func isValid(_ value: UInt8) -> Bool {
        (1...100).contains(value) || value == system
    }
}

import Foundation

enum TabletBrightness {
    static func isValid(_ value: UInt8) -> Bool {
        (1...100).contains(value)
    }
}

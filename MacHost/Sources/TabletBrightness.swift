import Foundation

struct TabletBrightness {
    struct Session: Hashable {
        let server: UUID
        let connection: UInt64
    }

    private var confirmed: UInt8?
    private var inFlight: UInt8?
    private var queued: UInt8?

    static func isValid(_ value: UInt8) -> Bool {
        (1...100).contains(value)
    }

    // Keep only the newest slider position while Android writes the previous one.
    mutating func request(_ level: UInt8) -> UInt8? {
        guard let confirmed, Self.isValid(level) else { return nil }
        if let inFlight {
            queued = level == inFlight ? nil : level
            return nil
        }
        guard level != confirmed else { return nil }
        inFlight = level
        return level
    }

    mutating func confirm(_ level: UInt8) -> UInt8? {
        confirmed = level
        inFlight = nil
        guard let next = queued else { return nil }
        queued = nil
        return request(next)
    }
}

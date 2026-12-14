import Foundation

/// Decides whether a hotkey hold was long enough to count as dictation.
/// Short taps are ignored so an accidental press never types anything.
struct PressGate {
    let minimumHold: TimeInterval
    private var pressedAt: Date?

    init(minimumHold: TimeInterval = 0.3) {
        self.minimumHold = minimumHold
    }

    var isPressed: Bool { pressedAt != nil }

    /// Records a press. Auto-repeat presses while already held keep the first timestamp.
    mutating func press(at date: Date) {
        if pressedAt == nil { pressedAt = date }
    }

    /// Closes the press. Returns true only if a press was open and held at least `minimumHold`.
    mutating func release(at date: Date) -> Bool {
        guard let start = pressedAt else { return false }
        pressedAt = nil
        return date.timeIntervalSince(start) >= minimumHold
    }
}

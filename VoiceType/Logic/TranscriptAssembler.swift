import Foundation

/// Joins streaming speech results: finalized text plus the latest volatile (still changing) guess.
struct TranscriptAssembler {
    private var finalized = ""
    private var volatile = ""

    mutating func add(_ text: String, isFinal: Bool) {
        if isFinal {
            finalized += text
            volatile = ""
        } else {
            volatile = text
        }
    }

    var text: String {
        (finalized + volatile).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

import AppKit

/// A copy of everything on a pasteboard (every item, every type) so it can be put back
/// after VoiceType borrows the clipboard to paste dictated text.
struct PasteboardSnapshot {
    /// Per item, its types in their original order (richest first) with their data.
    private let items: [[(type: NSPasteboard.PasteboardType, data: Data)]]

    static func capture(_ pasteboard: NSPasteboard) -> PasteboardSnapshot {
        let items = (pasteboard.pasteboardItems ?? []).map { item in
            item.types.compactMap { type in item.data(forType: type).map { (type: type, data: $0) } }
        }
        return PasteboardSnapshot(items: items)
    }

    func restore(to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        guard !items.isEmpty else { return }
        let restored = items.map { types in
            let item = NSPasteboardItem()
            for entry in types { item.setData(entry.data, forType: entry.type) }
            return item
        }
        pasteboard.writeObjects(restored)
    }
}

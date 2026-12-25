import AppKit

/// Everything on a pasteboard, so images, files and rich text can be put back later.
struct PasteboardSnapshot {
    private let items: [[NSPasteboard.PasteboardType: Data]]

    init(of pasteboard: NSPasteboard) {
        items = (pasteboard.pasteboardItems ?? []).compactMap { item in
            var itemData: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                itemData[type] = item.data(forType: type)
            }
            return itemData.isEmpty ? nil : itemData
        }
    }

    /// Replaces the contents of `pasteboard`. Returns false when they could not be written.
    func restore(to pasteboard: NSPasteboard) -> Bool {
        pasteboard.clearContents()
        guard !items.isEmpty else { return true }

        return pasteboard.writeObjects(items.map { itemData in
            let item = NSPasteboardItem()
            for (type, data) in itemData {
                item.setData(data, forType: type)
            }
            return item
        })
    }
}

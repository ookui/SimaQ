import AppKit

/// Test transfers without touching the system clipboard or requiring a pasteboard daemon.
final class FixturePasteboard: NoteTransfer {
    private var item = NSPasteboardItem()
    var types: [NSPasteboard.PasteboardType]? { item.types }
    var pasteboardItems: [NSPasteboardItem]? { [item] }
    func data(forType type: NSPasteboard.PasteboardType) -> Data? { item.data(forType:type) }
    func string(forType type: NSPasteboard.PasteboardType) -> String? { item.string(forType:type) }
    func propertyList(forType type: NSPasteboard.PasteboardType) -> Any? { item.propertyList(forType:type) }
    func storeNoteItem(_ value: NSPasteboardItem) -> Bool { item = value; return true }
}

import AppKit

extension NotePaste {
    static let imageFilenamePrefix = "simaq-"
    static let preserveDroppedImageFormat = true
}

// A tab supplies the whole file, including its original front matter. Never
// convert body-relative project offsets into tab selections or vice versa.
extension NativeReaderView {
    var editorContentWidth: CGFloat { NativeTheme.current.contentWidth }
    var acceptsActiveLine: Bool { editable }
    func notifyLiveResize(_ delta: CGFloat) { onResizeOffset?(delta) }
    func notifyPageLayout() { onPageLayout?() }
    func prepareDocumentHeader() {
        detectFrontMatter()
        styleFrontMatter()
    }
    func headerChanged(at offset: Int, in range: NSRange) -> Bool {
        if offset <= frontLength { return true }
        // A normal edit in the first paragraph should not relayout the entire
        // page. Only a delimiter at its start can change the folded header.
        guard range.location == 0, range.length >= 3 else { return false }
        let prefix = source.substring(to:3)
        return prefix == "---" || prefix == "..."
    }
    func configureWritingMenu(_ table: NativeTableView) {
        table.onWritingMenu = { [weak self] menu in self?.model.onContextMenu?(menu) }
    }
    func editorTextDidChange() {
        if !findQuery.isEmpty { find(findQuery, move:false) }
        model.onChange?()
    }
    func commitComposition() {
        guard pendingEdit != nil else { return }
        finishChange()
        model.onChange?()
    }
    func saveEditorChanges() { model.onSave?() }
    func handleEditorKey(_ event: NSEvent) -> Bool { model.onKeyDown?(event) == true }
    func appendEditorMenu(to menu: NSMenu, selection: NSRange) { model.onContextMenu?(menu) }
    func chooseLink() { model.onPickLink?() }
    func prepareEditorCommand(_ command: String) -> Bool { ensureDraft() }
    func flagsBeforeReplacing(_ range: NSRange) -> UInt32 {
        if range.length > 0 && source.substring(with:range).contains(where: \.isNewline) {
            pendingStructural = true
        }
        return NativeMarkdown.flags(source, in: NativeMarkdown.paragraphs(source, touching:range))
    }
    func trackSourceChange(_ note: InlineNoteDraft, previous: NSRange, delta: Int,
                           replacement: String, flags: inout UInt32) {
        if let start = titlePosition, NSMaxRange(previous) <= start {
            titlePosition = max(0, start+delta)
        }
        // There is no mirror buffer in a tab. Undo may bypass the delegate's
        // before-edit notification, so re-evaluate structure on those edits.
        pendingStructural = pendingStructural || edits.isUndoing || edits.isRedoing ||
            replacement.contains(where: \.isNewline)
    }
    func editableStyleRange(_ edited: NSRange) -> NSRange? {
        guard NSMaxRange(edited) <= storage.length else { return nil }
        var range = edited
        if range.location < frontLength { styleFrontMatter(); return nil }
        // Include the paired paragraph even when the last "=" was deleted.
        let end = NSMaxRange(edited)
        if edited.location > frontLength,
           storage.attribute(NativeMarkdown.setextKey,at:edited.location-1,effectiveRange:nil) != nil ||
           NativeMarkdown.titleUnderline(in:source,at:edited.location) {
            let before = line(at:edited.location-1)
            if !blocks.contains(where:{ NSIntersectionRange($0.range,before).length > 0 }) {
                range = NSUnionRange(before,range)
            }
        }
        if end < storage.length, NativeMarkdown.titleUnderline(in:source,at:end) {
            range = NSUnionRange(range,line(at:end))
        }
        return range
    }
}

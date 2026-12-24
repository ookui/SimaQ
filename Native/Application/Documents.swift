import AppKit
import CryptoKit
import NoteCore

enum TextScan {
    static func counts(_ string: String) -> SQCounts {
        let text = string.utf16
        if let value = text.withContiguousStorageIfAvailable({ sq_counts($0.baseAddress, $0.count) }) { return value }
        return Array(text).withUnsafeBufferPointer { sq_counts($0.baseAddress, $0.count) }
    }
    static func tokens(_ string: String, json: Bool) -> [SQSpan]? {
        let utf16 = Array(string.utf16)
        return utf16.withUnsafeBufferPointer { input in
            let count = sq_tokens(input.baseAddress, input.count, json ? 1 : 0, nil, 0)
            guard count >= 0, count <= 2_000_000 else { return nil }
            var output = Array(repeating: SQSpan(), count: count)
            let written = output.withUnsafeMutableBufferPointer {
                sq_tokens(input.baseAddress, input.count, json ? 1 : 0, $0.baseAddress, $0.count)
            }
            return written == count ? output : nil
        }
    }
    static func prettyJSON(_ source: String, tokens: [SQSpan]) -> String {
        let raw = source as NSString
        var result = source.hasPrefix("\u{feff}") ? "\u{feff}" : ""
        var last = ""
        for span in tokens {
            let token = raw.substring(with: span.range)
            if ((last == "[" || last == "{") && span.row != 4) ||
               (span.row == 4 && last != "[" && last != "{") || last == "," {
                result += "\n" + String(repeating:"  ", count:span.column)
            }
            if last == ":" { result += " " }
            result += token
            last = token
        }
        return result + (source.hasSuffix("\n") ? "\n" : "")
    }
}
extension SQSpan { var range: NSRange { NSRange(location:start, length:length) } }

/// Accessed only on the document queue. A close waits behind any in-flight
/// autosave and compares against its new version, never the last UI callback.
final class DocumentStore: @unchecked Sendable {
    let path: String
    private(set) var version: String
    private(set) var saved: String
    private(set) var pendingDay: String?
    let workspace: Workspace
    let root: URL
    private var hasDraft = false

    init(workspace: Workspace, path: String, pending: JSONObject? = nil) throws {
        guard let root = workspace.root else { throw SQError.message("请先打开资料库。") }
        self.workspace = workspace
        self.root = root
        self.path = path
        let record: JSONObject
        if let pending { record = pending; pendingDay = pending["date"] as? String }
        else { record = try workspace.call("read",["path":path]) as? JSONObject ?? [:] }
        guard let text = record["text"] as? String else { throw SQError.message("无法读取 " + path) }
        saved = text
        version = record["version"] as? String ?? ""
    }
    func draft(_ text: String) throws {
        guard root == workspace.root else { throw SQError.message("资料库已切换。") }
        _ = try workspace.call("draft",["path":path,"version":version,"text":text])
        hasDraft = true
    }
    func clearDraft() throws {
        if hasDraft {
            _ = try workspace.call("clearDraft",["path":path])
            hasDraft = false
        }
    }
    func adopt(_ record: JSONObject) {
        saved = record["text"] as? String ?? saved
        version = record["version"] as? String ?? version
        pendingDay = nil
    }
    func save(_ next: String) throws -> JSONObject? {
        guard root == workspace.root else { throw SQError.message("资料库已切换。") }
        if saved.utf8.elementsEqual(next.utf8) || (pendingDay != nil &&
           (next.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ||
            next.trimmingCharacters(in:.whitespacesAndNewlines) == saved.trimmingCharacters(in:.whitespacesAndNewlines))) {
            try clearDraft()
            return nil
        }
        try draft(next)
        var args: JSONObject = ["root":root.path,"path":path,"text":next,"version":version]
        if let day = pendingDay { args["day"] = day }
        guard let result = try workspace.call(pendingDay == nil ? "save" : "createJournal",args) as? JSONObject else {
            throw SQError.message("保存失败。")
        }
        if result["conflict"] as? Bool == true { return result }
        guard let updated = result["version"] as? String else { throw SQError.message("保存后无法确认文件版本。") }
        saved = next
        version = updated
        pendingDay = nil
        try clearDraft()
        return nil
    }
}

@MainActor final class DocumentTab {
    var path: String
    var pinned = false
    var state: JSONObject
    var store: DocumentStore?
    var rich: NativeReaderView?
    var references: PageReferences?
    var plain: SourcePane?
    var reader: ReaderController?
    var conflict: JSONObject?
    var pending = false
    var dirty = false
    var sourceMode = false
    var previewing = false
    var generation = 0
    var autosave: DispatchWorkItem?
    var draftJob: DispatchWorkItem?
    var scrollObserver: NSObjectProtocol?
    var baseline = ""
    var ext: String { (path as NSString).pathExtension.lowercased() }
    var markdown: Bool { ["md","markdown","mkd","mdown"].contains(ext) }
    var editable: Bool { markdown || ["txt","json","csv","svg"].contains(ext) }
    var html: Bool { ext == "html" || ext == "htm" }
    var textView: NSTextView? { sourceMode ? plain?.text : rich?.text }
    var text: String? { textView?.string }
    var composing: Bool { sourceMode ? plain?.text.hasMarkedText() == true : rich?.composing == true }
    var view: NSView? {
        if previewing || !editable { return reader?.view }
        if sourceMode { return plain }
        return rich
    }
    init(_ path: String, state: JSONObject = [:], pinned: Bool = false) {
        self.path = path
        self.state = state
        self.pinned = pinned
        sourceMode = editable && (!markdown || state["source"] as? Bool == true)
    }
    func capture() {
        if let reader, !previewing { state = reader.state() }
        if let textView {
            state["cursor"] = textView.selectedRange().location
            state["scrollTop"] = textView.enclosingScrollView?.contentView.bounds.minY ?? 0
            state["source"] = sourceMode
            if let rich { state["yamlCollapsed"] = rich.frontMatterCollapsed }
        }
    }
    func cancelSave() {
        autosave?.cancel()
        draftJob?.cancel()
        autosave = nil
        draftJob = nil
    }
    func dispose() {
        cancelSave()
        generation += 1
        if let scrollObserver { NotificationCenter.default.removeObserver(scrollObserver) }
        scrollObserver = nil
        rich?.detach()
        references = nil
        rich = nil
        plain = nil
        reader?.close()
        reader = nil
        previewing = false
        store = nil
    }
    deinit { if let scrollObserver { NotificationCenter.default.removeObserver(scrollObserver) } }
}

extension Host {
    func scheduleSave(_ tab: DocumentTab) {
        tab.cancelSave()
        guard let store = tab.store, !tab.composing, !slash.visible else { return }
        let revision = tab.generation
        let draft = DispatchWorkItem { [weak self, weak tab] in
            guard let self, let tab, tab.generation == revision, !tab.composing, let snapshot = tab.text else { return }
            self.io.async { [weak self] in
                do { try store.draft(snapshot) }
                catch { DispatchQueue.main.async { [weak self] in self?.notify(error.localizedDescription) } }
            }
        }
        let write = DispatchWorkItem { [weak self, weak tab] in
            guard let self, let tab, tab.generation == revision, !tab.composing,
                  tab.conflict == nil, let snapshot = tab.text else { return }
            self.io.async { [weak self, weak tab] in
                let result = Result { try store.save(snapshot) }
                DispatchQueue.main.async { [weak self, weak tab] in
                    guard let self, let tab, tab.generation == revision, tab.store === store else { return }
                    do { self.saved(tab, snapshot, conflict:try result.get()) }
                    catch { self.notify(error.localizedDescription) }
                }
            }
        }
        tab.draftJob = draft
        tab.autosave = write
        DispatchQueue.main.asyncAfter(deadline:.now()+0.18,execute:draft)
        DispatchQueue.main.asyncAfter(deadline:.now()+1.05,execute:write)
    }
    func saved(_ tab: DocumentTab, _ snapshot: String, conflict: JSONObject?) {
        tab.conflict = conflict
        if conflict == nil {
            tab.dirty = false
            tab.baseline = snapshot
            if !tab.sourceMode && !tab.composing && tab.text == snapshot { tab.rich?.didSave() }
            if let file = try? workspace.fileURL(tab.path), FileManager.default.fileExists(atPath:file.path) {
                if tab.pending { tab.pending = false; setupReferences(tab); navigation.refresh() }
                search.update(file)
            }
        }
        updateChrome()
        persistSoon()
    }
    @discardableResult func flush(_ tab: DocumentTab, interactive: Bool = true) -> Bool {
        guard let store = tab.store else { return true }
        guard !tab.composing, tab.sourceMode || tab.rich?.commitPendingEdits() != false else {
            notify("请先完成输入法选字。")
            return false
        }
        tab.cancelSave()
        guard let snapshot = tab.text, tab.dirty || tab.conflict != nil else { return true }
        tab.generation += 1
        do {
            let conflict = try io.sync { try store.save(snapshot) }
            saved(tab, snapshot, conflict:conflict)
            if let conflict { return interactive && resolve(tab, conflict, mine:snapshot) }
            return true
        } catch { alert(error.localizedDescription); return false }
    }
    func flushAll() -> Bool {
        closeSlash()
        for tab in tabs where !flush(tab) { return false }
        persist()
        return true
    }
    func resolve(_ tab: DocumentTab, _ record: JSONObject, mine: String) -> Bool {
        guard let store = tab.store else { return false }
        let deleted = record["deleted"] as? Bool == true
        let alert = NSAlert()
        alert.messageText = deleted ? "原文件已移走，编辑内容已保留在恢复副本中。" : "磁盘版本已更改，请核对后合并。"
        alert.informativeText = tab.path + (deleted ? "" : "\n左侧可编辑合并结果，右侧为磁盘版本。")
        let (left,input) = Self.editorBox(mine, width:340,height:275)
        let (right,other) = Self.editorBox(record["text"] as? String ?? "",width:340,height:275)
        other.isEditable = false
        let box = NSView(frame:NSRect(x:0,y:0,width:694,height:275))
        right.frame.origin.x = 354
        box.addSubview(left)
        box.addSubview(right)
        alert.accessoryView = box
        for title in ["取消","另存编辑内容…",deleted ? "放弃本地编辑" : "使用磁盘版本"] { alert.addButton(withTitle:title) }
        if !deleted { alert.addButton(withTitle:"保存合并结果") }
        let action = alert.runModal().rawValue - 1000
        if action == 1 { saveAs(tab, contents:input.string, openAfter:false); return false }
        guard action == 2 || action == 3 else { return false }
        do {
            if deleted {
                guard !FileManager.default.fileExists(atPath:try workspace.fileURL(tab.path).path) else { return false }
                try io.sync { try store.clearDraft() }
                tab.dirty = false
                tab.conflict = nil
                return true
            }
            let fresh = try workspace.call("read",["path":tab.path]) as? JSONObject ?? [:]
            guard fresh["version"] as? String == record["version"] as? String else {
                notify("磁盘版本再次改变，请重新比较。"); return false
            }
            io.sync { store.adopt(fresh) }
            let value = action == 2 ? (fresh["text"] as? String ?? "") : input.string
            reloadEditor(tab, text:value)
            tab.conflict = nil
            tab.dirty = true
            return flush(tab, interactive:false)
        } catch { self.alert(error.localizedDescription); return false }
    }
    func recoverDrafts() {
        guard let records = try? workspace.call("recovery",[:]) as? [JSONObject] else { return }
        for record in records {
            guard let path = record["path"] as? String, let text = record["text"] as? String else { continue }
            let disk = try? workspace.call("read",["path":path]) as? JSONObject
            let box = NSAlert()
            box.messageText = "检测到未完成的编辑"
            box.informativeText = path + "\n" + String(text.prefix(350))
            box.addButton(withTitle:disk == nil ? "另存恢复副本…" : "恢复到编辑器")
            box.addButton(withTitle:"稍后")
            box.addButton(withTitle:"丢弃恢复副本")
            let choice = disk?["text"] as? String == text ? 1002 : box.runModal().rawValue
            if choice == 1002 { _ = try? workspace.call("clearDraft",["path":path]); continue }
            guard choice == 1000 else { continue }
            guard let disk else { saveAs(DocumentTab(path), contents:text, openAfter:false); continue }
            open(path,newTab:true)
            if let t = active, t.path == path {
                reloadEditor(t,text:text)
                if disk["version"] as? String != record["version"] as? String {
                    t.conflict = disk
                    // Re-establish the stale base so save() can never overwrite the disk silently.
                    io.sync { t.store?.adopt(["version":record["version"] ?? "","text":disk["text"] ?? ""]) }
                }
                changed(t)
            }
        }
    }
}

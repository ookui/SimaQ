import AppKit

@MainActor private final class NavigationPicker: NSObject, NSSearchFieldDelegate {
    let list = NavigationTable(name:"筛选")
    let field = NSSearchField()
    let items: [String]
    private let alert = NSAlert()
    private var matches = [Int]()

    init(title:String,items:[String],button:String,cancel:String) {
        self.items = items
        super.init()
        alert.messageText = title
        let host = NSView(frame:NSRect(x:0,y:0,width:430,height:320))
        field.delegate = self
        field.sendsSearchStringImmediately = true
        list.activate = { [weak self] _,_ in
            if NSApp.currentEvent?.clickCount == 2 || NSApp.currentEvent?.type == .keyDown { self?.accept() }
        }
        NavigationUI.place(in:host,above:[field],body:list.makeScroll())
        alert.accessoryView = host
        alert.addButton(withTitle:button)
        alert.addButton(withTitle:cancel)
        filter()
    }
    private func accept() {
        guard matches.indices.contains(list.selectedRow) else { return }
        NSApp.stopModal(withCode:.alertFirstButtonReturn)
    }
    private func filter() {
        let value = field.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
        matches = items.indices.filter { value.isEmpty || items[$0].localizedCaseInsensitiveContains(value) }
        list.set(matches.map { NavigationRow(title:items[$0]) },selected:matches.isEmpty ? nil : 0)
        alert.buttons.first?.isEnabled = !matches.isEmpty
        if !matches.isEmpty { list.scrollRowToVisible(0) }
    }
    func controlTextDidChange(_ obj:Notification) { filter() }
    func control(_ control:NSControl,textView:NSTextView,doCommandBy selector:Selector) -> Bool {
        guard !textView.hasMarkedText(), !matches.isEmpty else { return false }
        switch selector {
        case #selector(NSResponder.moveDown(_:)): list.select(min(matches.count-1,list.selectedRow+1))
        case #selector(NSResponder.moveUp(_:)): list.select(max(0,list.selectedRow-1))
        case #selector(NSResponder.insertNewline(_:)): accept()
        default: return false
        }
        return true
    }
    func run() -> Int? {
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn, matches.indices.contains(list.selectedRow) else { return nil }
        return matches[list.selectedRow]
    }
}

extension NativeNavigation {
    func choose(_ title:String, items:[String], button:String) -> Int? {
        guard !items.isEmpty else { return nil }
        return NavigationPicker(title:title,items:items,button:button,cancel:translate("取消")).run()
    }

    func fileMenu(_ path:String,folder:Bool) -> NSMenu {
        let menu = NSMenu()
        func add(_ label:String,_ action:@escaping (NativeNavigation) -> Void) {
            menu.addItem(NavigationMenuItem(translate(label)) { [weak self] in if let self { action(self) } })
        }
        if folder {
            add("新建笔记…") { $0.createFile(in:path,folder:false) }
            add("新建文件夹…") { $0.createFile(in:path,folder:true) }
        } else {
            add("打开文档") { $0.onOpen?(path,false,[:]) }
            add("在新标签页中打开") { $0.onOpen?(path,true,[:]) }
            add("在目录中显示") { $0.reveal(path) }
        }
        if !path.isEmpty {
            add("重命名…") { $0.rename(path) }
            add("移动到…") { $0.move(path) }
            add("在 Finder 中显示") { owner in
                do { _ = try owner.workspace.call("reveal",["path":path]) }
                catch { owner.onError?(error.localizedDescription) }
            }
            add("复制相对路径") { _ in
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(path,forType:.string)
            }
            add("移入废纸篓…") { $0.trash(path) }
        } else { add("打开资料库…") { $0.onChooseRoot?() } }
        menu.addItem(.separator())
        add("检查失效链接…") { $0.repairLinks() }
        add("重建搜索索引") { owner in
            owner.search.rebuild()
            owner.search.whenReady { [weak owner] in owner?.refresh() }
        }
        return menu
    }

    private static func join(_ folder:String,_ name:String) -> String { folder.isEmpty ? name : folder + "/" + name }
    private func prompt(_ title:String,value:String) -> String? {
        let alert = NSAlert()
        alert.messageText = translate(title)
        let text = NSTextField(frame:NSRect(x:0,y:0,width:340,height:24))
        text.stringValue = value
        alert.accessoryView = text
        alert.window.initialFirstResponder = text
        alert.addButton(withTitle:translate("确定"))
        alert.addButton(withTitle:translate("取消"))
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let name = text.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
        guard Self.validName(name) else { onError?("请输入文件名，不含路径分隔符。"); return nil }
        return name
    }
    nonisolated static func validName(_ name:String) -> Bool {
        !name.isEmpty && name != "." && name != ".." && !name.contains("/") && !name.contains("\0")
    }

    func createFile(folder:Bool = false) { createFile(in:currentFolder,folder:folder) }
    private func createFile(in directory:String,folder:Bool) {
        guard let root = workspace.root else { onChooseRoot?(); return }
        guard var name = prompt(folder ? "新建文件夹" : "新建笔记",value:folder ? "未命名文件夹" : "未命名笔记.md"),
              root == workspace.root else { return }
        if !folder && !["md","mkd","markdown","mdown"].contains((name as NSString).pathExtension.lowercased()) { name += ".md" }
        let path = Self.join(directory,name)
        do {
            _ = try workspace.call(folder ? "newFolder" : "newFile",["path":path])
            if folder { expanded.insert(path); reveal(path) }
            else { onOpen?(path,false,["focus":true]) }
            refresh()
        } catch { onError?(error.localizedDescription) }
    }

    func rename(_ path:String) {
        let original = (path as NSString).lastPathComponent
        guard !path.isEmpty, let root = workspace.root,
              let name = prompt("重命名",value:original), name != original, root == workspace.root else { return }
        move(path,to:Self.join((path as NSString).deletingLastPathComponent,name))
    }
    func move(_ path:String) {
        let targets = [""] + folders.filter { $0 != path && !$0.hasPrefix(path + "/") }
        guard !path.isEmpty, let root = workspace.root,
              let index = choose(translate("选择目标目录"),items:targets.map { $0.isEmpty ? translate("工作区根目录") : $0 },
                                 button:translate("继续")), root == workspace.root else { return }
        move(path,toFolder:targets[index])
    }
    func move(_ path:String,toFolder folder:String) {
        move(path,to:Self.join(folder,(path as NSString).lastPathComponent))
    }
    private func preview(_ from:String,_ to:String,changes:[[String:Any]],metadata:[[String:Any]]) -> NSApplication.ModalResponse {
        let alert = NSAlert()
        alert.messageText = translate("预览移动与链接更新")
        alert.informativeText = from + " → " + to + "\n" + translate("更新链接") + " · " + String(changes.count)
        var lines = [String]()
        for item in metadata {
            lines.append(translate("目标目录元数据")+"\n"+(item["before"] as? String ?? "")+"\n→\n"+(item["after"] as? String ?? ""))
        }
        for item in changes {
            let location = (item["path"] as? String ?? "") + " · " + String(item["line"] as? Int ?? 0)
            lines.append(location + "\n" + (item["before"] as? String ?? "") + " → " + (item["after"] as? String ?? ""))
        }
        if !lines.isEmpty {
            let scroll = NSTextView.scrollableTextView()
            scroll.frame = NSRect(x:0,y:0,width:460,height:240)
            if let text = scroll.documentView as? NSTextView {
                text.isEditable = false
                text.font = .systemFont(ofSize:12)
                text.string = lines.joined(separator:"\n\n")
                text.textContainerInset = NSSize(width:6,height:6)
            }
            alert.accessoryView = scroll
        }
        alert.addButton(withTitle:translate(changes.isEmpty ? "确认移动" : "移动并更新链接"))
        alert.addButton(withTitle:translate("取消"))
        if !changes.isEmpty { alert.addButton(withTitle:translate("仅移动文件")) }
        return alert.runModal()
    }

    private func move(_ path:String,to destination:String) {
        guard let root = workspace.root, !path.isEmpty, destination != path, beforeMutation?() != false else { return }
        do {
            var args: [String:Any] = ["path":path,"to":destination]
            func plan() throws -> [String:Any] {
                guard root == workspace.root,
                      let result = try workspace.call("move",args) as? [String:Any], result["token"] is String else {
                    throw CocoaError(.fileReadUnknown)
                }
                return result
            }
            var output = try plan()
            var choices = [String:String]()
            for row in output["ambiguous"] as? [[String:Any]] ?? [] {
                let detail = (row["path"] as? String ?? "") + " · " + (row["link"] as? String ?? "")
                guard let id = row["id"] as? String, let options = row["candidates"] as? [String],
                      let index = choose(translate("确认同名链接的目标")+"\n"+detail,items:options,button:translate("确定")) else { return }
                choices[id] = options[index]
            }
            if !choices.isEmpty { args["choices"] = choices; output = try plan() }
            let changes = output["changes"] as? [[String:Any]] ?? []
            let metadata = output["metadata"] as? [[String:Any]] ?? []
            let response = preview(path,destination,changes:changes,metadata:metadata)
            guard response == .alertFirstButtonReturn || response == .alertThirdButtonReturn else { return }
            if response == .alertThirdButtonReturn {
                args["updateLinks"] = false
                output = try plan()
                guard (output["metadata"] as? NSArray)?.isEqual(to:metadata) == true else {
                    onError?("元数据已变化，请重新预览。"); return
                }
            }
            args["token"] = output["token"]
            args["commit"] = true
            let saved = try plan()
            guard saved["committed"] as? Bool == true else { onError?("文件或链接已发生变化，请重新预览。"); return }
            let affected = (saved["changes"] as? [[String:Any]] ?? []).compactMap { $0["targetPath"] as? String }
            expanded = Set(expanded.map { Self.mapPath($0,from:path,to:destination) })
            onMutation?(path,destination,Array(Set(affected)))
            reveal(destination)
            refresh()
        } catch { onError?(error.localizedDescription) }
    }

    nonisolated static func mapPath(_ path:String,from old:String,to new:String) -> String {
        path == old || path.hasPrefix(old + "/") ? new + String(path.dropFirst(old.count)) : path
    }
    func trash(_ path:String) {
        guard !path.isEmpty, let root = workspace.root else { return }
        let alert = NSAlert()
        alert.messageText = translate("移入废纸篓？")
        alert.informativeText = path
        alert.addButton(withTitle:translate("取消"))
        let remove = alert.addButton(withTitle:translate("移入废纸篓"))
        remove.hasDestructiveAction = true
        guard alert.runModal() == .alertSecondButtonReturn, root == workspace.root, beforeMutation?() != false else { return }
        do {
            _ = try workspace.call("trash",["path":path])
            expanded = expanded.filter { $0 != path && !$0.hasPrefix(path + "/") }
            onMutation?(path,nil,[])
            refresh()
        } catch { onError?(error.localizedDescription) }
    }

    func repairLinks() {
        guard let root = workspace.root, beforeMutation?() != false else { return }
        do {
            let broken = try workspace.call("dangling",[:]) as? [[String:Any]] ?? []
            if broken.isEmpty {
                let alert = NSAlert()
                alert.messageText = translate("没有发现失效链接。")
                alert.runModal()
                return
            }
            let labels = broken.map { row in
                let name = (row["link"] as? String ?? "") + "  ·  " + (row["path"] as? String ?? "")
                return name + "  ·  " + String(row["line"] as? Int ?? 0)
            }
            guard let i = choose(translate("修复失效链接"),items:labels,button:translate("选择目标")), root == workspace.root else { return }
            let row = broken[i]
            guard let path = row["path"] as? String, let id = row["id"] as? String, let version = row["version"] as? String else { return }
            let candidates = Set(row["candidates"] as? [String] ?? [])
            let files = try workspace.call("files",[:]) as? [[String:Any]] ?? []
            let paths = files.compactMap { $0["path"] as? String }.sorted { left, right in
                if candidates.contains(left) != candidates.contains(right) { return candidates.contains(left) }
                return left.localizedStandardCompare(right) == .orderedAscending
            }
            guard let index = choose(translate("选择目标")+" · "+(row["link"] as? String ?? ""),items:paths,button:translate("修复链接")),
                  root == workspace.root else { return }
            let result = try workspace.call("repair",["path":path,"id":id,"version":version,"to":paths[index]]) as? [String:Any]
            guard result?["conflict"] as? Bool != true else { onError?("文件已变化，请重新选择待修复链接。"); return }
            onMutation?(path,path,[path])
            refresh()
        } catch { onError?(error.localizedDescription) }
    }
}

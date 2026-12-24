import AppKit
import UniformTypeIdentifiers

extension Host {
    func enabled(_ id:String) -> Bool {
        let t = graph ? nil : active
        switch id {
        case "file.save","file.saveAs","file.exportHTML","file.exportPDF","template.insert": return t?.editable == true
        case "file.wechatDraft","view.article","edit.link","ai.write","ai.rewrite": return t?.markdown == true
        case "file.closeTab": return true
        case "file.print","edit.find","navigate.backlinks": return t != nil
        case "view.yaml","view.focus","view.typewriter": return t?.rich != nil && t?.sourceMode == false
        case "view.source": return t?.editable == true
        case "search.workspace","file.new","file.exclusions","file.journalFolder","template.create","navigate.repair","view.graph": return workspace.root != nil
        default:
            if id.hasPrefix("format.") || id.hasPrefix("paragraph.") || id.hasPrefix("table.") {
                return t?.rich != nil && t?.sourceMode == false
            }
            return true
        }
    }
    func installMenu() {
        menus.install(settings.commands,language:settings.language)
    }
    func add(_ menu:NSMenu,_ title:String,_ id:String,_ path:String? = nil, checked:Bool = false) {
        let item = menu.addItem(withTitle:settings.localized(title),action:#selector(selectedMenu(_:)),keyEquivalent:"")
        item.target = self
        item.representedObject = [id,path ?? ""]
        item.state = checked ? .on : .off
        item.isEnabled = enabled(id)
    }
    @objc private func selectedMenu(_ sender:NSMenuItem) {
        guard let args = sender.representedObject as? [String] else { return }
        command(args[0],path:args[1].isEmpty ? nil : args[1])
    }
    func tabMenu(_ t:DocumentTab) -> NSMenu {
        let menu = NSMenu()
        for (label,id) in [(t.pinned ? "取消固定" : "固定标签","pin"),("关闭标签","file.closeTab"),("关闭其他标签","close.others"),
                           ("关闭右侧标签","close.right"),("关闭所有未固定标签","close.all"),
                           ("在侧栏显示","reveal"),("在 Finder 中显示","finder"),("复制文件路径","copy.path")] {
            add(menu,label,id,t.path)
        }
        return menu
    }
    func popup(_ id:String,at button:NSButton) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let t = active
        switch id {
        case "newMenu":
            for (name,key) in [("新建笔记","file.new"),("新建文件夹","folder.new"),("从模板新建…","template.create"),
                               ("今日日记","file.today"),("重新打开关闭的标签","file.reopenTab"),("打开资料库…","file.openFolder"),("打开示例资料库","file.sample")] {
                add(menu,name,key)
            }
            if !data.recents.isEmpty {
                menu.addItem(.separator())
                for path in data.recents.prefix(10) { add(menu,path,"recent",path) }
            }
        case "viewMenu":
            add(menu,"显示侧栏","view.sidebar",checked:!chrome.sideHidden)
            add(menu,"显示大纲","view.outline",checked:!chrome.outlineHidden)
            add(menu,"切换源码模式","view.source",checked:t?.sourceMode == true)
            add(menu,"完整排版预览…","view.article")
            add(menu,"折叠／展开元数据","view.yaml",checked:t?.rich?.frontMatterCollapsed == true)
            add(menu,"专注模式","view.focus",checked:focusMode)
            add(menu,"打字机模式","view.typewriter",checked:typewriter)
            add(menu,"滚动速度…","view.scrollSpeed")
            add(menu,"主题设置…","theme.settings")
        default:
            if let t {
                for (title,key) in [("保存","file.save"),("另存为…","file.saveAs"),("复制文件路径","copy.path"),("复制页面链接","copy.link"),
                                    ("在侧栏显示","reveal"),("在 Finder 中显示","finder"),("查看反向链接","navigate.backlinks"),
                                    ("重命名…","rename"),("移动…","move"),("移到废纸篓","trash")] { add(menu,title,key) }
                if t.html { add(menu,"允许此版本运行脚本","trust",checked:(try? trust(t)) == true) }
                if t.reader != nil { add(menu,"复制当前位置引用","reader.reference") }
                menu.addItem(.separator())
                add(menu,"发布到微信公众号…","file.wechatDraft")
                add(menu,"导出 HTML…","file.exportHTML")
                add(menu,"导出 PDF…","file.exportPDF")
                add(menu,"打印…","file.print")
                menu.addItem(.separator())
            }
            add(menu,"命令面板…","app.palette")
            add(menu,"设置…","app.settings")
            add(menu,"重建搜索索引","index")
        }
        menu.popUp(positioning:nil,at:NSPoint(x:0,y:button.isFlipped ? button.bounds.maxY : 0),in:button)
    }
    func command(_ id:String,path:String? = nil) {
        if writer?.isVisible == true || (NSApp.keyWindow != nil && NSApp.keyWindow !== window) {
            let key = window.attachedSheet ?? NSApp.keyWindow
            switch id {
            case "file.closeTab": if writer?.isVisible == true { writer?.close() } else { key?.performClose(nil) }; return
            case "edit.selectAll": _ = NSApp.sendAction(#selector(NSText.selectAll(_:)),to:nil,from:nil); return
            case "edit.undo": key?.firstResponder?.undoManager?.undo(); return
            case "edit.redo": key?.firstResponder?.undoManager?.redo(); return
            default: break
            }
        }
        guard !settings.handle(id) else { return }
        let t = path.flatMap { p in tabs.first { $0.path == p } } ?? active
        switch id {
        case "app.quit": NSApp.terminate(nil)
        case "window.minimize": window.miniaturize(nil)
        case "window.zoom": window.zoom(nil)
        case "help.guide": NSWorkspace.shared.open(resources.appendingPathComponent("Guide.html"))
        case "file.openFolder":
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true; panel.canChooseFiles = false
            if panel.runModal() == .OK, let url = panel.url { choose(url) }
        case "file.sample": do { choose(try data.sample()) } catch { alert(error.localizedDescription) }
        case "recent": if let path { choose(URL(fileURLWithPath:path)) }
        case "file.new","folder.new": navigation.createFile(folder:id == "folder.new")
        case "file.today": navigation.openToday()
        case "file.save": if let t { closeSlash(); flush(t) }
        case "file.saveAs":
            if let t, !t.composing, t.rich?.commitPendingEdits() != false, let value = t.text { saveAs(t,contents:value) }
        case "file.closeTab":
            if graph { hideGraph() } else if let t { close(t) } else { window.performClose(nil) }
        case "pin": t?.pinned = !(t?.pinned ?? false); updateChrome()
        case "close.others","close.right","close.all":
            let end = tabs.firstIndex(where:{$0 === t}) ?? -1
            for (index,tab) in tabs.enumerated().reversed() where !tab.pinned {
                if id == "close.all" || (id == "close.others" && tab !== t) || (id == "close.right" && index > end) {
                    close(tab)
                }
            }
        case "file.reopenTab":
            if let item = closed.popLast(), let p = item["path"] as? String {
                open(p,newTab:true,options:item)
                if active?.path == p { active?.pinned = item["pinned"] as? Bool ?? false; updateChrome() }
            }
        case "file.print","file.exportHTML","file.exportPDF","file.wechatDraft","view.article":
            if let t { export(t,id:id) }
        case "edit.undo","edit.redo":
            let redo = id == "edit.redo"
            if let t, !t.sourceMode, let rich = t.rich, let first = window.firstResponder as? NSView, first.isDescendant(of:rich) {
                rich.undoEdit(redo:redo)
            } else if let manager = window.firstResponder?.undoManager {
                if redo { manager.redo() } else { manager.undo() }
            }
        case "edit.selectAll": NSApp.sendAction(#selector(NSText.selectAll(_:)),to:nil,from:nil)
        case "edit.find":
            chrome.findVisible = true
            chrome.layoutSubtreeIfNeeded()
            window.makeFirstResponder(chrome.find)
            chrome.find.selectText(nil)
            findChanged(move:true)
        case "find.next","find.prev":
            if !chrome.findVisible { command("edit.find"); return }
            findChanged(move:true,step:id == "find.next" ? 1 : -1)
        case "find.close": findClose()
        case "search.workspace","search.document":
            chrome.sideHidden = false
            chrome.layoutSubtreeIfNeeded()
            navigation.showSearch(document:id == "search.document")
        case "template.insert","template.create": template(create:id == "template.create")
        case "ai.write","ai.rewrite": writeAI(rewrite:id == "ai.rewrite")
        case "edit.link": if t?.sourceMode == true { insertLink() } else { t?.rich?.perform(id) }
        case "view.sidebar": chrome.sideHidden.toggle()
        case "view.outline":
            chrome.outlineHidden.toggle()
            if !chrome.outlineHidden { navigation.showOutline() }
        case "view.graph": if graph { hideGraph() } else { navigation.showGraph() }
        case "view.focus": focusMode.toggle(); tabs.forEach { $0.rich?.focusMode = focusMode }
        case "view.typewriter": typewriter.toggle(); tabs.forEach { $0.rich?.typewriter = typewriter }
        case "view.yaml": t?.rich?.toggleFrontMatter()
        case "view.source": switchSource()
        case "navigate.back","navigate.forward": travel(id == "navigate.forward")
        case "navigate.repair": navigation.repairLinks()
        case "navigate.backlinks": if let t { showReferences(t) }
        case "index": search.rebuild(); search.whenReady { [weak self] in self?.notify("索引已更新") }
        case "reader.reference": t?.reader?.action("copyReference",payload:[:])
        case "trust":
            if let t, let reader = t.reader {
                do { _ = try trust(t,change:true); try loadReader(reader,tab:t) } catch { alert(error.localizedDescription) }
            }
        case "reveal": if let t { chrome.sideHidden = false; navigation.reveal(t.path) }
        case "finder": if let t { _ = try? workspace.call("reveal",["path":t.path]) }
        case "rename": if let t { navigation.rename(t.path) }
        case "move": if let t { navigation.move(t.path) }
        case "trash": if let t { navigation.trash(t.path) }
        case "copy.path","copy.link":
            guard let t, let file = try? workspace.fileURL(t.path) else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(id == "copy.path" ? file.path : "[[\(t.path)]]",forType:.string)
        default:
            guard let t, !t.sourceMode, let rich = t.rich, !graph else { return }
            let name = id == "format.unhighlight" ? "format.highlight.clear" : id.hasPrefix("highlight.") ? "format."+id : id
            if !id.hasPrefix("highlight.") || rich.text.selectedRange().length > 0 || rich.focusedTable != nil { rich.perform(name) }
        }
        persistSoon()
    }
    func findClose() {
        guard chrome.findVisible else { return }
        chrome.findVisible = false
        active?.rich?.clearFind()
        if let text = active?.textView { window.makeFirstResponder(text) }
    }
    func findChanged(move:Bool,step:Int = 0) {
        guard let t = active else { return }
        let q = chrome.find.stringValue
        chrome.matches.stringValue = ""
        if let reader = t.reader {
            if move { reader.action("find",payload:["q":q]) }
        } else if let rich = t.rich, !t.sourceMode {
            if step != 0 && rich.findQuery == q { rich.stepFind(step) } else { rich.find(q,move:move) }
            chrome.matches.stringValue = q.isEmpty ? "" : "\((rich.findIndex ?? -1)+1) / \(rich.findRanges.count)"
        } else if let text = t.textView, !q.isEmpty {
            let ns = text.string as NSString
            let all = NSRange(location:0,length:ns.length)
            let current = text.selectedRange()
            let from = step == 0 ? 0 : NSMaxRange(current)
            let area = step < 0 ? NSRange(location:0,length:current.location) : NSRange(location:from,length:ns.length-from)
            let opts:NSString.CompareOptions = step < 0 ? [.backwards,.caseInsensitive] : [.caseInsensitive]
            var match = ns.range(of:q,options:opts,range:area)
            if match.location == NSNotFound { match = ns.range(of:q,options:opts,range:all) }
            if match.location != NSNotFound { text.setSelectedRange(match); text.scrollRangeToVisible(match) }
            else { chrome.matches.stringValue = "0" }
        }
    }
    func closeSlash() { slash.close() }
    func chooseSlash(_ id:String) {
        guard let rich = active?.rich, slash.consume(in:rich) else { return }
        command(id)
    }
    func writeAI(rewrite:Bool) {
        guard let t = active, !graph, !t.composing, let text = t.text, let selection = t.textView?.selectedRange() else { return }
        let table = t.sourceMode ? nil : t.rich?.focusedTable
        guard let target = EditorWritingTarget(text: text, selection: selection, table: table, rewrite: rewrite) else {
            if table != nil { notify("请先选中一个可编辑的单元格。") }
            return
        }
        if rewrite && target.selection.length == 0 { notify("请先选择要修改的文字。"); return }
        let session = t.generation
        let sourceMode = t.sourceMode
        let panel = WritingPanel(writing:writing,settings:settings)
        writer = panel
        panel.show(parent:window,text:target.context,selection:target.selection,rewrite:rewrite) { [weak self,weak t] result in
            guard let self, let t, self.active === t, session == t.generation, t.sourceMode == sourceMode,
                  t.conflict == nil, !t.composing else { return false }
            return target.apply(result, in: t.text) { range, value in self.replace(t,range,value) }
        }
    }
    @discardableResult func replace(_ tab:DocumentTab,_ range:NSRange,_ value:String,cursor:Int? = nil) -> Bool {
        guard let view = tab.textView, !tab.composing, NSMaxRange(range) <= view.string.utf16.count else { return false }
        let selection = NSRange(location:range.location + (cursor ?? value.utf16.count), length:0)
        let result = (view.string as NSString).replacingCharacters(in:range,with:value)
        if tab.sourceMode { view.insertText(value,replacementRange:range); view.setSelectedRange(selection) }
        else { tab.rich?.replace(range,with:value,selection:selection) }
        return view.string == result
    }
    static func editorBox(_ initial:String,width:CGFloat,height:CGFloat) -> (NSScrollView,NSTextView) {
        let scroll = NSScrollView(frame:NSRect(x:0,y:0,width:width,height:height))
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        let view = NSTextView(frame:scroll.contentView.bounds)
        view.isRichText = false
        view.font = .systemFont(ofSize:13)
        view.string = initial
        view.textContainer?.widthTracksTextView = true
        view.autoresizingMask = .width
        view.isVerticallyResizable = true
        view.allowsUndo = true
        scroll.documentView = view
        return (scroll,view)
    }
    func chooseString(_ title:String,_ values:[String],custom:Bool = false) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        let input = NSComboBox(frame:NSRect(x:0,y:0,width:450,height:27))
        input.addItems(withObjectValues:values)
        input.completes = true
        input.numberOfVisibleItems = 14
        if !custom && !values.isEmpty { input.selectItem(at:0) }
        alert.accessoryView = input
        alert.addButton(withTitle:"确定")
        alert.addButton(withTitle:"取消")
        alert.window.initialFirstResponder = input
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let result = input.stringValue
        guard !result.isEmpty else { return nil }
        if custom || values.contains(result) { return result }
        let matches = values.filter { $0.localizedCaseInsensitiveContains(result) }
        return matches.isEmpty ? nil : chooseString(title,matches)
    }
    func insertLink() {
        guard let t = active, let text = t.text, let range = t.textView?.selectedRange() else { return }
        do {
            let files = try workspace.call("files",[:]) as? [JSONObject] ?? []
            var rows = [String:String]()
            for file in files {
                guard let path = file["path"] as? String else { continue }
                let title = file["title"] as? String ?? ""
                rows[title.isEmpty ? path : title+"  ·  "+path] = path
            }
            guard let choice = chooseString("选择工作区文件或输入网址",rows.keys.sorted(),custom:true), t.text == text else { return }
            var value = rows[choice] ?? choice
            let href: String
            if let url = URL(string:value), ["http","https","mailto"].contains(url.scheme?.lowercased() ?? "") { href = value }
            else {
                if !rows.values.contains(value) {
                    let words = value.split(whereSeparator: { $0.isWhitespace })
                    let matches = rows.keys.filter { name in words.allSatisfy { name.localizedCaseInsensitiveContains(String($0)) } }.sorted()
                    guard !matches.isEmpty else { notify("资料库中没有找到匹配的文件。"); return }
                    guard let match = matches.count == 1 ? matches.first : chooseString("选择链接目标",matches),
                          let path = rows[match], t.text == text else { return }
                    value = path
                }
                guard let path = try workspace.call("relativeLink",["path":t.path,"to":value]) as? JSONObject,
                      let link = path["link"] as? String else { notify("请从列表选择笔记或输入一个网址。"); return }
                href = link
            }
            let label = range.length > 0 ? (text as NSString).substring(with:range) : ((value as NSString).lastPathComponent as NSString).deletingPathExtension
            replace(t,range,NotePaste.link(label,href))
        } catch { alert(error.localizedDescription) }
    }
    func template(create:Bool) {
        do {
            let list = try data.list("Templates",ext:"md",field:"text")
            guard !list.isEmpty else { NSWorkspace.shared.open(data.directory.appendingPathComponent("Templates")); return }
            guard let name = chooseString("选择模板",list.compactMap{$0["name"] as? String}),
                  let source = list.first(where:{ $0["name"] as? String == name })?["text"] as? String else { return }
            let t = active, original = active?.text, selection = active?.textView?.selectedRange()
            let defaultTitle = ((t?.path ?? "" as String) as NSString).lastPathComponent
            let args = ["title"] + NativeTemplate.variables(source)
            var values = [String:String]()
            let alert = NSAlert()
            alert.messageText = create ? "从模板新建" : "插入模板"
            let accessory = NSView(frame:NSRect(x:0,y:0,width:480,height:175+CGFloat(args.count)*31))
            let (preview,body) = Self.editorBox(source,width:480,height:164)
            body.isEditable = false
            accessory.addSubview(preview)
            var fields = [String:NSTextField]()
            for (i,key) in args.enumerated() {
                let y = accessory.bounds.height-CGFloat(i+1)*31
                let label = NSTextField(labelWithString:key == "title" ? "标题" : key)
                label.frame = NSRect(x:0,y:y+4,width:123,height:22)
                let field = NSTextField(frame:NSRect(x:130,y:y,width:350,height:27))
                if key == "title" && !create { field.stringValue = (defaultTitle as NSString).deletingPathExtension }
                fields[key] = field
                accessory.addSubview(label)
                accessory.addSubview(field)
            }
            alert.accessoryView = accessory
            alert.addButton(withTitle:create ? "新建" : "插入")
            alert.addButton(withTitle:"取消")
            alert.window.initialFirstResponder = fields["title"]
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            for (key,field) in fields { values[key] = field.stringValue }
            let expanded = NativeTemplate.expand(source,values:values)
            if create {
                guard let root = workspace.root, let title = values["title"], !title.isEmpty else { notify("请填写标题。"); return }
                let dialog = NSSavePanel()
                dialog.directoryURL = root.appendingPathComponent(navigation.currentFolder)
                dialog.nameFieldStringValue = title + ".md"
                guard dialog.runModal() == .OK, let url = dialog.url else { return }
                guard url.path.hasPrefix(root.path+"/") else { notify("请保存至当前资料库内。"); return }
                let path = String(url.path.dropFirst(root.path.count+1))
                _ = try workspace.call("newFile",["path":path,"text":expanded.text])
                navigation.refresh()
                open(path,newTab:true,options:["focus":true,"start":expanded.cursor])
            } else if let t, t === active, original == t.text, let selection {
                replace(t,selection,expanded.text,cursor:expanded.cursor)
            }
        } catch { alert(error.localizedDescription) }
    }
    func saveAs(_ tab:DocumentTab,contents:String,openAfter:Bool = true) {
        let save = NSSavePanel()
        save.nameFieldStringValue = (tab.path as NSString).lastPathComponent
        save.directoryURL = (try? workspace.fileURL(tab.path))?.deletingLastPathComponent()
        guard save.runModal() == .OK, let file = save.url else { return }
        do {
            if let existing = try? workspace.fileURL(tab.path), existing.standardizedFileURL == file.standardizedFileURL {
                if openAfter { flush(tab) } else { notify("请另选一个文件名保存恢复副本。") }
                return
            }
            try contents.write(to:file,atomically:true,encoding:.utf8)
            if openAfter, let root = workspace.root, file.path.hasPrefix(root.path+"/") {
                navigation.refresh()
                open(String(file.path.dropFirst(root.path.count+1)),newTab:true)
            }
        } catch { alert(error.localizedDescription) }
    }
}

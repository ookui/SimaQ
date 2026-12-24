import AppKit
import CryptoKit

extension Host {
    @discardableResult func open(_ path:String, newTab:Bool = false, options:JSONObject = [:], remember:Bool = true) -> Bool {
        guard let root = workspace.root else { return false }
        closeSlash()
        if let active, active.composing { notify("请先完成输入法选字。"); return false }
        let existing = tabs.first { $0.path == path }
        let tab = existing ?? DocumentTab(path,state:options["state"] as? JSONObject ?? positions[path] ?? [:])
        let url: URL
        let mounted = tab.view != nil
        do {
            url = try workspace.fileURL(path)
            if !tab.editable && !tab.html && tab.ext != "pdf" && !ReaderController.isImage(url) {
                notify("此文件格式可在 Finder 中打开。"); return false
            }
            if tab.view == nil {
                if tab.editable {
                    // History can point to a daily draft that was committed after its snapshot.
                    var pending = options["pendingJournal"] as? JSONObject
                    if tab.pending, let day = NoteMetadata.date(in:(path as NSString).lastPathComponent) {
                        pending = ["path":path,"date":day,"pending":true,"text":tab.baseline]
                    }
                    if fm.fileExists(atPath:url.path) { pending = nil }
                    let store = try DocumentStore(workspace:workspace,path:path,pending:pending)
                    tab.store = store
                    tab.baseline = store.saved
                    tab.pending = pending != nil
                    if tab.markdown { createEditor(tab,root:root,text:store.saved) }
                    if tab.sourceMode { createSource(tab, value:store.saved) }
                } else {
                    guard fm.fileExists(atPath:url.path) else { throw SQError.message("找不到 " + path) }
                    let reader = ReaderController()
                    try loadReader(reader,tab:tab)
                    tab.reader = reader
                }
            }
        } catch { notify(error.localizedDescription); return false }
        capture()
        if let current = active, current !== tab {
            if !flush(current) { if existing == nil { tab.dispose() }; return false }
        }
        let jumping = options["start"] != nil || options["line"] != nil || options["page"] != nil ||
            options["beginning"] as? Bool == true || !(options["fragment"] as? String ?? "").isEmpty
        if remember && (graph || active !== tab || jumping) { rememberLocation() }
        if graph { navigation.hideGraph() }
        findClose()
        if existing == nil {
            if !newTab, let current = active, !current.pinned, let i = tabs.firstIndex(where:{ $0 === current }) {
                recordClosed(current)
                current.dispose()
                tabs[i] = tab
            } else { tabs.append(tab) }
        }
        if let state = options["state"] as? JSONObject {
            let old = tab.state
            tab.state = state
            if mounted, let reader = tab.reader, !tab.previewing, !(old as NSDictionary).isEqual(to:state) {
                do { try loadReader(reader,tab:tab) } catch { tab.state = old; notify(error.localizedDescription) }
            }
        }
        let restore = active !== tab || options["state"] != nil
        active = tab
        graph = false
        display()
        if let tv = tab.textView {
            if restore { restorePosition(tab) }
            locate(tab,options)
            if options["focus"] as? Bool == true { window.makeFirstResponder(tv) }
        } else if let reader = tab.reader {
            if options["beginning"] as? Bool == true { reader.action("beginning",payload:[:]) }
            if let fragment = options["fragment"] as? String, !fragment.isEmpty {
                reader.action("anchor",payload:options)
            } else if options["start"] != nil || options["page"] != nil { reader.action("locate",payload:options) }
        }
        persistSoon()
        return true
    }

    func restorePosition(_ tab:DocumentTab) {
        guard let tv = tab.textView else { return }
        if !tab.sourceMode, let rich = tab.rich, rich.hasFrontMatter,
           let folded = tab.state["yamlCollapsed"] as? Bool, folded != rich.frontMatterCollapsed {
            rich.toggleFrontMatter()
        }
        let lower = !tab.sourceMode && tab.rich?.frontMatterCollapsed == true ? tab.rich?.frontLength ?? 0 : 0
        let offset = min(max(lower,tab.state["cursor"] as? Int ?? tv.selectedRange().location),tv.string.utf16.count)
        tv.setSelectedRange(NSRange(location:offset,length:0))
        // In-memory snapshots contain CGFloat and saved sessions contain JSON numbers.
        if let value = tab.state["scrollTop"] as? NSNumber, let scroll = tv.enclosingScrollView {
            let y = CGFloat(value.doubleValue)
            // AppKit initially sizes a newly mounted editor to one viewport.
            // Lay out the destination before clamping against the document height.
            if y > 0, y + scroll.contentSize.height > tv.bounds.height, let box = tv.textContainer {
                tv.layoutManager?.ensureLayout(forBoundingRect:NSRect(origin:NSPoint(x:0,y:y),size:scroll.contentSize),in:box)
            }
            scroll.contentView.scroll(to:NSPoint(x:0,y:max(0,min(y,tv.bounds.height-scroll.contentSize.height))))
            scroll.reflectScrolledClipView(scroll.contentView)
        }
    }

    func createEditor(_ t:DocumentTab,root:URL,text:String) {
        let model = EditorModel()
        configure(model,t)
        let rich = NativeReaderView(model:model)
        t.rich = rich
        rich.focusMode = focusMode
        rich.typewriter = typewriter
        model.wikiImagePath = { [weak self] name in
            guard let self else { return nil }
            if self.wikiImages == nil {
                let rows = (try? self.workspace.call("files",[:]) as? [JSONObject]) ?? []
                self.wikiImages = Dictionary(grouping:rows.compactMap { $0["path"] as? String }, by:{ ($0 as NSString).lastPathComponent.lowercased() })
            }
            let paths = self.wikiImages?[(name as NSString).lastPathComponent.lowercased()] ?? []
            return paths.count == 1 ? paths[0] : nil
        }
        model.onChange = { [weak self,weak t] in if let t { self?.changed(t) } }
        model.onNotice = { [weak self] in self?.notify($0) }
        model.onError = model.onNotice
        model.onSave = { [weak self,weak t] in if let t { self?.flush(t) } }
        model.onFollow = { [weak self] link in self?.follow(link) }
        model.onFollowWiki = { [weak self] link in self?.follow(link,wiki:true) }
        model.onPickLink = { [weak self] in self?.insertLink() }
        model.onContextMenu = { [weak self] menu in
            guard let self else { return }
            menu.addItem(.separator())
            self.add(menu,"AI 修改…","ai.rewrite")
            self.add(menu,"AI 写作…","ai.write")
        }
        model.onKeyDown = { [weak self] in self?.slash.key($0) ?? false }
        rich.load(root:root,path:t.path,text:text)
        rich.pageAccent = navigation.pageAccent(t.path)
        setupReferences(t)
        if rich.hasFrontMatter, let fold = t.state["yamlCollapsed"] as? Bool, rich.frontMatterCollapsed != fold {
            rich.toggleFrontMatter()
        }
        t.scrollObserver = NotificationCenter.default.addObserver(forName:NSView.boundsDidChangeNotification,object:rich.contentView,queue:.main) {
            [weak self,weak t] _ in
            MainActor.assumeIsolated {
                guard let self, let t, let r = t.rich, t === self.active, !t.sourceMode, !r.applying else { return }
                let y = r.documentVisibleRect.minY + min(52,r.contentSize.height/6)
                let position = r.text.characterIndexForInsertion(at:NSPoint(x:r.text.textContainerInset.width+1,y:y))
                self.navigation.highlight(at:position)
                t.references?.loadIfVisible()
                self.persistSoon()
            }
        }
    }
    func createSource(_ tab:DocumentTab, value:String) {
        if tab.plain == nil {
            let pane = SourcePane(ext:tab.ext)
            pane.applyTheme(settings.theme)
            pane.onChange = { [weak self, weak tab] in if let tab { self?.changed(tab) } }
            tab.plain = pane
        }
        tab.plain?.load(value)
    }
    func reloadEditor(_ t:DocumentTab,text:String) {
        guard let root = workspace.root else { return }
        t.rich?.load(root:root,path:t.path,text:text)
        if t.sourceMode { createSource(t,value:text) }
    }
    func switchSource() {
        guard let t = active, t.editable, !t.composing else { return }
        guard t.markdown else { t.plain?.togglePreview(); return }
        guard let rich = t.rich, rich.commitPendingEdits(), let text = t.text else { return }
        closeSlash()
        let range = t.textView?.selectedRange() ?? .init()
        if t.sourceMode {
            if !rich.text.string.utf8.elementsEqual(text.utf8) {
                rich.changingBlock = true
                rich.replace(rich.documentRange,with:text,selection:range)
                rich.changingBlock = false
                guard rich.text.string.utf8.elementsEqual(text.utf8) else { notify("源码同步失败，已保留当前编辑。"); return }
            }
            t.sourceMode = false
        } else { createSource(t,value:text); t.sourceMode = true }
        display()
        window.makeFirstResponder(t.textView)
        t.textView?.setSelectedRange(range)
        t.textView?.scrollRangeToVisible(range)
        if t.dirty { scheduleSave(t) }
    }

    func changed(_ t:DocumentTab) {
        t.generation += 1
        t.cancelSave()
        guard !t.composing else { return }
        let wasDirty = t.dirty
        t.dirty = true
        if t === active {
            if !wasDirty { updateChrome() }
            previewJob?.cancel()
            let job = DispatchWorkItem { [weak self, weak t] in
                guard let self, let t, self.active === t else { return }
                self.navigation.update(path:t.path,text:t.markdown ? t.text : nil)
                self.chrome.count(t.text)
                if self.chrome.findVisible { self.findChanged(move:false) }
            }
            previewJob = job
            DispatchQueue.main.asyncAfter(deadline:.now()+0.2,execute:job)
            DispatchQueue.main.async { [weak self, weak t] in
                guard let self, let t, t === self.active, !t.sourceMode, let r = t.rich,
                      self.window.firstResponder === r.text, !r.composing else { return }
                self.slash.refresh(r)
                if self.slash.visible { t.cancelSave() }
            }
        }
        scheduleSave(t)
        persistSoon()
    }
    func locate(_ t:DocumentTab, _ options:JSONObject) {
        guard let tv = t.textView else { return }
        let ns = tv.string as NSString
        let beginning = options["beginning"] as? Bool == true
        if beginning {
            let start = !t.sourceMode && t.rich?.frontMatterCollapsed == true ? t.rich?.frontLength ?? 0 : 0
            tv.setSelectedRange(NSRange(location:start,length:0))
            if let scroll = tv.enclosingScrollView {
                scroll.contentView.scroll(to:.zero)
                scroll.reflectScrolledClipView(scroll.contentView)
            }
        }
        var range: NSRange?
        if let start = options["start"] as? Int, start >= 0, start <= ns.length {
            range = NSRange(location:start,length:max(0,min(ns.length-start,options["length"] as? Int ?? 0)))
        } else if let line = options["line"] as? Int, line > 0 {
            var start = 0
            for _ in 1..<line { if start == ns.length { break }; start = NSMaxRange(ns.lineRange(for:NSRange(location:start,length:0))) }
            range = ns.lineRange(for:NSRange(location:start,length:0))
        } else if let fragment = options["fragment"] as? String, !fragment.isEmpty {
            range = NativeNavigation.heading(fragment:fragment,in:tv.string)
            if range == nil { notify("未找到标题 " + fragment) }
        }
        let heading = options["outline"] as? Bool == true || options["fragment"] != nil
        if !t.sourceMode, let rich = t.rich, beginning || range != nil {
            rich.findRanges = (options["ranges"] as? [JSONObject] ?? []).compactMap { item -> NSRange? in
                guard let start = item["start"] as? Int, let length = item["length"] as? Int,
                      start >= 0, length > 0, start <= ns.length, length <= ns.length-start else { return nil }
                return NSRange(location:start,length:length)
            }
            rich.findIndex = range.flatMap { rich.findRanges.firstIndex(of:$0) }
            rich.searchRange = heading ? nil : range
            rich.refreshPassages()
            rich.paintSearchInTables()
        }
        guard let range else { return }
        tv.setSelectedRange(heading ? NSRange(location:range.location,length:0) : range)
        tv.scrollRangeToVisible(range)
        if let scroll = tv.enclosingScrollView, let manager = tv.layoutManager, let box = tv.textContainer, range.location < ns.length {
            let rect = manager.boundingRect(forGlyphRange:manager.glyphRange(forCharacterRange:NSRange(location:range.location,length:1),actualCharacterRange:nil),in:box)
            let y = rect.minY + tv.textContainerOrigin.y - min(66,scroll.contentSize.height*0.15)
            scroll.contentView.scroll(to:NSPoint(x:0,y:max(0,min(y,tv.bounds.height-scroll.contentSize.height))))
            scroll.reflectScrolledClipView(scroll.contentView)
        }
    }
    func follow(_ href:String,wiki:Bool = false,from:String? = nil,newTab:Bool = false) {
        guard let t = active else { return }
        if let url = URL(string:href), ["https","http","mailto"].contains(url.scheme?.lowercased() ?? "") {
            NSWorkspace.shared.open(url)
            return
        }
        do {
            let result = try workspace.call("resolveLink",["path":from ?? t.path,"link":href,"wiki":wiki]) as? JSONObject ?? [:]
            var path = result["path"] as? String
            if path == nil, let matches = result["candidates"] as? [String], !matches.isEmpty {
                path = chooseString("选择链接目标",matches)
            }
            guard let path else { notify("找不到链接目标 " + href); return }
            open(path,newTab:newTab || NSEvent.modifierFlags.contains(.command) || t.dirty,options:result)
        } catch { notify(error.localizedDescription) }
    }
    func trust(_ t:DocumentTab, change:Bool = false) throws -> Bool {
        guard t.html else { return false }
        let file = try workspace.fileURL(t.path)
        let hash = SHA256.hash(data:try Data(contentsOf:file,options:.mappedIfSafe)).map { String(format:"%02x",$0) }.joined()
        var records = data.read("trusted-reports")
        let trusted = records[file.path] as? String == hash
        if change {
            if !trusted {
                let prompt = NSAlert()
                prompt.messageText = "允许此版本的 HTML 报告运行脚本？"
                prompt.informativeText = t.path
                prompt.addButton(withTitle:"取消")
                prompt.addButton(withTitle:"允许")
                guard prompt.runModal() == .alertSecondButtonReturn else { return false }
            }
            records[file.path] = trusted ? nil : hash
            try data.write("trusted-reports",records)
            return !trusted
        }
        return trusted
    }
    func loadReader(_ reader:ReaderController,tab:DocumentTab) throws {
        guard let root = workspace.root else { return }
        reader.onLink = { [weak self] url,newTab in
            if url.isFileURL {
                let file = url.standardizedFileURL.resolvingSymlinksInPath()
                guard file.path.hasPrefix(root.path+"/") else { return }
                self?.open(String(file.path.dropFirst(root.path.count+1)),newTab:newTab,options:["fragment":url.fragment ?? ""])
            } else { self?.follow(url.absoluteString) }
        }
        // Reader.state() also publishes a snapshot. Re-writing an identical
        // snapshot would start a new persistence timer every time we capture it.
        reader.onPosition = { [weak self,weak tab,weak reader] state in
            guard let self, let tab, let reader, tab.reader === reader, !tab.previewing,
                  !(tab.state as NSDictionary).isEqual(to:state) else { return }
            tab.state = state
            self.positions[tab.path] = state
            if tab === self.active, !self.capturing { self.persistSoon() }
        }
        reader.open(try workspace.fileURL(tab.path),root:root,trusted:try trust(tab),state:tab.state)
    }
    func display() {
        let doc = graph ? nil : active
        chrome.show(graph ? navigation.graphView : doc?.view)
        navigation.update(path:doc?.path,text:doc?.markdown == true ? doc?.text : nil)
        doc?.references?.schedule()
        chrome.count(doc?.text)
        updateChrome()
        installMenu()
    }
    func updateChrome() { chrome.refresh() }
    func hideGraph() {
        guard graph else { return }
        if !history.isEmpty {
            travel(false)
            if !graph { return }
        }
        navigation.hideGraph()
        graph = false
        display()
        persistSoon()
    }
    private func currentLocation() -> JSONObject? {
        var item: JSONObject
        if graph { item = ["graph":navigation.graphState] }
        else if let tab = active {
            item = snapshot(tab)
            if tab.pending, let day = NoteMetadata.date(in:(tab.path as NSString).lastPathComponent) {
                item["pendingJournal"] = ["path":tab.path,"date":day,"pending":true,"text":tab.baseline] as JSONObject
            }
        } else { return nil }
        item["navigation"] = navigation.session
        return item
    }
    func rememberLocation() {
        guard !restoring else { return }
        if let item = currentLocation() {
            if history.last.map({ !($0 as NSDictionary).isEqual(to:item) }) ?? true {
                history.append(item)
                if history.count > 150 { history.removeFirst() }
            }
        }
        forward.removeAll()
    }
    func snapshot(_ tab:DocumentTab) -> JSONObject { ["path":tab.path,"pinned":tab.pinned,"state":tab.state] }
    func recordClosed(_ tab:DocumentTab) {
        if !tab.pending { closed.append(snapshot(tab)); if closed.count > 30 { closed.removeFirst() } }
    }
    func close(_ t:DocumentTab) {
        guard let index = tabs.firstIndex(where:{ $0 === t }), flush(t) else { return }
        closeSlash()
        t.capture()
        positions[t.path] = t.state
        recordClosed(t)
        t.dispose()
        tabs.remove(at:index)
        if active === t {
            active = nil
            if tabs.isEmpty { display() }
            else { open(tabs[min(index,tabs.count-1)].path,newTab:true,remember:false) }
        } else { updateChrome() }
        persistSoon()
    }
    func travel(_ next: Bool) {
        guard !restoring, active?.composing != true else { return }
        guard let item = next ? forward.last : history.last else {
            if graph && !next { hideGraph() }
            return
        }
        capture()
        let origin = currentLocation()
        restoring = true
        defer { restoring = false; updateChrome(); persistSoon() }
        // Do not consume either stack until loading and saving have succeeded.
        // The graph occupies a normal history entry even when no tab is open.
        if let state = item["graph"] as? JSONObject {
            navigation.graphState = state
            navigation.showGraph()
        } else if let path = item["path"] as? String {
            guard open(path,newTab:false,options:item,remember:false) else { return }
        } else { return }
        if let side = item["navigation"] as? JSONObject { navigation.session = side }
        if next {
            forward.removeLast()
            if let origin { history.append(origin) }
        } else {
            history.removeLast()
            if let origin { forward.append(origin) }
        }
    }
}

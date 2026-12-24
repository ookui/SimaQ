import AppKit

@main struct NavigationTests {
    @MainActor static func child<T:NSView>(_ type:T.Type, in host:NSView) -> T? {
        if let item = host as? T { return item }
        for view in host.subviews { if let hit = child(type,in:view) { return hit } }
        return nil
    }
    @MainActor static func wait(_ label:String, _ ready: () -> Bool) async throws {
        for _ in 0..<600 {
            if ready() { return }
            try await Task.sleep(for:.milliseconds(10))
        }
        fatalError("等待超时 · " + label)
    }

    @MainActor static func checkColor(_ actual:NSColor?, _ expected:NSColor, file:StaticString = #file, line:UInt = #line) {
        guard let a = actual?.usingColorSpace(.sRGB), let b = expected.usingColorSpace(.sRGB) else {
            fatalError("颜色读取失败",file:file,line:line)
        }
        precondition(abs(a.redComponent-b.redComponent) < 0.03 && abs(a.greenComponent-b.greenComponent) < 0.03 &&
                     abs(a.blueComponent-b.blueComponent) < 0.03 && abs(a.alphaComponent-b.alphaComponent) < 0.03,
                     "颜色不符 \(a), \(b)",file:file,line:line)
    }
    @MainActor static func row(_ table:NavigationTable,_ index:Int) -> NavigationRowView {
        table.layoutSubtreeIfNeeded()
        return table.rowView(atRow:index,makeIfNecessary:true) as! NavigationRowView
    }
    @MainActor static func label(_ table:NavigationTable,_ index:Int) -> NSTextField {
        (table.view(atColumn:0,row:index,makeIfNecessary:true) as! NavigationCell).textField!
    }
    @MainActor static func color(_ row:NavigationRowView) -> NSColor? {
        let image = row.bitmapImageRepForCachingDisplay(in:row.bounds)!
        row.cacheDisplay(in:row.bounds,to:image)
        let x = Int(CGFloat(image.pixelsWide) * 10 / row.bounds.width)
        // colorAt returns a generic calibrated color even for sRGB bitmap data.
        // Interpret the components in the bitmap's actual profile.
        guard let c = image.colorAt(x:x,y:image.pixelsHigh/2) else { return nil }
        var components = [c.redComponent,c.greenComponent,c.blueComponent,c.alphaComponent]
        return NSColor(colorSpace:image.colorSpace,components:&components,count:4)
    }
    @MainActor static func hover(_ table:NavigationTable,_ index:Int) -> NSEvent {
        let r = table.rect(ofRow:index)
        let point = table.convert(NSPoint(x:r.midX,y:r.midY),to:nil)
        let event = NSEvent.mouseEvent(with:.mouseMoved,location:point,modifierFlags:[],timestamp:0,windowNumber:table.window!.windowNumber,
                                       context:nil,eventNumber:0,clickCount:0,pressure:0)!
        table.mouseMoved(with:event)
        return event
    }
    @MainActor static func main() async throws {
        let md = """
        ---
        # 插入标题
        ---
        # 😀主标题
        内容
        ## 章节 ##
        ~~~md
        ## 代码
        ~~~
        ## 章节
        ````
        ```
        # 仍在代码内
        ````
        Setext
        ====
        """
        let headings = NavigationHeading.parse(md)
        precondition(headings.map(\.title) == ["😀主标题","章节","章节","Setext"])
        precondition(headings.map(\.level) == [1,2,2,1])
        for h in headings { precondition((md as NSString).substring(with:h.range) == h.title) }
        precondition(NativeNavigation.heading(fragment:"%E7%AB%A0%E8%8A%82-1",in:md) == headings[2].range)
        precondition(NativeNavigation.heading(fragment:"missing",in:md) == nil)
        precondition(NativeNavigation.mapPath("a/b/c.md",from:"a/b",to:"x") == "x/c.md")
        precondition(NativeNavigation.mapPath("a/bc/c.md",from:"a/b",to:"x") == "a/bc/c.md")
        precondition(!NativeNavigation.validName("../a") && !NativeNavigation.validName(".") && NativeNavigation.validName("中文😀.md"))
        var month = JournalMonth()
        month.reveal("2024-02-28")
        precondition(month.count == 29 && month.offset == 3)
        month.advance(10)
        precondition(month.key(day:31) == "2024-12-31")
        month.advance(1)
        precondition(month.key(day:1) == "2025-01-01")
        print("通过：标题范围与锚点、元数据和代码块排除、同名前缀路径、闰年与跨年")

        _ = NSApplication.shared
        let theme = try NativeTheme(css:String(contentsOfFile:"Web/themes/tana.css",encoding:.utf8))
        NativeTheme.current = theme
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("SimaQ-nav-fixture-" + UUID().uuidString)
        try fm.createDirectory(at:tmp,withIntermediateDirectories:true)
        defer { try? fm.removeItem(at:tmp) }
        setenv("SIMAQ_SEARCH_INDEX_DIR",tmp.appendingPathComponent("index").path,1)
        let root = tmp.appendingPathComponent("Notes")
        let journal = root.appendingPathComponent("LifeOS/Journals")
        try fm.createDirectory(at:journal,withIntermediateDirectories:true)
        try fm.createDirectory(at:root.appendingPathComponent("Sources"),withIntermediateDirectories:true)
        func save(_ path:String,_ text:String) throws {
            try text.write(to:root.appendingPathComponent(path),atomically:true,encoding:.utf8)
        }
        try save("LifeOS/Journals/2024-02-29.md","# 闰日\n")
        try save("Sources/文档.md",md)
        try save("产业.md","# 产业\n\n" + String(repeating:"😀 國產芯片 [文档](Sources/文档.md)\n\n",count:7))
        let ws = Workspace(stateHome:tmp.appendingPathComponent("state"))
        let search = SearchService()
        let navigation = NativeNavigation(workspace:ws,search:search)
        var errors = [String]()
        navigation.onError = { errors.append($0) }
        var folderRefresh = 0
        navigation.onFolderColorsChanged = { folderRefresh += 1 }
        var opened: (String,Bool,[String:Any])?
        navigation.onOpen = { path,new,args in opened = (path,new,args) }
        let window = NSWindow(contentRect:NSRect(x:0,y:0,width:1200,height:680),styleMask:[.titled,.resizable],backing:.buffered,defer:false)
        let host = NSView(frame:window.contentView!.bounds)
        window.contentView = host
        navigation.sidebar.frame = NSRect(x:0,y:0,width:240,height:660)
        navigation.inspector.frame = NSRect(x:980,y:0,width:210,height:660)
        navigation.graphView.frame = NSRect(x:250,y:0,width:720,height:660)
        for pane in [navigation.sidebar,navigation.inspector,navigation.graphView] { host.addSubview(pane) }
        navigation.graphView.isHidden = true
        navigation.onGraph = { [weak navigation] in navigation?.graphView.isHidden = false }
        navigation.onCloseGraph = { [weak navigation] in navigation?.graphView.isHidden = true }
        host.layoutSubtreeIfNeeded()
        let tree = child(NavigationTable.self,in:navigation.sidebar)!
        precondition(tree.rows.first?.action == .choose)
        try ws.open(root)
        search.setRoot(ws.root!,excludedFolders:ws.excludedFolders)
        navigation.session = ["expanded":["Sources"]]
        navigation.refresh()
        try await wait("文件树") { tree.rows.contains { $0.path == "Sources/文档.md" } }
        host.layoutSubtreeIfNeeded()
        precondition(tree.enclosingScrollView!.frame.height > 300 && tree.frame.width >= 170)
        precondition(navigation.journalFolder == "LifeOS/Journals")
        navigation.collapseAll()
        precondition(!tree.rows.contains { $0.path == "Sources/文档.md" })
        navigation.reveal("Sources/文档.md")
        precondition(tree.selectedRow >= 0 && tree.rows[tree.selectedRow].path == "Sources/文档.md")
        tree.activate?(tree.rows[tree.selectedRow],true)
        precondition(opened?.0 == "Sources/文档.md" && opened?.1 == true)
        let menu = tree.context?(tree.rows[tree.selectedRow])
        precondition(menu?.item(withTitle:"在新标签页中打开") != nil && menu?.item(withTitle:"移入废纸篓…") != nil)
        precondition(folderRefresh > 0 && navigation.pageAccent("产业.md") == nil)
        let sources = NativeTheme.parseColor("#306bd6")!
        let lifeOS = NativeTheme.parseColor("#198468")!
        let blueSelection = theme.sidebar.blended(withFraction:0.14,of:sources)!
        let greenSelection = theme.sidebar.blended(withFraction:0.14,of:lifeOS)!
        checkColor(navigation.pageAccent("Sources/文档.md"),sources)
        let directory = tree.rows.firstIndex { $0.path == "Sources" }!
        let document = tree.selectedRow
        let selected = row(tree,document)
        precondition(tree.selectionHighlightStyle == .none && selected.isSelected)
        checkColor(color(selected),blueSelection)
        checkColor(label(tree,document).textColor,theme.selectedText)
        let hoverEvent = hover(tree,directory)
        precondition(row(tree,directory).hovered)
        checkColor(color(row(tree,directory)),theme.hover)
        tree.select(directory)
        checkColor(color(row(tree,directory)),blueSelection)
        _ = hover(tree,document)
        checkColor(color(row(tree,document)),theme.hover)
        tree.mouseExited(with:hoverEvent)
        precondition(!row(tree,document).hovered)
        let diary = "LifeOS/Journals/2024-02-29.md"
        navigation.reveal(diary)
        checkColor(color(row(tree,tree.selectedRow)),greenSelection)
        let cell = tree.view(atColumn:0,row:tree.selectedRow,makeIfNecessary:true) as! NavigationCell
        checkColor(cell.imageView?.contentTintColor,theme.muted)
        for folder in ["LifeOS/Journals","LifeOS"] {
            tree.select(tree.rows.firstIndex { $0.path == folder }!)
            checkColor(color(row(tree,tree.selectedRow)),greenSelection)
        }
        navigation.reveal("产业.md")
        checkColor(color(row(tree,tree.selectedRow)),theme.selected)
        navigation.reveal("Sources/文档.md")
        checkColor(color(row(tree,tree.selectedRow)),blueSelection)
        print("通过：跨板块切换、嵌套目录与文件选中色、根目录默认色、文件图标和悬停背景")
        var response: (String,[NavigationRow])?
        navigation.shouldLoadBacklinks = { _ in false }
        navigation.onBacklinks = { response = ($0,$1) }
        navigation.update(path:"Sources/文档.md",text:md)
        let inspector = child(NavigationTable.self,in:navigation.inspector)!
        try await wait("右侧大纲") { inspector.rows.count == 4 }
        navigation.highlight(at:headings[2].range.location+1)
        precondition(inspector.selectedRow == 2)
        inspector.activate?(inspector.rows[2],false)
        precondition(opened?.2["start"] as? Int == headings[2].range.location)
        precondition(child(NSSegmentedControl.self,in:navigation.inspector) == nil && response == nil)
        checkColor(color(row(inspector,2)),theme.color("tana-event-bg",.orange))
        checkColor(label(inspector,2).textColor,theme.color("tana-event",.orange))
        _ = hover(inspector,1)
        checkColor(color(row(inspector,1)),theme.hover)
        navigation.showBacklinks(all:false)
        try await wait("文末三条摘要") { response?.1.count == 3 }
        precondition(response?.0 == "Sources/文档.md" && navigation.backlinkPageCount == 1)
        precondition(!navigation.showingAllBacklinks && navigation.backlinks.count == 3)
        precondition(response?.1[0].destination["text"] != nil && response?.1[0].destination["targets"] != nil)
        navigation.showBacklinks()
        try await wait("完整反链") { response?.1.count == 7 }
        precondition(navigation.showingAllBacklinks && navigation.backlinkPageCount == 1)
        precondition(inspector.rows.count == 4 && inspector.selectedRow == 2)
        navigation.openBacklink(navigation.backlinks[0],newTab:true)
        precondition(opened?.0 == "产业.md" && opened?.1 == true && opened?.2["line"] as? Int == 3)
        navigation.shouldLoadBacklinks = nil
        navigation.update(path:"产业.md",text:"# 产业")
        try await wait("切换文档重置反链") { response?.0 == "产业.md" }
        precondition(navigation.backlinks.isEmpty && navigation.backlinkPageCount == 0 && !navigation.showingAllBacklinks)
        navigation.update(path:"Sources/文档.md",text:md)
        try await wait("默认只显示摘要") { response?.1.count == 3 }
        print("通过：空工作区、目录展开和折叠、在新标签页打开、右侧大纲、七条反链及行号")
        let longHeading = "长期研究与数据核验，跨期比较收入、毛利率、人工成本和资本开支"
        navigation.update(path:"Sources/文档.md",text:"# " + longHeading)
        try await wait("长标题") { inspector.rows.first?.title == longHeading }
        host.layoutSubtreeIfNeeded()
        let initialHeight = inspector.rect(ofRow:0).height
        precondition(inspector.frame.width == inspector.enclosingScrollView!.contentSize.width && initialHeight > 30)
        navigation.inspector.setFrameSize(NSSize(width:400,height:660))
        host.layoutSubtreeIfNeeded()
        precondition(inspector.frame.width == inspector.enclosingScrollView!.contentSize.width && inspector.rect(ofRow:0).height < initialHeight,
                     "frame=\(inspector.frame), visible=\(inspector.enclosingScrollView!.contentSize), row=\(inspector.rect(ofRow:0)), prior=\(initialHeight)")
        navigation.inspector.setFrameSize(NSSize(width:210,height:660))
        host.layoutSubtreeIfNeeded()
        precondition(inspector.rect(ofRow:0).height == initialHeight)
        print("通过：大纲长标题随右栏变宽和变窄重新换行")
        let picker = child(NavigationSegments.self,in:navigation.sidebar)!
        let journalButton = picker.arrangedSubviews[2] as! NavigationButton
        journalButton.performClick(nil)
        precondition(picker.selectedSegment == 2 && journalButton.selected)
        let list = child(NavigationTable.self,in:navigation.sidebar)!
        try await wait("日记列表") { list.rows.first?.title == "闰日" }
        host.layoutSubtreeIfNeeded()
        let grid = child(JournalCalendar.self,in:navigation.sidebar)!
        precondition(grid.frame.height >= 200 && grid.dates.contains("2024-02-29"))
        grid.month.reveal("2024-02-01")
        grid.selected = "2024-02-29"
        grid.refresh()
        let day = grid.subviews.compactMap { $0 as? NavigationButton }.first { $0.tag == 29 }!
        precondition(day.hasJournal && day.selected)
        checkColor(NSColor(cgColor:day.layer!.backgroundColor!),theme.selected)
        let emptyDay = grid.subviews.compactMap { $0 as? NavigationButton }.first { $0.tag == 28 }!
        emptyDay.mouseEntered(with:hoverEvent)
        checkColor(NSColor(cgColor:emptyDay.layer!.backgroundColor!),theme.hover)
        emptyDay.mouseExited(with:hoverEvent)
        navigation.open(day:"2024-02-29",newTab:false)
        try await wait("已存日记") { opened?.0 == "LifeOS/Journals/2024-02-29.md" }
        precondition(opened?.2["pendingJournal"] == nil)
        navigation.open(day:"2024-03-01",newTab:true)
        try await wait("待写日记") { opened?.2["pendingJournal"] != nil }
        let pending = opened?.2["pendingJournal"] as? [String:Any]
        precondition(pending?["date"] as? String == "2024-03-01" && !fm.fileExists(atPath:journal.appendingPathComponent("2024-03-01.md").path))
        print("通过：日历、读取日记、空白日记不提前创建文件")
        navigation.showSearch()
        let searchTable = child(NavigationTable.self,in:navigation.sidebar)!
        let field = child(NSSearchField.self,in:navigation.sidebar)!
        let filters = child(NavigationSegments.self,in:field.superview!)!
        let caseButton = filters.arrangedSubviews[0] as! NavigationButton
        caseButton.performClick(nil)
        precondition(filters.isSelected(forSegment:0) && (navigation.session["search"] as? [String:Any])?["caseSensitive"] as? Bool == true)
        checkColor(NSColor(cgColor:caseButton.layer!.backgroundColor!),theme.selected)
        caseButton.performClick(nil)
        precondition(!filters.isSelected(forSegment:0))
        func query(_ term:String) {
            field.stringValue = term
            field.delegate?.controlTextDidChange?(Notification(name:NSControl.textDidChangeNotification,object:field))
        }
        query("国产")
        try await wait("简繁混搜") { searchTable.rows.last?.action == .moreHits }
        searchTable.activate?(searchTable.rows.last!,false)
        try await wait("显示更多") { searchTable.rows.count == 8 && searchTable.rows.last?.action == .open }
        host.layoutSubtreeIfNeeded()
        precondition(searchTable.rows[0].resultCount == 7)
        let hit = searchTable.rows[1].highlight!.location
        let normal = label(searchTable,1).attributedStringValue
        checkColor(normal.attribute(.backgroundColor,at:hit,effectiveRange:nil) as? NSColor,theme.searchHit)
        _ = hover(searchTable,1)
        checkColor(color(row(searchTable,1)),theme.hover)
        searchTable.select(1)
        checkColor(color(row(searchTable,1)),theme.searchRow)
        let current = label(searchTable,1).attributedStringValue
        checkColor(current.attribute(.backgroundColor,at:hit,effectiveRange:nil) as? NSColor,theme.searchCurrent)
        checkColor(current.attribute(.foregroundColor,at:hit,effectiveRange:nil) as? NSColor,theme.searchCurrentText)
        searchTable.activate?(searchTable.rows[1],true)
        precondition(opened?.0 == "产业.md" && opened?.2["match"] as? String == "國產")
        precondition((opened?.2["ranges"] as? [[String:Any]])?.count == 7)
        navigation.refresh()
        try await Task.sleep(for:.milliseconds(125))
        precondition(field.stringValue == "国产" && searchTable.rows.count == 8)
        navigation.buffers = { ["Sources/文档.md":md+"\n未保存正文"] }
        query("未保存正文")
        try await wait("脏缓冲区搜索") { searchTable.rows.first?.path == "Sources/文档.md" }
        let dark = try NativeTheme(css:String(contentsOfFile:"Web/themes/tanadark.css",encoding:.utf8))
        NativeTheme.current = dark
        window.appearance = NSAppearance(named:.darkAqua)
        navigation.translate = { $0 }
        host.layoutSubtreeIfNeeded()
        searchTable.select(1)
        checkColor(color(row(searchTable,1)),dark.searchRow)
        checkColor(label(searchTable,1).textColor,dark.text)
        let darkRange = searchTable.rows[1].highlight!
        let darkValue = label(searchTable,1).attributedStringValue
        checkColor(darkValue.attribute(.backgroundColor,at:darkRange.location,effectiveRange:nil) as? NSColor,dark.searchCurrent)
        checkColor(darkValue.attribute(.foregroundColor,at:darkRange.location,effectiveRange:nil) as? NSColor,dark.searchCurrentText)
        print("通过：浅色与深色主题切换、搜索普通命中与活动命中、日历标注和悬停")
        let state = navigation.session
        precondition(JSONSerialization.isValidJSONObject(state))
        navigation.showFiles()
        navigation.reveal(diary)
        host.layoutSubtreeIfNeeded()
        checkColor(color(row(tree,tree.selectedRow)),dark.sidebar.blended(withFraction:0.20,of:lifeOS)!)
        checkColor(label(tree,tree.selectedRow).textColor,dark.selectedText)
        navigation.session = state
        try await wait("会话恢复") { searchTable.rows.first?.path == "Sources/文档.md" }
        print("通过：简繁混搜、更多命中、原文坐标、编辑中搜索、刷新与会话恢复")
        navigation.showGraph()
        host.layoutSubtreeIfNeeded()
        let canvas = child(NativeGraphCanvas.self,in:navigation.graphView)!
        try await wait("图谱") { canvas.points.count == 2 }
        canvas.zoom(by:1.35)
        let saved = navigation.graphState
        navigation.includeJournals = true
        try await wait("图谱日记筛选") { canvas.points.count == 3 }
        navigation.graphState = saved
        precondition(navigation.graphState["scale"] as? Double == saved["scale"] as? Double)
        navigation.showFiles()
        precondition(navigation.graphView.isHidden)
        precondition(errors.isEmpty,errors.description)
        print("通过：原生图谱、日记筛选、缩放复原和返回")
    }
}

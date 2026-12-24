import AppKit

@MainActor final class NativeNavigation: NSObject {
    let sidebar = NSView()
    let inspector = NSView()
    let graphView = NSView()
    let workspace: Workspace
    let search: SearchService
    var onOpen: ((String,Bool,[String:Any]) -> Void)?
    var onFolderColorsChanged: (() -> Void)?
    var onBacklinks: ((String,[NavigationRow]) -> Void)?
    var shouldLoadBacklinks: ((String) -> Bool)?
    var onGraph: (() -> Void)?
    var onCloseGraph: (() -> Void)?
    var onChooseRoot: (() -> Void)?
    var onChooseJournalFolder: (() -> Void)?
    var beforeMutation: (() -> Bool)?
    var onMutation: ((String,String?,[String]) -> Void)?
    var buffers: (() -> [String:String])?
    var onError: ((String) -> Void)?
    var onSessionChange: (() -> Void)?
    var includeJournals = false { didSet { if oldValue != includeJournals { refreshGraph() } } }
    var translate: (String) -> String = { $0 } { didSet { localize() } }
    private nonisolated let queue = DispatchQueue(label:"SimaQ.NativeNavigation",qos:.userInitiated)
    // Workspace.call takes its recursive lock for every operation. Dispatch
    // read-only requests to one queue and publish only matching generations.
    private nonisolated func read(_ operation:@escaping () -> Void) {
        queue.async(execute:DispatchWorkItem(block:operation))
    }
    private var root: URL?
    private var mode = "tree"
    private var active: String?
    private var selectedPath = ""
    var expanded = Set<String>()
    private var initialExpansion = true
    private var treeOffset: CGFloat?
    private var tree = [[String:Any]]()
    private(set) var folders = [String]()
    private var folderSet = Set<String>()
    private var colors = NavigationFolderStyles()
    private let fileList = NavigationTable(name:"文件目录")
    private let journalList = NavigationTable(name:"全部日记")
    private let details = NavigationTable(name:"大纲",kind:.outline)
    private let searchPanel: NavigationSearch
    private let sideBody = NSView()
    private let filePanel = NSView()
    private let journalPanel = NSView()
    private let calendar = JournalCalendar(frame:.zero)
    private let fileTitle = NavigationUI.caption("")
    private let journalTitle = NavigationUI.caption("")
    private let detailTitle = NavigationUI.caption("")
    private let sections = NavigationSegments(symbols:["folder","magnifyingglass","calendar","point.3.connected.trianglepath.dotted"])
    private var journals = [[String:Any]]()
    private var journalRequest = 0
    private var openRequest = 0
    private var treeRequest = 0
    private var treeJob: DispatchWorkItem?
    private var outlineRequest = 0
    private var outlineJob: DispatchWorkItem?
    private var outlines = [NavigationHeading]()
    private var visibleOffset = 0
    private var referenceRequest = 0
    private(set) var backlinks = [NavigationRow]()
    private(set) var backlinkPageCount = 0
    private(set) var showingAllBacklinks = false
    private let graphTitle = NavigationUI.caption("")
    private let graphHint = NavigationUI.caption("")
    private let graphZoom = NavigationUI.caption("100%")
    private let canvas = NativeGraphCanvas(frame:.zero)
    private var graphRequest = 0
    private var graphNodes = [NavigationGraphNode]()
    private var graphEdges = [[Int]]()
    private var pendingCamera: [String:Any]?
    private var buttons = [(NavigationButton,String)]()

    init(workspace: Workspace, search: SearchService) {
        self.workspace = workspace
        self.search = search
        self.searchPanel = NavigationSearch(service:search)
        super.init()
        setupSidebar()
        setupInspector()
        setupGraph()
        localize()
        displayPanel()
        renderTree()
        renderInspector()
    }

    private func button(_ label:String,_ icon:String,_ action:@escaping (NSButton)->Void) -> NSButton {
        let control = NavigationButton(label,symbol:icon,action:action)
        buttons.append((control,label))
        return control
    }
    private func localize() {
        let tr = translate
        let theme = NativeTheme.current
        for pane in [sidebar,inspector] {
            pane.wantsLayer = true
            pane.layer?.backgroundColor = (pane === inspector ? NavigationKind.outlineBackground(theme) : theme.sidebar).cgColor
        }
        graphView.wantsLayer = true
        graphView.layer?.backgroundColor = theme.background.cgColor
        for table in [fileList,details,journalList,searchPanel.table] { table.reloadData() }
        for label in [fileTitle,journalTitle,detailTitle,graphHint,graphZoom,graphTitle] { label.textColor = theme.muted }
        sections.applyTheme()
        detailTitle.textColor = theme.text
        detailTitle.font = .systemFont(ofSize:14,weight:.semibold)
        journalTitle.textColor = theme.text
        for (button,label) in buttons {
            button.applyTheme()
            button.toolTip = tr(label)
            button.setAccessibilityLabel(tr(label))
        }
        for (i,label) in ["文件目录","搜索资料库","全部日记","知识库关系图"].enumerated() {
            sections.setToolTip(tr(label),forSegment:i)
        }
        details.setAccessibilityLabel(tr("大纲"))
        calendar.localize(tr)
        searchPanel.tr = tr
        journalTitle.stringValue = tr("全部日记")
        graphHint.stringValue = tr("拖动节点调整布局 · 拖动空白处平移 · 滚轮缩放")
        renderTree()
        renderInspector()
    }
    private func setupSidebar() {
        sections.onChoose = { [weak self] in self?.switchPanel() }
        NavigationUI.place(in:sidebar,above:[sections],body:sideBody)
        let new = button("新建笔记","square.and.pencil") { [weak self] _ in self?.createFile() }
        let collapse = button("折叠全部","arrow.up.and.down.text.horizontal") { [weak self] _ in self?.collapseAll() }
        let more = button("目录操作","ellipsis.circle") { [weak self] sender in
            self?.fileMenu("",folder:true).popUp(positioning:nil,at:NSPoint(x:0,y:sender.bounds.maxY),in:sender)
        }
        NavigationUI.place(in:filePanel,above:[NavigationUI.row([fileTitle,new,collapse,more],gap:3)],body:fileList.makeScroll())
        fileList.activate = { [weak self] item, new in
            guard let self else { return }
            if item.action == .choose { self.onChooseRoot?(); return }
            self.selectedPath = item.path
            if item.branch { self.expand(item,!item.expanded) }
            else { self.onOpen?(item.path,new,[:]) }
        }
        fileList.expand = { [weak self] item, state in self?.expand(item,state) }
        fileList.move = { [weak self] path,folder in self?.move(path,toFolder:folder) }
        fileList.context = { [weak self] item in
            guard let self else { return nil }
            self.selectedPath = item?.path ?? ""
            return self.fileMenu(item?.path ?? "",folder:item?.branch ?? true)
        }
        for table in [fileList,searchPanel.table,journalList] {
            table.trash = { [weak self] path in self?.trash(path) }
        }
        for table in [searchPanel.table,journalList,details] {
            table.context = { [weak self] item in
                guard let item, !item.path.isEmpty else { return nil }
                return self?.fileMenu(item.path,folder:false)
            }
        }
        searchPanel.buffers = { [weak self] in self?.buffers?() ?? [:] }
        searchPanel.onChanged = { [weak self] in self?.onSessionChange?() }
        searchPanel.onSelect = { [weak self] path,new,options in self?.onOpen?(path,new,options) }
        let today = button("今天","calendar.badge.clock") { [weak self] _ in self?.openToday() }
        let folder = button("日记目录…","folder.badge.gearshape") { [weak self] _ in self?.chooseJournalFolder() }
        NavigationUI.place(in:journalPanel,above:[calendar,NavigationUI.row([journalTitle,today,folder])],body:journalList.makeScroll())
        calendar.onDay = { [weak self] day,new in self?.open(day:day,newTab:new) }
        calendar.menuForDay = { [weak self] day in self?.journalMenu(day:day) }
        journalList.activate = { [weak self] item,new in
            if item.action == .choose { self?.chooseJournalFolder(); return }
            self?.calendar.month.reveal(item.subtitle)
            self?.onOpen?(item.path,new,[:])
        }
    }

    private func setupInspector() {
        NavigationUI.place(in:inspector,above:[detailTitle],body:details.makeScroll())
        details.activate = { [weak self] item,new in
            guard item.action == .open else { return }
            self?.onOpen?(item.path,new,item.destination)
        }
    }

    private func setupGraph() {
        let close = button("返回","chevron.left") { [weak self] _ in self?.onCloseGraph?() }
        let smaller = button("缩小图谱","minus") { [weak self] _ in self?.canvas.zoom(by:1/1.35) }
        let larger = button("放大图谱","plus") { [weak self] _ in self?.canvas.zoom(by:1.35) }
        let fit = button("适合窗口","arrow.up.left.and.arrow.down.right") { [weak self] _ in self?.canvas.fit() }
        graphZoom.setContentHuggingPriority(.required,for:.horizontal)
        graphZoom.setContentCompressionResistancePriority(.required,for:.horizontal)
        graphZoom.alignment = .center
        graphZoom.widthAnchor.constraint(greaterThanOrEqualToConstant:48).isActive = true
        NavigationUI.place(in:graphView,above:[NavigationUI.row([close,graphTitle])],body:canvas,
                           below:[NavigationUI.row([graphHint,smaller,graphZoom,larger,fit])])
        canvas.onOpen = { [weak self] path in self?.onOpen?(path,NSApp.currentEvent?.modifierFlags.contains(.command) == true,["beginning":true]) }
        canvas.onZoom = { [weak self] zoom in self?.graphZoom.stringValue = String(zoom) + "%" }
    }

    var session: [String:Any] {
        get {
            ["mode":mode,"expanded":Array(expanded).sorted(),"treeScroll":Double(fileList.visibleRect.minY),
             "search":searchPanel.session,"selectedPath":selectedPath]
        }
        set {
            resetIfNeeded()
            let state = newValue["mode"] as? String ?? "tree"
            mode = ["search","journals"].contains(state) ? state : "tree"
            selectedPath = newValue["selectedPath"] as? String ?? ""
            searchPanel.session = newValue["search"] as? [String:Any] ?? [:]
            expanded = Set(newValue["expanded"] as? [String] ?? [])
            initialExpansion = newValue["expanded"] == nil && newValue["tabs"] == nil
            treeOffset = CGFloat(newValue["treeScroll"] as? Double ?? 0)
            displayPanel()
            refresh()
        }
    }

    private func resetIfNeeded() {
        let next = workspace.root
        guard next != root else { return }
        root = next
        treeRequest += 1; journalRequest += 1; openRequest += 1; referenceRequest += 1; graphRequest += 1
        outlineJob?.cancel()
        outlineRequest += 1
        active = nil; selectedPath = ""; initialExpansion = true; treeOffset = nil
        tree = []; folders = []; folderSet = []; expanded = []
        journals = []; calendar.month = JournalMonth(); calendar.selected = nil; calendar.dates = []; calendar.refresh()
        outlines = []; clearBacklinks(); visibleOffset = 0
        graphNodes = []; graphEdges = []; pendingCamera = nil
        canvas.update(nodes:[],edges:[]); canvas.state = [:]
        colors = NavigationFolderStyles()
        searchPanel.session = [:]; searchPanel.path = nil; searchPanel.folders = []
        mode = "tree"
        renderTree()
        renderInspector()
        displayPanel()
    }

    func refresh() {
        resetIfNeeded()
        guard let root else { renderTree(); return }
        treeRequest += 1
        let request = treeRequest
        treeJob?.cancel()
        let job = DispatchWorkItem { [weak self,workspace] in
            let result = Result { try workspace.call("tree",[:]) as? [[String:Any]] ?? [] }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.root == root, request == self.treeRequest else { return }
                do {
                    self.tree = try result.get()
                    self.folders = Self.collectDirectories(self.tree)
                    self.folderSet = Set(self.folders)
                    self.searchPanel.folders = self.folders
                    let roots = self.tree.filter { $0["dir"] as? Bool == true }.compactMap { $0["name"] as? String }
                    self.colors.assign(roots.sorted { $0.utf16.lexicographicallyPrecedes($1.utf16) })
                    self.onFolderColorsChanged?()
                    if self.initialExpansion {
                        self.expanded.formUnion(roots.prefix(2))
                        self.initialExpansion = false
                    }
                    self.renderTree()
                    if self.mode == "journals" { self.refreshJournals() }
                    if self.mode == "search" { self.searchPanel.refresh() }
                    self.loadReferences()
                    self.refreshGraph()
                } catch { self.onError?(error.localizedDescription) }
            }
        }
        treeJob = job
        queue.asyncAfter(deadline:.now()+0.025,execute:job)
    }

    private static func collectDirectories(_ rows:[[String:Any]]) -> [String] {
        var paths = [String]()
        for row in rows where row["dir"] as? Bool == true {
            if let path = row["path"] as? String { paths.append(path) }
            paths.append(contentsOf:collectDirectories(row["children"] as? [[String:Any]] ?? []))
        }
        return paths
    }
    @objc private func switchPanel() {
        switch sections.selectedSegment {
        case 0: showFiles()
        case 1: showSearch()
        case 2: showJournals()
        case 3: showGraph()
        default: break
        }
    }
    private func markPanel() {
        sections.selectedSegment = graphView.window != nil && !graphView.isHiddenOrHasHiddenAncestor ? 3 :
            mode == "search" ? 1 : mode == "journals" ? 2 : 0
    }
    private func displayPanel() {
        markPanel()
        let next = mode == "search" ? searchPanel.view : mode == "journals" ? journalPanel : filePanel
        if next.superview === sideBody { return }
        sideBody.subviews.forEach { $0.removeFromSuperview() }
        NavigationUI.fill(next,in:sideBody)
    }
    @discardableResult private func show(_ next:String) -> Bool {
        guard workspace.root != nil else { onChooseRoot?(); return false }
        if graphView.window != nil && !graphView.isHiddenOrHasHiddenAncestor { onCloseGraph?() }
        mode = next
        if next != "search" { searchPanel.cancel() }
        if next != "journals" { openRequest += 1 }
        displayPanel()
        onSessionChange?()
        return true
    }
    func showFiles() { if show("tree") { renderTree() } }
    func showSearch(document: Bool = false) { if show("search") { searchPanel.focus(document:document) } }
    func showJournals() { if show("journals") { refreshJournals() } }
    func collapseAll() {
        expanded = []
        initialExpansion = false
        renderTree()
        onSessionChange?()
    }
    private func expand(_ item:NavigationRow,_ expand:Bool) {
        if item.branch, expand { expanded.insert(item.path) }
        else if item.branch, expanded.contains(item.path) { expanded.remove(item.path) }
        else if !expand {
            selectedPath = (item.path as NSString).deletingLastPathComponent
            renderTree()
            return
        }
        selectedPath = item.path
        renderTree()
        onSessionChange?()
    }
    var currentFolder: String {
        if folderSet.contains(selectedPath) { return selectedPath }
        return ((selectedPath.isEmpty ? active ?? "" : selectedPath) as NSString).deletingLastPathComponent
    }
    func reveal(_ path:String) {
        guard show("tree") else { return }
        selectPath(path)
    }
    private func selectPath(_ path:String) {
        var parent = (path as NSString).deletingLastPathComponent
        var changed = false
        while !parent.isEmpty, parent != "/" {
            if expanded.insert(parent).inserted { changed = true }
            parent = (parent as NSString).deletingLastPathComponent
        }
        selectedPath = path
        if changed { renderTree() }
        if let index = fileList.rows.firstIndex(where:{$0.path == path}) { fileList.select(index) }
        else { fileList.deselectAll(nil) }
    }
    private func renderTree() {
        fileTitle.stringValue = root?.lastPathComponent ?? translate("工作区")
        fileTitle.toolTip = root?.path
        guard root != nil else {
            fileList.set([NavigationRow(title:translate("打开资料库…"),icon:"folder.badge.plus",action:.choose)])
            return
        }
        var rows = [NavigationRow]()
        func append(_ list:[[String:Any]],depth:Int,sectionTint:NSColor? = nil) {
            for node in list {
                guard let path = node["path"] as? String, let name = node["name"] as? String else { continue }
                let branch = node["dir"] as? Bool == true, open = branch && expanded.contains(path)
                let symbol = depth == 0 ? colors.index(path).map{NavigationFolderStyles.symbols[$0]} : nil
                let icon = branch ? (symbol ?? (open ? "folder.fill" : "folder")) : NavigationRow.fileIcon(path)
                let tint = depth == 0 && branch ? colors.tint(path) : sectionTint
                rows.append(NavigationRow(title:name,path:path,icon:icon,sectionTint:tint,
                                          indent:depth + (branch ? 0 : 1),branch:branch,expanded:open,action:branch ? .folder : .open))
                if open { append(node["children"] as? [[String:Any]] ?? [],depth:depth+1,sectionTint:tint) }
            }
        }
        append(tree,depth:0)
        if rows.isEmpty { rows.append(NavigationRow(title:translate("这个文件夹还是空的。"),action:.none)) }
        fileList.set(rows,selected:rows.firstIndex{$0.path == selectedPath && !$0.path.isEmpty})
        if let treeOffset, !tree.isEmpty {
            fileList.scroll(NSPoint(x:0,y:treeOffset))
            self.treeOffset = nil
        }
    }

    func update(path: String?, text: String?) {
        markPanel()
        let changed = path != active
        active = path
        searchPanel.path = path
        if changed {
            visibleOffset = 0
            outlines = []
            clearBacklinks()
            if let path { selectPath(path) }
            if mode == "journals" { renderJournals() }
            renderInspector()
            loadReferences()
        }
        outlineRequest += 1
        let request = outlineRequest
        outlineJob?.cancel()
        guard let path, let text, ["md","markdown","mkd","mdown"].contains((path as NSString).pathExtension.lowercased()) else {
            outlines = []
            renderInspector()
            return
        }
        let job = DispatchWorkItem { [weak self] in
            let headings = NavigationHeading.parse(text)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.outlineRequest == request, self.active == path else { return }
                if self.outlines != headings {
                    self.outlines = headings
                    self.renderInspector()
                }
            }
        }
        outlineJob = job
        queue.asyncAfter(deadline:.now() + (changed ? 0 : 0.15),execute:job)
    }
    nonisolated static func heading(fragment:String, in text:String) -> NSRange? { NavigationHeading.find(fragment,in:text) }
    func highlight(at offset:Int) {
        visibleOffset = offset
        guard !outlines.isEmpty else { return }
        var left = 0, right = outlines.count
        while left < right {
            let mid = (left + right)/2
            if outlines[mid].range.location <= offset { left = mid + 1 } else { right = mid }
        }
        let index = max(0,left-1)
        if details.selectedRow != index { details.select(index) }
    }
    func pageAccent(_ path:String) -> NSColor? {
        guard colors.index(path) != nil else { return nil }
        return NativeTheme.parseColor(colors.color(path))
    }
    func showBacklinks(all:Bool = true) {
        showingAllBacklinks = all
        loadReferences(force:true)
    }
    func openBacklink(_ row:NavigationRow,newTab:Bool = false) {
        guard !row.path.isEmpty, let line = row.destination["line"] as? Int else { return }
        onOpen?(row.path,newTab,["line":line])
    }
    private func clearBacklinks() {
        referenceRequest += 1
        backlinks = []
        backlinkPageCount = 0
        showingAllBacklinks = false
    }
    func showOutline() { renderInspector() }
    private func renderInspector() {
        let rows = outlines.map { h in
            NavigationRow(title:h.title,path:active ?? "",indent:h.level-1,
                          destination:["outline":true,"start":h.range.location,"length":h.range.length])
        }
        detailTitle.stringValue = translate("大纲")
        details.set(rows)
        highlight(at:visibleOffset)
    }
    private static func backlinkRow(_ hit:[String:Any]) -> NavigationRow? {
        guard let path = hit["path"] as? String, let line = hit["line"] as? Int else { return nil }
        let excerpt = referenceExcerpt(hit["text"] as? String ?? path,targets:hit["targets"] as? [[String:Any]] ?? [])
        return NavigationRow(title:excerpt.text,path:path,subtitle:path + " · " + String(line),
                             icon:"link",highlight:excerpt.range,destination:hit)
    }
    nonisolated static func referenceExcerpt(_ original: String, targets: [[String:Any]]) -> (text:String,range:NSRange?) {
        // Center on the visible link label. A long destination in the middle
        // of a Markdown reference should not consume all available line width.
        let raw = targets.compactMap { $0["raw"] as? String }.first
        guard let raw, !raw.isEmpty, let destination = original.range(of:raw) else { return (original,nil) }
        var start = destination.lowerBound, end = destination.upperBound
        var title = String(raw.split(separator:"/").last ?? Substring(raw))
        let before = original[..<start]
        if before.hasSuffix("]("), let left = before.lastIndex(of:"["), original[end...].hasPrefix(")") {
            title = String(original[original.index(after:left)..<before.dropLast(2).endIndex])
            start = left
            end = original.index(after:end)
        } else if before.hasSuffix("[["), let right = original[end...].range(of:"]]") {
            let suffix = original[end..<right.lowerBound]
            if suffix.hasPrefix("|") { title = String(suffix.dropFirst()) }
            start = before.dropLast(2).endIndex
            end = right.upperBound
        }
        if title.isEmpty { title = raw }
        let lead = original[..<start]
        let prefix = (lead.count > 10 ? "…" : "") + String(lead.suffix(10))
        let label = prefix + title + original[end...]
        return (String(label),NSRange(location:prefix.utf16.count,length:title.utf16.count))
    }
    private func loadReferences(force:Bool = false) {
        guard let path = active, let root, force || shouldLoadBacklinks?(path) != false else { return }
        referenceRequest += 1
        let request = referenceRequest
        let all = showingAllBacklinks
        // Select indexed candidate paragraphs first. A full scan of every Markdown
        // document on each keystroke would hold Workspace's file lock for seconds.
        read { [weak self,workspace,search] in
            let names = (try? workspace.call("referenceNames",["path":path]) as? [String]) ?? []
            search.whenReady {
                search.references(names:names,root:root.path) { [weak self] candidates in
                    guard let self, request == self.referenceRequest, root == self.root else { return }
                    self.read { [weak self] in
                        let parameters: [String:Any] = ["path":path,"root":root.path,"candidates":candidates,"all":all]
                        let result = Result { try workspace.call("referenceParagraphs",parameters) as? [String:Any] }
                        DispatchQueue.main.async { [weak self] in
                            guard let self, request == self.referenceRequest, root == self.root else { return }
                            do {
                                let data = try result.get()
                                self.backlinkPageCount = data?["pageCount"] as? Int ?? 0
                                self.backlinks = (data?["rows"] as? [[String:Any]] ?? []).compactMap(Self.backlinkRow)
                                self.onBacklinks?(path,self.backlinks)
                            } catch { self.onError?(error.localizedDescription) }
                        }
                    }
                }
            }
        }
    }
}

// MARK: Journals
extension NativeNavigation {
    var journalFolder: String? {
        guard let root else { return nil }
        if let stored = workspace.configuredJournalFolder {
            return stored.isEmpty || folderSet.contains(stored) ? stored : nil
        }
        if root.path.lowercased().hasSuffix("/lifeos/journals") { return "" }
        return folders.first(where:{root.appendingPathComponent($0).path.lowercased().hasSuffix("/lifeos/journals")})
    }
    func chooseJournalFolder() {
        guard let root else { onChooseRoot?(); return }
        if let onChooseJournalFolder { onChooseJournalFolder(); return }
        let all = [""] + folders
        let labels = all.map { $0.isEmpty ? translate("工作区根目录") : $0 }
        guard let i = choose(translate("日记目录…"),items:labels,button:translate("使用此目录")),
              root == workspace.root else { return }
        do {
            _ = try workspace.call("setJournalFolder",["folder":all[i],"root":root.path])
            refreshJournals()
            refreshGraph()
        } catch { onError?(error.localizedDescription) }
    }
    private func refreshJournals() {
        journalRequest += 1
        let request = journalRequest
        guard let folder = journalFolder else {
            journals = []
            renderJournals()
            return
        }
        read { [weak self,workspace] in
            let result = Result { try workspace.call("journals",["folder":folder]) as? [[String:Any]] ?? [] }
            DispatchQueue.main.async { [weak self] in
                guard let self, request == self.journalRequest else { return }
                do {
                    self.journals = try result.get()
                    self.renderJournals()
                } catch { self.onError?(error.localizedDescription) }
            }
        }
    }
    private func renderJournals() {
        var rows = journals.compactMap { entry -> NavigationRow? in
            guard let path = entry["path"] as? String else { return nil }
            let day = entry["date"] as? String ?? ""
            return NavigationRow(title:entry["title"] as? String ?? path,path:path,subtitle:day.isEmpty ? translate("日期未记") : day)
        }
        let configured = journalFolder != nil
        calendar.isHidden = !configured
        if !configured { rows = [NavigationRow(title:translate("日记目录…"),icon:"folder.badge.plus",action:.choose)] }
        let selected = rows.firstIndex { $0.path == active }
        calendar.dates = Set(journals.compactMap { $0["date"] as? String })
        calendar.selected = selected.map { rows[$0].subtitle } ?? active.flatMap { NoteMetadata.date(in:$0) }
        calendar.refresh()
        journalList.set(rows,selected:selected)
    }
    func openToday() {
        guard show("journals") else { return }
        open(day:JournalMonth.today,newTab:false)
    }
    func open(day: String, newTab: Bool) {
        guard let root else { return }
        guard let folder = journalFolder else { chooseJournalFolder(); return }
        openRequest += 1
        let request = openRequest
        calendar.month.reveal(day)
        calendar.refresh()
        read { [weak self,workspace] in
            let result = Result { try workspace.call("openJournal",["root":root.path,"day":day,"folder":folder]) as? [String:Any] }
            DispatchQueue.main.async { [weak self] in
                guard let self, request == self.openRequest, root == self.root, self.journalFolder == folder else { return }
                do {
                    guard let entry = try result.get(), let path = entry["path"] as? String else { return }
                    self.onOpen?(path,newTab,entry["pending"] as? Bool == true ? ["pendingJournal":entry] : [:])
                    self.refreshJournals()
                } catch { self.onError?(error.localizedDescription) }
            }
        }
    }
    private func journalMenu(day: String) -> NSMenu {
        let menu = NSMenu()
        let matches = journals.filter { $0["date"] as? String == day }
        for row in matches {
            guard let path = row["path"] as? String else { continue }
            let suffix = matches.count > 1 ? " · " + path : ""
            menu.addItem(NavigationMenuItem(translate("在新标签页中打开")+suffix) { [weak self] in self?.onOpen?(path,true,[:]) })
            menu.addItem(NavigationMenuItem(translate("移入废纸篓…")+suffix) { [weak self] in self?.trash(path) })
        }
        return menu
    }
}

// MARK: Workspace graph
extension NativeNavigation {
    var graphState: [String:Any] {
        get { pendingCamera ?? canvas.state }
        set {
            if graphNodes.isEmpty { pendingCamera = newValue }
            else { canvas.state = newValue }
        }
    }
    func showGraph() {
        guard root != nil else { onChooseRoot?(); return }
        onGraph?()
        markPanel()
        canvas.resume()
        refreshGraph(force:true)
    }
    func hideGraph() { canvas.pause() }
    private func refreshGraph(force:Bool = false) {
        guard let root, force || (graphView.window != nil && !graphView.isHiddenOrHasHiddenAncestor) else { return }
        graphRequest += 1
        let request = graphRequest
        var args: [String:Any] = ["root":root.path,"includeJournals":includeJournals,"buffers":buffers?() ?? [:]]
        args["journalFolder"] = journalFolder
        if graphNodes.isEmpty { graphTitle.stringValue = translate("正在读取链接…") }
        search.whenReady { [weak self] in
            guard let self, request == self.graphRequest, root == self.root else { return }
            self.search.graphLinks(root:root.path) { [weak self,workspace = self.workspace] outcome in
                let result = Result { () -> [String:Any] in
                    var request = args
                    request["links"] = try outcome.get()
                    return try workspace.call("workspaceGraph",request) as? [String:Any] ?? [:]
                }
                DispatchQueue.main.async { [weak self] in
                    guard let self, request == self.graphRequest, root == self.root else { return }
                    do {
                        let data = try result.get()
                        let nodes = (data["nodes"] as? [[String:Any]] ?? []).compactMap { item -> NavigationGraphNode? in
                            guard let path = item["path"] as? String else { return nil }
                            return NavigationGraphNode(path:path,title:item["title"] as? String ?? path,color:self.colors.color(path))
                        }
                        let edges = data["edges"] as? [[Int]] ?? []
                        self.graphTitle.stringValue = self.translate("知识库关系图") + "    \(nodes.count) " + self.translate("节点")
                            + " · \(edges.count) " + self.translate("关系")
                        if nodes != self.graphNodes || edges != self.graphEdges {
                            self.graphNodes = nodes
                            self.graphEdges = edges
                            self.canvas.update(nodes:nodes,edges:edges)
                        }
                        if let state = self.pendingCamera {
                            self.canvas.state = state
                            self.pendingCamera = nil
                        }
                    } catch { self.graphTitle.stringValue = error.localizedDescription }
                }
            }
        }
    }
}

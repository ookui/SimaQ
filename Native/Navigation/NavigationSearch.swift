import AppKit

/// The SQLite service owns matching and UTF-16 offsets. The sidebar only adds
/// grouping, filters, pagination and keyboard navigation.
@MainActor final class NavigationSearch: NSObject, NSSearchFieldDelegate {
    let view = NSView()
    let table = NavigationTable(name:"搜索结果",kind:.search)
    private let field = NSSearchField()
    private let status = NavigationUI.caption("")
    private let modes = NavigationSegments(labels:["Aa","ab",".*","“ ”"])
    private let keys = ["caseSensitive","wholeWord","regex","exact"]
    private let service: SearchService
    private var options = [String:Any]()
    private var groups = [[String:Any]]()
    private var collapsed = Set<String>()
    private var hitLimits = [String:Int]()
    private var limit = 60
    private var pending: DispatchWorkItem?
    private var ticket = 0
    private var selected: (String,Int)?
    private var restoreScroll: CGFloat?
    private lazy var filters = NavigationButton("搜索范围",symbol:"line.3.horizontal.decrease.circle") { [weak self] sender in
        self?.showFilters(sender)
    }
    var path: String?
    var folders = [String]()
    var buffers: (() -> [String:String])?
    var onSelect: ((String,Bool,[String:Any]) -> Void)?
    var onChanged: (() -> Void)?
    var tr: (String) -> String = { $0 } { didSet { localize() } }

    init(service:SearchService) {
        self.service = service
        super.init()
        field.delegate = self
        field.sendsSearchStringImmediately = true
        modes.onChoose = { [weak self] in self?.toggleOptions() }
        modes.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        modes.setContentHuggingPriority(.defaultLow,for:.horizontal)
        NavigationUI.place(in:view,above:[field,NavigationUI.row([modes,filters]),status],body:table.makeScroll())
        table.activate = { [weak self] item, new in self?.select(item,newTab:new) }
        table.expand = { [weak self] item,expand in
            if item.branch, item.expanded != expand { self?.toggleGroup(item.path) }
        }
        localize()
        redraw()
    }

    private func localize() {
        for (index,title) in ["区分大小写","整词","正则表达式","精确短语"].enumerated() {
            modes.setToolTip(tr(title),forSegment:index)
        }
        let theme = NativeTheme.current
        filters.applyTheme()
        modes.applyTheme()
        field.font = theme.sidebarFont
        field.textColor = theme.text
        field.backgroundColor = theme.surface
        status.textColor = theme.muted
        filters.toolTip = tr("搜索范围")
        field.placeholderString = tr(options["scope"] as? String == "document" ? "查找当前文档" : "搜索资料库")
    }

    var session: [String:Any] {
        get {
            var value = options
            value["q"] = field.stringValue
            value["collapsed"] = Array(collapsed)
            value["hitLimits"] = hitLimits
            value["limit"] = limit
            value["scroll"] = Double(table.visibleRect.minY)
            if let selected { value["selected"] = [selected.0,selected.1] }
            return value
        }
        set {
            ticket += 1
            pending?.cancel()
            options.removeAll()
            for key in keys + ["excludeArchive","extensions","folder","scope","document"] { options[key] = newValue[key] }
            field.stringValue = newValue["q"] as? String ?? ""
            collapsed = Set(newValue["collapsed"] as? [String] ?? [])
            hitLimits = newValue["hitLimits"] as? [String:Int] ?? [:]
            limit = min(1000,max(60,newValue["limit"] as? Int ?? 60))
            selected = nil
            if let value = newValue["selected"] as? [Any], value.count == 2, let path = value[0] as? String, let start = value[1] as? Int {
                selected = (path,start)
            }
            restoreScroll = CGFloat(newValue["scroll"] as? Double ?? 0)
            for i in keys.indices { modes.setSelected(options[keys[i]] as? Bool == true,forSegment:i) }
            localize()
            groups = []
            redraw()
        }
    }

    func focus(document: Bool) {
        let old = options["document"] as? String
        options["document"] = document ? path : nil
        options["scope"] = document && path != nil ? "document" : "all"
        localize()
        refresh(reset:old != options["document"] as? String)
        view.window?.makeFirstResponder(field)
        field.selectText(nil)
    }
    func cancel() {
        ticket += 1
        pending?.cancel()
    }

    @objc private func toggleOptions() {
        for i in keys.indices { options[keys[i]] = modes.isSelected(forSegment:i) }
        refresh(reset:true)
    }

    private func showFilters(_ sender: NSButton) {
        let menu = NSMenu()
        let doc = options["document"] as? String
        menu.addItem(NavigationMenuItem(tr("整个工作区"),checked:doc == nil) { [weak self] in self?.focus(document:false) })
        if path != nil {
            menu.addItem(NavigationMenuItem(tr("当前文档"),checked:doc != nil) { [weak self] in self?.focus(document:true) })
        }
        let folderMenu = NSMenu()
        let current = options["folder"] as? String ?? ""
        for folder in [""] + folders {
            folderMenu.addItem(NavigationMenuItem(folder.isEmpty ? tr("全部目录") : folder,checked:folder == current) { [weak self] in
                self?.options["folder"] = folder
                self?.refresh(reset:true)
            })
        }
        menu.addItem(withTitle:tr("目录"),action:nil,keyEquivalent:"").submenu = folderMenu
        menu.addItem(.separator())
        let selected = Set(options["extensions"] as? [String] ?? [])
        for (name,exts) in [("Markdown",["md","markdown","mkd","mdown"]),("PDF",["pdf"]),("HTML",["html","htm"]),
                            ("SVG",["svg"]),("TXT",["txt"]),("JSON",["json"])] {
            let active = !selected.isDisjoint(with:exts)
            menu.addItem(NavigationMenuItem(name,checked:active) { [weak self] in
                self?.options["extensions"] = Array(active ? selected.subtracting(exts) : selected.union(exts)).sorted()
                self?.refresh(reset:true)
            })
        }
        let exclude = options["excludeArchive"] as? Bool == true
        menu.addItem(.separator())
        menu.addItem(NavigationMenuItem(tr("排除归档目录"),checked:exclude) { [weak self] in
            self?.options["excludeArchive"] = !exclude
            self?.refresh(reset:true)
        })
        menu.popUp(positioning:nil,at:NSPoint(x:0,y:sender.bounds.maxY),in:sender)
    }

    func controlTextDidChange(_ obj: Notification) {
        guard (field.currentEditor() as? NSTextView)?.hasMarkedText() != true else { return }
        refresh(reset:true)
    }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard !textView.hasMarkedText() else { return false }
        let indices = table.rows.indices.filter { table.rows[$0].action == .open }
        guard let first = indices.first, let last = indices.last else { return false }
        let current = table.selectedRow
        switch selector {
        case #selector(NSResponder.moveDown(_:)): table.select(indices.first(where:{$0 > current}) ?? last)
        case #selector(NSResponder.moveUp(_:)): table.select(current < 0 ? last : indices.last(where:{$0 < current}) ?? first)
        case #selector(NSResponder.insertNewline(_:)):
            select(table.rows[indices.contains(current) ? current : first],newTab:NSApp.currentEvent?.modifierFlags.contains(.command) == true)
        default: return false
        }
        return true
    }

    func refresh(reset: Bool = false) {
        cancel()
        if reset {
            collapsed.removeAll()
            hitLimits.removeAll()
            selected = nil
            restoreScroll = 0
            limit = 60
            groups.removeAll()
            onChanged?()
        }
        let filtered = !(options["extensions"] as? [String] ?? []).isEmpty || options["excludeArchive"] as? Bool == true ||
            !(options["folder"] as? String ?? "").isEmpty || options["document"] is String
        filters.selected = filtered
        let q = field.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !q.isEmpty else { groups = []; redraw(); return }
        if options["regex"] as? Bool == true, (try? NSRegularExpression(pattern:q)) == nil {
            groups = []
            table.set([])
            status.stringValue = tr("正则表达式无效")
            return
        }
        if groups.isEmpty { status.stringValue = tr("搜索中…"); table.set([]) }
        let id = ticket
        let job = DispatchWorkItem { [weak self] in
            guard let self, self.ticket == id else { return }
            var request = self.options
            request["q"] = q
            request["limit"] = self.limit
            request["hitLimit"] = 5
            request["hitLimits"] = self.hitLimits
            if let buffers = self.buffers?(), !buffers.isEmpty { request["buffers"] = buffers }
            self.service.query(request) { [weak self] result in
                guard let self, self.ticket == id else { return }
                self.groups = result
                self.redraw()
            }
        }
        pending = job
        DispatchQueue.main.asyncAfter(deadline:.now()+0.025,execute:job)
    }

    private func toggleGroup(_ path:String) {
        if !collapsed.insert(path).inserted { collapsed.remove(path) }
        redraw()
        onChanged?()
    }
    private func select(_ item:NavigationRow, newTab:Bool) {
        switch item.action {
        case .moreHits: hitLimits[item.path] = (hitLimits[item.path] ?? 5) + 25; refresh()
        case .moreFiles: limit = min(1000,limit + 60); refresh()
        case .group:
            if !newTab, NSApp.currentEvent?.type == .leftMouseUp,
               let event = NSApp.currentEvent, table.convert(event.locationInWindow,from:nil).x < 30 {
                toggleGroup(item.path)
            } else { onSelect?(item.path,newTab,item.destination) }
        case .open:
            selected = (item.path,item.destination["start"] as? Int ?? -1)
            onSelect?(item.path,newTab,item.destination)
        default: break
        }
    }

    private func redraw() {
        var rows = [NavigationRow](), selectedRow: Int?
        let scope = options["document"] is String ? tr("当前文档") : tr("工作区搜索")
        status.stringValue = field.stringValue.isEmpty ? scope : scope + "  ·  " + String(groups.count)
        for group in groups {
            guard let path = group["path"] as? String, let hits = group["hits"] as? [[String:Any]] else { continue }
            let name = (path as NSString).lastPathComponent
            let count = group["count"] as? Int ?? 0
            let ranges = hits.filter { !["name","path","filename"].contains($0["kind"] as? String ?? "") }
            let open = !collapsed.contains(path)
            rows.append(NavigationRow(title:name,path:path,subtitle:(path as NSString).deletingLastPathComponent,
                                      icon:NavigationRow.fileIcon(path),resultCount:count > 0 ? count : nil,branch:true,expanded:open,
                                      destination:["beginning":true,"ranges":ranges],action:.group))
            if !open { continue }
            for var hit in hits {
                let before = String((hit["before"] as? String ?? "").suffix(13))
                let match = hit["match"] as? String ?? ""
                let after = hit["after"] as? String ?? ""
                let label = (before + match + after).replacingOccurrences(of:"\n",with:" ")
                let range = NSRange(location:(before as NSString).length,length:(match as NSString).length)
                if let selected, selected.0 == path, selected.1 == hit["start"] as? Int { selectedRow = rows.count }
                if ["name","path","filename"].contains(hit["kind"] as? String ?? "") {
                    hit = ["beginning":true]
                } else { hit["ranges"] = ranges }
                let detail = (hit["page"] as? Int).map { "PDF · \($0)" } ?? ""
                rows.append(NavigationRow(title:label,path:path,subtitle:detail,indent:1,highlight:range,destination:hit))
            }
            if count > hits.count {
                rows.append(NavigationRow(title:tr("显示更多") + " (\(count - hits.count))",path:path,indent:1,action:.moreHits))
            }
        }
        if groups.count == limit, limit < 1000 { rows.append(NavigationRow(title:tr("显示更多"),icon:"plus.circle",action:.moreFiles)) }
        table.set(rows,selected:selectedRow)
        if let offset = restoreScroll, !groups.isEmpty {
            table.scroll(NSPoint(x:0,y:offset))
            restoreScroll = nil
        }
    }
}

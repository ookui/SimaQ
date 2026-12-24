import AppKit

/// A sibling of the native media controls inside the same scrollable text
/// view. Its size never enters the Markdown, caret offsets or undo history.
@MainActor final class PageReferences: NSView, @preconcurrency NSLayoutManagerDelegate {
    weak var reader: NativeReaderView?
    let summary = NSButton()
    private(set) var expanded = true
    private(set) var cards = [ReferenceCard]()
    private var groups = [NSTextField]()
    private var rows = [NavigationRow]()
    private var count:Int?
    private var full = false
    private var dirty = true
    private var scheduled = false
    private var width:CGFloat = -1
    private var height:CGFloat = 0
    private var bottom:CGFloat = 0
    private var title = ""
    private var theme: NativeTheme
    var request: ((Bool)->Void)?
    var jump: ((NavigationRow,Bool)->Void)?
    var follow: ((String,String,Bool,Bool)->Void)?
    override var isFlipped:Bool { true }

    init(reader:NativeReaderView,theme:NativeTheme) {
        self.reader = reader
        self.theme = theme
        super.init(frame:.zero)
        summary.isBordered = false
        summary.alignment = .left
        summary.target = self
        summary.action = #selector(toggle)
        addSubview(summary)
        reader.text.addSubview(self)
        reader.text.layoutManager?.delegate = self
        reader.onPageLayout = { [weak self] in self?.schedule() }
        reader.onResizeOffset = { [weak self] dy in
            guard let self else { return }
            if dy == 0 { self.schedule() }
            self.setFrameOrigin(NSPoint(x:self.frame.minX,y:self.bottom+dy))
        }
        schedule()
    }
    required init?(coder:NSCoder) { fatalError() }

    func apply(_ style:NativeTheme, label:String) {
        guard theme !== style || title != label else { return }
        theme = style
        title = label
        rebuild()
    }
    private func refreshTitle() {
        let label = (expanded ? "▾  " : "▸  ") + title + (count.map { " · " + String($0) } ?? "")
        summary.attributedTitle = NSAttributedString(string:label,attributes:[
            .font:NSFont.systemFont(ofSize:theme.bodyFont.pointSize,weight:.semibold),.foregroundColor:theme.text])
        summary.setAccessibilityLabel(label)
    }
    @objc func toggle() {
        expanded.toggle()
        refreshTitle()
        width = -1
        place()
        if expanded { loadIfVisible() }
    }
    func revealAll() {
        guard let reader, let layout = reader.text.layoutManager, let box = reader.text.textContainer else { return }
        expanded = true
        full = true
        dirty = false
        width = -1
        refreshTitle()
        layout.ensureLayout(for:box)
        place()
        reader.text.scrollToVisible(frame)
        request?(true)
    }
    var nearEnd:Bool {
        guard let reader, !isHidden, reader.superview != nil, height > 0 else { return false }
        return expanded && frame.intersects(reader.documentVisibleRect.insetBy(dx:0,dy:-160))
    }
    func invalidateReferences() -> Bool {
        dirty = !nearEnd
        return !dirty
    }
    func loadIfVisible() {
        guard dirty, nearEnd else { return }
        dirty = false
        request?(full)
    }
    func update(_ newRows:[NavigationRow],count:Int,all:Bool) {
        dirty = false
        full = all
        if self.count == count, rows.count == newRows.count,
           zip(rows,newRows).allSatisfy({ ($0.destination as NSDictionary).isEqual(to:$1.destination) }) { return }
        self.count = count
        rows = newRows
        rebuild()
    }
    private func rebuild() {
        cards.forEach { $0.removeFromSuperview() }
        groups.forEach { $0.removeFromSuperview() }
        cards.removeAll()
        groups.removeAll()
        refreshTitle()
        var seen = Set<String>()
        let order = rows.compactMap { seen.insert($0.path).inserted ? $0.path : nil }
        let byPath = Dictionary(grouping:rows,by:\.path)
        for path in order {
            let label = NSTextField(labelWithString:path)
            label.textColor = theme.muted
            label.font = .systemFont(ofSize:max(11,theme.bodyFont.pointSize*0.9))
            label.lineBreakMode = .byTruncatingMiddle
            label.toolTip = path
            groups.append(label)
            addSubview(label)
            for row in byPath[path] ?? [] {
                let card = ReferenceCard(row:row,theme:theme,jump:{ [weak self] in self?.jump?($0,$1) },
                                         follow:{ [weak self] in self?.follow?($0,$1,$2,$3) })
                cards.append(card)
                addSubview(card)
            }
        }
        width = -1
        schedule()
    }
    func layoutManager(_ layoutManager:NSLayoutManager,didCompleteLayoutFor textContainer:NSTextContainer?,atEnd layoutFinishedFlag:Bool) {
        if layoutFinishedFlag { schedule() }
    }
    func schedule() {
        guard !scheduled else { return }
        scheduled = true
        DispatchQueue.main.async { [weak self] in
            self?.scheduled = false
            self?.place()
        }
    }
    private func measure(_ w:CGFloat) {
        guard width != w else { return }
        width = w
        let em = theme.bodyFont.pointSize
        var y = ceil(em*3.1)
        summary.frame = NSRect(x:0,y:1,width:w,height:y-1)
        var previous = "", index = 0
        for label in groups { label.isHidden = !expanded }
        for card in cards {
            card.isHidden = !expanded
            guard expanded else { continue }
            if previous != card.row.path {
                let label = groups[index]
                previous = card.row.path
                label.frame = NSRect(x:0,y:y+6,width:w,height:ceil(em*1.5))
                y = label.frame.maxY+7
                index += 1
            }
            let h = card.measure(width:w)
            card.frame = NSRect(x:0,y:y,width:w,height:h)
            y += h+ceil(em*0.35)
        }
        height = y
    }
    private func place() {
        guard let reader, let layout = reader.text.layoutManager, let box = reader.text.textContainer,
              reader.resizingImage == nil, reader.text.bounds.width > 30 else { return }
        let text = reader.text
        let inset = text.textContainerOrigin
        // No ensureLayout(for:) on scroll or edit. TextKit notifies us when
        // the end has actually been laid out, including after an image loads.
        guard layout.firstUnlaidCharacterIndex() >= reader.storage.length else { return }
        let end = max(layout.usedRect(for:box).maxY,layout.extraLineFragmentRect.maxY)
        let w = max(90,floor(text.bounds.width-2*inset.x))
        measure(w)
        bottom = ceil(max(end+inset.y,(reader.pageTagRect?.maxY ?? -16)+16)+44)
        let position = NSRect(x:inset.x,y:bottom,width:w,height:height)
        if frame != position { frame = position }
        let required = ceil(max(reader.contentSize.height,bottom+height+32,end+inset.y*2))
        if abs(text.minSize.height-required) > 0.5 { text.minSize = NSSize(width:0,height:required) }
        if abs(text.frame.height-required) > 0.5 { text.setFrameSize(NSSize(width:text.frame.width,height:required)) }
        loadIfVisible()
    }
    override func draw(_ dirtyRect:NSRect) {
        theme.border.setFill()
        NSRect(x:0,y:0,width:bounds.width,height:1).fill()
    }
}

extension Host {
    func setupReferences(_ tab:DocumentTab) {
        guard !tab.pending, let reader = tab.rich, tab.references == nil else { return }
        let footer = PageReferences(reader:reader,theme:settings.theme)
        tab.references = footer
        footer.apply(settings.theme,label:settings.localized("引用此页"))
        footer.request = { [weak self,weak tab] all in
            guard let self, let tab, self.active === tab, !self.graph, !tab.sourceMode else { return }
            self.navigation.showBacklinks(all:all)
        }
        footer.jump = { [weak self] row,newTab in self?.navigation.openBacklink(row,newTab:newTab) }
        footer.follow = { [weak self] from,href,wiki,newTab in self?.follow(href,wiki:wiki,from:from,newTab:newTab) }
    }
    func showReferences(_ tab:DocumentTab) {
        if tab !== active { guard open(tab.path,newTab:true) else { return } }
        if tab.markdown {
            if tab.sourceMode { switchSource() }
            tab.references?.revealAll()
            return
        }
        // PDFs, HTML and other attachments have no Markdown footer.
        navigation.showBacklinks()
    }
    func showReferencePicker(_ rows:[NavigationRow]) {
        guard !rows.isEmpty else { notify("资料库中没有找到引用此页的笔记。"); return }
        let names = rows.map { $0.subtitle + "  ·  " + String($0.title.prefix(80)) }
        if let name = chooseString(settings.localized("引用此页"),names), let index = names.firstIndex(of:name) {
            navigation.openBacklink(rows[index])
        }
    }
}

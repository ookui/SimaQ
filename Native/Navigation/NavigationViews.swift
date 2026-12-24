import AppKit

/// Reusable rows are created only for the visible part of a folder, search or document.
struct NavigationRow {
    var title: String
    var path: String = ""
    var subtitle: String = ""
    var icon: String = ""
    var sectionTint: NSColor?
    var resultCount: Int?
    var indent: Int = 0
    var branch: Bool = false
    var expanded: Bool = false
    var highlight: NSRange?
    var destination: [String:Any] = [:]
    var action: Action = .open

    enum Action { case open, folder, group, moreHits, moreFiles, choose, none }

    static func fileIcon(_ path: String) -> String {
        switch (path as NSString).pathExtension.lowercased() {
        case "md","markdown","mdown","mkd": return "doc.text"
        case "html","htm": return "globe"
        case "pdf": return "doc.richtext"
        case "csv": return "tablecells"
        case "json": return "curlybraces"
        case "png","jpg","jpeg","gif","svg","heic","avif","tif","tiff","webp","bmp","ico": return "photo"
        default: return "doc"
        }
    }
}

struct NavigationFolderStyles {
    static let names = ["sources","mechanisms","theses","lifeos","library","projects","archive","tasks"]
    static let colors = ["#306bd6","#8056cc","#ad48b1","#198468","#297ba9","#c74778","#ac691e","#758624"]
    static let symbols = ["folder","slider.horizontal.3","link","calendar","books.vertical","square.and.pencil","clock","checkmark.square"]
    private var map = [String:Int]()

    mutating func assign(_ names: [String]) {
        var count = [Int](repeating:0,count:Self.colors.count)
        for name in names {
            let key = name.lowercased()
            if let index = Self.names.firstIndex(of:key) ?? map[key] {
                map[key] = index
                count[index] += 1
            }
        }
        for name in names where map[name.lowercased()] == nil {
            if let i = count.indices.min(by: { count[$0] < count[$1] }) {
                count[i] += 1
                map[name.lowercased()] = i
            }
        }
    }

    func index(_ path: String) -> Int? {
        guard let name = path.split(separator:"/",maxSplits:1).first else { return nil }
        return map[name.lowercased()]
    }

    func color(_ path: String) -> String {
        index(path).map { Self.colors[$0] } ?? "#5080a6"
    }

    func tint(_ path: String) -> NSColor {
        NativeTheme.parseColor(color(path)) ?? NativeTheme.current.accent
    }
}

@MainActor final class NavigationCell: NSTableCellView {
    private let indicator = NSImageView()
    private let icon = NSImageView()
    private let iconBackground = NSView()
    private let title = NSTextField(labelWithString:"")
    private let subtitle = NSTextField(labelWithString:"")
    private let count = NSTextField(labelWithString:"")
    private var item: NavigationRow?
    private var kind: NavigationKind = .standard
    private var indent: CGFloat = 0
    private var selected = false
    override var allowsVibrancy: Bool { false }

    override init(frame: NSRect) {
        super.init(frame:frame)
        [indicator,iconBackground,icon,title,subtitle,count].forEach { addSubview($0) }
        textField = title
        imageView = icon
        for label in [title,subtitle] {
            label.lineBreakMode = .byTruncatingTail
            label.usesSingleLineMode = true
        }
        for view in [iconBackground,count] {
            view.wantsLayer = true
            view.layer?.cornerRadius = 4
        }
        count.alignment = .center
        count.font = .monospacedDigitSystemFont(ofSize:11,weight:.regular)
        subtitle.font = .systemFont(ofSize:11)
    }
    required init?(coder: NSCoder) { fatalError() }

    func configure(_ row:NavigationRow,kind:NavigationKind,selected:Bool) {
        self.item = row
        self.kind = kind
        self.selected = selected
        let theme = NativeTheme.current
        indent = CGFloat(row.indent) * (kind == .outline ? 12 : 15)
        title.usesSingleLineMode = kind != .outline
        title.maximumNumberOfLines = kind == .outline ? 0 : 1
        title.cell?.wraps = kind == .outline
        title.lineBreakMode = kind == .outline ? .byWordWrapping : .byTruncatingTail
        indicator.image = row.branch ? NSImage(systemSymbolName:row.expanded ? "chevron.down" : "chevron.right",accessibilityDescription:nil) : nil
        indicator.contentTintColor = theme.muted
        icon.image = row.icon.isEmpty ? nil : NSImage(systemSymbolName:row.icon,accessibilityDescription:nil)
        iconBackground.isHidden = row.action != .folder
        if row.action == .folder {
            let tint = row.sectionTint ?? theme.accent
            icon.contentTintColor = theme.isDark ? tint.blended(withFraction:0.39,of:.white) ?? tint : tint
            iconBackground.layer?.backgroundColor = tint.withAlphaComponent(theme.isDark ? 0.18 : 0.11).cgColor
        } else {
            switch (row.path as NSString).pathExtension.lowercased() {
            case "html","htm": icon.contentTintColor = theme.color("tana-mom",theme.muted)
            case "pdf": icon.contentTintColor = theme.color("tana-project",theme.muted)
            default: icon.contentTintColor = theme.muted
            }
        }
        count.isHidden = row.resultCount == nil
        count.stringValue = row.resultCount.map(String.init) ?? ""
        count.textColor = theme.countColor
        count.layer?.backgroundColor = theme.selected.cgColor
        subtitle.textColor = theme.muted
        subtitle.stringValue = row.subtitle
        subtitle.isHidden = row.subtitle.isEmpty
        toolTip = [row.title,row.subtitle,row.path].filter{ !$0.isEmpty }.joined(separator:"\n")
        applyTitle(row)
        needsLayout = true
    }
    func setSelected(_ next:Bool) {
        guard selected != next, let item else { return }
        selected = next
        applyTitle(item)
    }
    private func applyTitle(_ row:NavigationRow) {
        let theme = NativeTheme.current
        let body = kind == .outline || row.highlight != nil ? theme.font("sidebar-font",12) : theme.sidebarFont
        let bold = row.action == .group || (kind == .outline && selected)
        let font = bold ? NSFontManager.shared.convert(body,toHaveTrait:.boldFontMask) : body
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = title.lineBreakMode
        let foreground: NSColor
        switch row.action {
        case .moreHits,.moreFiles: foreground = theme.link
        case .none: foreground = theme.muted
        default: foreground = kind.text(theme,selected:selected)
        }
        title.textColor = foreground
        let value = NSMutableAttributedString(string:row.title,attributes:[.font:font,.paragraphStyle:paragraph,.foregroundColor:foreground])
        if let hit = row.highlight, hit.location != NSNotFound, NSMaxRange(hit) <= value.length {
            value.addAttributes([.backgroundColor:selected ? theme.searchCurrent : theme.searchHit,
                                 .foregroundColor:selected ? theme.searchCurrentText : theme.searchHitText],range:hit)
        }
        title.attributedStringValue = value
    }

    override func layout() {
        super.layout()
        var x = min(indent,max(0,bounds.width - 80)) + 13
        if indicator.image != nil {
            indicator.frame = NSRect(x:x,y:bounds.midY-5,width:10,height:10)
            x += 16
        }
        if icon.image != nil {
            let folder = !iconBackground.isHidden
            iconBackground.frame = NSRect(x:x,y:bounds.midY-9.5,width:19,height:19)
            icon.frame = NSRect(x:x+(folder ? 2 : 0),y:bounds.midY-7.5,width:15,height:15)
            x += folder ? 26 : 22
        }
        let badgeWidth = count.isHidden ? 0 : max(17,count.intrinsicContentSize.width+7)
        let width = max(0,bounds.width - x - 14 - (count.isHidden ? 0 : badgeWidth+5))
        let h = kind == .outline ? max(17,bounds.height-8) : max(18,ceil(NativeTheme.current.sidebarFont.pointSize*1.4))
        let bottom = bounds.midY-(h+(subtitle.isHidden ? 0 : 15))/2
        title.frame = NSRect(x:x,y:bottom+(subtitle.isHidden ? 0 : 15),width:width,height:h)
        subtitle.frame = NSRect(x:x,y:bottom,width:width,height:15)
        count.frame = NSRect(x:bounds.width-13-badgeWidth,y:floor(title.frame.midY-8),width:badgeWidth,height:16)
    }
}

@MainActor final class NavigationTable: NSTableView, NSTableViewDataSource, NSTableViewDelegate {
    var activate: ((NavigationRow,Bool) -> Void)?
    var context: ((NavigationRow?) -> NSMenu?)?
    var move: ((String,String) -> Void)?
    var expand: ((NavigationRow,Bool) -> Void)?
    var trash: ((String) -> Void)?
    private(set) var rows = [NavigationRow]()
    private static let dragType = NSPasteboard.PasteboardType("app.simaq.internal.path")

    let kind: NavigationKind
    private var hoverArea: NSTrackingArea?
    private var hoveredRow = -1
    private var layoutWidth: CGFloat = 0
    init(name: String,kind:NavigationKind = .standard) {
        self.kind = kind
        super.init(frame:NSRect(x:0,y:0,width:1,height:300))
        let column = NSTableColumn(identifier:NSUserInterfaceItemIdentifier(name))
        column.resizingMask = [.autoresizingMask]
        column.minWidth = 0
        column.width = bounds.width
        addTableColumn(column)
        autoresizingMask = [.width]
        headerView = nil
        style = .plain
        selectionHighlightStyle = .none
        focusRingType = .none
        backgroundColor = .clear
        columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        allowsMultipleSelection = false
        allowsEmptySelection = true
        allowsColumnResizing = false
        rowSizeStyle = .custom
        rowHeight = 26
        intercellSpacing = NSSize(width:0,height:2)
        target = self
        action = #selector(pressed)
        dataSource = self
        delegate = self
        registerForDraggedTypes([Self.dragType])
        setDraggingSourceOperationMask(.move,forLocal:true)
        setAccessibilityLabel(name)
    }
    required init?(coder: NSCoder) { fatalError() }
    func makeScroll() -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.documentView = self
        scroll.contentView.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(self,selector:#selector(fitWidth),name:NSView.frameDidChangeNotification,object:scroll.contentView)
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self,selector:#selector(recheckHover),name:NSView.boundsDidChangeNotification,object:scroll.contentView)
        return scroll
    }
    @objc private func fitWidth() {
        guard let width = enclosingScrollView?.contentSize.width, width > 0,
              let column = tableColumns.first, abs(layoutWidth-width) > 0.5 else { return }
        layoutWidth = width
        if abs(column.width-width) > 0.5 { column.width = width }
        if kind == .outline && !rows.isEmpty {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0
                noteHeightOfRows(withIndexesChanged:IndexSet(integersIn:rows.indices))
            }
        }
    }
    func set(_ rows: [NavigationRow], selected: Int? = nil) {
        self.rows = rows
        reloadData()
        if let selected, rows.indices.contains(selected) { selectRowIndexes([selected],byExtendingSelection:false) }
        else { deselectAll(nil) }
        recheckHover()
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect:.zero,options:[.inVisibleRect,.activeInKeyWindow,.mouseEnteredAndExited,.mouseMoved],owner:self)
        addTrackingArea(area)
        hoverArea = area
        recheckHover()
    }
    @objc private func recheckHover() {
        guard let window, window.isKeyWindow else { setHover(-1); return }
        trackHover(window.mouseLocationOutsideOfEventStream)
    }
    private func trackHover(_ point:NSPoint) {
        let local = convert(point,from:nil)
        let index = visibleRect.contains(local) ? row(at:local) : -1
        setHover(rows.indices.contains(index) && rows[index].action != .none ? index : -1)
    }
    private func setHover(_ index:Int) {
        guard hoveredRow != index else { return }
        if rows.indices.contains(hoveredRow) { (rowView(atRow:hoveredRow,makeIfNecessary:false) as? NavigationRowView)?.hovered = false }
        hoveredRow = index
        if rows.indices.contains(index) { (rowView(atRow:index,makeIfNecessary:false) as? NavigationRowView)?.hovered = true }
    }
    override func mouseEntered(with event:NSEvent) { trackHover(event.locationInWindow) }
    override func mouseMoved(with event:NSEvent) { trackHover(event.locationInWindow) }
    override func mouseExited(with event:NSEvent) { setHover(-1) }
    func select(_ index: Int) {
        guard rows.indices.contains(index) else { return }
        selectRowIndexes([index],byExtendingSelection:false)
        scrollRowToVisible(index)
    }
    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }
    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        if kind == .outline {
            // Measure the active weight as well, so the list stays still as the
            // selected heading changes. Keep its full text visible in narrow panes.
            let width = max(44,layoutWidth - 31 - CGFloat(rows[row].indent)*12)
            let font = NSFontManager.shared.convert(NativeTheme.current.font("sidebar-font",12),toHaveTrait:.boldFontMask)
            let height = (rows[row].title as NSString).boundingRect(with:NSSize(width:width,height:.greatestFiniteMagnitude),
                options:[.usesLineFragmentOrigin,.usesFontLeading],attributes:[.font:font]).height
            return max(26,ceil(height)+10)
        }
        return max(26,ceil(NativeTheme.current.sidebarFont.pointSize*1.4)+6) + (rows[row].subtitle.isEmpty ? 0 : 16)
    }
    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { rows[row].action != .none }
    func tableView(_ tableView:NSTableView,rowViewForRow row:Int) -> NSTableRowView? {
        let id = NSUserInterfaceItemIdentifier("SimaQNavigationRow")
        let view = makeView(withIdentifier:id,owner:self) as? NavigationRowView ?? NavigationRowView(frame:.zero)
        view.identifier = id
        view.kind = kind
        view.sectionTint = rows[row].sectionTint
        view.hovered = hoveredRow == row
        view.needsDisplay = true
        return view
    }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let id = NSUserInterfaceItemIdentifier("SimaQNavigationCell")
        let cell = makeView(withIdentifier:id,owner:self) as? NavigationCell ?? NavigationCell(frame:.zero)
        cell.identifier = id
        cell.configure(rows[row],kind:kind,selected:isRowSelected(row))
        return cell
    }
    @objc private func pressed() {
        guard rows.indices.contains(clickedRow) else { return }
        activate?(rows[clickedRow],NSApp.currentEvent?.modifierFlags.contains(.command) == true)
    }
    override func keyDown(with event: NSEvent) {
        if rows.indices.contains(selectedRow) {
            let item = rows[selectedRow]
            switch event.keyCode {
            case 36,76: activate?(item,event.modifierFlags.contains(.command)); return
            case 123,124:
                if let expand { expand(item,event.keyCode == 124); return }
            case 51 where event.modifierFlags.contains(.command):
                if let trash, !item.path.isEmpty { trash(item.path); return }
            default: break
            }
        }
        super.keyDown(with:event)
    }
    override func menu(for event: NSEvent) -> NSMenu? {
        let index = row(at:convert(event.locationInWindow,from:nil))
        if rows.indices.contains(index) { selectRowIndexes([index],byExtendingSelection:false); return context?(rows[index]) }
        return context?(nil)
    }
    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard move != nil, !rows[row].path.isEmpty else { return nil }
        let item = NSPasteboardItem()
        item.setString(rows[row].path,forType:Self.dragType)
        return item
    }
    private func target(_ info: NSDraggingInfo) -> (String,String)? {
        guard info.draggingSource as? NavigationTable === self, move != nil,
              let path = info.draggingPasteboard.string(forType:Self.dragType) else { return nil }
        let index = row(at:convert(info.draggingLocation,from:nil))
        let folder = rows.indices.contains(index) ? rows[index].path : ""
        guard (folder.isEmpty || rows[index].action == .folder),
              folder != path, !folder.hasPrefix(path + "/"),
              folder != (path as NSString).deletingLastPathComponent else { return nil }
        return (path,folder)
    }
    func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int, proposedDropOperation operation: NSTableView.DropOperation) -> NSDragOperation {
        guard let (_,folder) = target(info) else { return [] }
        if folder.isEmpty { setDropRow(rows.count,dropOperation:.above) }
        else { setDropRow(self.row(at:convert(info.draggingLocation,from:nil)),dropOperation:.on) }
        return .move
    }
    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        guard let (path,folder) = target(info) else { return false }
        DispatchQueue.main.async { [weak self] in self?.move?(path,folder) }
        return true
    }
}

@MainActor final class NavigationButton: NSButton {
    enum Style { case icon, section, option, day }
    private var handler: ((NSButton) -> Void)?
    private var area: NSTrackingArea?
    private let style: Style
    private var hovered = false
    var selected = false {
        didSet {
            guard selected != oldValue else { return }
            setAccessibilitySelected(selected)
            applyTheme()
        }
    }
    var today = false
    var hasJournal = false

    init(_ title:String,symbol:String? = nil,style:Style = .icon,action:@escaping (NSButton)->Void) {
        self.style = style
        super.init(frame:.zero)
        handler = action
        target = self
        self.action = #selector(clicked)
        isBordered = false
        wantsLayer = true
        layer?.cornerRadius = 5
        if let symbol {
            image = NSImage(systemSymbolName:symbol,accessibilityDescription:title)
                ?? NSImage(systemSymbolName:"network",accessibilityDescription:title)
            imagePosition = .imageOnly
            toolTip = title
            setAccessibilityLabel(title)
        } else {
            self.title = title
            controlSize = .small
        }
        if style == .icon {
            widthAnchor.constraint(equalToConstant:24).isActive = true
            heightAnchor.constraint(equalToConstant:24).isActive = true
        }
        if style == .section || style == .option {
            heightAnchor.constraint(equalToConstant:style == .section ? 27 : 23).isActive = true
            setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        }
        applyTheme()
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func clicked() { handler?(self) }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let next = NSTrackingArea(rect:.zero,options:[.activeInKeyWindow,.inVisibleRect,.mouseEnteredAndExited],owner:self)
        addTrackingArea(next)
        area = next
    }
    override func mouseEntered(with event:NSEvent) { hovered = true; applyTheme() }
    override func mouseExited(with event:NSEvent) { hovered = false; applyTheme() }
    func applyTheme() {
        let theme = NativeTheme.current
        let bg:NSColor, fg:NSColor
        if selected {
            switch style {
            case .section:
                bg = theme.isTana && !theme.isDark ? theme.background : theme.surface
                fg = theme.text
            case .day:
                bg = theme.selected
                fg = today ? theme.accent : theme.selectedText
            default:
                bg = theme.selected
                fg = theme.accent
            }
        } else {
            bg = hovered ? (style == .section ? theme.sidebar : theme.hover) : .clear
            fg = today ? theme.accent : (style == .day || hovered ? theme.text : theme.muted)
        }
        layer?.backgroundColor = bg.cgColor
        layer?.borderWidth = selected && style == .option ? 1 : 0
        layer?.borderColor = theme.accent.withAlphaComponent(theme.isTana ? 1 : 0.27).cgColor
        if image != nil { contentTintColor = fg }
        else {
            let font = NSFont.monospacedDigitSystemFont(ofSize:12,weight:today ? .bold : .regular)
            attributedTitle = NSAttributedString(string:title,attributes:[.font:font,.foregroundColor:fg])
        }
        needsDisplay = true
    }
    override func draw(_ dirtyRect:NSRect) {
        super.draw(dirtyRect)
        if hasJournal {
            NativeTheme.current.accent.setFill()
            NSBezierPath(roundedRect:NSRect(x:bounds.midX-2,y:isFlipped ? bounds.maxY-4 : 1,width:4,height:3),
                         xRadius:1.5,yRadius:1.5).fill()
        }
    }
}

/// Native buttons keep target/action and keyboard focus while allowing the
/// four independent search options and sidebar tabs to use the theme palette.
@MainActor final class NavigationSegments: NSStackView {
    private var buttons = [NavigationButton]()
    private let multiple:Bool
    var onChoose:(()->Void)?
    var selectedSegment = -1 {
        didSet { for i in buttons.indices { buttons[i].selected = i == selectedSegment } }
    }

    convenience init(symbols:[String]) { self.init(symbols,multiple:false) }
    convenience init(labels:[String]) { self.init(labels,multiple:true) }
    private init(_ items:[String],multiple:Bool) {
        self.multiple = multiple
        super.init(frame:.zero)
        orientation = .horizontal
        distribution = .fillEqually
        alignment = .centerY
        spacing = 3
        if !multiple { edgeInsets = NSEdgeInsets(top:3,left:3,bottom:3,right:3) }
        wantsLayer = true
        layer?.cornerRadius = 7
        for (index,value) in items.enumerated() {
            let button = NavigationButton(multiple ? value : "",symbol:multiple ? nil : value,
                                          style:multiple ? .option : .section) { [weak self] _ in
                guard let self else { return }
                if multiple { self.buttons[index].selected.toggle() }
                else { self.selectedSegment = index }
                self.onChoose?()
            }
            buttons.append(button)
            addArrangedSubview(button)
        }
        applyTheme()
    }
    required init?(coder: NSCoder) { fatalError() }
    func applyTheme() {
        layer?.backgroundColor = multiple ? nil : NativeTheme.current.hover.cgColor
        buttons.forEach { $0.applyTheme() }
    }
    func setToolTip(_ label:String,forSegment index:Int) {
        buttons[index].toolTip = label
        buttons[index].setAccessibilityLabel(label)
    }
    func setSelected(_ value:Bool,forSegment index:Int) { buttons[index].selected = value }
    func isSelected(forSegment index:Int) -> Bool { buttons[index].selected }
}

@MainActor final class NavigationMenuItem: NSMenuItem {
    private let handler: () -> Void
    init(_ title: String, checked: Bool = false, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title:title,action:#selector(chosen),keyEquivalent:"")
        state = checked ? .on : .off
        target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func chosen() { handler() }
}

/// Native layout for a fixed-height row of controls and a scrolling content area.
@MainActor enum NavigationUI {
    static func row(_ views: [NSView], gap: CGFloat = 6) -> NSStackView {
        let stack = NSStackView(views:views)
        stack.orientation = .horizontal
        stack.distribution = .fill
        stack.alignment = .centerY
        stack.spacing = gap
        stack.setHuggingPriority(.init(10),for:.horizontal)
        return stack
    }
    static func caption(_ label: String) -> NSTextField {
        let field = NSTextField(labelWithString:label)
        field.font = .systemFont(ofSize:12,weight:.medium)
        field.textColor = .secondaryLabelColor
        field.lineBreakMode = .byTruncatingTail
        field.setContentHuggingPriority(.defaultLow,for:.horizontal)
        field.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        return field
    }
    static func place(in host: NSView, above: [NSView], body: NSView, below: [NSView] = []) {
        var top = host.topAnchor
        for view in above + [body] + below {
            view.translatesAutoresizingMaskIntoConstraints = false
            host.addSubview(view)
            let margin: CGFloat = view === body ? 0 : 10
            let height = view.topAnchor.constraint(equalTo:top,constant:8)
            height.priority = .defaultHigh
            NSLayoutConstraint.activate([view.leadingAnchor.constraint(equalTo:host.leadingAnchor,constant:margin),
                                         view.trailingAnchor.constraint(equalTo:host.trailingAnchor,constant:-margin),height])
            if view !== body {
                view.setContentHuggingPriority(.required,for:.vertical)
                view.setContentCompressionResistancePriority(.required,for:.vertical)
            }
            top = view.bottomAnchor
        }
        top.constraint(equalTo:host.bottomAnchor,constant:below.isEmpty ? 0 : -8).isActive = true
    }
    static func fill(_ child: NSView, in host: NSView) {
        child.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(child)
        NSLayoutConstraint.activate([child.topAnchor.constraint(equalTo:host.topAnchor),
                                     child.bottomAnchor.constraint(equalTo:host.bottomAnchor),
                                     child.leadingAnchor.constraint(equalTo:host.leadingAnchor),
                                     child.trailingAnchor.constraint(equalTo:host.trailingAnchor)])
    }
}

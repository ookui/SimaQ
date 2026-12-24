import AppKit

@MainActor final class PaneGrip: NSView {
    var moved: ((CGFloat)->Void)?
    override func resetCursorRects() { addCursorRect(bounds,cursor:.resizeLeftRight) }
    override func mouseDragged(with event:NSEvent) { moved?(event.locationInWindow.x) }
    override func draw(_ dirtyRect:NSRect) {
        NativeTheme.current.border.setFill()
        NSRect(x:floor(bounds.midX),y:0,width:1,height:bounds.height).fill()
    }
}
@MainActor final class ShelfButton: NSButton {
    weak var host: Host?
    weak var tab: DocumentTab?
    weak var closeControl: NSButton?
    var chosen = false
    private var hoverArea: NSTrackingArea?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect:.zero,options:[.activeInKeyWindow,.inVisibleRect,.mouseEnteredAndExited],owner:self)
        addTrackingArea(area)
        hoverArea = area
    }
    override func mouseEntered(with event:NSEvent) { tint(hover:true) }
    override func mouseExited(with event:NSEvent) { tint(hover:false) }
    func tint(hover:Bool) {
        let theme = NativeTheme.current
        layer?.backgroundColor = (chosen ? theme.activeTab : hover ? theme.hover : NSColor.clear).cgColor
        closeControl?.isHidden = !(chosen || hover)
    }
    override func rightMouseDown(with event:NSEvent) {
        guard let tab, let host else { return }
        host.tabMenu(tab).popUp(positioning:nil,at:convert(event.locationInWindow,from:nil),in:self)
    }
    override func otherMouseDown(with event:NSEvent) {
        if event.buttonNumber == 2, let tab { host?.close(tab) }
    }
    override func mouseDown(with event:NSEvent) {
        guard let host, let tab, let window else { return }
        let start = event.locationInWindow.x
        var drag = false
        while let next = window.nextEvent(matching:[.leftMouseDragged,.leftMouseUp]) {
            if next.type == .leftMouseUp {
                if !drag { host.open(tab.path,newTab:true) }
                break
            }
            if abs(next.locationInWindow.x-start) < 5 && !drag { continue }
            drag = true
            let target = host.chrome.tabList.subviews.first { button in
                button is ShelfButton && button.frame.contains(host.chrome.tabList.convert(next.locationInWindow,from:nil))
            }
            if let other = (target as? ShelfButton)?.tab, other !== tab,
               let i = host.tabs.firstIndex(where:{$0 === tab}), let j = host.tabs.firstIndex(where:{$0 === other}) {
                host.tabs.remove(at:i)
                host.tabs.insert(tab,at:j)
                host.updateChrome()
                host.persistSoon()
            }
        }
    }
}

@MainActor final class WorkspaceChrome: NSView, NSSearchFieldDelegate {
    unowned let host:Host
    let tabScroll = NSScrollView()
    let tabList = NSView()
    let leftGrip = PaneGrip(), rightGrip = PaneGrip()
    private let status = NSTextField(labelWithString:"")
    private let stats = NSTextField(labelWithString:"")
    private let crumbs = NSTextField(labelWithString:"")
    private let welcome = NSView()
    private let tabBar = NSView(), upperLine = NSView(), middleLine = NSView(), lowerLine = NSView()
    private var items = [String:NSButton]()
    private var side: NSView { host.navigation.sidebar }
    private var outline: NSView { host.navigation.inspector }
    private var stage:NSView?
    var sideWidth:CGFloat = 276
    var rightWidth:CGFloat = 210
    var sideHidden = false { didSet { needsLayout = true } }
    var outlineHidden = false { didSet { needsLayout = true } }
    var findVisible = false { didSet { needsLayout = true } }
    let find = NSSearchField()
    let matches = NSTextField(labelWithString:"")
    private var statusTimer: DispatchWorkItem?
    private var countID = 0
    private var theme = NativeTheme.current
    override var isFlipped:Bool { true }
    init(host:Host,frame:NSRect) {
        self.host = host
        super.init(frame:frame)
        wantsLayer = true
        addSubview(side)
        addSubview(outline)
        addSubview(leftGrip)
        addSubview(rightGrip)
        leftGrip.moved = { [weak self] x in
            guard let self else { return }
            self.sideWidth = min(520,max(190,x))
            self.needsLayout = true
            self.host.persistSoon()
        }
        rightGrip.moved = { [weak self] x in
            guard let self else { return }
            self.rightWidth = min(460,max(158,self.bounds.width-x))
            self.needsLayout = true
            self.host.persistSoon()
        }
        tabScroll.drawsBackground = false
        tabScroll.documentView = tabList
        tabScroll.hasHorizontalScroller = false
        tabScroll.horizontalScrollElasticity = .allowed
        for area in [tabBar,upperLine,middleLine,lowerLine] { area.wantsLayer = true; addSubview(area) }
        addSubview(tabScroll)
        for label in [status,stats,crumbs,matches] {
            label.font = .systemFont(ofSize:11)
            label.lineBreakMode = .byTruncatingMiddle
            label.maximumNumberOfLines = 1
            addSubview(label)
        }
        stats.alignment = .right
        find.placeholderString = "在当前文档中查找"
        find.delegate = self
        find.sendsSearchStringImmediately = true
        find.target = self
        find.action = #selector(findReturn)
        addSubview(find)
        for (id,name,title) in [
            ("view.sidebar","sidebar.left","显示侧栏"),("navigate.back","chevron.left","后退"),
            ("navigate.forward","chevron.right","前进"),("newMenu","plus","新建或打开"),
            ("view.outline","sidebar.right","显示大纲"),("viewMenu","slider.horizontal.3","文档视图"),
            ("docMenu","ellipsis.circle","文档操作"),("find.prev","chevron.up","上一个"),
            ("find.next","chevron.down","下一个"),("find.close","xmark","关闭查找"),
            ("file.save","exclamationmark.triangle.fill","比较磁盘版本")
        ] {
            let b = NavigationButton(title,symbol:name) { [weak self] in self?.press($0) }
            b.identifier = NSUserInterfaceItemIdentifier(id)
            b.isBordered = false
            b.toolTip = title
            b.imagePosition = .imageOnly
            items[id] = b
            addSubview(b)
        }
        let heading = NSTextField(labelWithString:"SimaQ")
        heading.font = .systemFont(ofSize:30,weight:.semibold)
        heading.alignment = .center
        heading.frame = NSRect(x:0,y:132,width:320,height:44)
        welcome.frame.size = NSSize(width:320,height:185)
        welcome.addSubview(heading)
        for (idx,entry) in [("file.openFolder","打开资料库…"),("file.sample","打开示例资料库"),("app.palette","命令面板…")].enumerated() {
            let b = NSButton(title:host.settings.localized(entry.1),target:self,action:#selector(press(_:)))
            b.frame = NSRect(x:40,y:91-CGFloat(idx)*37,width:240,height:30)
            b.bezelStyle = .rounded
            b.identifier = .init(entry.0)
            welcome.addSubview(b)
        }
    }
    required init?(coder:NSCoder) { fatalError() }
    func applyTheme(_ value: NativeTheme) {
        theme = value
        layer?.backgroundColor = theme.background.cgColor
        [status,stats,crumbs,matches].forEach { $0.textColor = theme.muted }
        tabBar.layer?.backgroundColor = theme.sidebar.cgColor
        [upperLine,middleLine,lowerLine].forEach { $0.layer?.backgroundColor = theme.border.cgColor }
        [leftGrip,rightGrip].forEach { $0.needsDisplay = true }
        items.values.forEach { ($0 as? NavigationButton)?.applyTheme() }
        items.values.forEach { $0.contentTintColor = theme.muted }
        items["file.save"]?.contentTintColor = .systemOrange
    }
    func show(_ view:NSView?) {
        let next = view ?? welcome
        if stage !== next {
            stage?.removeFromSuperview()
            stage = next
            addSubview(next,positioned:.below,relativeTo:leftGrip)
        }
        needsLayout = true
        layoutSubtreeIfNeeded()
    }
    func refresh() {
        let current = host.active
        let folder = host.workspace.root?.lastPathComponent ?? "SimaQ"
        let parts = host.graph ? ["知识库关系图"] : [folder] + (current?.path.components(separatedBy:"/") ?? [])
        let route = NSMutableAttributedString()
        for (i,name) in parts.enumerated() {
            if i > 0 { route.append(NSAttributedString(string:"  ›  ",attributes:[.foregroundColor:theme.muted])) }
            route.append(NSAttributedString(string:name,attributes:[.font:NSFont.systemFont(ofSize:11),
                .foregroundColor:i == parts.count-1 ? theme.text : theme.muted]))
        }
        crumbs.attributedStringValue = route
        crumbs.toolTip = current?.path
        items["navigate.back"]?.isEnabled = host.graph || !host.history.isEmpty
        items["navigate.forward"]?.isEnabled = !host.forward.isEmpty
        items["file.save"]?.isHidden = current?.conflict == nil
        if statusTimer == nil { status.stringValue = statusText }
        tabList.subviews.forEach { $0.removeFromSuperview() }
        var x:CGFloat = 2
        var selected: ShelfButton?
        for (i,tab) in host.tabs.enumerated() {
            let chosen = tab === current && !host.graph
            let file = (tab.path as NSString).lastPathComponent
            let title = (tab.pinned ? "⚑ " : "") + (tab.conflict != nil ? "⚠︎ " : tab.dirty ? "• " : "") + file
            let button = ShelfButton()
            button.host = host
            button.tab = tab
            button.title = title
            button.toolTip = tab.path
            button.isBordered = false
            button.font = theme.tabFont
            button.alignment = .center
            button.lineBreakMode = .byTruncatingMiddle
            button.wantsLayer = true
            button.layer?.cornerRadius = 6
            button.chosen = chosen
            button.contentTintColor = chosen ? theme.text : theme.muted
            let w = max(110,min(215,floor(tabScroll.bounds.width/CGFloat(max(1,host.tabs.count)))-4))
            button.frame = NSRect(x:x,y:4,width:w,height:26)
            let font = chosen ? NSFontManager.shared.convert(theme.tabFont,toHaveTrait:.boldFontMask) : theme.tabFont
            button.attributedTitle = NSAttributedString(string:title+"    ",attributes:[.foregroundColor:chosen ? theme.text : theme.muted,.font:font])
            tabList.addSubview(button)
            if chosen { selected = button }
            if !tab.pinned {
                let close = NSButton(image:NSImage(systemSymbolName:"xmark",accessibilityDescription:"关闭标签") ?? NSImage(),target:self,action:#selector(closeTab(_:)))
                close.frame = NSRect(x:x+w-22,y:8,width:18,height:18)
                close.isBordered = false
                close.controlSize = .mini
                close.tag = i
                close.contentTintColor = theme.muted
                tabList.addSubview(close)
                button.closeControl = close
            }
            button.tint(hover:false)
            x += w + 4
        }
        tabList.frame.size = NSSize(width:max(x,tabScroll.bounds.width),height:34)
        needsLayout = true
        if let selected { tabList.scrollToVisible(selected.frame) }
    }
    private var statusText: String {
        if host.graph { return "知识库关系图" }
        guard let t = host.active else { return host.workspace.root?.path ?? "" }
        if t.conflict != nil { return "磁盘版本有变化，按 ⌘S 比较并合并" }
        if t.pending { return "填写内容后自动创建日记" }
        if !t.editable { return t.ext.uppercased() }
        return (t.sourceMode ? "源码" : "Markdown") + (t.dirty ? "   ·   正在编辑" : "   ·   已保存")
    }
    func count(_ text: String?) {
        countID += 1
        let token = countID
        guard let text else { stats.stringValue = ""; return }
        DispatchQueue.global(qos:.utility).async { [weak self] in
            let result = TextScan.counts(text)
            DispatchQueue.main.async { [weak self] in
                guard self?.countID == token else { return }
                self?.stats.stringValue = "\(result.lines) 行    \(result.words) 字词    \(result.characters) 字符"
            }
        }
    }
    func notify(_ text:String) {
        statusTimer?.cancel()
        status.stringValue = text
        status.toolTip = text
        let job = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.statusTimer = nil
            self.status.stringValue = self.statusText
            self.status.toolTip = nil
        }
        statusTimer = job
        DispatchQueue.main.asyncAfter(deadline:.now()+5,execute:job)
    }
    @objc private func closeTab(_ sender:NSButton) {
        if host.tabs.indices.contains(sender.tag) { host.close(host.tabs[sender.tag]) }
    }
    @objc private func press(_ sender:NSButton) {
        guard let id = sender.identifier?.rawValue else { return }
        if id.hasSuffix("Menu") { host.popup(id,at:sender) }
        else { host.command(id) }
    }
    func controlTextDidChange(_ obj:Notification) { host.findChanged(move:true) }
    @objc private func findReturn() {
        if NSApp.currentEvent?.type == .keyDown { host.command("find.next") }
    }
    override func layout() {
        super.layout()
        let w = bounds.width, h = bounds.height
        let left = sideHidden ? 0 : min(max(sideWidth,190),w-430)
        let right = outlineHidden || host.active == nil || host.active?.markdown != true || host.graph || w-left < 540 ? 0 : min(max(rightWidth,158),w-left-360)
        let outer = max(0,w-left)
        side.isHidden = left == 0
        leftGrip.isHidden = left == 0
        outline.isHidden = right == 0
        rightGrip.isHidden = right == 0
        if left > 0 {
            side.frame = NSRect(x:0,y:0,width:left,height:h)
            leftGrip.frame = NSRect(x:left-3,y:0,width:7,height:h)
        }
        func place(_ name:String,_ x:CGFloat,_ y:CGFloat) { items[name]?.frame = NSRect(x:x,y:y,width:24,height:24) }
        place("view.sidebar",left+7,5)
        place("navigate.back",left+39,5)
        place("navigate.forward",left+65,5)
        tabBar.frame = NSRect(x:left,y:0,width:outer,height:34)
        tabScroll.frame = NSRect(x:left+97,y:0,width:max(40,outer-170),height:34)
        place("newMenu",w-65,5)
        place("view.outline",w-35,5)
        upperLine.frame = NSRect(x:left,y:33,width:outer,height:1)
        middleLine.frame = NSRect(x:left,y:63,width:outer,height:1)
        crumbs.frame = NSRect(x:left+18,y:40,width:max(20,outer-123),height:17)
        place("file.save",w-94,37)
        place("viewMenu",w-65,37)
        place("docMenu",w-35,37)
        let top:CGFloat = findVisible ? 99 : 64
        find.isHidden = !findVisible
        matches.isHidden = !findVisible
        for id in ["find.prev","find.next","find.close"] { items[id]?.isHidden = !findVisible }
        if findVisible {
            find.frame = NSRect(x:left+14,y:69,width:max(64,outer-193),height:25)
            matches.frame = NSRect(x:w-170,y:73,width:69,height:20)
            place("find.prev",w-95,69)
            place("find.next",w-65,53)
            place("find.close",w-35,53)
        }
        let area = NSRect(x:left+1,y:top,width:max(1,w-left-right-1),height:max(1,h-top-27))
        if stage === welcome { welcome.setFrameOrigin(NSPoint(x:area.midX-160,y:area.midY-92)) }
        else { stage?.frame = area }
        if right > 0 {
            outline.frame = NSRect(x:w-right+1,y:top,width:right-1,height:area.height)
            rightGrip.frame = NSRect(x:w-right-3,y:top,width:7,height:area.height)
        }
        lowerLine.frame = NSRect(x:left,y:h-26,width:outer,height:1)
        status.frame = NSRect(x:left+14,y:h-20,width:max(0,outer-234),height:17)
        stats.frame = NSRect(x:w-221,y:h-20,width:207,height:17)
    }
}

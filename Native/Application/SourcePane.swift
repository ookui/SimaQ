import AppKit
import NoteCore

@MainActor private final class PreviewDivider: NSView {
    var onMove: ((CGFloat) -> Void)?
    override func resetCursorRects() { addCursorRect(bounds,cursor:.resizeUpDown) }
    override func mouseDragged(with event:NSEvent) {
        guard let parent = superview else { return }
        onMove?(parent.convert(event.locationInWindow, from:nil).y)
    }
    override func draw(_ dirtyRect:NSRect) {
        NSColor.separatorColor.setFill()
        NSRect(x:0,y:bounds.midY,width:bounds.width,height:1).fill()
        NSColor.tertiaryLabelColor.setFill()
        NSBezierPath(roundedRect:NSRect(x:bounds.midX-14,y:bounds.midY-1,width:28,height:3),
                     xRadius:1.5,yRadius:1.5).fill()
    }
}

/// Structured previews retain offsets in the original text, including quotes,
/// duplicate keys and integer literals that cannot round-trip through Double.
@MainActor final class SourcePane: NSView, NSTextViewDelegate, NSTableViewDataSource, NSTableViewDelegate {
    let text = NSTextView()
    private let edits = UndoManager()
    private let divider = PreviewDivider()
    private var fraction: CGFloat = 0.45
    private var playback: Task<Void,Never>?
    private let scroller = NSScrollView()
    private let preview = NSScrollView()
    private let grid = NSTableView()
    private let tools = NSStackView()
    private let status = NSTextField(labelWithString:"")
    private var picture: ImageReaderView?
    private var panel: ReaderImagePanel?
    private let ext: String
    private var visible: Bool
    private var revision = 0
    private var pending: DispatchWorkItem?
    private var snapshot: NSString = ""
    private var spans = [SQSpan]()
    private var rows = [[Int]]()
    private var collapsed = Set<Int>()
    var onChange:(()->Void)?
    init(ext:String) {
        self.ext = ext
        visible = ["svg","csv","json"].contains(ext)
        super.init(frame:NSRect(x:0,y:0,width:850,height:600))
        text.isRichText = false
        text.allowsUndo = true
        text.usesFindBar = true
        text.isAutomaticQuoteSubstitutionEnabled = false
        text.isAutomaticDashSubstitutionEnabled = false
        text.isAutomaticTextReplacementEnabled = false
        text.isAutomaticSpellingCorrectionEnabled = false
        text.autoresizingMask = .width
        text.isVerticallyResizable = true
        text.isHorizontallyResizable = false
        text.maxSize = .init(width:CGFloat.greatestFiniteMagnitude,height:CGFloat.greatestFiniteMagnitude)
        text.textContainer?.widthTracksTextView = true
        text.textContainerInset = NSSize(width:15,height:17)
        text.delegate = self
        scroller.documentView = text
        scroller.hasVerticalScroller = true
        addSubview(scroller)
        guard visible else { return }
        divider.onMove = { [weak self] y in
            guard let self, bounds.height > 0 else { return }
            fraction = min(0.90,max(0.10,y / bounds.height))
            needsLayout = true
        }
        addSubview(divider)
        preview.hasVerticalScroller = true
        preview.hasHorizontalScroller = true
        grid.delegate = self
        grid.dataSource = self
        grid.usesAlternatingRowBackgroundColors = true
        grid.target = self
        grid.action = #selector(selectCell)
        grid.rowHeight = 24
        preview.documentView = grid
        addSubview(preview)
        tools.orientation = .horizontal
        tools.spacing = 6
        for (i,title) in (ext == "json" ? ["格式化 JSON","全部展开","全部折叠"] : ext == "svg" ? ["−","＋","适应窗口","100%","放大预览"] : []).enumerated() {
            let button = NSButton(title:title,target:self,action:#selector(action(_:)))
            button.tag = i
            button.bezelStyle = .rounded
            button.controlSize = .small
            tools.addArrangedSubview(button)
        }
        status.font = .systemFont(ofSize:11)
        status.lineBreakMode = .byTruncatingTail
        tools.addArrangedSubview(status)
        addSubview(tools)
    }
    required init?(coder:NSCoder) { fatalError() }
    func undoManager(for view:NSTextView) -> UndoManager? { edits }
    override func viewWillMove(toWindow newWindow:NSWindow?) {
        super.viewWillMove(toWindow:newWindow)
        if newWindow == nil { playback?.cancel(); panel?.close(); panel = nil }
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil && ext == "svg" && visible { schedule() }
    }
    func applyTheme(_ t:NativeTheme) {
        text.font = .monospacedSystemFont(ofSize:max(12,t.bodyFont.pointSize-1),weight:.regular)
        text.backgroundColor = t.background
        text.textColor = t.bodyColor
        text.insertionPointColor = t.bodyColor
        status.textColor = t.muted
    }
    func load(_ s:String) {
        text.string = s
        edits.removeAllActions()
        text.setSelectedRange(.init(location:0,length:0))
        schedule()
    }
    func textDidChange(_ notification:Notification) {
        guard !text.hasMarkedText() else { return }
        onChange?()
        schedule()
    }
    func togglePreview() {
        guard ["csv","json","svg"].contains(ext) else { return }
        visible.toggle()
        schedule()
        needsLayout = true
    }
    override func layout() {
        super.layout()
        let height = visible ? max(0,min(bounds.height-80,max(100,bounds.height*fraction))) : 0
        let w = bounds.width
        divider.isHidden = !visible
        divider.frame = NSRect(x:0,y:height,width:w,height:8)
        tools.isHidden = !visible
        preview.isHidden = !visible || ext == "svg"
        picture?.isHidden = !visible
        tools.frame = NSRect(x:14,y:max(0,height-32),width:max(10,w-28),height:30)
        let rect = NSRect(x:0,y:0,width:w,height:max(0,height-34))
        preview.frame = rect
        picture?.frame = rect
        let origin = visible ? height+8 : 0
        scroller.frame = NSRect(x:0,y:origin,width:w,height:max(1,bounds.height-origin))
        if ext == "json" { grid.tableColumns.first?.width = max(180,w-22) }
    }
    private func schedule() {
        revision += 1
        pending?.cancel()
        playback?.cancel()
        guard visible else { return }
        let token = revision
        let job = DispatchWorkItem { [weak self] in
            guard let self, !self.text.hasMarkedText() else { return }
            let source = self.text.string
            if self.ext == "svg" { self.drawSVG(source); return }
            let json = self.ext == "json"
            DispatchQueue.global(qos:.userInitiated).async { [weak self] in
                let ranges = TextScan.tokens(source,json:json)
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.revision == token, !self.text.hasMarkedText() else { return }
                    self.snapshot = source as NSString
                    self.spans = ranges ?? []
                    self.collapsed.removeAll()
                    self.rebuild()
                    if ranges == nil { self.status.stringValue = "格式无效或数据量过大，可继续编辑源码。" }
                }
            }
        }
        pending = job
        DispatchQueue.main.asyncAfter(deadline:.now()+0.14,execute:job)
    }
    private func drawSVG(_ source:String) {
        let state = picture?.snapshot() ?? [:]
        picture?.removeFromSuperview()
        picture = nil
        guard let safe = try? NativeMediaSVG.presentationData(Data(source.utf8)),
              let image = NSImage(data:safe), let view = ImageReaderView(image:image,state:state) else {
            status.stringValue = "SVG 暂时无法预览"
            return
        }
        picture = view
        view.fitLarger = true
        view.onExpand = { [weak self] in
            guard let self, let window = self.window else { return }
            self.panel?.close()
            self.panel = ReaderImagePanel(image:image,title:"SVG",scale:nil,owner:window)
        }
        if panel?.isVisible == true { view.onExpand?() }
        addSubview(view)
        status.stringValue = "\(Int(image.size.width)) × \(Int(image.size.height))"
        needsLayout = true
        guard window != nil, safe.range(of:Data("<animate".utf8)) != nil,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let original = image.size
        playback = Task(priority:.utility) { [weak view] in
            guard let animation = await Task.detached(priority:.utility, operation:{
                try? NativeMediaSVG(data:safe)
            }).value else { return }
            var elapsed = 0.0
            while !Task.isCancelled, let view, let window = view.window {
                if !window.occlusionState.contains(.visible) || view.isHiddenOrHasHiddenAncestor || view.inLiveResize {
                    try? await Task.sleep(for:.milliseconds(250))
                    continue
                }
                guard let size = SVGFrameRenderer.Size(points:original,scale:window.backingScaleFactor*view.magnification) else { return }
                let start = ProcessInfo.processInfo.systemUptime
                let frame = await animation.render(at:elapsed,size:size)
                guard !Task.isCancelled else { return }
                if let bitmap = frame.image {
                    (view.documentView as? NSImageView)?.image = NSImage(cgImage:bitmap,size:original)
                }
                if frame.finished { return }
                try? await Task.sleep(for:.seconds(max(0.016,1.0/15 - (ProcessInfo.processInfo.systemUptime-start))))
                elapsed += ProcessInfo.processInfo.systemUptime-start
            }
        }
    }
    @objc private func action(_ sender:NSButton) {
        if ext == "svg" {
            switch sender.tag {
            case 0: picture?.zoom(0.8)
            case 1: picture?.zoom(1.25)
            case 2: picture?.fit()
            case 3: picture?.actualSize()
            default: picture?.onExpand?()
            }
            return
        }
        guard !spans.isEmpty, snapshot.isEqual(to:text.string) else { return }
        if sender.tag == 0 {
            let result = TextScan.prettyJSON(text.string,tokens:spans)
            text.insertText(result,replacementRange:NSRange(location:0,length:snapshot.length))
        } else {
            collapsed = sender.tag == 1 ? [] : Set(spans.indices.filter { spans[$0].row == 3 && spans[$0].column > 0 })
            rebuild()
        }
    }
    private func rebuild() {
        rows.removeAll()
        var columns = 1
        if ext == "json" {
            var hidden: Int?
            let manager = text.layoutManager
            manager?.removeTemporaryAttribute(.foregroundColor,forCharacterRange:NSRange(location:0,length:snapshot.length))
            for (i,span) in spans.enumerated() {
                if span.row == 1 { manager?.addTemporaryAttribute(.foregroundColor,value:NSColor.systemBlue,forCharacterRange:span.range) }
                if let depth = hidden {
                    if span.row == 4 && span.column == depth { hidden = nil }
                    continue
                }
                if span.row == 2 || span.row == 3 {
                    rows.append([i])
                    if collapsed.contains(i) { hidden = span.column }
                }
            }
        } else {
            for (i,span) in spans.enumerated() {
                if span.row == rows.count { rows.append([]) }
                rows[span.row].append(i)
                columns = max(columns,span.column+1)
            }
        }
        for c in grid.tableColumns { grid.removeTableColumn(c) }
        for i in 0..<min(512,columns) {
            let c = NSTableColumn(identifier:.init(String(i)))
            c.title = ext == "json" ? "JSON" : String(i+1)
            c.width = ext == "json" ? max(180,bounds.width-22) : 145
            grid.addTableColumn(c)
        }
        grid.reloadData()
        status.stringValue = "\(rows.count) 行" + (ext == "csv" ? " × \(columns) 列" + (columns > 512 ? "，预览前 512 列" : "") : "")
    }
    func numberOfRows(in tableView:NSTableView) -> Int { rows.count }
    func tableView(_ tableView:NSTableView, viewFor tableColumn:NSTableColumn?, row:Int) -> NSView? {
        let column = Int(tableColumn?.identifier.rawValue ?? "") ?? 0
        guard rows.indices.contains(row), rows[row].indices.contains(column) else { return nil }
        let index = rows[row][column], span = spans[index]
        var value = snapshot.substring(with:span.range)
        if ext == "json" {
            let prefix = String(repeating:"    ",count:span.column)
            let key = index >= 2 && spans[index-2].row == 1 ? snapshot.substring(with:spans[index-2].range) + "   " : ""
            if span.row == 3 { value = (collapsed.contains(index) ? "▸  " : "▾  ") + key + (value == "[" ? "[…]" : "{…}") }
            else { value = key + value }
            value = prefix + value
        } else if value.hasPrefix("\"") {
            value = String(value.trimmingCharacters(in:.whitespaces).dropFirst().dropLast()).replacingOccurrences(of:"\"\"",with:"\"")
        }
        let id = NSUserInterfaceItemIdentifier("preview")
        let label = tableView.makeView(withIdentifier:id,owner:nil) as? NSTextField ?? NSTextField(labelWithString:"")
        label.identifier = id
        label.font = .monospacedSystemFont(ofSize:12,weight:.regular)
        label.lineBreakMode = .byTruncatingTail
        label.stringValue = value.replacingOccurrences(of:"\n",with:" ↵ ")
        label.toolTip = value
        return label
    }
    @objc private func selectCell() {
        let row = grid.clickedRow, col = grid.clickedColumn
        guard rows.indices.contains(row), rows[row].indices.contains(col), snapshot.isEqual(to:text.string) else { return }
        let idx = rows[row][col], span = spans[idx]
        if ext == "json" && span.row == 3 {
            if !collapsed.insert(idx).inserted { collapsed.remove(idx) }
            rebuild()
        }
        window?.makeFirstResponder(text)
        text.setSelectedRange(span.range)
        text.scrollRangeToVisible(span.range)
    }
}

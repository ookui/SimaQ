import AppKit

/// Draw excerpts from the source note, never by inserting display text into
/// the open note. Keep URL attributes separate from the visible labels.
enum ReferenceExcerpt {
    private static let wikiPrefix = "simaq-wiki:"
    static func destination(_ value:String) -> (String,Bool) {
        value.hasPrefix(wikiPrefix) ? (String(value.dropFirst(wikiPrefix.count)),true) : (value,false)
    }
    static func make(_ row:NavigationRow, theme:NativeTheme) -> NSAttributedString {
        let source = row.destination["text"] as? String ?? row.title
        let targets = (row.destination["targets"] as? [JSONObject]) ?? [row.destination]
        let raw = NSTextStorage(string:source)
        let all = NSRange(location:0,length:raw.length)
        NativeMarkdown.style(raw,range:all,active:nil,path:row.path)
        let visible = NSMutableAttributedString()
        let size = max(10,theme.bodyFont.pointSize-1)
        let font = theme.font("body-font",size)
        let base: [NSAttributedString.Key:Any] = [.font:font,.foregroundColor:theme.text]
        raw.enumerateAttributes(in:all) { attrs,range,_ in
            guard attrs[NativeMarkdown.hiddenKey] == nil, attrs[NativeMarkdown.syntaxKey] == nil else { return }
            var style = base
            if let original = attrs[.font] as? NSFont {
                let traits = NSFontManager.shared.traits(of:original).intersection([.boldFontMask,.italicFontMask])
                if !traits.isEmpty { style[.font] = NSFontManager.shared.convert(font,toHaveTrait:traits) }
            }
            if attrs[NativeMarkdown.codeKey] != nil { style[.font] = NSFont.monospacedSystemFont(ofSize:size-1,weight:.regular) }
            for key in [NSAttributedString.Key.backgroundColor,.strikethroughStyle,.underlineStyle] { style[key] = attrs[key] }
            if let value = attrs[.link] as? String {
                style[.link] = value
                style[.foregroundColor] = theme.link
            }
            visible.append(NSAttributedString(string:(source as NSString).substring(with:range),attributes:style))
        }
        var ranges = [NSRange]()
        visible.enumerateAttribute(.link,in:NSRange(location:0,length:visible.length)) { value,range,_ in
            guard let value = value as? String else { return }
            let (href,wiki) = destination(value)
            if targets.contains(where:{ target in
                guard let raw = target["raw"] as? String, (target["wiki"] as? Bool ?? false) == wiki else { return false }
                return raw == href || raw.replacingOccurrences(of:"\\(",with:"(").replacingOccurrences(of:"\\)",with:")") == href
            }) { ranges.append(range) }
        }
        // A reference definition has no rendered inline text of its own.
        if ranges.isEmpty, let target = targets.first, let link = target["raw"] as? String {
            var fallback = row.title
            var focus = row.highlight
            if let match = source.range(of:#"^\s*\[[^\]]+\]:"#,options:.regularExpression) {
                fallback = String(source[match]).trimmingCharacters(in:.whitespaces).dropFirst().dropLast(2).description
                focus = NSRange(location:0,length:fallback.utf16.count)
            }
            visible.setAttributedString(NSAttributedString(string:fallback,attributes:base))
            if let focus, NSMaxRange(focus) <= visible.length {
                visible.addAttribute(.link,value:(target["wiki"] as? Bool == true ? wikiPrefix : "")+link,range:focus)
                ranges.append(focus)
            }
        }
        let mutedFill = NSColor(srgbRed:0.882,green:0.933,blue:0.918,alpha:1)
        let fill = theme.color("tana-investlog-bg",theme.isDark ? NativeTheme.parseColor("#293d38")! : mutedFill)
        let ink = theme.isTana && !theme.isDark ? theme.text : NativeTheme.parseColor(theme.isDark ? "#b2d9cb" : "#28584d")!
        for range in ranges {
            visible.addAttributes([.font:NSFont.systemFont(ofSize:size,weight:.semibold),.foregroundColor:ink,
                                   .backgroundColor:fill,.underlineColor:theme.color("tana-investlog",ink),
                                   .underlineStyle:NSUnderlineStyle.single.rawValue],range:range)
        }
        let string = visible.string
        guard let first = ranges.first, let focus = Range(first,in:string) else { return visible }
        let labelLength = string[focus].count
        let budget = 96 - min(60,labelLength)
        let trailing = string[focus.upperBound...].prefix(budget).count
        let head = string[..<focus.lowerBound].suffix(max(budget/2,budget-trailing))
        let tail = string[focus.upperBound...].prefix(budget-head.count)
        let excerpt = NSMutableAttributedString()
        func append(_ part:Substring) { excerpt.append(visible.attributedSubstring(from:NSRange(part.startIndex..<part.endIndex,in:string))) }
        func dots() { excerpt.append(NSAttributedString(string:"…",attributes:base)) }
        if head.startIndex > string.startIndex { dots() }
        append(head)
        if labelLength <= 60 { append(string[focus]) }
        else { append(string[focus].prefix(30)); dots(); append(string[focus].suffix(30)) }
        append(tail)
        if tail.endIndex < string.endIndex { dots() }
        return excerpt
    }
}

@MainActor private final class ReferenceArrow: NSButton {
    private let theme: NativeTheme

    init(theme:NativeTheme) {
        self.theme = theme
        super.init(frame:.zero)
        isBordered = false
        wantsLayer = true
        layer?.cornerRadius = 4
        addTrackingArea(NSTrackingArea(rect:.zero,options:[.activeInKeyWindow,.inVisibleRect,.mouseEnteredAndExited],owner:self))
        setHovered(false)
    }
    required init?(coder:NSCoder) { fatalError() }
    override func mouseEntered(with event:NSEvent) { setHovered(true) }
    override func mouseExited(with event:NSEvent) { setHovered(false) }
    private func setHovered(_ hovered:Bool) {
        layer?.backgroundColor = (hovered ? theme.hover : NSColor.clear).cgColor
        attributedTitle = NSAttributedString(string:"↗",attributes:[
            .font:NSFont.systemFont(ofSize:16,weight:.medium),
            .foregroundColor:hovered ? theme.text : theme.muted])
    }
}

@MainActor final class ReferenceCard: NSView, NSTextViewDelegate {
    let row: NavigationRow
    let excerpt = NSTextView()
    let arrow: NSButton
    private let theme: NativeTheme
    private let jump: (NavigationRow,Bool)->Void
    private let follow: (String,String,Bool,Bool)->Void
    override var isFlipped: Bool { true }

    init(row:NavigationRow,theme:NativeTheme,jump:@escaping(NavigationRow,Bool)->Void,follow:@escaping(String,String,Bool,Bool)->Void) {
        self.row = row
        self.theme = theme
        self.arrow = ReferenceArrow(theme:theme)
        self.jump = jump
        self.follow = follow
        super.init(frame:.zero)
        excerpt.isEditable = false
        excerpt.isSelectable = true
        excerpt.isVerticallyResizable = false
        excerpt.isHorizontallyResizable = false
        excerpt.drawsBackground = false
        excerpt.textContainerInset = .zero
        excerpt.textContainer?.lineFragmentPadding = 0
        excerpt.textContainer?.widthTracksTextView = true
        excerpt.linkTextAttributes = [:]
        excerpt.textStorage?.setAttributedString(ReferenceExcerpt.make(row,theme:theme))
        excerpt.delegate = self
        addSubview(excerpt)
        arrow.toolTip = row.subtitle
        arrow.setAccessibilityLabel(row.subtitle)
        arrow.target = self
        arrow.action = #selector(activate)
        addSubview(arrow)
        let click = NSClickGestureRecognizer(target:self,action:#selector(clicked(_:)))
        click.delaysPrimaryMouseButtonEvents = false
        addGestureRecognizer(click)
    }
    required init?(coder:NSCoder) { fatalError() }
    private var newTab:Bool { !NSEvent.modifierFlags.intersection([.control,.command]).isEmpty }
    @objc func activate() { jump(row,newTab) }
    @objc private func clicked(_ sender:NSClickGestureRecognizer) {
        let point = sender.location(in:self)
        guard !arrow.frame.contains(point), excerpt.selectedRange().length == 0 else { return }
        let local = excerpt.convert(point,from:self)
        if excerpt.bounds.contains(local), let layout = excerpt.layoutManager, let container = excerpt.textContainer {
            let i = layout.characterIndex(for:local,in:container,fractionOfDistanceBetweenInsertionPoints:nil)
            if i < excerpt.string.utf16.count, excerpt.textStorage?.attribute(.link,at:i,effectiveRange:nil) != nil { return }
        }
        activate()
    }
    func textView(_ textView:NSTextView,clickedOnLink link:Any,at charIndex:Int) -> Bool {
        guard let raw = (link as? String) ?? (link as? URL)?.absoluteString else { return false }
        let (href,wiki) = ReferenceExcerpt.destination(raw)
        follow(row.path,href,wiki,newTab)
        return true
    }
    override func resetCursorRects() { addCursorRect(bounds,cursor:.pointingHand) }
    func measure(width:CGFloat) -> CGFloat {
        let pad = ceil(theme.bodyFont.pointSize * 0.55)
        let w = max(30,width-64)
        excerpt.frame = NSRect(x:19,y:pad,width:w,height:24)
        guard let layout = excerpt.layoutManager, let box = excerpt.textContainer else { return 44 }
        layout.ensureLayout(for:box)
        let h = max(21,ceil(layout.usedRect(for:box).height))
        excerpt.frame.size.height = h
        arrow.frame = NSRect(x:width-36,y:pad-2,width:28,height:23)
        return h+2*pad
    }
    override func draw(_ dirtyRect:NSRect) {
        let shape = NSBezierPath(roundedRect:bounds.insetBy(dx:0.5,dy:0.5),xRadius:6,yRadius:6)
        theme.surface.setFill()
        shape.fill()
        theme.border.setStroke()
        shape.stroke()
        shape.addClip()
        theme.border.setFill()
        NSRect(x:0,y:0,width:5,height:bounds.height).fill()
    }
}

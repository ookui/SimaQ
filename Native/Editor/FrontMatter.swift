import AppKit

/// The delimiters and all metadata stay in NSTextStorage. Folding only changes
/// the line fragments; no YAML values pass through a serializer.
extension NativeReaderView {
    private static let frontDelimiter = try! NSRegularExpression(pattern: #"(?m)^(?:---|\.\.\.)[ \t]*(?:\r\n?|\n|\z)"#)
    private static let yamlKey = try! NSRegularExpression(pattern: #"(?m)^[ \t]*[^\s\[\{#:\-][^:\r\n]*?:(?=[ \t\r\n]|$)"#)
    private static let yamlComment = try! NSRegularExpression(pattern: #"(?m)^[ \t]*#.*$"#)

    var hasFrontMatter: Bool { frontLength > 0 }
    var frontMatterCollapsed: Bool { hasFrontMatter && frontFolded && !frontHovered }

    func detectFrontMatter() {
        frontLength = 0
        guard storage.length >= 7, source.character(at:0) == 45 else { return }
        let first = line(at:0)
        guard source.substring(with:first).clean == "---", NSMaxRange(first) < storage.length else { return }
        let remainder = NSRange(location:NSMaxRange(first), length:storage.length-NSMaxRange(first))
        guard let match = Self.frontDelimiter.firstMatch(in:storage.string,range:remainder) else { return }
        frontLength = NSMaxRange(match.range)
    }

    func toggleFrontMatter() {
        guard hasFrontMatter, !composing else { return }
        frontFolded.toggle()
        frontHovered = false
        refreshFrontMatter()
    }

    private func refreshFrontMatter() {
        guard !applying else { return }
        applying = true
        defer { applying = false }
        if frontMatterCollapsed && text.selectedRange().location < frontLength {
            text.setSelectedRange(NSRange(location:frontLength, length:0))
            activeLine = nil
        }
        styleFrontMatter()
        scheduleBlockLayout()
        text.needsDisplay = true
    }

    func hoverFrontMatter(at point: NSPoint?) {
        guard frontFolded, hasFrontMatter, !applying, !composing else { return }
        var show = false
        if let p = point, p.x >= text.textContainerOrigin.x-8, p.y >= text.textContainerOrigin.y-7 {
            if frontHovered, let layout = text.layoutManager {
                let glyph = layout.glyphIndexForCharacter(at:frontLength-1)
                show = p.y < layout.lineFragmentRect(forGlyphAt:glyph, effectiveRange:nil).maxY + text.textContainerOrigin.y + 4
            } else {
                show = p.x < text.textContainerOrigin.x+62 && p.y < text.textContainerOrigin.y+18
            }
        }
        guard show != frontHovered else { return }
        if !show, window?.firstResponder === text, text.selectedRange().location < frontLength { return }
        frontHovered = show
        refreshFrontMatter()
    }

    func styleFrontMatter() {
        guard hasFrontMatter, frontLength <= storage.length else { return }
        let span = NSRange(location:0, length:frontLength)
        let p = NSMutableParagraphStyle()
        storage.beginEditing()
        defer { storage.endEditing() }
        if frontMatterCollapsed {
            p.minimumLineHeight = 0.1 / CGFloat(frontLength)
            p.maximumLineHeight = p.minimumLineHeight
            p.lineBreakMode = .byClipping
            storage.setAttributes([.paragraphStyle:p, .font:NSFont.systemFont(ofSize:0.01),
                .foregroundColor:NSColor.clear, NativeMarkdown.hiddenKey:true], range:span)
            let first = NSMutableParagraphStyle()
            first.minimumLineHeight = 16
            first.maximumLineHeight = 16
            storage.addAttribute(.paragraphStyle,value:first,range:line(at:0))
        } else {
            let theme = NativeTheme.current
            let size = theme.size("yaml-font-size",13)
            p.minimumLineHeight = ceil(size * 1.4)
            storage.setAttributes([.font:theme.font("yaml-font",size), .paragraphStyle:p,
                .foregroundColor:theme.color("yaml-value",theme.muted)], range:span)
            let raw = source.substring(with:span)
            for (regex, tint) in [(Self.yamlKey,theme.color("yaml-key",theme.link)), (Self.yamlComment,theme.color("yaml-comment",theme.muted))] {
                for token in regex.matches(in:raw, range:span) {
                    storage.addAttribute(.foregroundColor,value:tint,range:token.range)
                }
            }
        }
    }

    func drawFrontMatter(in rect: NSRect) {
        guard frontMatterCollapsed else { return }
        let origin = text.textContainerOrigin
        let line = NSRect(x:origin.x, y:origin.y+7, width:48, height:2)
        guard rect.intersects(line) else { return }
        NativeTheme.current.muted.withAlphaComponent(0.55).setFill()
        NSBezierPath(roundedRect:line, xRadius:1, yRadius:1).fill()
    }
}

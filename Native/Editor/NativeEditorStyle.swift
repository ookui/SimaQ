import AppKit

/// Reuse SimaQ's live CSS token resolver. A theme switch replaces the instance
/// and invalidates cached native paragraph attributes automatically.
typealias EditorStyle = NativeTheme

extension NativeTheme: NoteEditorAppearance {
    static let attributePrefix = "SimaQ"
    static let setextTitles = true
    static let quotedHeadingsInOutline = false
    static let wikiPrefix: String? = "simaq-wiki:"
    static let inlineScripts = true
    static let defaultHighlight = "yellow"
    static let defaultLanguage = "zh-Hans"
    static let highlightChoices = EditorMenu.colors + [("clear","取消高亮")]
    static func highlightTitle(_ key: String, in language: String) -> String {
        EditorMenu.title(key, in:language)
    }
    static func tableActionTitle(_ key: String, language: String, hans: String, hant: String) -> String {
        language.hasPrefix("zh-Hant") ? hant : language.hasPrefix("zh") ? hans : key
    }
    var bodyLineHeight: CGFloat { ceil(bodyFont.pointSize * lineHeight) }
    var tableCodeFill: NSColor? { color("code-bg",surface) }
    var checkedOutline: NSColor? { color("tana-node",accent) }
    var bulletCenter: CGFloat { 2.25 }
    @MainActor func styleTable(field: NSTextView, toolbar: NSStackView) {
        field.selectedTextAttributes = [.backgroundColor:NativeTableStyle.textSelection,
                                        .foregroundColor:self.color("select-text-font-color",NativeTableStyle.ink)]
        field.insertionPointColor = self.accent
        for case let button as NSButton in toolbar.arrangedSubviews {
            button.contentTintColor = self.text
            button.font = self.font("body-font",11)
        }
        toolbar.wantsLayer = true
        toolbar.layer?.backgroundColor = self.surface.cgColor
        toolbar.layer?.cornerRadius = 5
    }
}

extension NativeMarkdown {
    static func bodyMarkInk(legacy: Bool) -> NSColor? { legacy ? markText : explicitMarkText }
    static var codeAttributes: [Key:Any] {
        let theme = NativeTheme.current
        let size = theme.isTana ? theme.bodyFont.pointSize * 0.91 : max(10, theme.bodyFont.pointSize - 1)
        return [.font:theme.font("monospace", size), .backgroundColor:theme.color("code-bg",theme.surface),
                .foregroundColor:theme.color("code-color",ink), codeKey:true]
    }
    static func strong(_ storage: NSTextStorage, in range: NSRange, face: String, size: CGFloat) {
        let theme = NativeTheme.current
        let font = theme.font(face, size, weight:.bold)
        storage.enumerateAttributes(in:range) { attrs, run, _ in
            guard attrs[syntaxKey] == nil, attrs[codeKey] == nil else { return }
            storage.addAttribute(.font,value:font,range:run)
            if attrs[.link] == nil, attrs[.backgroundColor] == nil {
                let previous = attrs[.foregroundColor] as? NSColor ?? ink
                let color = theme.color("strong-color", previous)
                if color != previous { storage.addAttribute(.foregroundColor,value:color,range:run) }
            }
        }
    }
    static let simaHighlights = ["yellow":"#ffe780", "green":"#a7edaf", "blue":"#a9daff",
                                  "pink":"#ffbcd6", "orange":"#ffc58b", "purple":"#d6c1ff"]

    static func highlightName(_ name: String) -> String {
        if name.hasPrefix("#") { return simaHighlights.first { $0.value == name.lowercased() }?.key ?? name }
        return name
    }

    static func highlightFill(_ name: String) -> NSColor? {
        if let fallback = colors[name] { return NativeTheme.current.color("tana-" + name + "-bg",fallback) }
        return NativeTheme.parseColor(simaHighlights[name] ?? name)
    }
    static var markFill: NSColor { NativeTheme.current.color("mark-bg",colors["person"]!) }
    static var markText: NSColor { NativeTheme.current.color("mark-color",explicitMarkText) }
    static let explicitMarkText = NSColor(srgbRed:32/255,green:33/255,blue:36/255,alpha:1)

    static func markStart(_ color: String) -> String {
        if let code = simaHighlights[color] ?? (color.hasPrefix("#") ? color : nil) {
            return "<mark style=\"background-color:\(code);color:#202124\">"
        }
        return "<mark data-hl=\"\(color)\">"
    }
}

import AppKit

@main struct NativeThemeTests {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        let defaults = try String(contentsOfFile:"Web/settings.css",encoding:.utf8).prefix { $0 != "}" }
        func load(_ file: String, custom: String = "") throws -> NativeTheme {
            let css = try String(contentsOfFile:"Web/themes/" + file + ".css",encoding:.utf8)
            let theme = NativeTheme(css:String(defaults) + "}\n" + css, userCSS:custom)
            NativeTheme.current = theme
            return theme
        }
        let raw = "## Heading\n\n正文 ABC **Strong** ==mark== <code>code</code> [link](https://example.org)\n\n> quote\n\n~~~\nblock\n~~~"
        let storage = NSTextStorage(string:raw)
        func attribute<T>(_ key: NSAttributedString.Key, _ token: String, _: T.Type) -> T {
            storage.attribute(key,at:(raw as NSString).range(of:token).location,effectiveRange:nil) as! T
        }
        func paint() {
            NativeMarkdown.style(storage,range:NSRange(location:0,length:storage.length),active:nil,path:"theme.md")
            precondition(storage.string == raw)
        }
        let light = try load("tana")
        paint()
        precondition(attribute(.font,"Heading",NSFont.self).pointSize == 24)
        precondition(attribute(.font,"ABC",NSFont.self).pointSize == 15)
        precondition(attribute(.foregroundColor,"quote",NSColor.self) == light.text)
        precondition(attribute(.backgroundColor,"block",NSColor.self) == light.surface)
        precondition(attribute(.backgroundColor,"mark",NSColor.self) == light.color("tana-person-bg",.clear))
        precondition(attribute(.foregroundColor,"link",NSColor.self) == light.link)
        precondition(attribute(.foregroundColor,"code</",NSColor.self) == light.color("tana-mom",.clear))
        precondition(attribute(.backgroundColor,"code</",NSColor.self) == light.color("tana-mom-bg",.clear))
        precondition(NativeTableStyle.headingFill == light.activeTab && NativeTableStyle.stripe == light.surface)
        precondition(NativeTableStyle.edge == light.border && NativeTableStyle.selectionEdge == light.focus)
        precondition(NativeLinkHover.attributes[.backgroundColor] as? NSColor == light.hover)
        let reader = NativeReaderView(model:EditorModel())
        let window = NSWindow(contentRect:NSRect(x:0,y:0,width:730,height:540),styleMask:[.titled],backing:.buffered,defer:false)
        window.contentView = reader
        let text = "测试 你好\n\n你好"
        reader.load(root:FileManager.default.temporaryDirectory,path:"theme-fixture.md",text:text)
        reader.layoutSubtreeIfNeeded()
        reader.find("你好",move:false)
        let layout = reader.text.layoutManager!
        func checkFind(_ theme: NativeTheme) {
            precondition(reader.findRanges.count == 2)
            for range in reader.findRanges {
                let attrs = layout.temporaryAttributes(atCharacterIndex:range.location,effectiveRange:nil)
                let current = range == reader.searchRange
                precondition(attrs[.backgroundColor] as? NSColor == (current ? theme.searchCurrent : theme.searchHit))
                precondition(attrs[.foregroundColor] as? NSColor == (current ? theme.searchCurrentText : theme.searchHitText))
            }
        }
        checkFind(light)
        let dark = try load("tanadark")
        reader.applyTheme()
        checkFind(dark)
        reader.clearFind()
        let attrs = layout.temporaryAttributes(atCharacterIndex:3,effectiveRange:nil)
        precondition(attrs[.backgroundColor] == nil && attrs[.foregroundColor] == nil)
        precondition(!reader.edits.canUndo && reader.text.string == text)
        reader.detach()
        paint()
        precondition(attribute(.foregroundColor,"Heading",NSColor.self) == NativeTheme.parseColor("#b3b4b9"))
        precondition(attribute(.foregroundColor,"Strong",NSColor.self) == NativeTheme.parseColor("#b1b7bc"))
        precondition(attribute(.backgroundColor,"mark",NSColor.self) == NativeTheme.parseColor("#29473b"))
        precondition(attribute(.foregroundColor,"quote",NSColor.self) == NativeTheme.parseColor("#aaa5b3"))
        precondition(attribute(.foregroundColor,"code</",NSColor.self) == NativeTheme.parseColor("#bfa68c"))
        precondition(NativeTableStyle.stripe == NativeTheme.parseColor("#1e2025"))
        precondition(NativeTableStyle.edge == dark.border && NativeTableStyle.textSelection == dark.selection)
        precondition(NativeLinkHover.attributes[.foregroundColor] as? NSColor == NativeTheme.parseColor("#a1b8c1"))
        let custom = try load("tana",custom:":root{--body-font:Menlo;--tana-mom:#123;--table-background:#456;--shell-hover:#789;--font-size:18px}")
        paint()
        precondition(attribute(.font,"Strong",NSFont.self).familyName == "Menlo")
        precondition(attribute(.font,"ABC",NSFont.self).pointSize == 18)
        precondition(attribute(.foregroundColor,"code</",NSColor.self) == NativeTheme.parseColor("#123"))
        precondition(NativeTableStyle.stripe == NativeTheme.parseColor("#456"))
        precondition(custom.hover == NativeTheme.parseColor("#789"))
        print("Tana light and dark typography, quotations, marks, links, code, table colors, custom overrides and find refresh passed.")
    }
}

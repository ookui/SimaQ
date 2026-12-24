import AppKit
import SwiftUI

@main struct NativeSettingsTests {
    static func shortcuts() throws {
        precondition(Set(NativeCommands.all.map(\.id)).count == NativeCommands.all.count)
        for c in NativeCommands.all {
            let label = NativeCommands.translate(c.label, "en")
            precondition(label.range(of: #"\p{Han}"#, options: .regularExpression) == nil, label)
            precondition(NativeCommands.translate(c.label, "zh-Hans") == c.label)
        }
        precondition(NativeCommands.translate("在右侧插入列", "zh-Hant") == "在右側插入直欄")
        precondition(NativeCommands.normalize("⌘⇧k") == "Cmd+Shift+K")
        precondition(NativeCommands.normalize("Command+Option+K") == "Cmd+Alt+K")
        precondition(NativeCommands.normalize("Cmd+Shift+Alt+K") == "Cmd+Alt+Shift+K")
        precondition(NativeCommands.normalize("Cmd+\\") == "Cmd+\\")
        precondition(NativeCommands.normalize("") == "")
        precondition(NativeCommands.menuKey("F1") == "\u{f704}")
        precondition((try? NativeCommands.validate(["file.new":"Cmd+S"])) == nil)
        precondition((try? NativeCommands.validate(["file.new":"x"])) == nil)
        let valid = try NativeCommands.validate(["unknown":"T","file.new":"Cmd+S", "file.save":""])
        precondition(valid == ["file.new":"Cmd+S", "file.save":""])
        let defaults = Dictionary(uniqueKeysWithValues: NativeCommands.all.map { ($0.id,$0.key) })
        let original = try NativeCommands.validate(defaults)
        precondition(original == defaults)
    }
    static func templates() {
        let date = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 11, day: 13, hour: 9, minute: 5))!
        let raw = "---\r\n# 注释\r\ntitle: \"{{title}}\"\r\ndate: {{date:YYYY-MM-DD HH:mm}}\r\n---\r\n{{公司}}\r\n{{cursor}}保留"
        let expected = "---\r\n# 注释\r\ntitle: \"富瀚微\"\r\ndate: 2026-11-13 09:05\r\n---\r\n上海\r\n保留"
        let result = NativeTemplate.expand(raw, values:["title":"富瀚微","公司":"上海"], now:date)
        precondition(result.text == expected)
        precondition((result.text as NSString).substring(from: result.cursor) == "保留")
        let emoji = NativeTemplate.expand("😀{{cursor}}a{{cursor}} {{未知}}")
        precondition(emoji.cursor == 2 && emoji.text == "😀a {{未知}}")
        precondition(NativeTemplate.variables(raw + "{{ 公司 }} {{作者}}") == ["公司","作者"])
    }
    static func material() {
        let text = "---\r\nowner: metadata\r\n---\r\n\r\n# Title\r\n\r\nA\r\n\r\nB\r\n\r\nStart😀end\r\n\r\nC\r\n\r\nD\r\n\r\nMore"
        let range = (text as NSString).range(of: "😀")
        func context(_ scope: String) -> String {
            WritingMaterial(text:text,range:range,scope:scope,rewrite:true).context
        }
        precondition(context("none") == "")
        precondition(context("nearby") == "A\r\n\r\nB\r\n\r\nStart⟦SimaQ⟧end\r\n\r\nC\r\n\r\nD")
        precondition(context("article") == "\r\n\r\n# Title\r\n\r\n" + context("nearby") + "\r\n\r\nMore")
        let across = WritingMaterial(text:"A\n\nB\n\nC\n\nD\n\nE\n\nF\n\nG\n\nH", range:NSRange(location:9,length:4),scope:"nearby",rewrite:true)
        precondition(across.selection == "D\n\nE" && across.context == "B\n\nC\n\n⟦SimaQ⟧\n\nF\n\nG")
        let side = String(repeating:"a",count:2999), left = "Z😀" + side
        let long = WritingMaterial(text:left+side+"😀Y",range:NSRange(location:left.utf16.count,length:0),scope:"nearby",rewrite:false)
        precondition(long.context == side + "⟦SimaQ⟧" + side)
        precondition(long.replacingSelection(with:"  - 嵌套") == "  - 嵌套")
        let margins = WritingMaterial(text:"  旧文\n\n",range:NSRange(location:0,length:6),scope:"article",rewrite:true)
        precondition(margins.context.isEmpty && margins.replacingSelection(with:" 新文\n") == "  新文\n\n")
        let hiddenHeader = WritingMaterial(text:"---\nsecret: hidden\n...\n\nnote",range:NSRange(location:6,length:0),scope:"article",rewrite:false)
        precondition(hiddenHeader.context == "⟦SimaQ⟧\n\nnote")
    }
    @MainActor static func panel(_ model: NativeSettings) {
        let writing = WritingAssistant(executable: URL(fileURLWithPath: CommandLine.arguments[0]))
        let panel = WritingPanel(writing:writing,settings:model)
        let parent = NSWindow(contentRect:NSRect(x:0,y:0,width:800,height:600),styleMask:[.titled],backing:.buffered,defer:false)
        model.set("writingProvider", "codex")
        var applied = "", valid = false
        let text = "---\nowner: never-send\n---\n\n开始 旧文 结束"
        panel.show(parent:parent,text:text,selection:(text as NSString).range(of:" 旧文 "),rewrite:true) { value in
            if valid { applied = value }
            return valid
        }
        precondition(panel.isVisible && !panel.busy && panel.material.selection == " 旧文 ")
        precondition(!panel.material.context.contains("never-send"))
        func runRequest(_ instruction: String) {
            panel.prompt = instruction
            panel.generate()
            let deadline = Date().addingTimeInterval(5)
            while panel.busy && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
            precondition(!panel.busy)
        }
        runRequest("failed")
        precondition(panel.answer.isEmpty && !panel.status.isEmpty)
        runRequest("retry")
        precondition(panel.answer == "新文" && applied.isEmpty)
        panel.confirm()
        precondition(panel.isVisible && !panel.status.isEmpty && panel.answer == "新文")
        panel.generate()
        panel.cancel()
        precondition(!panel.busy && panel.isVisible)
        valid = true
        panel.confirm()
        precondition(!panel.isVisible && applied == " 新文 ")
        print("Writing panel request, retry, preview, cancellation, stale target and replacement passed.")
    }
    @MainActor static func main() throws {
        if CommandLine.arguments.contains("--no-daemon") {
            let input = FileHandle.standardInput.readDataToEndOfFile()
            let request = try JSONSerialization.jsonObject(with:input) as! [String:String]
            precondition(request["selection"] == " 旧文 " && request["context"]?.contains("never-send") == false)
            if request["instruction"] == "failed" { exit(1) }
            print(#"{"type":"item.completed","item":{"type":"agent_message","text":"新文"}}"#)
            print(#"{"type":"turn.completed"}"#)
            return
        }
        try shortcuts()
        templates()
        material()
        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appendingPathComponent("simaq-settings-\(UUID().uuidString)")
        defer { try? fm.removeItem(at:directory) }
        let data = try LocalData(resources:URL(fileURLWithPath:fm.currentDirectoryPath), directory:directory)
        let workspace = Workspace(stateHome:directory.appendingPathComponent("Workspaces"))
        try data.write("preferences", ["futureKey":1, "appearance":"light","menuLanguage":"zh-Hans",
                                        "typography":["fontSize":"16px","h2Size":"1.5em"],"writingProvider":"invalid"])
        let model = NativeSettings(data:data,workspace:workspace,writing:WritingAssistant(executable:nil),observe:false)
        precondition(model.string("lightTheme") == "Tana Light" && model.string("darkTheme") == "Tana Dark")
        precondition(model.string("writingProvider") == "codex" && !model.flag("graphJournals"))
        precondition(model.commands.contains { $0["id"] as? String == "file.openFolder" && $0["key"] as? String == "Cmd+O" })
        precondition(model.handle("ai.provider.claude") && model.string("writingProvider") == "claude")
        precondition(!model.handle("highlight.green") && model.string("highlightColor") == "green")
        precondition(model.handle("view.graphJournals") && model.flag("graphJournals"))
        precondition(model.theme.contentWidth == 896 && model.theme.size("h2-size",0) == 24)
        precondition(abs(model.theme.size("table-font-size",0) - 13.866672) < 0.001)
        precondition(model.theme.background == NativeTheme.parseColor("#f4f4f4"))
        precondition(model.theme.text == NativeTheme.parseColor("color(display-p3 0.32549 0.329412 0.329412)"))
        precondition(model.theme.isTana && !model.theme.isDark && model.theme.lineHeight == 1.55)
        precondition(model.theme.sidebar == NativeTheme.parseColor("#eeeeee"))
        precondition(model.theme.border == NativeTheme.parseColor("#d2d2d2"))
        precondition(model.theme.activeTab == model.theme.hover && model.theme.hover == model.theme.color("tana-books-bg",.clear))
        precondition(model.theme.selected == model.theme.searchRow && model.theme.selected == model.theme.selection)
        precondition(model.theme.focus == model.theme.accent && model.theme.searchCurrent == model.theme.color("tana-event",.clear))
        precondition(model.theme.size("h2-before",0) == 24 * 0.92)
        precondition(model.theme.bodyFont.pointSize == 16 && model.theme.sidebarFont.pointSize == 13 && model.theme.tabFont.pointSize == 12)
        precondition(model.handle("theme.dark") && model.theme.isTana && model.theme.isDark)
        precondition(model.theme.border == NativeTheme.parseColor("#36383e"),"Print overrides must not leak into dark mode.")
        precondition(model.theme.sidebar == NativeTheme.parseColor("#202329"))
        precondition(model.theme.selection == NativeTheme.parseColor("#344c56"))
        precondition(model.theme.searchHit == NativeTheme.parseColor("#554628") && model.theme.searchHitText == NativeTheme.parseColor("#ddc99a"))
        precondition(model.theme.searchCurrent == NativeTheme.parseColor("#bd965b") && model.theme.searchCurrentText == NativeTheme.parseColor("#251b0e"))
        precondition(model.handle("theme.select.Neutral Dark") && !model.theme.isTana && model.theme.isDark)
        let reopened = NativeSettings(data:data,workspace:workspace,writing:WritingAssistant(executable:nil),observe:false)
        precondition(reopened.string("darkTheme") == "Neutral Dark" && reopened.theme.background == NativeTheme.parseColor("#222326"))
        precondition(model.handle("theme.select.Tana Dark") && model.string("appearance") == "dark")
        precondition(model.theme.background == NativeTheme.parseColor("#191a1e"))
        let custom = ":root{--font-size:17px;--h2-color:#123;--bg:#fff;--body-color:var(--text);--text:rgba(200,50,0,.3)}"
        try custom.write(to: directory.appendingPathComponent("Themes/user.css"), atomically:true, encoding:.utf8)
        model.reloadThemes()
        precondition(model.handle("theme.select.user.css"))
        precondition(model.theme.size("font-size",0) == 16 && model.theme.background == NativeTheme.parseColor("#fff"))
        model.set("userCSS",":root {--font-size: 21px; --h2-color: #2345;}")
        precondition(model.theme.size("font-size",0) == 21 && model.theme.color("h2-color",.clear) == NativeTheme.parseColor("#22334455"))
        precondition(model.theme.bodyColor.alphaComponent == 0.3)
        let invalid = NativeTheme(css:":root{--a:var(--b); --b:var(--a);--font-size:NaNpx}")
        precondition(invalid.color("a", .black) == .black && invalid.size("font-size",12) == 12)
        precondition(model.imageFolder(for:"子目录/文章.md") == "attachments")
        model.update(["attachmentFolder":"$" + "{filename}.assets","attachmentPath":"root"])
        precondition(model.imageFolder(for:"a/子目录/文章.md") == "../../文章.assets")
        for bad in ["/outside","../images","a/../../images","\\absolute",""] {
            precondition((try? NativeSettings.validFolder(bad)) == nil)
        }
        precondition(data.read("preferences")["futureKey"] as? Int == 1)
        precondition(data.read("preferences")["writingProvider"] as? String == "claude")
        print("Native settings: \(NativeCommands.all.count) commands, shortcuts, templates, writing contexts, persistence, CSS themes and image folders passed.")
        if CommandLine.arguments.contains("--layout") {
            _ = NSApplication.shared
            let root = NSHostingView(rootView: SettingsRoot(model: model))
            root.frame = NSRect(x:0,y:0,width:790,height:580)
            for name in ["general","appearance","editor","writing","images","workspace","shortcuts","templates","help"] {
                model.section = name
                root.layoutSubtreeIfNeeded()
                precondition(root.fittingSize.width <= root.bounds.width)
            }
            let palette = NSHostingView(rootView:CommandPalette(model:model))
            palette.frame = NSRect(x:0,y:0,width:540,height:408)
            palette.layoutSubtreeIfNeeded()
            precondition(model.theme.bodyFont.pointSize == 21)
            print("All nine settings sections and palette laid out.")
            panel(model)
        }
    }
}

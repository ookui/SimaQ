import AppKit

@main struct SlashPickerTests {
    static func token(_ value: String, _ location: Int? = nil) -> String? {
        let source = value as NSString
        return SlashCommands.token(source, at: NSRange(location: location ?? source.length, length:0)).map { source.substring(with:$0) }
    }
    static func ids(_ query: String) -> [String] { SlashCommands.matches(query).map(\.id) }

    @MainActor static func main() {
        precondition(token("/") == "/")
        precondition(token("😀前文 /AI后文","😀前文 /AI".utf16.count) == "/AI")
        precondition(token("操作：/範本") == "/範本" && token("- [ ] /h2") == "/h2")
        precondition(token("第一行\r\n/写作") == "/写作")
        precondition(SlashCommands.token("/ai",at:NSRange(location:1,length:2)) == nil)
        precondition(token("/ai",0) == nil)
        let tick = "\u{60}"
        for value in ["1/2","2026/12","https:/","https://","https://example.com/ai","~/temp","../ai","/Users/me/ai",
                      "[title](/ai","\\/ai","//","/ai ","/ai!","/temp/","foo/ai",tick+"code /ai",tick+tick+" "+tick+"code /ai","/ai\n"] {
            precondition(token(value) == nil, value)
        }
        precondition(token(tick+"code"+tick+" /ai") == "/ai")
        precondition(token("\\"+tick+" /ai") == "/ai")
        precondition(ids("").prefix(2) == ["ai.write","template.insert"])
        precondition(ids("").count == Set(ids("")).count)
        for query in ["AI","ai","Ai","寫作","写作","ai写","xz","ＡＩ"] { precondition(ids(query) == ["ai.write"], query) }
        for query in ["temp","Temp","template","mb","模板","範本","插入模板","InsertTemp"] { precondition(ids(query) == ["template.insert"], query) }
        for query in ["h2","bt2","標題2","Heading2"] { precondition(ids(query) == ["paragraph.h2"], query) }
        precondition(ids("h").count == 6)
        precondition(ids("t") == ["template.insert","table.insert","paragraph.task","paragraph.mermaid","paragraph.toc"])
        precondition(ids("bg") == ["table.insert"] && ids("lj") == ["edit.link"] && ids("rwlb") == ["paragraph.task"])
        precondition(ids("引用") == ["paragraph.quote"] && ids("plate").isEmpty && ids("Users").isEmpty)
        for item in SlashCommands.items {
            precondition(ids(item.key).first == item.id)
            precondition(NativeCommands.all.contains { $0.id == item.id })
        }
        let view = CGRect(x:310,y:210,width:640,height:716)
        let below = SlashCommands.placement(in:view,caret:CGRect(x:453,y:879,width:1,height:24),count:18)
        let above = SlashCommands.placement(in:view,caret:CGRect(x:910,y:249,width:1,height:24),count:18)
        precondition(below == CGRect(x:453,y:559,width:288,height:314))
        precondition(above == CGRect(x:656,y:279,width:288,height:314))
        print("Slash command tokens, localized prefixes, shortcuts and popup placement passed.")
        guard CommandLine.arguments.contains("--layout") else { return }
        _ = NSApplication.shared
        let reader = NativeReaderView(model: EditorModel())
        let shell = NSWindow(contentRect:NSRect(x:0,y:0,width:800,height:600),styleMask:[.titled],backing:.buffered,defer:false)
        shell.contentView = reader
        let picker = SlashPicker()
        let note = "# 主题\n\n😀 /temp"
        reader.load(root:FileManager.default.temporaryDirectory,path:"slash-fixture.md",text:note)
        shell.makeFirstResponder(reader.text)
        reader.text.setSelectedRange(NSRange(location:note.utf16.count,length:0))
        reader.layoutSubtreeIfNeeded()
        picker.refresh(reader)
        precondition(picker.visible && shell.firstResponder === reader.text)
        var action: String?
        picker.onChoose = { name in if picker.consume(in:reader) { action = name } }
        let enter = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:shell.windowNumber,
                                     context:nil,characters:"\r",charactersIgnoringModifiers:"\r",isARepeat:false,keyCode:36)!
        precondition(picker.key(enter) && action == "template.insert" && !picker.visible)
        precondition(reader.text.string == "# 主题\n\n😀 ")
        reader.text.insertText("/ai",replacementRange:reader.text.selectedRange())
        picker.refresh(reader)
        precondition(picker.visible)
        reader.text.setSelectedRange(NSRange(location:0,length:0))
        precondition(!picker.consume(in:reader) && reader.text.string.hasSuffix("/ai"))
        reader.detach()
        print("Slash command keyboard selection and stale-target guard passed.")
    }
}

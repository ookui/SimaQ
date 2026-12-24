import AppKit

@main @MainActor struct NativeTableWritingTests {
    static func main() throws {
        _ = NSApplication.shared
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
        defer { try? fm.removeItem(at:root) }
        let window = NSWindow(contentRect:NSRect(x:0,y:0,width:720,height:480),styleMask:.borderless,backing:.buffered,defer:false)
        window.isReleasedWhenClosed = false
        let model = EditorModel()
        let reader = NativeReaderView(model:model)
        window.contentView = reader
        defer { reader.detach(); window.close() }
        model.onContextMenu = { menu in
            for title in ["AI 修改…","AI 写作…"] { menu.addItem(withTitle:title,action:nil,keyEquivalent:"") }
        }
        let raw = "正文 🍀\n\n|名称|结论|\n|---|---|\n|甲|🧪旧判断。|\n\n尾段"
        reader.load(root:root,path:"测试.md",text:raw)
        let table = reader.blocks.first!.view as! NativeTableView
        table.focus(row:1,column:1)
        let field = window.firstResponder as! NSTextView
        let selected = (field.string as NSString).range(of:"旧判断")
        field.setSelectedRange(selected)
        let event = NSEvent.mouseEvent(with:.rightMouseDown,location:field.convert(.zero,to:nil),modifierFlags:[],timestamp:1,
                windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
        let menu = field.menu(for:event)!
        precondition(menu.item(withTitle:"AI 修改…") != nil && menu.item(withTitle:"AI 写作…") != nil)
        let target = table.writingTarget()!
        precondition(target.text == "🧪旧判断。" && target.selection == selected)
        precondition(table.writingSelectionInDocument(selected) == (raw as NSString).range(of:"旧判断"))
        window.makeFirstResponder(nil)
        precondition(target.apply("新|值\n第二行"))
        let expected = raw.replacingOccurrences(of:"旧判断",with:"新\\|值<br>第二行")
        precondition(reader.text.string == expected && NativeTableModel(table.markdown)?.columnCount == 2)
        precondition(!target.apply("重复请求"))
        reader.undoEdit(redo:false)
        precondition(reader.text.string == raw)
        reader.undoEdit(redo:true)
        precondition(reader.text.string == expected)
        table.focus(row:1,column:1)
        let stale = table.writingTarget()!
        table.focus(row:1,column:0)
        table.focus(row:1,column:1)
        precondition(!stale.apply("已切换单元格"))
        let changed = table.writingTarget()!
        let editor = window.firstResponder as! NSTextView
        editor.insertText("增补",replacementRange:NSRange(location:0,length:0))
        precondition(!changed.apply("已变更"))
        editor.setSelectedRange(NSRange(location:0,length:2))
        let insert = table.writingTarget(rewrite:false)!
        precondition(insert.selection == NSRange(location:2,length:0) && insert.apply("说明"))
        precondition(reader.text.string.contains("增补说明🧪"))
        table.isEditable = false
        precondition(table.writingTarget() == nil)
        print("通过表格 AI 右键菜单、中文与 emoji 选区、正文定位、换行及竖线转义、撤销重做、过期响应及只读保护")
    }
}

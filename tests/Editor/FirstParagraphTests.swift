import AppKit

@main @MainActor struct FirstParagraphTests {
    static func main() throws {
        _ = NSApplication.shared
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
        defer { try? fm.removeItem(at:root) }
        let reader = NativeReaderView(model:EditorModel())
        defer { reader.detach() }
        for prefix in ["","---\ntitle: 文稿\n---\n"] {
            let body = prefix + "开头😀正文\n\n" + String(repeating:"正文很长。\n\n",count:500) + "末尾"
            reader.load(root:root,path:"test.md",text:body)
            let marker = NSAttributedString.Key("LastParagraphMarker")
            reader.storage.addAttribute(marker,value:true,range:reader.source.range(of:"末尾"))
            let caret = prefix.utf16.count + 4
            reader.replace(NSRange(location:caret,length:0),with:"新增")
            precondition(reader.source.hasPrefix(prefix + "开头😀新增正文"))
            precondition(reader.storage.attribute(marker,at:reader.storage.length-1,effectiveRange:nil) != nil)
            reader.undoEdit(redo:false)
            precondition(reader.text.string == body)
        }
        print("通过首段局部重排、YAML 原文及 emoji 后输入与撤销")
    }
}

import AppKit

@main @MainActor struct NativeImageCopyTests {
    static func main() async throws {
        _ = NSApplication.shared
        let board = FixturePasteboard()
        func check(_ ok:Bool,_ reason:String) throws { if !ok { throw Failure(reason) } }
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at:root) }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let svg = """
        <svg xmlns="http://www.w3.org/2000/svg" width="180" height="80">
          <title>布局😀</title><circle cx="5" cy="5" r="3"/>
        </svg>
        """
        let vector = Data(svg.utf8)
        let image = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:48,pixelsHigh:32,bitsPerSample:8,samplesPerPixel:4,
                                     hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        let bitmap = image.representation(using:.png,properties:[:])!
        let ref = #"![源😀](<assets/a%20b.svg> "原始标题"){width=160}{align=right}"#
        let html = #"  <img alt="原图" src='assets/a.png' width="90">{align=center}"#
        let embedded = "![](data:image/png;base64," + bitmap.base64EncodedString() + "){width=80}"
        let code = "```markdown\n" + ref + "\n```"
        let raw = ["**甲乙**",ref,html,svg+"{width=120}",embedded,code,"**丙丁**"].joined(separator:"\n\n")
        let first = "概念/源.md", second = "概念/同目录.md", third = "实体/另一目录.md"
        for entry in [first,second,third] {
            let url = try Files.child(root,entry)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data((entry == first ? raw : "正文").utf8).write(to: url)
        }
        let model = EditorModel()
        model.root = root.resolvingSymlinksInPath().standardizedFileURL
        let origin = try model.documentURL(first)
        let assets = origin.deletingLastPathComponent().appendingPathComponent("assets")
        try fm.createDirectory(at:assets,withIntermediateDirectories:true)
        let originalURL = assets.appendingPathComponent("a b.svg")
        try vector.write(to:originalURL)
        try bitmap.write(to:assets.appendingPathComponent("a.png"))
        let reader = NativeReaderView(model:model)
        defer { reader.detach() }
        model.noteReader = reader
        reader.load(root: root, path:first,text:raw,editable:true)
        let start = reader.source.range(of:"乙").location
        reader.text.setSelectedRange(NSRange(location:start,length:reader.source.range(of:"丙").location+1-start))
        try check(reader.text.copySelection(to:board),"复制选区失败")
        let original = board.string(forType:NotePaste.noteMarkdown)!
        try check(original.hasPrefix("**乙**") && original.hasSuffix("**丙**"),"混排选区未配对")
        try check(try NotePaste.markdown(from:board,beside:origin) == original,"同页复制发生变化")
        let sibling = try model.documentURL(second)
        let other = try model.documentURL(third)
        try check(try NotePaste.markdown(from:board,beside:other,inCode:true) == original,"代码块粘贴意外复制图片")
        try check(try fm.contentsOfDirectory(atPath:assets.path).count == 2,"同页或代码块额外生成了文件")
        try fm.removeItem(at:originalURL)
        let local = try NotePaste.markdown(from:board,beside:sibling)!
        try check(local.contains("![源😀](<assets/") && local.contains(#"> "原始标题"){width=160}{align=right}"#) &&
                  local.contains(#"  <img alt="原图" src='assets/"#) && local.contains(#".png' width="90">{align=center}"#) &&
                  local.contains(code) && !local.contains("<svg") && !local.contains("base64,"),"标题、HTML 属性或代码块发生变化")
        try check(try fm.contentsOfDirectory(atPath:assets.path).count == 5,"同目录跨页未创建独立的四份原图")
        let again = try NotePaste.markdown(from:board,beside:sibling)!
        try check(again != local && !again.contains(originalURL.lastPathComponent),"重复粘贴复用了旧图片")
        reader.load(root: root, path:third,text:"正文",editable:true)
        reader.text.setSelectedRange(NSRange(location:reader.storage.length,length:0))
        try check(reader.text.pasteMarkdown(from:board),"原生粘贴失败")
        let media = reader.blocks.compactMap { $0.view as? NativeMediaView }
        try check(media.count == 4 && reader.text.string.contains(code),"错误处理代码块或丢失图片")
        let targetAssets = other.deletingLastPathComponent().appendingPathComponent("assets").standardizedFileURL.resolvingSymlinksInPath()
        for (index,view) in media.enumerated() {
            guard let url = view.sourceURL else { throw Failure("目标地址无法解析") }
            try check(url.deletingLastPathComponent().path == targetAssets.path && url != originalURL,"目标页引用了来源目录")
            let expected = index.isMultiple(of:2) ? vector : bitmap
            try check(try Data(contentsOf:url) == expected,"复制改变了原图字节")
        }
        try check(Set(media.compactMap(\.sourceURL)).count == 4,"新图片共用源文件")
        for _ in 0..<120 where media.contains(where:{ $0.loaded == nil }) { try await Task.sleep(for:.milliseconds(10)) }
        try check(media.allSatisfy { $0.loaded != nil },"跨页图片无法显示")
        print("通过混合选区、同页、同目录及跨目录粘贴、移除来源后的复制、HTML、SVG、数据图原件与代码块保护")
    }
}

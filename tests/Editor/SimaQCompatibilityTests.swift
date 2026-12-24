import AppKit

/// Compatibility checks for SimaQ notes opened in the native editor. The
/// workspace and the mock Trash are disposable and never use the user's files.
@main @MainActor struct SimaQCompatibilityTests {
    static func main() async throws {
        _ = NSApplication.shared
        func check(_ ok: Bool, _ message: String) throws { if !ok { throw Failure(message) } }
        let root = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at:root) }
        let path = "专题/片段.md"
        let note = root.appendingPathComponent(path)
        let assets = root.appendingPathComponent("图像 库")
        let existing = assets.appendingPathComponent("示意 图.svg")
        let svg = Data(#"<svg xmlns="http://www.w3.org/2000/svg" width="120" height="48"><rect width="120" height="48" fill="green"/></svg>"#.utf8)
        try fm.createDirectory(at: note.deletingLastPathComponent(),withIntermediateDirectories:true)
        try fm.createDirectory(at: assets,withIntermediateDirectories:true)
        try svg.write(to: existing)
        let yaml = "---\ntitle: # ☘️\n![yaml](missing.svg)\n---\n"
        let first = "![本地](../图像 库/示意 图.svg)"
        let second = "![[示意 图.svg|120]]"
        let linked = "[![图片](../图像 库/示意 图.svg)](page.md)"
        let raw = yaml + ["# 标题", first, second, "[[中文|别名]]", "正文", #"<mark style="background-color:#ffe780;color:#202124">旧高亮</mark>"#].joined(separator:"\n\n")
        try Data(raw.utf8).write(to:note)
        let window = NSWindow(contentRect:NSRect(x:0,y:0,width:720,height:620),styleMask:.borderless,backing:.buffered,defer:false)
        window.isReleasedWhenClosed = false
        let model = EditorModel()
        let reader = NativeReaderView(model:model)
        let text = reader.text
        window.contentView = reader
        defer { reader.detach(); window.close() }
        var edits = 0
        model.onChange = { edits += 1 }
        model.assetDirectory = "../图像 库"
        reader.load(root:root,path:path,text:raw)
        let images = reader.blocks.compactMap { $0.view as? NativeMediaView }
        try check(reader.frontMatterCollapsed && reader.frontLength == yaml.utf16.count && images.count == 2, "YAML 折叠、正文媒体区间检查失败")
        try check(images.allSatisfy { $0.sourceURL?.path == existing.path } && images[1].source.width == 120, "含空格的相对路径或双括号图片解析失败")
        let board = FixturePasteboard()
        for image in images {
            try NoteImageClipboard.write(NSPasteboardItem(),to:board,markdown:image.raw,images:[(image,0)])
            let pasted = try model.withAssets { try NotePaste.markdown(from:board,beside:note) }
            try check(pasted == image.raw, "同页粘贴在工作区根目录生成了额外图片")
        }
        let alias = reader.source.range(of:"别名").location
        let mark = reader.source.range(of:"旧高亮")
        try check(reader.storage.attribute(.link,at:alias,effectiveRange:nil) as? String == "simaq-wiki:中文", "双括号链接别名丢失")
        try check(reader.storage.attribute(NativeMarkdown.markKey,at:mark.location,effectiveRange:nil) as? String == "yellow", "旧版黄色高亮失效")
        reader.toggleFrontMatter()
        try check(!reader.frontMatterCollapsed && reader.blocks.count == 2, "展开 YAML 误加载图片")
        reader.toggleFrontMatter()
        NativeTheme.current = NativeTheme(css:":root { --font-size: 18px; }")
        reader.applyTheme()
        let font = reader.storage.attribute(.font,at:reader.source.range(of:"正文").location,effectiveRange:nil) as? NSFont
        try check(font?.pointSize == 18 && edits == 0 && text.string == raw, "更换字体或折叠 YAML 改动正文")
        text.setSelectedRange(mark)
        reader.perform("format.highlight.blue")
        try check(text.string == raw.replacingOccurrences(of:"#ffe780",with:"#a9daff"), "旧高亮换色导致标签嵌套")
        reader.undoEdit(redo:false)
        try check(text.string == raw, "高亮撤销丢失原文")
        reader.replace(reader.source.range(of:"标题"), with:"新标题")
        try check(text.string == raw.replacingOccurrences(of:"标题",with:"新标题") && edits > 0, "正文编辑破坏 YAML")
        let beforeReload = edits
        reader.load(root:root,path:path,text:first + " " + second)
        try check(reader.blocks.isEmpty && text.string == first + " " + second && !reader.edits.canUndo && edits == beforeReload, "同路径重载误改内容或相邻图片被合并")
        let titles = yaml + "> # 引用内的标题\n\n```\n代码\n===\n```\n\n原文标题\n===\n\n# 下一标题\n"
        reader.load(root:root,path:path,text:titles)
        let titleStart = reader.source.range(of:"原文标题").location
        let marker = reader.source.range(of:"===",options:.backwards)
        try check(reader.titlePosition == titleStart && reader.pageTagRect != nil && text.string == titles,
                  "页首应识别下划线标题，跳过引用与代码块")
        try check(reader.storage.attribute(NativeMarkdown.hiddenKey,at:marker.location,effectiveRange:nil) != nil,
                  "未编辑的页首下划线没有隐藏")
        reader.replace(marker,with:"正文")
        try check(reader.titlePosition == reader.source.range(of:"# 下一标题").location, "替换下划线后页首没有跟随")
        reader.undoEdit(redo:false)
        try check(reader.titlePosition == titleStart && text.string == titles, "撤销后页首没有还原")
        reader.load(root:root,path:path,text:"第一段\n===")
        reader.replace(NSRange(location:4,length:3),with:"")
        try check(reader.titlePosition == nil && reader.pageTagRect == nil, "文末删除下划线残留页首")
        // Match the previous app-image-end cases, including a blank final line,
        // no final newline, a linked figure, and Windows line endings.
        for image in [first, first + "{width=180}{align=center}", second, linked] {
            for ending in ["", "\n", "\n\n", "\r\n"] {
                let newline = ending == "\r\n" ? ending : "\n"
                let source = "# 标题" + newline + newline + image + ending
                reader.load(root:root,path:path,text:source)
                guard let last = reader.blocks.last?.view as? NativeMediaView else { throw Failure("文末图片未渲染 " + image) }
                try check(last.sourceURL?.path == existing.path && text.string == source, "文末图片打开时改写正文或地址失效")
                if image == linked { try check(last.source.linkedTarget == "page.md", "图片外链未保留") }
                let point = text.convert(NSPoint(x:60,y:last.frame.maxY+10),to:nil)
                let event = NSEvent.mouseEvent(with:.leftMouseDown,location:point,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,
                        windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
                text.mouseDown(with:event)
                try check(window.firstResponder === text && text.selectedRange().location == source.utf16.count && text.string == source, "点击末图下方未聚焦或插入多余换行")
                text.insertText("图片下面的文字",replacementRange:NSRange(location:NSNotFound,length:0))
                let expected = "# 标题" + newline + newline + image + newline + newline + "图片下面的文字"
                try check(text.string == expected && reader.blocks.count == 1, "末图下方输入失败 " + text.string.debugDescription)
                reader.undoEdit(redo:false)
                try check(text.string == source, "文末输入撤销破坏图片 " + text.string.debugDescription)
                reader.undoEdit(redo:true)
                try check(text.string == expected, "文末输入重做失效")
            }
        }
        reader.load(root:root,path:path,text:first)
        reader.focusText(at:text.string.utf16.count)
        let unspecified = NSRange(location:NSNotFound,length:0)
        text.setMarkedText("pin", selectedRange:NSRange(location:3,length:0), replacementRange:unspecified)
        text.insertText("拼",replacementRange:unspecified)
        try check(text.string == first + "\n\n拼" && reader.blocks.count == 1, "文末中文输入法未保留图片")
        try check((try? NotePaste.assetFolder(beside:note,directory:"../../越界",root:root)) == nil, "允许在工作区外写入附件")
        let reference = try model.withAssets { try NotePaste.storeImage(svg,name:"图.svg",note:note) }
        reader.load(root:root,path:path,text:first + "\n\n" + reference)
        guard let managed = reader.blocks.last?.view as? NativeMediaView, let managedURL = managed.sourceURL,
              let draft = (reader.ensureDraft() ? reader.draft : nil) else { throw Failure("未能加载托管图片") }
        try check(managedURL.deletingLastPathComponent().path == assets.path && NoteImageFile(managed,in:draft) != nil, "自定义附件目录未生效")
        let trash = root.appendingPathComponent("recycled.svg")
        model.noteImages.moveToTrash = { file in
            try fm.moveItem(at:file,to:trash)
            return trash
        }
        let sibling = root.appendingPathComponent("其他.md")
        try Data(("![[" + managedURL.lastPathComponent + "]]").utf8).write(to:sibling)
        func removeLast() async throws {
            (reader.blocks.last?.view as? NativeMediaView)?.onChange?("")
            try check(fm.fileExists(atPath:managedURL.path), "保存前误回收原图")
            try Data(text.string.utf8).write(to:note)
            reader.didSave()
            await model.noteImages.cleanup?.value
        }
        try await removeLast()
        try check(fm.fileExists(atPath:managedURL.path), "其他页面仍在引用的托管图片被回收")
        reader.undoEdit(redo:false)
        try Data().write(to:sibling)
        model.openDrafts = { [reference] }
        try await removeLast()
        try check(fm.fileExists(atPath:managedURL.path), "源码页草稿正在引用的图片被回收")
        reader.undoEdit(redo:false)
        model.openDrafts = nil
        try await removeLast()
        try check(fm.fileExists(atPath:trash.path) && !fm.fileExists(atPath:managedURL.path), "未回收无引用托管图片")
        reader.undoEdit(redo:false)
        try check(fm.fileExists(atPath:managedURL.path) && text.string.contains(reference), "撤销未恢复回收图片")
        reader.load(root:root,path:path,text:first)
        try await removeLast()
        try check(fm.fileExists(atPath:existing.path), "自有原图被误回收")
        print("通过 YAML、旧高亮与主题、Wiki 图片、含空格路径、同名重载、16 组末图输入及撤销重做、输入法与托管图片安全回收测试")
    }
}

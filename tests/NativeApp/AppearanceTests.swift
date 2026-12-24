import AppKit

extension NavigationHostTests {
    static let sampleTitle = "AI推理时代的软件机会"
    static let sampleName = "LifeOS/articles/" + sampleTitle + ".md"
    static let sampleContent = "---\ndate: 2025-11-11\n---\n\n# "+sampleTitle+"\n\n通过几次访谈，整理推理成本、需求和应用的变化。\n\n## 基础设施厂商\n\n笔记中可以突出 **关键内容**，也可以返回[相关资料](../../other.md)。\n"
    static func createSamples(in root:URL) throws {
        try FileManager.default.createDirectory(at:root.appendingPathComponent("LifeOS/articles"),withIntermediateDirectories:true)
        try sampleContent.write(to:root.appendingPathComponent(sampleName),atomically:true,encoding:.utf8)
        let source = "# 推理成本\n\n从应用的使用频次看，[模型推理](\(sampleName))的需求取决于成本和体验。另见[资料](other.md)。\n\n重复引用 [[\(sampleTitle)|同一篇研究]]。\n"
        try source.write(to:root.appendingPathComponent("研究提纲.md"),atomically:true,encoding:.utf8)
        try "# 行业观察\n\n相关背景见 [[\(sampleTitle)|软件机会]]，这一段只讨论应用层。\n".write(to:root.appendingPathComponent("行业观察.md"),atomically:true,encoding:.utf8)
    }
    @MainActor static func appearance(_ h:Host) async throws {
        let target = URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("build/preview")
        try FileManager.default.createDirectory(at:target,withIntermediateDirectories:true)
        func image(_ name:String) throws {
            h.chrome.layoutSubtreeIfNeeded()
            let view = h.chrome!
            let bitmap = view.bitmapImageRepForCachingDisplay(in:view.bounds)!
            view.cacheDisplay(in:view.bounds,to:bitmap)
            try bitmap.representation(using:.png,properties:[:])!.write(to:target.appendingPathComponent(name+".png"))
        }
        h.settings.update(["appearance":"light","menuLanguage":"zh-Hans"])
        precondition(h.open(sampleName,options:["beginning":true]))
        h.navigation.reveal(sampleName)
        let t = h.active!, r = t.rich!, footer = t.references!
        h.chrome.layoutSubtreeIfNeeded()
        r.text.layoutManager!.ensureLayout(for:r.text.textContainer!)
        for _ in 0..<90 {
            if footer.cards.count == 3 && footer.frame.height > 120 { break }
            try await Task.sleep(for:.milliseconds(40))
        }
        try image("tana-light")
        print("页首",r.pageTagRect as Any,"文尾",footer.frame,"页数",h.navigation.backlinkPageCount,"摘要",footer.cards.count)
        fflush(stdout)
        precondition(r.pageFolder == "articles" && r.pageAccent == NativeTheme.parseColor("#198468"))
        precondition(r.pageTagRect != nil && footer.frame.minY > r.pageTagRect!.maxY)
        precondition(footer.cards.count == 3 && h.navigation.backlinkPageCount == 2)
        precondition(footer.cards.contains { $0.excerpt.string.contains("模型推理") && !$0.excerpt.string.contains(".md") })
        precondition(footer.cards.contains { $0.excerpt.string.contains("同一篇研究") })
        precondition(footer.cards.allSatisfy { $0.frame.maxY <= footer.frame.height })
        let initialHeight = footer.frame.height
        footer.toggle()
        precondition(!footer.expanded && footer.frame.height < initialHeight && footer.cards.allSatisfy(\.isHidden))
        footer.toggle()
        precondition(footer.expanded && footer.frame.height == initialHeight)
        precondition(r.text.string == sampleContent && !t.dirty && !r.edits.canUndo)
        h.settings.set("appearance","dark")
        try await Task.sleep(for:.milliseconds(300))
        try image("tana-dark")
        precondition(h.settings.theme.isDark)
        let reference = footer.cards.first { $0.excerpt.string.contains("模型推理") }!
        let label = (reference.excerpt.string as NSString).range(of:"模型推理").location
        let colors = reference.excerpt.textStorage!.attributes(at:label,effectiveRange:nil)
        precondition(colors[.foregroundColor] as? NSColor == NativeTheme.parseColor("#b2d9cb"))
        precondition(colors[.backgroundColor] as? NSColor == NativeTheme.parseColor("#293d38"))
        let arrow = reference.arrow
        let event = NSEvent.enterExitEvent(with:.mouseEntered,location:.zero,modifierFlags:[],timestamp:0,
                                           windowNumber:0,context:nil,eventNumber:1,trackingNumber:0,userData:nil)!
        arrow.mouseEntered(with:event)
        precondition(arrow.layer?.backgroundColor == h.settings.theme.hover.cgColor)
        arrow.mouseExited(with:event)
        precondition(arrow.layer?.backgroundColor == NSColor.clear.cgColor)
        h.settings.set("appearance","light")
        try await Task.sleep(for:.milliseconds(200))
        let oldY = footer.frame.minY
        r.replace(NSRange(location:r.storage.length,length:0),with:"\n\n新增内容\n\n验证文末跟随。")
        try await Task.sleep(for:.milliseconds(180))
        precondition(footer.frame.minY > oldY)
        r.undoEdit(redo:false)
        try await Task.sleep(for:.milliseconds(150))
        precondition(r.text.string == sampleContent)
        precondition(abs(footer.frame.minY-oldY)<1)
        let card = footer.cards.first { $0.row.path == "行业观察.md" }!
        card.activate()
        try await Task.sleep(for:.milliseconds(150))
        precondition(h.active?.path == "行业观察.md" && h.active!.textView!.selectedRange().location > 0)
        print("通过：Tana 浅色和深色标题、目录色、文尾分组与别名、折叠、回跳、正文伸缩和撤销")
    }
}

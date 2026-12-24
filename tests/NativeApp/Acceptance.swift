import AppKit
import WebKit

// Compiled into build/Acceptance.app only. No automation surface in release builds.
extension Host {
    func runAcceptance() {
        guard isolatedHome != nil, testRoot != nil, let root = workspace.root,
              root.lastPathComponent == "fixture", fm.fileExists(atPath:root.appendingPathComponent(".isolated-test").path) else { exit(2) }
        Task { @MainActor in
            do {
                try await exercise(root)
                print("Native application checks passed")
                exit(0)
            } catch {
                FileHandle.standardError.write(Data(("Acceptance failure: "+error.localizedDescription+"\n").utf8))
                exit(1)
            }
        }
    }
    private func exercise(_ root:URL) async throws {
        func check(_ outcome:Bool,_ name:String) throws {
            if !outcome { throw SQError.message(name) }
            print("✓ "+name)
            fflush(stdout)
        }
        func settle(_ milliseconds:Int = 110) async {
            try? await Task.sleep(for:.milliseconds(milliseconds))
            chrome.layoutSubtreeIfNeeded()
            active?.rich?.positionBlocks()
            chrome.layoutSubtreeIfNeeded()
        }
        func url(_ path:String)->URL { root.appendingPathComponent(path) }
        func snapshot(_ file:String) throws {
            guard let dest = ProcessInfo.processInfo.environment["SIMAQ_LAYOUT_OUTPUT"],
                  let rep = chrome.bitmapImageRepForCachingDisplay(in:chrome.bounds) else { return }
            chrome.cacheDisplay(in:chrome.bounds,to:rep)
            try rep.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:dest).appendingPathComponent(file+".png"))
        }
        func hasBrowser(_ view:NSView) -> Bool { view is WKWebView || view.subviews.contains(where:hasBrowser) }
        let counts = TextScan.counts("🧊 A股\n投资")
        try check(counts.characters == 5 && counts.words == 4 && counts.lines == 2,"Rust UTF-16 statistics")
        let json = #"{"数据":[9007199254740993123,true,{},-2.5e+5]}"#
        guard let tokens = TextScan.tokens(json,json:true) else { throw Failure("JSON parser") }
        let pretty = TextScan.prettyJSON(json,tokens:tokens)
        try check(pretty.contains("9007199254740993123") && pretty.contains("-2.5e+5") && TextScan.tokens(pretty,json:true)?.count == tokens.count && TextScan.tokens("{",json:true) == nil,"JSON literal fidelity and invalid input")
        let csv = "a,b\n😀,\"多行\n文本,和\"\"引号\"\"\""
        let cells = TextScan.tokens(csv,json:false)!
        try check(cells.count == 4 && (csv as NSString).substring(with:cells[3].range) == "\"多行\n文本,和\"\"引号\"\"\"","CSV multiline source ranges")
        let name = "图文排版.md"
        let old = ImageMetadata(title:"旧标题",caption:"旧说明")
        let first = "![甲](a.svg){width=172}" + old.suffix
        let second = "![乙](b.svg){width=172}"
        let third = "![丙](c.svg){width=172}"
        let source = "---\ntitle: 图文排版\n---\n\n# 图文排版\n\n三张图可以并排，也可以分别标注。\n\n" +
            first + "\n\n" + second + "\n\n" + third + "\n\n## 数据\n\n| 维度 | 原生编辑 |\n| --- | --- |\n| 表格 | 直接修改 |\n\n[[另一页]]\n"
        try Data(source.utf8).write(to:url(name))
        try Data("# 另一页\n\n正文与中文输入\n".utf8).write(to:url("另一页.md"))
        try Data(csv.utf8).write(to:url("表格.csv"))
        try Data(json.utf8).write(to:url("原文.json"))
        for (letter,color) in [("a","#357966"),("b","#aa6447"),("c","#536ea5")] {
            let image = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"260\" height=\"150\"><rect width=\"260\" height=\"150\" rx=\"9\" fill=\"\(color)\"/><circle cx=\"127\" cy=\"77\" r=\"50\" fill=\"#ffffff\" opacity=\"0.45\"/><circle cx=\"140\" cy=\"72\" r=\"25\" fill=\"#ffffff\" opacity=\"0.9\"/></svg>"
            try Data(image.utf8).write(to:url(letter+".svg"))
        }
        navigation.refresh()
        settings.set("menuLanguage","zh-Hans")
        window.setContentSize(NSSize(width:1270,height:830))
        open(name,newTab:true)
        await settle(350)
        guard let tab = active, let r = tab.rich else { throw Failure("missing rich tab") }
        try check(!hasBrowser(chrome) && !fm.fileExists(atPath:resources.appendingPathComponent("Web/editor/editor.js").path),"No web shell or editor loaded")
        try check(r.frontMatterCollapsed && r.text.string == source && !tab.dirty,"Opening preserves Markdown and YAML")
        try check(r.blocks.contains{ $0.kind == .table } && r.bounds.width > 480,"Native table and document pane")
        func media() -> [NativeMediaView] { r.blocks.compactMap { $0.view as? NativeMediaView } }
        try check(media().count == 3 && media().allSatisfy{$0.loaded != nil},"All three local images loaded")
        func point(_ view:NativeMediaView,_ fraction:CGFloat) -> NSPoint {
            let frame = view.referenceRect
            return view.convert(.init(x:frame.minX+frame.width*fraction,y:frame.midY),to:nil)
        }
        func mouse(_ view:NativeMediaView, _ kind:NSEvent.EventType, _ at:NSPoint) {
            let event = NSEvent.mouseEvent(with:kind,location:at,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,
                                           windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
            if kind == .leftMouseDown { view.mouseDown(with:event) }
            if kind == .leftMouseDragged { view.mouseDragged(with:event) }
            if kind == .leftMouseUp { view.mouseUp(with:event) }
        }
        func move(_ i:Int,_ j:Int,_ f:CGFloat) async {
            let view = media()[i], destination = point(media()[j],f)
            mouse(view,.leftMouseDown,point(view,0.5))
            mouse(view,.leftMouseDragged,destination)
            mouse(view,.leftMouseUp,destination)
            await settle()
        }
        guard let footer = tab.references else { throw Failure("missing footer") }
        let topImage = media()[0]
        let initial = topImage.referenceRect
        let oldFooter = footer.frame.minY
        let corner = topImage.convert(NSPoint(x:initial.maxX-4,y:initial.minY+4),to:nil)
        let change = NSPoint(x:corner.x-30,y:corner.y-48)
        mouse(topImage,.leftMouseDown,corner)
        mouse(topImage,.leftMouseDragged,change)
        try await Task.sleep(for:.milliseconds(65))
        try check(topImage.referenceRect.size == NSSize(width:initial.width-30,height:initial.height+48) &&
                  r.text.string == source,"Independent width and height are visible before mouse-up")
        try check(abs(footer.frame.minY-oldFooter-48) < 1.1,"Footer follows live resize")
        mouse(topImage,.leftMouseUp,change)
        await settle()
        try check(topImage.source.height != nil && r.text.string.contains("{height="),"Mouse-up persists custom image height")
        r.undoEdit(redo:false)
        await settle()
        try check(r.text.string == source && topImage.referenceRect.size == initial.size &&
                  abs(footer.frame.minY-oldFooter) < 1.1,"Single undo restores image, footer and source")
        await move(1,0,0.91)
        await move(2,1,0.91)
        try check(tab.dirty && media().allSatisfy{$0.column != nil} && Set(media().map{$0.frame.minY}).count == 1,"Mouse drag forms a three-image row")
        await move(2,0,0.13)
        try check(media().map{$0.source.title} == ["丙","甲","乙"],"Dragging left reorders a row")
        let middle = media()[1]
        let oldPoint = point(middle,0.5)
        mouse(middle,.leftMouseDown,oldPoint)
        mouse(middle,.leftMouseUp,oldPoint)
        guard let field = middle.imageCaption.captionField.currentEditor() as? NSTextView else { throw Failure("no caption focus") }
        try check(field.string == "旧标题 · 旧说明" && field === window.firstResponder,"Legacy caption coalesced with immediate focus")
        field.insertText("图 2　行业增速",replacementRange:NSRange(location:0,length:field.string.utf16.count))
        command("file.save")
        await settle()
        let rowSource = try String(contentsOf:url(name),encoding:.utf8)
        try check(rowSource == r.text.string && rowSource.contains("行业增速") && !tab.dirty,"⌘S commits the active caption and current row")
        r.dismissImageReference()
        await settle()
        r.find("行业",move:true)
        try check(r.findRanges.count == 1,"Caption in find results")
        r.clearFind()
        try snapshot("native-workspace")
        let figures = ArticleImages(rowSource,model:r.model,path:name,chat:false)
        let figureHTML = try AssetHandler.embedImages(figures.insert(into:figures.text),workspace:workspace)
        try check(figureHTML.contains("sima-image-row") && figureHTML.contains("行业增速") && figureHTML.components(separatedBy:"data:image/svg+xml;base64,").count == 4,"Portable HTML contains three embedded figures and caption")
        command("view.source")
        guard let plain = tab.plain else { throw Failure("source pane not mounted") }
        plain.text.insertText("\n原文修改 🧊",replacementRange:NSRange(location:plain.text.string.utf16.count,length:0))
        command("view.source")
        await settle()
        try check(r.text.string.hasSuffix("原文修改 🧊") && !tab.sourceMode && media().count == 3,"Switch source and rich mode without dropping data")
        await settle(1300)
        try check(try String(contentsOf:url(name),encoding:.utf8) == r.text.string && !tab.dirty,"Debounced native autosave")
        let saved = r.text.string
        command("view.focus")
        command("view.typewriter")
        command("view.typewriter")
        command("view.focus")
        follow("另一页",wiki:true)
        await settle()
        try check(active?.path == "另一页.md" && tabs.count == 1,"Wiki link opens in the current tab")
        command("navigate.back")
        await settle()
        try check(active?.text == saved && active?.rich?.blocks.filter{$0.imageRow != nil}.count == 3,"Back restores saved row")
        open("表格.csv",newTab:true)
        await settle(200)
        try check(active?.plain?.text.string == csv,"CSV native preview keeps source")
        open("原文.json",newTab:true)
        await settle(200)
        try check(active?.plain?.text.string == json,"JSON native preview keeps source")
        open("b.svg",newTab:true)
        await settle(300)
        try check(active?.plain?.subviews.contains{$0 is ImageReaderView} == true,"Standalone SVG preview")
        open(name,newTab:true)
        command("pin")
        persist()
        choose(root)
        await settle(300)
        try check(tabs.count == 4 && active?.path == name && active?.pinned == true && active?.text == saved,"Pinned tabs and session restored")
        guard let current = active, let editor = current.rich else { throw Failure("missing restored editor") }
        editor.focusText(at:editor.storage.length)
        editor.replace(NSRange(location:editor.storage.length,length:0),with:"\n\n/h2")
        await settle()
        try check(slash.visible,"Slash picker opened in the live host")
        chooseSlash("paragraph.h2")
        try check(!slash.visible && !editor.text.string.hasSuffix("/h2"),"Slash token consumed")
        command("file.save")
        try Data("base".utf8).write(to:url("conflict.md"))
        let store = try DocumentStore(workspace:workspace,path:"conflict.md")
        try Data("external".utf8).write(to:url("conflict.md"))
        let conflict = try store.save("mine")
        let recovery = try workspace.call("recovery",["path":"conflict.md"]) as? [JSONObject]
        try check(conflict?["conflict"] as? Bool == true && recovery?.first?["text"] as? String == "mine","Disk conflict retains a recovery draft")
        try check(try String(contentsOf:url("conflict.md"),encoding:.utf8) == "external","Disk conflict leaves external bytes intact")
        if ProcessInfo.processInfo.environment["SIMAQ_TEST_ARTICLE"] == "1" {
            let renderer = ArticleRenderer(resources:resources)
            let sample = figures.text + "\n\n$$x^2 + y^2$$\n\n" + String(repeating:"\u{60}",count:3) + "mermaid\ngraph LR\nA-->B\n" + String(repeating:"\u{60}",count:3)
            var output:Result<Any,Error>?
            renderer.render(text:sample,path:name,folder:"attachments",wechat:false){output = $0}
            for _ in 0..<100 where output == nil { await settle(100) }
            let html = try output?.get() as? String ?? ""
            let full = try AssetHandler.embedImages(figures.insert(into:html),workspace:workspace)
            try check(full.contains("sima-image-row") && full.contains("行业增速") && full.contains("mjx-container") && full.contains("<svg"),"HTML engine + MathJax + figure export")
            try check(!full.contains("fy-img:") && !full.contains("SQFigure"),"No image metadata leak")
            try check(full.contains("sima-diagram") && !full.contains("sima-mermaid-source"),"Mermaid emitted SVG instead of a code block")
        }
    }
}

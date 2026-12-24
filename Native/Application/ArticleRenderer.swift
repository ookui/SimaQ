import AppKit
import WebKit

/// The HTML engine is created only for document output. It has no script
/// message handlers and never owns or edits a live note.
@MainActor final class ArticleRenderer: NSObject, WKNavigationDelegate {
    private let page: URL
    private let web: WKWebView
    private var request = [String:Any]()
    private var completion: ((Result<Any,Error>)->Void)?
    init(resources: URL) {
        page = resources.appendingPathComponent("Web/article.html")
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        web = WKWebView(frame:NSRect(x:0,y:0,width:900,height:1100), configuration:config)
        super.init()
        web.navigationDelegate = self
    }
    func render(text:String, path:String, folder:String, wechat:Bool,
                completion:@escaping(Result<Any,Error>)->Void) {
        self.completion = completion
        request = ["source":text,"note":path,"folder":folder,"wechat":wechat]
        web.loadFileURL(page,allowingReadAccessTo:page.deletingLastPathComponent())
    }
    private func finish(_ result:Result<Any,Error>) {
        let callback = completion
        completion = nil
        callback?(result)
    }
    func webView(_ webView:WKWebView,didFail navigation:WKNavigation!,withError error:Error) { finish(.failure(error)) }
    func webView(_ webView:WKWebView,didFailProvisionalNavigation navigation:WKNavigation!,withError error:Error) { finish(.failure(error)) }
    func webViewWebContentProcessDidTerminate(_ webView:WKWebView) { finish(.failure(SQError.message("排版进程退出。"))) }
    func webView(_ webView:WKWebView,didFinish navigation:WKNavigation!) {
        let script = """
            window.assetURL = p => 'simaq-asset://workspace/' + p.split('/').map(encodeURIComponent).join('/');
            window.SimaSettings = {imageFolder:()=>folder};
            if (wechat) return SimaWeChatArticle.format(source,note);
            return await SimaRender.exportWithDiagrams(source,{path:note});
            """
        web.callAsyncJavaScript(script,arguments:request,in:nil,in:.page) { [weak self] in self?.finish($0) }
    }
}

/// The same Markdown photo records feed the native layout and the static
/// print layout. Substitute unique plain-text anchors before Markdown parsing
/// so comments in fenced code or other prose cannot create a figure.
@MainActor struct ArticleImages {
    let text: String
    var replacements = [(String,String)]()
    private static func escape(_ text:String) -> String {
        text.replacingOccurrences(of:"&",with:"&amp;").replacingOccurrences(of:"<",with:"&lt;")
            .replacingOccurrences(of:">",with:"&gt;").replacingOccurrences(of:"\"",with:"&quot;")
    }
    init(_ body:String,model:EditorModel,path:String,chat:Bool) {
        let original = body as NSString
        let value = NSMutableString(string:body)
        let attributed = NSAttributedString(string:body)
        var groups = [[(NSRange,NativeMediaSource)]]()
        var covered = 0
        for match in NativeNoteBlock.records.matches(in:body,range:NSRange(location:0,length:original.length)) {
            guard match.range.location >= covered else { continue }
            let range:NSRange
            if match.range(at:3).location != NSNotFound { range = match.range }
            else if match.range(at:6).location != NSNotFound,
                    let svg = NativeSVGBlock.range(in:body,storage:attributed,prefix:match.range) { range = svg }
            else { continue }
            covered = NSMaxRange(range)
            let image = NativeMediaSource(original.substring(with:range))
            guard !image.isVideo, image.inlineSVG || image.src != nil else { continue }
            if let id = image.metadata.row, let last = groups.last?.last, last.1.metadata.row == id,
               (1...2).contains(range.location-NSMaxRange(last.0)),
               ["\n","\r\n","\r"].contains(original.substring(with:NSRange(location:NSMaxRange(last.0),length:range.location-NSMaxRange(last.0)))) {
                groups[groups.count-1].append((range,image))
            } else { groups.append([(range,image)]) }
        }
        for group in groups.reversed() {
            let token = "SQFigure"+UUID().uuidString.replacingOccurrences(of:"-",with:"")
            var items = [String]()
            for (_,image) in group {
                let label = image.metadata.singleLine
                if chat {
                    let markdown = image.inlineSVG ? "〔SVG 图片〕" : image.content
                    items.append(markdown + (label.isEmpty ? "" : "\n"+label))
                    continue
                }
                let link:String
                let url = try? image.resolve(in:model,path:path)
                var svg: Data?
                if image.inlineSVG { svg = Data(image.content.utf8) }
                else if image.height != nil, image.declaresSVG {
                    if let url, url.isFileURL { svg = try? Data(contentsOf:url,options:.mappedIfSafe) }
                    else if let src = image.src { svg = NotePaste.WebImage(dataURL:src)?.data }
                }
                if let svg, let safe = try? NativeMediaSVG.presentationData(svg,stretch:image.height != nil) {
                    link = "data:image/svg+xml;base64,"+safe.base64EncodedString()
                } else if let url {
                    if url.isFileURL, let key = try? model.documentKey(for:url) {
                        var parts = URLComponents()
                        parts.scheme = "simaq-asset"
                        parts.host = "workspace"
                        parts.path = "/"+key
                        link = parts.string ?? ""
                    } else { link = ["http","https"].contains(url.scheme) ? url.absoluteString : "" }
                } else if let src = image.src, src.lowercased().hasPrefix("data:image/") { link = src }
                else { link = "" }
                let single = group.count == 1
                let align = ["right","left","center"].contains(image.alignment ?? "") ? image.alignment! : "left"
                let imageStyle = image.exportImageStyle(single:single)
                let weight = min(1e6,max(0.000001,image.metadata.weight))
                let caption = label.isEmpty ? "" : "<figcaption style=\"margin-top:5px;font-size:0.9em;text-align:center\">\(Self.escape(label))</figcaption>"
                let img = "<img src=\"\(Self.escape(link))\" alt=\"\(Self.escape(image.title))\" style=\"\(imageStyle)\">"
                let placement = single ? "text-align:\(align)" : "flex:\(weight) 1 0;min-width:0;text-align:center"
                items.append("<figure style=\"margin:0;\(placement)\"><div>\(img)</div>\(caption)</figure>")
            }
            guard let first = group.first, let last = group.last else { continue }
            let range = NSUnionRange(first.0,last.0)
            if chat { value.replaceCharacters(in:range,with:items.joined(separator:"\n\n")) }
            else {
                let row = items.count == 1 ? items[0] :
                    "<div class=\"sima-image-row\" style=\"display:flex;gap:14px;align-items:flex-start;break-inside:avoid\">\(items.joined())</div>"
                replacements.append((token,row))
                value.replaceCharacters(in:range,with:"\n\n"+token+"\n\n")
            }
        }
        text = value as String
    }
    func insert(into html:String) -> String {
        var result = html
        for (token,group) in replacements {
            let para = "<p>"+token+"</p>"
            result = result.replacingOccurrences(of:result.contains(para) ? para : token,with:group)
        }
        return result
    }
}

extension Host {
    func export(_ tab:DocumentTab,id:String) {
        if let reader = tab.reader { reader.action("print",payload:[:]); return }
        guard !tab.composing, tab.rich?.commitPendingEdits() != false, let text = tab.text, let root = workspace.root else { return }
        guard renderer == nil else { notify("正在排版，请稍候。"); return }
        let path = tab.path
        let chat = id == "file.wechatDraft"
        let model = tab.rich?.model ?? EditorModel()
        let images = ArticleImages(tab.markdown ? text : "",model:model,path:path,chat:chat)
        let render = ArticleRenderer(resources:resources)
        renderer = render
        notify("正在排版…")
        render.render(text:images.text,path:path,folder:settings.imageFolder(for:path),wechat:chat) { [weak self,weak render] result in
            guard let self, let render, self.renderer === render, self.workspace.root == root else { return }
            self.renderer = nil
            do {
                let rendered = try result.get()
                if chat, let item = rendered as? JSONObject, let title = item["title"] as? String,
                   let body = item["html"] as? String, let plain = item["plainText"] as? String {
                    try WeChatDraftWindow.present(title:title,html:body,plainText:plain,missingImageCount:(item["missingImages"] as? [Any])?.count ?? 0)
                    self.notify("微信草稿已生成")
                    return
                }
                guard var html = rendered as? String else { throw SQError.message("未收到排版结果。") }
                if tab.markdown { html = try AssetHandler.embedImages(images.insert(into:html),workspace:self.workspace) }
                else {
                    let escaped = text.replacingOccurrences(of:"&",with:"&amp;").replacingOccurrences(of:"<",with:"&lt;").replacingOccurrences(of:">",with:"&gt;")
                    html = "<!doctype html><meta charset=utf-8><pre style=\"white-space:pre-wrap\">"+escaped+"</pre>"
                }
                if id == "view.article" {
                    let preview = NSPanel(contentRect:NSRect(x:0,y:0,width:940,height:760),
                        styleMask:[.titled,.closable,.resizable,.utilityWindow],backing:.buffered,defer:false)
                    preview.title = "完整排版预览 — "+path
                    let config = WKWebViewConfiguration()
                    config.defaultWebpagePreferences.allowsContentJavaScript = false
                    let web = WKWebView(frame:preview.contentView!.bounds,configuration:config)
                    preview.contentView = web
                    web.loadHTMLString(html,baseURL:nil)
                    preview.center()
                    self.window.addChildWindow(preview,ordered:.above)
                    preview.makeKeyAndOrderFront(nil)
                    self.notify("排版完成")
                    return
                }
                var destination: URL?
                if id != "file.print" {
                    let save = NSSavePanel()
                    let asHTML = id == "file.exportHTML"
                    save.allowedContentTypes = [asHTML ? .html : .pdf]
                    save.nameFieldStringValue = ((path as NSString).lastPathComponent as NSString).deletingPathExtension + (asHTML ? ".html" : ".pdf")
                    guard save.runModal() == .OK, let url = save.url else { return }
                    destination = url
                    if asHTML {
                        try html.write(to:url,atomically:true,encoding:.utf8)
                        self.notify("已导出 "+url.lastPathComponent)
                        return
                    }
                }
                self.exporter = self.exporter ?? DocumentExporter(window:self.window)
                self.exporter?.begin(html:html,base:nil,destination:destination,printOnly:id == "file.print") { [weak self] result in
                    if case .failure(let error) = result { self?.alert(error.localizedDescription) }
                    else { self?.notify("排版完成") }
                }
            } catch { self.alert(error.localizedDescription) }
        }
    }
}

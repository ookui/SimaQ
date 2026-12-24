import AppKit
import SwiftUI

extension WritingMaterial {
    /// Part of the prompt contract with this host's configured writing tools.
    static let marker = "⟦SimaQ⟧"
    init(text: String, range: NSRange, scope: String, rewrite: Bool) {
        self.init(text: text, range: range, scope: scope, rewrite: rewrite, marker: Self.marker)
    }
}

@MainActor final class WritingPanel: NSObject, ObservableObject, NSWindowDelegate {
    let writing: WritingAssistant
    let settings: NativeSettings
    private var window: NSPanel?
    private var apply: ((String) -> Bool)?
    private var source = ""
    private var range = NSRange()
    private(set) var rewrite = false
    @Published var prompt = ""
    @Published var answer = ""
    @Published var status = ""
    @Published var scope = "nearby" { didSet { updateMaterial() } }
    @Published private(set) var material = WritingMaterial(text: "", range: NSRange(), scope: "none", rewrite: false)
    @Published private var request = EditorWritingRequest()
    var requestID: String? { request.current?.uuidString }
    @Published var preview = false
    @Published var tools = [String:Bool]()
    var isVisible: Bool { window != nil }
    var busy: Bool { requestID != nil }

    init(writing: WritingAssistant, settings: NativeSettings) {
        self.writing = writing
        self.settings = settings
    }

    func local(_ hans: String, _ en: String, _ hant: String) -> String {
        switch settings.language {
        case "en": return en
        case "zh-Hant": return hant
        default: return hans
        }
    }
    var provider: String { settings.string("writingProvider") }
    var limit: String {
        if rewrite && material.selection.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return local("请先选择要修改的文字。", "Select the passage to rewrite.", "請先選擇要修改的文字。")
        }
        if prompt.utf16.count > 8000 { return local("写作要求超过 8,000 字符。","Use up to 8,000 characters for instructions.","寫作要求超過 8,000 字元。") }
        if material.selection.utf16.count > 60000 { return local("选区超过 60,000 字符。","Select up to 60,000 characters.","選取內容超過 60,000 字元。") }
        if material.before.utf16.count + material.after.utf16.count + WritingMaterial.marker.utf16.count > 100000 {
            return local("正文过长，请改选附近段落或无上下文。","Article too long. Choose nearby paragraphs or no context.","正文過長，請改選附近段落或無上下文。")
        }
        return ""
    }

    func show(parent: NSWindow, text: String, selection: NSRange, rewrite: Bool, apply: @escaping (String) -> Bool) {
        if let window { window.makeKeyAndOrderFront(nil); return }
        guard selection.location >= 0, selection.location <= text.utf16.count, selection.length >= 0,
              selection.length <= text.utf16.count - selection.location else { return }
        self.apply = apply
        source = text
        range = selection
        self.rewrite = rewrite
        prompt = ""
        status = ""
        answer = ""
        scope = "nearby"
        preview = rewrite
        tools = writing.availability()
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 635, height: 558),
                            styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        panel.title = settings.localized(rewrite ? "AI 修改" : "AI 写作")
        panel.minSize = NSSize(width: 560, height: 440)
        panel.isReleasedWhenClosed = false
        panel.contentView = NSHostingView(rootView: WritingSheet(model: self, settings: settings))
        panel.delegate = self
        panel.appearance = settings.appearance
        window = panel
        parent.beginSheet(panel) { [weak self, weak panel] _ in
            if let panel, self?.window === panel { self?.close() }
        }
    }

    private func updateMaterial() {
        material = WritingMaterial(text: source, range: range, scope: scope, rewrite: rewrite)
    }
    func generate() {
        let instruction = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !busy, !instruction.isEmpty, limit.isEmpty, window != nil else { return }
        let token = request.begin()
        let id = token.uuidString
        let args: JSONObject = ["id":id,"provider":provider,"mode":rewrite ? "rewrite" : "insert",
                                "instruction":instruction,"selection":material.selection,"scope":scope,"context":material.context]
        status = local("正在生成…","Generating…","正在產生…")
        writing.generate(args, language: settings.language) { [weak self] result in
            guard let self, self.request.finish(token) else { return }
            self.tools = self.writing.availability()
            switch result {
            case .success(let value):
                self.answer = value as? String ?? ""
                self.status = ""
            case .failure(let error):
                self.status = error.localizedDescription
            }
        }
    }
    func confirm() {
        guard !busy, !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        if apply?(material.replacingSelection(with: answer)) == true { close() }
        else {
            status = local("原文已变化，未写入。可以复制生成结果。","The note changed. Copy the result to keep it.","原文已變更，未寫入。可以複製結果。")
        }
    }
    func cancel() {
        guard let id = requestID else { return }
        request.cancel()
        _ = writing.cancel(id)
        status = local("已停止生成。","Generation stopped.","已停止產生。")
    }
    func close() {
        cancel()
        guard let panel = window else { return }
        window = nil
        apply = nil
        panel.sheetParent?.endSheet(panel)
        panel.orderOut(nil)
        panel.contentView = nil
        source = ""
        range = NSRange()
        answer = ""
        prompt = ""
        updateMaterial()
    }
    func windowWillClose(_ notification: Notification) { close() }
}

private struct WritingSheet: View {
    @ObservedObject var model: WritingPanel
    @ObservedObject var settings: NativeSettings
    @FocusState private var promptFocused: Bool
    private func tr(_ hans: String, _ en: String, _ hant: String) -> String { model.local(hans,en,hant) }

    private var shortcuts: [(String,String)] {
        if model.rewrite {
            return [
                (tr("润色","Polish","潤飾"),tr("保留原意和事实，改善行文和逻辑。","Improve clarity and flow while preserving meaning and facts.","保留原意和事實，改善行文和邏輯。")),
                (tr("精简","Shorten","精簡"),tr("删掉重复表达，保留关键数据和限定条件。","Remove repetition. Keep important data and qualifications.","刪除重複表達，保留關鍵數據和限定條件。")),
                (tr("扩写","Expand","擴寫"),tr("把推理过程写清楚，不增加未经证实的事实。","Explain the reasoning in more detail without unsupported claims.","把推理過程寫清楚，不增加未經證實的事實。")),
                (tr("纠错","Proofread","校對"),tr("只修正错别字、语法和标点。","Correct spelling, grammar and punctuation only.","只修正錯別字、文法和標點。"))
            ]
        }
        return [
            (tr("续写","Continue","續寫"),tr("沿用前文的语言和风格，续写下一段。","Continue with one paragraph in the same language and style.","沿用前文的語言和風格，續寫下一段。")),
            (tr("提炼要点","Summarize","提煉要點"),tr("用简洁的列表归纳上下文中的关键事实和结论。","Summarize the key facts and conclusions in a concise list.","用簡潔的清單歸納上下文中的關鍵事實和結論。")),
            (tr("列提纲","Outline","列大綱"),tr("根据已有内容列出后续写作提纲。","Outline the remaining sections based on the existing text.","根據已有內容列出後續寫作大綱。"))
        ]
    }
    private var controls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 16) {
                Picker(tr("上下文","Context","上下文"), selection: $model.scope) {
                    Text(tr("附近段落","Nearby paragraphs","附近段落")).tag("nearby")
                    Text(tr("整篇正文","Entire article","整篇正文")).tag("article")
                    Text(tr("无上下文","No context","無上下文")).tag("none")
                }
                Picker(settings.localized("写作服务"), selection: Binding(get: { model.provider }, set: { settings.set("writingProvider",$0) })) {
                    Text("Codex").tag("codex")
                    Text("Gemini").tag("gemini")
                    Text("Claude").tag("claude")
                }
            }
            if model.tools[model.provider] == false {
                Text(tr("未检测到命令行工具，可在「设置 → AI 写作」查看安装说明。","Tool unavailable. See Settings → AI Writing for setup.","未偵測到命令列工具，可在「設定 → AI 寫作」查看安裝說明。"))
                    .foregroundStyle(.orange).font(.callout)
            }
            if !model.material.context.isEmpty || model.rewrite {
                let count = model.material.before.utf16.count + model.material.selection.utf16.count + model.material.after.utf16.count
                DisclosureGroup(tr("查看将发送的笔记内容","Review note text to send","檢視將傳送的筆記內容") + " · " + count.formatted(),
                                isExpanded: $model.preview) {
                    WritingPreview(material: model.material, placeholder: tr("插入位置","Insertion point","插入位置"))
                        .frame(height: 100)
                }
            }
            Text(tr("写作要求","Instructions","寫作要求")).font(.headline)
            TextEditor(text: $model.prompt).font(.body).focused($promptFocused)
                .frame(minHeight: 60, maxHeight: 170).border(Color.secondary.opacity(0.3))
            HStack {
                ForEach(shortcuts, id: \.0) { option in
                    Button(option.0) {
                        let prior = model.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
                        if prior.isEmpty || shortcuts.contains(where: { $0.1 == prior }) { model.prompt = option.1 }
                        else if !prior.contains(option.1) { model.prompt = prior + "\n" + option.1 }
                        promptFocused = true
                    }.help(option.1)
                }
            }
        }.disabled(model.busy)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    controls
                    if !model.answer.isEmpty {
                        HStack {
                            Text(tr("生成结果","Generated text","產生的結果")).font(.headline)
                            Spacer()
                            Button(settings.localized("复制")) {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(model.answer, forType: .string)
                            }
                        }
                        TextEditor(text: $model.answer).font(.body).frame(minHeight: 144)
                            .border(Color.secondary.opacity(0.3)).disabled(model.busy)
                    }
                }.padding(2)
            }
            if !model.status.isEmpty || !model.limit.isEmpty {
                Text(model.limit.isEmpty ? model.status : model.limit).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if model.busy { ProgressView().controlSize(.small) }
                Spacer()
                Button(model.busy ? tr("停止生成","Stop","停止產生") : settings.localized("取消")) {
                    if model.busy { model.cancel() } else { model.close() }
                }.keyboardShortcut(.cancelAction)
                Button(model.answer.isEmpty ? tr("生成","Generate","產生") : tr("重新生成","Regenerate","重新產生")) { model.generate() }
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(model.busy || !model.limit.isEmpty || model.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if !model.answer.isEmpty {
                    Button(model.rewrite ? tr("替换选区","Replace","取代選取文字") : tr("插入正文","Insert","插入正文")) { model.confirm() }
                        .disabled(model.busy).buttonStyle(.borderedProminent)
                }
            }
        }.padding(20).frame(minWidth: 550, minHeight: 400)
            .onAppear { promptFocused = true }
    }
}

private struct WritingPreview: NSViewRepresentable {
    var material: WritingMaterial
    var placeholder: String
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        if let text = scroll.documentView as? NSTextView {
            text.isEditable = false
            text.textContainerInset = NSSize(width: 6, height: 6)
        }
        return scroll
    }
    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let text = scroll.documentView as? NSTextView else { return }
        let mark = material.selection.isEmpty ? placeholder : material.selection
        let value = material.before + mark + material.after
        guard text.string != value else { return }
        let range = NSRange(location: material.before.utf16.count, length: mark.utf16.count)
        let attr = NSMutableAttributedString(string: value, attributes: [.font:NSFont.systemFont(ofSize: 13), .foregroundColor:NSColor.labelColor])
        attr.addAttribute(.backgroundColor, value: NSColor.systemYellow.withAlphaComponent(0.35), range: range)
        text.textStorage?.setAttributedString(attr)
        text.scrollRangeToVisible(NSRange(location: range.location, length: 0))
    }
}

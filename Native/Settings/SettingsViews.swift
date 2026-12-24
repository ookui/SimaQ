import SwiftUI
import AppKit

// Refer to the property-wrapper type explicitly. Command Line Tools ship the
// SwiftUI 27 module without its optional State macro plug-in.
private typealias PrefState<Value> = SwiftUI.State<Value>

private extension NativeSettings {
    func choice(_ key: String) -> Binding<String> {
        Binding(get: { self.string(key) }, set: { self.set(key, $0) })
    }
    func toggle(_ key: String) -> Binding<Bool> {
        Binding(get: { self.flag(key) }, set: { self.set(key, $0) })
    }
    func speed(_ key: String) -> Binding<Double> {
        Binding(get: { (self.preferences[key] as? NSNumber)?.doubleValue ?? 1 }, set: { self.set(key, $0) })
    }
    func commandName(_ id: String) -> String {
        localized(NativeCommands.all.first(where: { $0.id == id })?.label ?? id)
    }
}

struct SettingsRoot: View {
    @ObservedObject var model: NativeSettings
    private let tabs = [
        ("general","常规","gearshape"),("appearance","外观","paintpalette"),("editor","编辑与阅读","textformat"),
        ("writing","AI 写作","sparkles"),("images","图片目录","photo"),("workspace","工作区","folder"),
        ("shortcuts","快捷键","keyboard"),("templates","模板","doc.on.doc"),("help","主题说明","questionmark.circle")
    ]

    var body: some View {
        HStack(spacing: 0) {
            List(selection: Binding<String?>(get: { model.section }, set: {
                if let id = $0, id != model.section { model.record(nil); model.status = ""; model.section = id }
            })) {
                ForEach(tabs, id: \.0) { tab in
                    Label(model.localized(tab.1), systemImage: tab.2).tag(tab.0).padding(.vertical, 4)
                }
            }.listStyle(.sidebar).frame(minWidth: 160, idealWidth: 184, maxWidth: 202)
            Divider()
            configuration.frame(minWidth: 492, maxWidth: .infinity, maxHeight: .infinity)
        }.frame(minWidth: 660, minHeight: 415)
    }

    @ViewBuilder private var configuration: some View {
        switch model.section {
        case "appearance": AppearancePreferences(model: model)
        case "editor": editor
        case "writing": WritingPreferences(model: model)
        case "images": ImagePreferences(model: model)
        case "workspace": workspace
        case "shortcuts": ShortcutPreferences(model: model)
        case "templates": templates
        case "help": help
        default: general
        }
    }
    private var general: some View {
        Form {
            Section(model.localized("常规")) {
                Picker(model.localized("菜单语言"), selection: model.choice("menuLanguage")) {
                    Text(model.localized("跟随系统")).tag("system")
                    Text("English").tag("en")
                    Text("简体中文").tag("zh-Hans")
                    Text("繁體中文").tag("zh-Hant")
                }
            }
            Section(model.localized("滚动速度")) {
                ForEach(["mouseScrollSpeed","trackpadScrollSpeed"], id: \.self) { key in
                    Picker(model.localized(key == "mouseScrollSpeed" ? "鼠标滚轮" : "触控板"), selection: model.speed(key)) {
                        ForEach([0.5,0.75,1.0,1.25,1.5,2.0,3.0], id: \.self) { n in
                            Text(n.formatted() + "×").tag(n)
                        }
                    }
                }
                Text(model.localized("立即生效并保存。1× 为系统速度；适用于侧栏、正文与预览。"))
                    .foregroundStyle(.secondary).font(.callout)
            }
        }.formStyle(.grouped)
    }
    private var editor: some View {
        Form {
            Section(model.localized("编辑与阅读")) {
                Toggle("默认折叠 YAML 元数据", isOn: model.toggle("autoHideYaml"))
                Toggle(model.commandName("view.graphJournals"), isOn: model.toggle("graphJournals"))
                Picker(model.localized("高亮颜色"), selection: model.choice("highlightColor")) {
                    ForEach(["yellow","green","blue","pink","orange","purple"], id: \.self) { key in
                        Text(model.commandName("highlight." + key)).tag(key)
                    }
                }
            }
            Section("当前文档") {
                ForEach(["view.source","view.outline","view.focus","view.typewriter","view.yaml"], id: \.self) { id in
                    Button(model.commandName(id)) { model.forward(id) }.disabled(model.isEnabled?(id) == false)
                }
            }
        }.formStyle(.grouped)
    }
    private var workspace: some View {
        Form {
            if let root = model.workspace.root {
                Section(model.localized("工作区")) {
                    Text(root.path).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                    LabeledContent(model.localized("当前日记目录")) {
                        Text(model.journal.map { $0.isEmpty ? model.localized("工作区根目录") : $0 } ?? model.localized("未设置"))
                        Button("更改…") { model.chooseFolder(journal: true) }
                    }
                }
                Section("排除目录") {
                    ForEach(model.excluded, id: \.self) { path in
                        LabeledContent(path) { Button("移除") { model.includeFolder(path) } }
                    }
                    if model.excluded.isEmpty { Text("当前工作区没有排除目录。").foregroundStyle(.secondary) }
                    Button("添加子目录…") { model.chooseFolder(journal: false) }
                }
            } else {
                Text("请先打开资料库。")
                Button(model.commandName("file.openFolder")) { model.forward("file.openFolder") }
            }
        }.formStyle(.grouped)
    }
    private var templates: some View {
        Form {
            Section("本地 Markdown 模板") {
                Text("模板是 .md 文件，支持日期、标题、光标位置和自定义变量。\n{{date}}、{{date:YYYY-MM-DD HH:mm}}、{{title}}、{{cursor}}")
                    .foregroundStyle(.secondary).textSelection(.enabled)
                Button("打开模板目录") { NSWorkspace.shared.open(model.data.directory.appendingPathComponent("Templates")) }
                ForEach(["template.create","template.insert"], id: \.self) { id in
                    Button(model.commandName(id)) { model.forward(id) }.disabled(model.isEnabled?(id) == false)
                }
            }
        }.formStyle(.grouped)
    }
    private var help: some View {
        Form {
            Section("原生编辑器的主题设置") {
                Text("可以导入旧版主题。原生界面读取 CSS 变量，依次应用主题、字号和颜色、用户 CSS。\n网页选择器、动画和外部资源不在原生控件中执行。")
                Text("字号和长度支持 px、em 和 rem。\n颜色支持十六进制、rgb、rgba 及 Display P3。")
                Text(":root {\n  --font-size: 16px;\n  --table-font-size: 13px;\n  --sidebar-font-size: 14px;\n  --h2-color: #426b59;\n  --search-hit: #ffe0a0;\n}")
                    .font(.system(.body, design: .monospaced)).textSelection(.enabled)
            }
        }.formStyle(.grouped)
    }
}

private struct AppearancePreferences: View {
    @ObservedObject var model: NativeSettings
    @PrefState private var typography: [String:String] = [:]
    @PrefState private var css = ""
    @PrefState private var pending = false

    private static let main = [
        ("fontFamily","正文字体"), ("fontSize","正文字号"), ("bodyColor","正文颜色"), ("bodyWeight","正文字重"),
        ("contentWidth","正文宽度"), ("lineHeight","行距"), ("paragraphBefore","段前间距"), ("paragraphAfter","段后间距"),
        ("sidebarFont","侧栏字体"), ("sidebarFontSize","侧栏字号"), ("tabFontSize","标签字号")
    ]
    private static let table = [
        ("tableFont","表体字体"), ("tableFontSize","表体字号"), ("tableColor","表体颜色"), ("tableBackground","表体底色"),
        ("tableHeaderFont","表头字体"), ("tableHeaderSize","表头字号"), ("tableHeaderColor","表头颜色"),
        ("tableHeaderBackground","表头底色"), ("tableHeaderWeight","表头字重"), ("tableBorder","边线颜色"),
        ("tablePadding","单元格内边距")
    ]
    private static let extras = [
        ("yamlKey","YAML 键"), ("yamlValue","YAML 值"), ("yamlComment","YAML 注释"), ("linkColor","链接"),
        ("selectionColor","文本选区"), ("focusColor","焦点边框"), ("searchHit","搜索命中"),
        ("searchCurrent","当前搜索命中"), ("searchRow","选中结果行"), ("countColor","命中计数")
    ]
    private static let heading = [("Font","字体"),("Size","字号"),("Weight","字重"),("Color","颜色"),("Before","上间距"),("After","下间距")]

    private func read() {
        typography = (model.preferences["typography"] as? JSONObject ?? [:]).mapValues { String(describing:$0) }
        css = model.string("userCSS")
        pending = false
    }
    private func apply() {
        guard pending else { return }
        if model.update(["typography":typography.filter { !$0.value.isEmpty }, "userCSS":css]) { pending = false }
    }
    private func fields(_ rows: [(String,String)], prefix: String = "") -> some View {
        ForEach(rows, id: \.0) { row in
            let key = prefix + row.0
            TextField(row.1, text: Binding(get: { typography[key] ?? "" }, set: { typography[key] = $0; pending = true }),
                      prompt: Text("--" + NativeTheme.variable(for: key)))
                .multilineTextAlignment(.trailing).onSubmit { apply() }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section("外观与主题") {
                    Picker(model.localized("外观"), selection: model.choice("appearance")) {
                        Text(model.localized("跟随系统")).tag("system")
                        Text("浅色").tag("light")
                        Text("深色").tag("dark")
                    }
                    ForEach(["lightTheme","darkTheme"], id: \.self) { key in
                        Picker(key == "lightTheme" ? "浅色主题" : "深色主题", selection: model.choice(key)) {
                            ForEach(model.themes, id: \.self) { name in Text(name).tag(name) }
                        }
                    }
                    HStack {
                        Button("导入 CSS…") { model.importTheme() }
                        Button("打开主题目录") { NSWorkspace.shared.open(model.data.directory.appendingPathComponent("Themes")) }
                        Button("重新载入") { model.reloadThemes() }
                    }
                }
                Section("字号与阅读区域") { fields(Self.main) }
                Section("标题") {
                    ForEach(1...6, id: \.self) { n in
                        DisclosureGroup("H\(n)") { fields(Self.heading, prefix: "h\(n)") }
                    }
                }
                Section("表格") { fields(Self.table) }
                Section("元数据、链接与搜索") { fields(Self.extras) }
                Section("用户 CSS 覆盖") {
                    TextEditor(text: Binding(get: { css }, set: { css = $0; pending = true }))
                        .font(.system(.body, design: .monospaced)).frame(minHeight: 130)
                }
            }.formStyle(.grouped)
            Divider()
            HStack {
                Button("恢复默认外观") { model.resetAppearance(); read() }
                Spacer()
                Text("留空沿用主题").foregroundStyle(.secondary).font(.callout)
                Button("应用样式") { apply() }.disabled(!pending).buttonStyle(.borderedProminent)
            }.padding()
        }.onAppear(perform: read).onDisappear(perform: apply)
    }
}

private struct ImagePreferences: View {
    @ObservedObject var model: NativeSettings
    @PrefState private var base = "relative"
    @PrefState private var folder = ""
    @PrefState private var result = ""

    var body: some View {
        Form {
            Section("Markdown 图片目录") {
                Picker("基准目录", selection: $base) {
                    Text("Markdown 文件所在目录").tag("relative")
                    Text("当前工作区根目录").tag("root")
                }
                TextField("图片子目录", text: $folder).onSubmit { save() }
                Text("可填写 images 或 $" + "{filename}.assets，$" + "{filename} 代表当前笔记名。")
                    .font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                Button("保存图片设置") { save() }
                if !result.isEmpty { Text(result).font(.callout).foregroundStyle(.secondary) }
            }
        }.formStyle(.grouped).onAppear {
            folder = model.string("attachmentFolder")
            base = model.string("attachmentPath")
        }
    }
    private func save() {
        do {
            let path = try NativeSettings.validFolder(folder)
            if model.update(["attachmentPath":base,"attachmentFolder":path]) {
                folder = path
                result = "已保存。"
            }
        } catch { result = error.localizedDescription }
    }
}

private struct WritingPreferences: View {
    @ObservedObject var model: NativeSettings
    @PrefState private var available = [String: Bool]()
    private static let clients = [
        ("codex","Codex CLI · ChatGPT / Codex","https://developers.openai.com/codex/cli/"),
        ("gemini","Gemini CLI / Gemini.app","https://geminicli.com/docs/get-started/installation/"),
        ("claude","Claude Code CLI","https://code.claude.com/docs/en/quickstart")
    ]

    var body: some View {
        Form {
            Section(model.localized("AI 写作")) {
                Picker(model.localized("写作服务"), selection: model.choice("writingProvider")) {
                    ForEach(Self.clients, id: \.0) { c in Text(model.commandName("ai.provider." + c.0)).tag(c.0) }
                }
                Text(model.localized("菜单和写作框共用此选择。调用失败时不会切换服务。"))
                    .foregroundStyle(.secondary).font(.callout)
            }
            Section(model.localized("命令行工具")) {
                Text(model.localized("检测只检查工具是否存在。首次使用前，请登录相应服务。")).foregroundStyle(.secondary).font(.callout)
                ForEach(Self.clients, id: \.0) { c in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(c.1)
                            Text(model.localized(available[c.0] == true ? "已检测到" : "未检测到"))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if available[c.0] == true { Button(model.localized("复制登录命令")) { copy(c.0) } }
                        Button(model.localized("安装说明")) { if let url = URL(string: c.2) { NSWorkspace.shared.open(url) } }
                    }
                }
                Button(model.localized("重新检测")) { available = model.writing.availability() }
                if !model.status.isEmpty { Text(model.status).font(.callout) }
            }
        }.formStyle(.grouped).onAppear { available = model.writing.availability() }
    }
    private func copy(_ provider: String) {
        guard let text = model.writing.loginCommand(provider) else { available = model.writing.availability(); return }
        NSPasteboard.general.clearContents()
        if NSPasteboard.general.setString(text, forType: .string) {
            model.status = model.localized("已复制。请在终端粘贴并运行，按提示登录。")
        }
    }
}

private struct ShortcutPreferences: View {
    @ObservedObject var model: NativeSettings
    @PrefState private var query = ""

    var body: some View {
        let prefs = model.bindings
        let rows = NativeCommands.all.filter {
            query.isEmpty || (model.localized($0.label) + " " + $0.id + " " + model.localized($0.group) + " " + $0.label)
                .localizedCaseInsensitiveContains(query)
        }
        VStack(alignment: .leading, spacing: 10) {
            TextField("搜索命令名称、ID 或菜单", text: $query).textFieldStyle(.roundedBorder)
            HStack {
                Button("恢复默认") { model.set("bindings",[String:String]()); model.status = "已恢复默认快捷键。" }
                Button("导入 JSON…") { model.importBindings() }
                Button("导出 JSON…") { model.exportBindings() }
            }
            Text(model.status).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            List(rows, id: \.id) { c in
                HStack {
                    VStack(alignment: .leading) {
                        Text(model.localized(c.label))
                        Text(model.localized(c.group) + " · " + c.id).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    let key = prefs[c.id] ?? c.key
                    Button(model.recording == c.id ? "请按键…" : key.isEmpty ? "录制快捷键" : key) { model.record(c.id) }
                    Button { model.record(nil); model.bind(c.id, to: "") } label: { Image(systemName: "xmark.circle") }
                        .help("清除快捷键").disabled(key.isEmpty)
                }.padding(.vertical, 3)
            }.buttonStyle(.borderless).listStyle(.inset)
        }.padding(20)
    }
}

struct CommandPalette: View {
    @ObservedObject var model: NativeSettings
    @PrefState private var query = ""
    @PrefState private var selected = 0
    @FocusState private var focused: Bool
    @PrefState private var keys: Any?

    private var matches: [NativeCommands.Command] {
        NativeCommands.all.filter {
            guard model.isEnabled?($0.id) != false else { return false }
            return query.isEmpty || (model.localized($0.label) + " " + $0.id + " " + model.localized($0.group) + " " + $0.label)
                .localizedCaseInsensitiveContains(query)
        }
    }
    var body: some View {
        let rows = matches
        let prefs = model.bindings
        VStack(spacing: 0) {
            TextField(model.localized("输入命令名称…"), text: $query)
                .textFieldStyle(.plain).font(.title3).focused($focused)
                .padding(.leading, 78).padding(.trailing, 14).frame(height: 50)
                .onSubmit { if rows.indices.contains(selected) { model.forward(rows[selected].id) } }
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        if rows.isEmpty { Text(model.localized("没有匹配的命令。")).foregroundStyle(.secondary).padding(24) }
                        ForEach(rows.indices, id: \.self) { i in
                            let c = rows[i]
                            Button { model.forward(c.id) } label: {
                                HStack {
                                    Text(model.localized(c.label))
                                    Text(model.localized(c.group)).font(.callout).opacity(0.7)
                                    Spacer()
                                    Text(prefs[c.id] ?? c.key).font(.callout).monospaced()
                                }.padding(.horizontal, 10).frame(height: 30)
                                    .foregroundStyle(selected == i ? Color.white : Color.primary)
                                    .background(selected == i ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                                    .contentShape(Rectangle())
                            }.buttonStyle(.plain).id(i)
                        }
                    }.padding(7)
                }.onChange(of: selected) { i in proxy.scrollTo(i) }
                    .onChange(of: query) { _ in selected = 0; proxy.scrollTo(0) }
            }
        }.frame(width: 540, height: 408)
        .onAppear {
            focused = true
            keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                guard model.isPalette(event.window), (event.window?.firstResponder as? NSTextView)?.hasMarkedText() != true else {
                    return event
                }
                if event.keyCode == 53 { event.window?.close(); return nil }
                if event.keyCode == 125 || event.keyCode == 126 {
                    let n = max(matches.count, 1)
                    selected = (selected + (event.keyCode == 125 ? 1 : -1) + n) % n
                    return nil
                }
                return event
            }
        }.onDisappear { if let keys { NSEvent.removeMonitor(keys); self.keys = nil } }
    }
}

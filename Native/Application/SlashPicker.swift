import AppKit

extension SlashCommands {
    private static func item(_ id: String, _ key: String, _ icon: String?, _ aliases: String) -> Item {
        let title = id == "ai.write" ? "AI 写作" : NativeCommands.all.first { $0.id == id }?.label ?? key
        return Item(id, key, icon, aliases, label: title, alternateLabels: [
            NativeCommands.translate(title, "zh-Hant"), NativeCommands.translate(title, "en")
        ])
    }

    static let items: [Item] = [
        item("ai.write","ai","sparkles","write writing 写作 寫作 续写 續寫 改写 改寫 xz xx gx"),
        item("template.insert","temp","doc.on.doc","template 模板 範本 mb fb crmb")
    ] + editorItems(item)

    static func matches(_ query: String) -> [Item] { matches(query, in: items) }
}

extension SlashPicker {
    convenience init(language: String = "zh-Hans") {
        self.init(items: SlashCommands.items, translate: NativeCommands.translate, bodyStart: { $0.frontLength })
        self.language = language
    }
}

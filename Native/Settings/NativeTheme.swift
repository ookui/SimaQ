import AppKit

/// Resolve the public SimaQ CSS tokens once per theme change. AppKit never
/// executes a style sheet or follows a URL, even for user-imported themes.
final class NativeTheme {
    static var current = NativeTheme()
    private let values: [String: String]
    let isTana: Bool
    let isDark: Bool
    private var colors: [String: NSColor] = [:]
    private var fonts: [String: NSFont] = [:]
    private var sizes: [String: CGFloat] = [:]

    init(css: String = "", typography: [String: Any] = [:], userCSS: String = "") {
        var properties = Self.declarations(css)
        for (key, value) in typography {
            let text = String(describing: value).trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { properties[Self.variable(for: key)] = text }
        }
        properties.merge(Self.declarations(userCSS)) { _, next in next }
        isTana = properties["tana-paper"] != nil && properties["tana-ink"] != nil
        if isTana {
            // Some of the original Tana styles are selectors rather than CSS
            // variables. Keep the aliases live when a user overrides a token.
            let darkPalette = properties["tana-node"] != nil
            let aliases = [
                "tab-font": "var(--tana-sans)",
                "yaml-font": "var(--monospace)", "yaml-font-size": ".91rem",
                "code-bg": darkPalette ? "#302b27" : "var(--tana-mom-bg)",
                "code-color": darkPalette ? "#bfa68c" : "var(--tana-mom)",
                "code-block-bg": "var(--surface)",
                "quote-color": darkPalette ? "#aaa5b3" : "var(--tana-ink)",
                "quote-bg": darkPalette ? "#242329" : "var(--tana-investlog-bg)",
                "quote-border": darkPalette ? "#7d778d" : "var(--tana-investlog)",
                "table-stripe": darkPalette ? "#1e2025" : "var(--tana-surface)",
                "mark-color": darkPalette ? "#acd1ba" : "var(--tana-person)",
                "mark-bg": "var(--tana-mark)",
                "bullet": darkPalette ? "var(--tana-node)" : "var(--tana-investlog)",
                "link-hover": darkPalette ? "#a1b8c1" : "var(--tana-books)",
                "link-hover-bg": darkPalette ? "#23343e" : "var(--tana-books-bg)",
                "anchor-bg": darkPalette ? "var(--tana-tag-bg)" : "var(--tana-investlog-bg)"
            ]
            properties.merge(aliases) { existing, _ in existing }
            if darkPalette {
                properties.merge(["strong-color":"#b1b7bc", "task-border":"#616772", "task-bg":"#303138",
                                  "task-checked":"#28404a", "task-tick":"#a2bdc5"]) { existing, _ in existing }
            }
        }
        // Limit both recursion and expansion for invalid or cyclical variables.
        var resolved: [String: String] = [:]
        func resolve(_ key: String, _ chain: Set<String>) -> String? {
            if let value = resolved[key] { return value }
            guard let value = properties[key], chain.count < 16, !chain.contains(key) else { return nil }
            var result = ""
            var rest = value[...]
            while let start = rest.range(of: "var(--") {
                guard let end = rest[start.upperBound...].firstIndex(of: ")") else { return nil }
                result += rest[..<start.lowerBound]
                let names = rest[start.upperBound..<end].split(separator: ",", maxSplits: 1).map {
                    $0.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                guard let name = names.first,
                      let sub = resolve(name, chain.union([key])) ?? names.dropFirst().first else { return nil }
                result += sub
                if result.utf8.count > 4096 { return nil }
                rest = rest[rest.index(after: end)...]
            }
            result += rest
            resolved[key] = result
            return result
        }
        for key in properties.keys { _ = resolve(key, []) }
        values = resolved
        if let bg = resolved["bg"].flatMap(Self.parseColor)?.usingColorSpace(.sRGB) {
            isDark = 0.2126 * bg.redComponent + 0.7152 * bg.greenComponent + 0.0722 * bg.blueComponent < 0.5
        } else {
            isDark = properties["tana-node"] != nil
        }
    }

    static func variable(for key: String) -> String {
        let aliases = ["fontFamily":"body-font", "linkColor":"link", "selectionColor":"selection", "focusColor":"focus"]
        if let name = aliases[key] { return name }
        return key.map { $0.isUppercase ? "-" + $0.lowercased() : String($0) }.joined()
    }

    private static let declarationsPattern = try! NSRegularExpression(pattern: #"--([a-zA-Z0-9_-]+)\s*:\s*([^;{}]+)"#)
    private static func declarations(_ css: String) -> [String: String] {
        var result: [String: String] = [:]
        let clean = css.replacingOccurrences(of: #"(?s)/\*.*?\*/"#, with: "", options: .regularExpression)
            // The dark theme supplies light border and text overrides for paper.
            .replacingOccurrences(of: #"(?i)@media\s+print\s*\{(?:[^{}]|\{[^{}]*\})*\}"#,
                                  with: "", options: .regularExpression)
        let source = clean as NSString
        for m in declarationsPattern.matches(in: clean, range: NSRange(location: 0, length: source.length)) {
            let value = source.substring(with: m.range(at: 2)).replacingOccurrences(of: "!important", with: "")
            result[source.substring(with: m.range(at: 1))] = value.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return result
    }

    var background: NSColor { color("bg", .textBackgroundColor) }
    var surface: NSColor { color("surface", .controlBackgroundColor) }
    var sidebar: NSColor { color("sidebar-bg", .windowBackgroundColor) }
    var text: NSColor { color("text", .labelColor) }
    var muted: NSColor { color("muted", .secondaryLabelColor) }
    var accent: NSColor { color("accent", .controlAccentColor) }
    var link: NSColor { color("link", .linkColor) }
    var selection: NSColor { color("selection", .selectedTextBackgroundColor) }
    var selectionText: NSColor { color("select-text-font-color", text) }
    var border: NSColor { color("border", .separatorColor) }
    var hover: NSColor { color("shell-hover", muted.withAlphaComponent(0.10)) }
    var selected: NSColor { color("shell-selected", accent.withAlphaComponent(0.12)) }
    var selectedText: NSColor { color("shell-selected-text", text) }
    var activeTab: NSColor { color("tab-active", color("tana-books-bg", selected)) }
    var focus: NSColor { color("focus", accent) }
    var countColor: NSColor { color("count-color", accent) }
    var searchRow: NSColor { color("search-row", selected) }
    var searchHit: NSColor { color("search-hit", .systemYellow) }
    var searchHitText: NSColor { color("search-hit-text", .black) }
    var searchCurrent: NSColor { color("search-current", NSColor(srgbRed:0.95,green:0.796,blue:0.447,alpha:1)) }
    var searchCurrentText: NSColor { color("search-current-text", .black) }
    var bodyColor: NSColor { color("body-color", text) }
    var bodyFont: NSFont { font("body-font", size("font-size", 15)) }
    var sidebarFont: NSFont { font("sidebar-font", size("sidebar-font-size", 13)) }
    var tabFont: NSFont { font("tab-font", size("tab-font-size", 12)) }
    var contentWidth: CGFloat { max(240, size("content-width", 900)) }
    var lineHeight: CGFloat {
        guard values["line-height"] != nil else { return 1.55 }
        let raw = size("line-height", 1.55)
        let ratio = values["line-height"].flatMap(Double.init) == nil ? raw / bodyFont.pointSize : raw
        return min(5, max(1, ratio))
    }

    func color(_ name: String, _ fallback: NSColor) -> NSColor {
        if let color = colors[name] { return color }
        guard let token = values[name], let color = Self.parseColor(token) else { return fallback }
        colors[name] = color
        return color
    }

    static func parseColor(_ token: String) -> NSColor? {
        let lower = token.lowercased()
        if lower.hasPrefix("#") {
            var hex = String(lower.dropFirst())
            if [3, 4].contains(hex.count) { hex = hex.map { "\($0)\($0)" }.joined() }
            if hex.count == 6 { hex += "ff" }
            guard hex.count == 8, let rgba = UInt32(hex, radix: 16) else { return nil }
            func channel(_ shift: Int) -> CGFloat { CGFloat((rgba >> shift) & 255) / 255 }
            return NSColor(srgbRed: channel(24), green: channel(16), blue: channel(8), alpha: channel(0))
        }
        let p3 = lower.hasPrefix("color(display-p3 ")
        if let start = lower.firstIndex(of: "("), lower.hasSuffix(")"), p3 || lower.hasPrefix("rgb(") || lower.hasPrefix("rgba(") {
            let list = lower[lower.index(after: start)...].dropLast().split { $0.isWhitespace || $0 == "," || $0 == "/" }
            let tokens = Array(list.dropFirst(p3 ? 1 : 0))
            guard tokens.count == 3 || tokens.count == 4 else { return nil }
            var c = [CGFloat]()
            for (index, token) in tokens.enumerated() {
                let percent = token.hasSuffix("%")
                guard let number = Double(token.dropLast(percent ? 1 : 0)), number.isFinite else { return nil }
                c.append(min(1, max(0, number / (percent ? 100 : (p3 || index == 3 ? 1 : 255)))))
            }
            let alpha = c.count == 4 ? c[3] : 1
            if p3 { return NSColor(displayP3Red: c[0], green: c[1], blue: c[2], alpha: alpha) }
            return NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: alpha)
        }
        return ["transparent": NSColor.clear, "white": .white, "black": .black, "red": .red, "blue": .blue,
                "yellow": .yellow, "green": .green, "gray": .gray, "grey": .gray, "orange": .orange, "purple": .purple][lower]
    }

    func size(_ name: String, _ fallback: CGFloat) -> CGFloat {
        if let size = sizes[name] { return size }
        guard let raw = values[name] else { return fallback }
        var em: CGFloat = name == "font-size" ? 16 : size("font-size", 15)
        if name.first == "h", name.hasSuffix("-before") || name.hasSuffix("-after") {
            em = size(String(name.prefix(2)) + "-size", em)
        }
        func length(_ value: String) -> CGFloat? {
            let item = value.trimmingCharacters(in: .whitespacesAndNewlines)
            for (unit, scale) in [("rem", CGFloat(16)), ("em", em), ("px", 1), ("pt", 4/3), ("%", em/100), ("", 1)] {
                if (unit.isEmpty || item.hasSuffix(unit)), let n = Double(item.dropLast(unit.count)), n.isFinite {
                    return CGFloat(n) * scale
                }
            }
            return nil
        }
        var result: CGFloat?
        if raw.hasPrefix("calc("), raw.hasSuffix(")") {
            let parts = raw.dropFirst(5).dropLast().split(separator: "*").map(String.init)
            if parts.count == 2, let a = length(parts[0]), let b = length(parts[1]) { result = a * b }
        } else if let first = raw.split(whereSeparator: \.isWhitespace).first {
            result = length(String(first))
        }
        guard let n = result, (0...10000).contains(n) else { return fallback }
        if name.contains("size") && !(5...256).contains(n) { return fallback }
        sizes[name] = n
        return n
    }

    func weight(_ name: String, _ fallback: NSFont.Weight) -> NSFont.Weight {
        guard let token = values[name] else { return fallback }
        if token == "bold" { return .bold }
        if token == "normal" { return .regular }
        guard let n = Int(token) else { return fallback }
        switch n {
        case ..<200: return .ultraLight
        case ..<300: return .thin
        case ..<400: return .light
        case ..<500: return .regular
        case ..<600: return .medium
        case ..<700: return .semibold
        case ..<800: return .bold
        case ..<900: return .heavy
        default: return .black
        }
    }

    func font(_ name: String, _ size: CGFloat, weight override: NSFont.Weight? = nil) -> NSFont {
        let key = name + "-" + String(describing: size) + (override.map { "-\($0.rawValue)" } ?? "")
        if let font = fonts[key] { return font }
        let weightName = name.replacingOccurrences(of: "-font", with: "-weight")
        let boldByDefault = name.hasPrefix("h") || name == "table-header-font"
        let w = override ?? weight(weightName, boldByDefault ? .bold : .regular)
        let fallback = name == "monospace" ? NSFont.monospacedSystemFont(ofSize:size,weight:w) : NSFont.systemFont(ofSize: size, weight: w)
        let family = values[name] ?? ""
        var font = fallback
        var pingFang = false
        for item in family.split(separator: ",") {
            let face = item.trimmingCharacters(in: CharacterSet(charactersIn: " \"'\t\r\n"))
            if face == "Tana PingFang" { pingFang = true; continue }
            if ["system-ui","-apple-system","BlinkMacSystemFont","sans-serif"].contains(face) { break }
            if ["monospace","ui-monospace","SFMono-Regular"].contains(face) {
                font = NSFont.monospacedSystemFont(ofSize: size, weight: w)
                break
            }
            if let base = NSFont(name: face, size: size) ?? NSFontManager.shared.font(withFamily: face, traits: [], weight: 5, size: size) {
                let descriptor = base.fontDescriptor.addingAttributes([.traits: [NSFontDescriptor.TraitKey.weight: w]])
                font = NSFont(descriptor: descriptor, size: size) ?? base
                break
            }
        }
        if pingFang {
            // Match @font-face's CJK range without replacing the system's
            // Latin glyphs or the user's chosen primary typeface.
            let face = w.rawValue >= NSFont.Weight.medium.rawValue ? "PingFangSC-Semibold" : "PingFangSC-Regular"
            let cascade = NSFontDescriptor(name: face, size: size)
            let descriptor = font.fontDescriptor.addingAttributes([.cascadeList: [cascade]])
            font = NSFont(descriptor: descriptor, size: size) ?? font
        }
        fonts[key] = font
        return font
    }
}

import AppKit

struct NavigationHeading: Equatable {
    let title: String
    let level: Int
    let range: NSRange

    private static let atx = try! NSRegularExpression(pattern:#"^ {0,3}(#{1,6})[ \t]+(.+?)(?:[ \t]+#+)?[ \t]*$"#)
    private static let yaml = try! NSRegularExpression(pattern:#"(?m)\A---[ \t]*\n(?s:.*?)^(?:---|\.\.\.)[ \t]*(?:\n|$)"#)
    private static let markers = try! NSRegularExpression(pattern:#"(?m)^ {0,3}(?:#{1,6}[ \t]|\x60{3,}|~{3,}|=+[ \t]*$|-+[ \t]*$)[^\n]*"#)
    private static let setextBody = try! NSRegularExpression(pattern:#"^ {0,3}([^\s>\-+#*].*?)[ \t]*$"#)

    /// Keep raw TextKit UTF-16 ranges, including non-BMP text before a heading.
    static func parse(_ text: String) -> [NavigationHeading] {
        let ns = text as NSString, all = NSRange(location:0,length:ns.length)
        let skip = text.hasPrefix("---") ? yaml.firstMatch(in:text,range:all).map{NSMaxRange($0.range)} ?? 0 : 0
        var headings = [NavigationHeading](), fence: (Character,Int)?
        marks: for match in markers.matches(in:text,range:NSRange(location:skip,length:ns.length-skip)) {
            let line = ns.substring(with:match.range), left = line.drop(while:{$0 == " "})
            guard let first = left.first else { continue }
            if first == "`" || first == "~" {
                let n = left.prefix(while:{$0 == first}).count
                if let active = fence {
                    if active.0 == first, n >= active.1, left.dropFirst(n).allSatisfy({$0.isWhitespace}) { fence = nil }
                } else { fence = (first,n) }
                continue
            }
            guard fence == nil else { continue marks }
            if first == "#" {
                guard let item = atx.firstMatch(in:line,range:NSRange(location:0,length:(line as NSString).length)) else { continue }
                let local = item.range(at:2)
                let range = NSRange(location:match.range.location + local.location,length:local.length)
                headings.append(Self(title:ns.substring(with:range),level:item.range(at:1).length,range:range))
            } else if match.range.location > skip {
                let previous = ns.lineRange(for:NSRange(location:match.range.location-1,length:0))
                let prior = ns.substring(with:previous).trimmingCharacters(in:.newlines)
                guard !prior.hasPrefix("```"), !prior.hasPrefix("~~~"),
                      let item = setextBody.firstMatch(in:prior,range:NSRange(location:0,length:(prior as NSString).length)) else { continue }
                let local = item.range(at:1)
                let range = NSRange(location:previous.location + local.location,length:local.length)
                headings.append(Self(title:ns.substring(with:range),level:first == "=" ? 1 : 2,range:range))
            }
        }
        return headings
    }

    static func find(_ fragment: String, in text: String) -> NSRange? {
        func slug(_ value: String) -> String {
            value.lowercased().trimmingCharacters(in:.whitespacesAndNewlines)
                .replacingOccurrences(of:#"[^\p{L}\p{N} _-]"#,with:"",options:.regularExpression)
                .replacingOccurrences(of:#"\s+"#,with:"-",options:.regularExpression)
        }
        let decoded = fragment.removingPercentEncoding ?? fragment
        let target = slug(decoded)
        var seen = Set<String>(), literal: NSRange?
        for h in parse(text) {
            if literal == nil && h.title == decoded { literal = h.range }
            let base = slug(h.title)
            var key = base, ordinal = 0
            while !seen.insert(key).inserted { ordinal += 1; key = base + "-" + String(ordinal) }
            if key == target { return h.range }
        }
        return literal
    }
}

struct JournalMonth {
    private var calendar = Calendar(identifier:.gregorian)
    var date: Date
    init(_ date: Date = Date()) {
        self.date = calendar.dateInterval(of:.month,for:date)?.start ?? date
    }
    mutating func advance(_ count: Int) {
        date = calendar.date(byAdding:.month,value:count,to:date) ?? date
    }
    mutating func reveal(_ day: String) {
        let fields = day.split(separator:"-").compactMap{Int($0)}
        guard fields.count == 3, let value = calendar.date(from:DateComponents(year:fields[0],month:fields[1],day:1)) else { return }
        date = value
    }
    var offset: Int { (calendar.component(.weekday,from:date)+5)%7 }
    var count: Int { calendar.range(of:.day,in:.month,for:date)?.count ?? 0 }
    func key(day: Int) -> String {
        String(format:"%04d-%02d-%02d",calendar.component(.year,from:date),calendar.component(.month,from:date),day)
    }
    static var today: String {
        let now = Date()
        return JournalMonth(now).key(day:Calendar(identifier:.gregorian).component(.day,from:now))
    }
}

@MainActor final class JournalCalendar: NSView {
    var month = JournalMonth()
    var selected: String?
    var dates = Set<String>()
    var onDay: ((String,Bool) -> Void)?
    var menuForDay: ((String) -> NSMenu?)?
    private var buttons = [NavigationButton]()
    private var labels = [NSTextField]()
    private let title = NSTextField(labelWithString:"")
    private var language = "zh-Hans"
    private lazy var back = NavigationButton("上个月",symbol:"chevron.left") { [weak self] _ in self?.shift(-1) }
    private lazy var forward = NavigationButton("下个月",symbol:"chevron.right") { [weak self] _ in self?.shift(1) }
    override var intrinsicContentSize: NSSize { NSSize(width:NSView.noIntrinsicMetric,height:202) }
    override var isFlipped: Bool { true }
    override init(frame:NSRect) {
        super.init(frame:frame)
        title.alignment = .center
        title.font = .systemFont(ofSize:13,weight:.semibold)
        [title,back,forward].forEach { addSubview($0) }
        for _ in 0..<7 {
            let label = NavigationUI.caption("")
            label.alignment = .center
            labels.append(label)
            addSubview(label)
        }
        for day in 1...31 {
            let button = NavigationButton(String(day),style:.day) { [weak self] sender in self?.open(sender) }
            button.tag = day
            buttons.append(button)
            addSubview(button)
        }
        refresh()
    }
    required init?(coder:NSCoder) { fatalError() }
    func localize(_ tr: (String)->String) {
        back.toolTip = tr("上个月")
        forward.toolTip = tr("下个月")
        language = tr("今天") == "Today" ? "en" : "zh-Hans"
        title.stringValue = month.date.formatted(.dateTime.year().month(.wide).locale(Locale(identifier:language)))
        let days = language == "en" ? ["M","T","W","T","F","S","S"] : ["一","二","三","四","五","六","日"]
        for i in labels.indices { labels[i].stringValue = days[i] }
        refresh()
    }
    func refresh() {
        title.stringValue = month.date.formatted(.dateTime.year().month(.wide).locale(Locale(identifier:language)))
        let theme = NativeTheme.current
        wantsLayer = true
        layer?.backgroundColor = theme.background.cgColor
        layer?.borderWidth = 1
        layer?.borderColor = theme.border.cgColor
        layer?.cornerRadius = 8
        title.textColor = theme.text
        labels.forEach { $0.textColor = theme.muted; $0.font = .systemFont(ofSize:10) }
        back.applyTheme()
        forward.applyTheme()
        let today = JournalMonth.today
        for button in buttons {
            button.isHidden = button.tag > month.count
            guard !button.isHidden else { continue }
            let key = month.key(day:button.tag)
            let filled = dates.contains(key)
            button.toolTip = key
            button.setAccessibilityLabel(key)
            button.today = key == today
            button.hasJournal = filled
            button.selected = key == selected
            button.applyTheme()
            button.menu = filled ? menuForDay?(key) : nil
        }
        needsLayout = true
    }
    override func layout() {
        super.layout()
        title.frame = NSRect(x:27,y:4,width:max(1,bounds.width-54),height:19)
        back.frame = NSRect(x:0,y:0,width:24,height:24)
        forward.frame = NSRect(x:bounds.width-24,y:0,width:24,height:24)
        let span = bounds.width/7
        for i in labels.indices {
            labels[i].frame = NSRect(x:CGFloat(i)*span,y:28,width:span,height:17)
        }
        for button in buttons {
            let slot = month.offset + button.tag - 1
            button.frame = NSRect(x:CGFloat(slot%7)*span+1,y:49+CGFloat(slot/7)*25,width:max(1,span-2),height:23)
        }
    }
    private func shift(_ count: Int) { month.advance(count); refresh() }
    @objc private func open(_ button: NSButton) {
        onDay?(month.key(day:button.tag),NSApp.currentEvent?.modifierFlags.contains(.command) == true)
    }
}

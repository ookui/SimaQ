import AppKit

extension NativeReaderView {
    func pageMatcher(_ query: String) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: ChineseSearchForms.shared.literalPattern(query), options: [.caseInsensitive])
    }

    // On mouse exit restore just the old link, including overlapping search
    // and passage colors, without repainting the entire note.
    func displayPassages(in previousHover: NSRange? = nil) {
        guard let layout = text.layoutManager, storage.length > 0 else { return }
        let scope = NSIntersectionRange(previousHover ?? documentRange, documentRange)
        guard scope.length > 0 else { return }
        let theme = NativeTheme.current
        // Temporary attributes never enter Markdown, the undo manager or IME.
        for key in [NSAttributedString.Key.backgroundColor, .foregroundColor, .underlineColor, .underlineStyle, .toolTip] {
            layout.removeTemporaryAttribute(key, forCharacterRange: scope)
        }
        paintPageMatches(in: scope, layout: layout,
                         match: [.backgroundColor:theme.searchHit, .foregroundColor:theme.searchHitText],
                         current: [.backgroundColor:theme.searchCurrent, .foregroundColor:theme.searchCurrentText])
    }

    func refreshPassages() {
        for block in blocks {
            guard let table = block.view as? NativeTableView else { continue }
            table.setPassages(tableMatches(in: block, color: NativeTheme.current.searchHit))
        }
        displayPassages()
    }

    func shiftPassages(_ oldRange: NSRange, by delta: Int) {
        shiftSearchRanges(oldRange, by: delta)
    }

    func follow(_ href: String) {
        guard !href.isEmpty else { return }
        if href.hasPrefix("simaq-wiki:") {
            (model.onFollowWiki ?? model.onFollow)?(String(href.dropFirst("simaq-wiki:".count)))
        } else {
            model.onFollow?(href)
        }
    }
}

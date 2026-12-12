import AppKit
import SwiftUI

private extension NSAttributedString.Key {
    static let notahTask = Self("NotahTask")
}

struct MarkdownDocument {
    struct Style {
        var range: NSRange
        var font: NSFont?
        var foreground: NSColor?
        var background: NSColor?
        var underline = false
        var strike = false
        var link: URL?
        var bold = false
        var italic = false
    }

    struct TaskBox {
        var range: NSRange
        var checked: Bool
    }

    var styles: [Style] = []
    var markers = IndexSet()
    var tasks: [TaskBox] = []
    var swatches: [NSRange] = []

    private static let heading = regex(#"^([#]{1,5}[ \t]+)"#)
    private static let quote = regex(#"^(\s*>[ \t]?)"#)
    private static let list = regex(#"^(\s*)([-+*]|\d+[.)])([ \t]+)"#)
    private static let task = regex(#"(?:^\s*(?:[-+*][ \t]+)?)(\[[ xX]\])(?=\s|$)"#)
    private static let separator = regex(#"^\s*(?:-{3,}|\*{3,}|_{3,})\s*$"#)
    private static let fence = regex(#"^\s*(`{3,}|~{3,})[^\r\n]*"#)
    private static let code = regex(#"(?<!\\)(`+)([^`\n]+?)\1(?!`)"#)
    private static let link = regex(#"(?<!\\)\[([^\]\n]+)\]\(([^)\s]+)\)"#)
    private static let color = regex(#"(?<!\w)#([0-9a-fA-F]{6})(?!\w)"#)
    private static let formats: [(NSRegularExpression, StyleKind)] = [
        (regex(#"(?<!\\)(\*\*\*|___)(?=\S)(.+?)(?<=\S)\1"#), .both),
        (regex(#"(?<!\\)(\*\*|__)(?=\S)(.+?)(?<=\S)\1"#), .bold),
        (regex(#"(?<!\\)(?<!\*)(\*)(?!\*)(?=\S)(.+?)(?<=\S)\1(?!\*)"#), .italic),
        (regex(#"(?<![\w\\])(_)(?!_)(?=\S)(.+?)(?<=\S)\1(?!\w)"#), .italic),
        (regex(#"(?<!\\)(~~)(?=\S)(.+?)(?<=\S)\1"#), .strike),
        (regex(#"(?<!\\)(::)(?=\S)(.+?)(?<=\S)\1"#), .highlight),
        (regex(#"(?<!\\)(\+\+)(?=\S)(.+?)(?<=\S)\1"#), .underline)
    ]
    private enum StyleKind { case bold, italic, both, strike, highlight, underline }

    static let ink = NSColor(srgbRed: 0.11, green: 0.12, blue: 0.14, alpha: 1)
    static let accent = NSColor(srgbRed: 0.14, green: 0.38, blue: 0.68, alpha: 1)
    static let muted = NSColor(srgbRed: 0.42, green: 0.43, blue: 0.46, alpha: 1)
    static let codeBackground = NSColor.black.withAlphaComponent(0.06)
    static let baseFont = NSFont.systemFont(ofSize: 13.5)
    static let mono = NSFont.monospacedSystemFont(ofSize: 12.2, weight: .regular)

    private static func regex(_ pattern: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern)
    }

    static func parse(_ source: String) -> Self {
        let text = source as NSString
        var document = Self()
        var exclusion = IndexSet()
        var fenceDelimiter: String?
        var offset = 0
        while offset < text.length {
            let full = text.lineRange(for: NSRange(location: offset, length: 0))
            let raw = text.substring(with: full) as NSString
            let line = (raw as String).trimmingCharacters(in: .newlines) as NSString
            let lineRange = NSRange(location: 0, length: line.length)
            let absolute = { (range: NSRange) in NSRange(location: offset + range.location, length: range.length) }
            defer { offset = NSMaxRange(full) }

            if let fenceMatch = fence.firstMatch(in: line as String, range: lineRange) {
                let delimiter = line.substring(with: fenceMatch.range(at: 1))
                if fenceDelimiter == nil || (delimiter.first == fenceDelimiter?.first &&
                    delimiter.count >= (fenceDelimiter?.count ?? 0) &&
                    line.substring(from: NSMaxRange(fenceMatch.range(at: 1))).trimmingCharacters(in: .whitespaces).isEmpty) {
                    fenceDelimiter = fenceDelimiter == nil ? delimiter : nil
                    document.markers.insert(integersIn: Range(absolute(fenceMatch.range))!)
                    exclusion.insert(integersIn: Range(full)!)
                    continue
                }
            }
            if fenceDelimiter != nil {
                document.styles.append(Style(range: full, font: mono, foreground: NSColor(srgbRed: 0.16, green: 0.28, blue: 0.22, alpha: 1), background: codeBackground))
                exclusion.insert(integersIn: Range(full)!)
                continue
            }
            if let match = heading.firstMatch(in: line as String, range: lineRange) {
                let level = line.substring(with: match.range).prefix { $0 == "#" }.count
                document.styles.append(Style(range: absolute(lineRange), font: .systemFont(ofSize: 22 - CGFloat(level) * 1.5, weight: .bold)))
                document.markers.insert(integersIn: Range(absolute(match.range))!)
            } else if let match = quote.firstMatch(in: line as String, range: lineRange) {
                document.styles.append(Style(range: absolute(lineRange), foreground: muted, italic: true))
                document.styles.append(Style(range: absolute(match.range), foreground: accent))
            } else if let match = list.firstMatch(in: line as String, range: lineRange) {
                document.styles.append(Style(range: absolute(match.range(at: 2)), foreground: accent, bold: true))
            }
            if separator.firstMatch(in: line as String, range: lineRange) != nil {
                document.styles.append(Style(range: absolute(lineRange), font: mono, foreground: muted))
                exclusion.insert(integersIn: Range(full)!)
                continue
            }
            if let match = task.firstMatch(in: line as String, range: lineRange) {
                let local = match.range(at: 1)
                let active = !line.substring(with: local).contains(" ")
                let range = absolute(local)
                document.tasks.append(TaskBox(range: range, checked: active))
                if active {
                    let next = NSMaxRange(local)
                    document.styles.append(Style(range: absolute(NSRange(location: next, length: line.length - next)), foreground: muted, strike: true))
                }
            }
        }

        let full = NSRange(location: 0, length: text.length)
        Self.code.enumerateMatches(in: source, range: full) { match, _, _ in
            guard let match, !exclusion.intersects(integersIn: Range(match.range)!) else { return }
            let payload = match.range(at: 2)
            document.styles.append(Style(range: payload, font: mono, foreground: NSColor(srgbRed: 0.16, green: 0.24, blue: 0.36, alpha: 1), background: codeBackground))
            document.hideDelimiters(around: payload, in: match.range)
            exclusion.insert(integersIn: Range(match.range)!)
        }
        Self.link.enumerateMatches(in: source, range: full) { match, _, _ in
            guard let match, !exclusion.intersects(integersIn: Range(match.range)!),
                  let url = URL(string: text.substring(with: match.range(at: 2))),
                  let scheme = url.scheme?.lowercased(), ["https", "http", "mailto"].contains(scheme) else { return }
            let label = match.range(at: 1)
            document.styles.append(Style(range: label, foreground: accent, underline: true, link: url))
            document.hideDelimiters(around: label, in: match.range)
            exclusion.insert(integersIn: Range(match.range)!)
        }
        for (pattern, type) in formats {
            pattern.enumerateMatches(in: source, range: full) { match, _, _ in
                guard let match, !exclusion.intersects(integersIn: Range(match.range)!),
                      !document.markers.contains(match.range.location) else { return }
                let content = match.range(at: 2)
                var style = Style(range: content)
                switch type {
                case .bold: style.bold = true
                case .italic: style.italic = true
                case .both: style.bold = true; style.italic = true
                case .strike: style.strike = true
                case .highlight:
                    style.background = NSColor(srgbRed: 0.98, green: 0.87, blue: 0.44, alpha: 0.85)
                    style.foreground = ink
                case .underline: style.underline = true
                }
                document.styles.append(style)
                document.hideDelimiters(around: content, in: match.range)
            }
        }
        Self.color.enumerateMatches(in: source, range: full) { match, _, _ in
            guard let match, !exclusion.intersects(integersIn: Range(match.range)!),
                  let rgb = UInt32(text.substring(with: match.range(at: 1)), radix: 16) else { return }
            let red = CGFloat((rgb >> 16) & 255) / 255
            let green = CGFloat((rgb >> 8) & 255) / 255
            let blue = CGFloat(rgb & 255) / 255
            let foreground: NSColor = red * 0.21 + green * 0.72 + blue * 0.07 > 0.55 ? .black : .white
            document.styles.append(Style(range: match.range, font: mono, foreground: foreground, background: NSColor(srgbRed: red, green: green, blue: blue, alpha: 1)))
            document.swatches.append(match.range)
        }
        return document
    }

    private mutating func hideDelimiters(around content: NSRange, in whole: NSRange) {
        markers.insert(integersIn: whole.location..<content.location)
        markers.insert(integersIn: NSMaxRange(content)..<NSMaxRange(whole))
    }
}

final class PassThroughScrollView: NSScrollView {
    override func scrollWheel(with event: NSEvent) {
        guard let documentView else {
            nextResponder?.scrollWheel(with: event)
            return
        }
        let overflows = documentView.frame.height > contentView.bounds.height + 2
        if overflows {
            super.scrollWheel(with: event)
        } else {
            nextResponder?.scrollWheel(with: event)
        }
    }
}

final class MarkdownTextView: NSTextView, NSLayoutManagerDelegate {
    private(set) var document = MarkdownDocument()
    private var activeLine: NSRange?
    var onFocus: (() -> Void)?
    var onHeightChange: ((CGFloat) -> Void)?
    var markupVisible = false {
        didSet { if oldValue != markupVisible { style() } }
    }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted {
            adjustActiveLine(focused: true)
            onFocus?()
        }
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let accepted = super.resignFirstResponder()
        if accepted { adjustActiveLine(focused: false) }
        return accepted
    }

    func adjustActiveLine(focused: Bool) {
        let ns = string as NSString
        let selection = selectedRange()
        let next = focused && selection.location <= ns.length
            ? ns.lineRange(for: NSRange(location: selection.location, length: 0)) : nil
        guard next != activeLine else { return }
        let previous = activeLine
        activeLine = next
        guard !markupVisible else { return }
        for range in [previous, next].compactMap({ $0 }) {
            let valid = NSIntersectionRange(range, NSRange(location: 0, length: ns.length))
            guard valid.length > 0 else { continue }
            layoutManager?.invalidateGlyphs(forCharacterRange: valid, changeInLength: 0, actualCharacterRange: nil)
        }
        needsDisplay = true
    }

    func parseAndStyle() {
        document = MarkdownDocument.parse(string)
        adjustActiveLine(focused: window?.firstResponder === self)
        style()
        reportContentHeight()
    }

    func reportContentHeight() {
        guard let manager = layoutManager, let container = textContainer else { return }
        manager.ensureLayout(for: container)
        let used = manager.usedRect(for: container).height + textContainerInset.height * 2 + 4
        onHeightChange?(used)
    }

    private func style() {
        guard let storage = textStorage else { return }
        let whole = NSRange(location: 0, length: storage.length)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 4.5
        paragraph.paragraphSpacing = 4.5
        paragraph.baseWritingDirection = .natural
        paragraph.alignment = .natural
        let base: [NSAttributedString.Key: Any] = [
            .font: MarkdownDocument.baseFont, .foregroundColor: MarkdownDocument.ink, .paragraphStyle: paragraph
        ]
        storage.beginEditing()
        storage.setAttributes(base, range: whole)
        for run in document.styles where run.range.length > 0 {
            var attributes: [NSAttributedString.Key: Any] = [:]
            if let color = run.foreground { attributes[.foregroundColor] = color }
            if let color = run.background { attributes[.backgroundColor] = color }
            if let url = run.link { attributes[.link] = url }
            if run.underline { attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue }
            if run.strike { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            if let font = run.font { attributes[.font] = font }
            storage.addAttributes(attributes, range: run.range)
            if run.bold || run.italic {
                var fonts: [(NSRange, NSFont)] = []
                storage.enumerateAttribute(.font, in: run.range) { value, range, _ in
                    var font = value as? NSFont ?? MarkdownDocument.baseFont
                    if run.bold { font = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask) }
                    if run.italic { font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask) }
                    fonts.append((range, font))
                }
                for (range, font) in fonts { storage.addAttribute(.font, value: font, range: range) }
            }
        }
        document.markers.rangeView.forEach { range in
            storage.addAttribute(.foregroundColor, value: MarkdownDocument.muted, range: NSRange(range))
        }
        for task in document.tasks {
            storage.addAttribute(.notahTask, value: task.checked, range: task.range)
            storage.addAttribute(.font, value: MarkdownDocument.mono, range: task.range)
            storage.addAttribute(.foregroundColor, value: markupVisible ? MarkdownDocument.accent : NSColor.clear, range: task.range)
        }
        storage.endEditing()
        typingAttributes = base
        if whole.length > 0 {
            layoutManager?.invalidateGlyphs(forCharacterRange: whole, changeInLength: 0, actualCharacterRange: nil)
        }
        needsDisplay = true
    }

    func layoutManager(_ manager: NSLayoutManager, shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>,
                       properties: UnsafePointer<NSLayoutManager.GlyphProperty>, characterIndexes: UnsafePointer<Int>,
                       font: NSFont, forGlyphRange glyphRange: NSRange) -> Int {
        guard !markupVisible, !document.markers.isEmpty else { return 0 }
        var changed = false
        var output = Array(UnsafeBufferPointer(start: properties, count: glyphRange.length))
        for index in 0..<glyphRange.length {
            let character = characterIndexes[index]
            if document.markers.contains(character), activeLine.map({ NSLocationInRange(character, $0) }) != true {
                output[index].insert(.null)
                changed = true
            }
        }
        guard changed else { return 0 }
        output.withUnsafeBufferPointer {
            manager.setGlyphs(glyphs, properties: $0.baseAddress!, characterIndexes: characterIndexes, font: font, forGlyphRange: glyphRange)
        }
        return glyphRange.length
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard !markupVisible, let manager = layoutManager, let container = textContainer else { return }
        let origin = textContainerOrigin
        let bounds = dirtyRect.offsetBy(dx: -origin.x, dy: -origin.y)
        let visibleGlyphs = manager.glyphRange(forBoundingRect: bounds, in: container)
        let visibleCharacters = manager.characterRange(forGlyphRange: visibleGlyphs, actualGlyphRange: nil)
        for task in document.tasks where NSIntersectionRange(task.range, visibleCharacters).length > 0 {
            guard let token = textRect(task.range), token.intersects(dirtyRect) else { continue }
            let side: CGFloat = 14
            let box = NSRect(x: token.midX - side / 2, y: token.midY - side / 2, width: side, height: side)
            let circle = NSBezierPath(ovalIn: box)
            if task.checked {
                MarkdownDocument.muted.withAlphaComponent(0.22).setFill()
                circle.fill()
                MarkdownDocument.muted.setStroke()
                circle.lineWidth = 1.2
                circle.stroke()
                MarkdownDocument.ink.withAlphaComponent(0.75).setStroke()
                let check = NSBezierPath()
                check.move(to: NSPoint(x: box.minX + 3.5, y: box.midY))
                check.line(to: NSPoint(x: box.minX + 6.0, y: box.midY + 2.5))
                check.line(to: NSPoint(x: box.maxX - 3.0, y: box.midY - 3.0))
                check.lineWidth = 1.5
                check.lineCapStyle = .round
                check.stroke()
            } else {
                MarkdownDocument.ink.withAlphaComponent(0.45).setStroke()
                circle.lineWidth = 1.2
                circle.stroke()
            }
        }
    }

    override func mouseDown(with event: NSEvent) {
        if !markupVisible, let manager = layoutManager, let container = textContainer, manager.numberOfGlyphs > 0 {
            let point = convert(event.locationInWindow, from: nil)
            let origin = textContainerOrigin
            let glyph = manager.glyphIndex(for: NSPoint(x: point.x - origin.x, y: point.y - origin.y), in: container)
            let character = manager.characterIndexForGlyph(at: glyph)
            if let task = document.tasks.first(where: { NSLocationInRange(character, $0.range) }),
               textRect(task.range)?.contains(point) == true {
                let replacement = task.checked ? "[ ]" : "[x]"
                if shouldChangeText(in: task.range, replacementString: replacement) {
                    textStorage?.replaceCharacters(in: task.range, with: replacement)
                    didChangeText()
                }
                return
            }
            if let color = document.swatches.first(where: { NSLocationInRange(character, $0) }),
               textRect(color)?.contains(point) == true {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString((string as NSString).substring(with: color), forType: .string)
                return
            }
        }
        super.mouseDown(with: event)
    }

    private func textRect(_ characters: NSRange) -> NSRect? {
        guard let manager = layoutManager, let container = textContainer else { return nil }
        let glyphs = manager.glyphRange(forCharacterRange: characters, actualCharacterRange: nil)
        return manager.boundingRect(forGlyphRange: glyphs, in: container)
            .offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
    }
}

struct MarkdownEditor: NSViewRepresentable {
    @Binding var text: String
    var showMarkup: Bool
    @Binding var measuredHeight: CGFloat
    var onFocus: (() -> Void)? = nil

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> PassThroughScrollView {
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layout.addTextContainer(container)

        let view = MarkdownTextView(frame: .zero, textContainer: container)
        layout.delegate = view
        view.delegate = context.coordinator
        view.onFocus = onFocus
        view.onHeightChange = { [weak coordinator = context.coordinator] height in
            coordinator?.updateHeight(height)
        }
        view.isRichText = false
        view.importsGraphics = false
        view.allowsUndo = true
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticLinkDetectionEnabled = false
        view.drawsBackground = false
        view.alignment = .natural
        view.insertionPointColor = MarkdownDocument.accent
        view.textContainerInset = NSSize(width: 0, height: 2)
        view.textContainer?.lineFragmentPadding = 0
        view.isHorizontallyResizable = false
        view.isVerticallyResizable = true
        view.autoresizingMask = [.width]
        view.string = text
        view.markupVisible = showMarkup
        view.parseAndStyle()

        let scroll = PassThroughScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.clipsToBounds = true
        scroll.documentView = view
        return scroll
    }

    func updateNSView(_ scroll: PassThroughScrollView, context: Context) {
        guard let view = scroll.documentView as? MarkdownTextView else { return }
        context.coordinator.parent = self
        view.onFocus = onFocus
        if view.string != text, !view.hasMarkedText() {
            let selection = view.selectedRange()
            view.string = text
            let count = (text as NSString).length
            view.setSelectedRange(NSRange(location: min(selection.location, count), length: 0))
            view.parseAndStyle()
        }
        view.markupVisible = showMarkup
        DispatchQueue.main.async {
            view.reportContentHeight()
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: MarkdownEditor
        init(_ parent: MarkdownEditor) { self.parent = parent }

        func updateHeight(_ height: CGFloat) {
            let clamped = min(max(height, 44), 380)
            if abs(parent.measuredHeight - clamped) > 1 {
                DispatchQueue.main.async {
                    self.parent.measuredHeight = clamped
                }
            }
        }

        func textDidChange(_ event: Notification) {
            guard let view = event.object as? MarkdownTextView, !view.hasMarkedText() else { return }
            view.parseAndStyle()
            if parent.text != view.string { parent.text = view.string }
        }

        func textViewDidChangeSelection(_ event: Notification) {
            guard let view = event.object as? MarkdownTextView else { return }
            view.adjustActiveLine(focused: view.window?.firstResponder === view)
        }
    }
}

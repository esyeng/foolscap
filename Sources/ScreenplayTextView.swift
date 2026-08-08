import AppKit

final class ScreenplayTextView: NSTextView, NSTextStorageDelegate {

    /// Called after any edit that changes the script, for the outline and status bar.
    var onScriptChanged: (() -> Void)?
    /// Called when the caret moves to a different element type.
    var onElementChanged: ((ElementType) -> Void)?

    private var isRestyling = false
    private var lastEditedRange: NSRange?
    private var lastReportedType: ElementType?

    /// Draws scene numbers in both margins, and writes them into the file.
    var showsSceneNumbers = false {
        didSet { needsDisplay = true }
    }

    // MARK: - Setup

    func configure() {
        isRichText = false
        allowsUndo = true
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isContinuousSpellCheckingEnabled = true
        usesFindBar = true
        isIncrementalSearchingEnabled = true
        backgroundColor = .white
        insertionPointColor = .black
        drawsBackground = true
        // The view is a full sheet of paper; the text column sits inside it.
        // The inset gives the view its 8.5" width, while textContainerOrigin
        // puts the column at the real 1.5"/1" margins.
        textContainerInset = NSSize(width: (PageGeometry.width - PageGeometry.contentWidth) / 2,
                                    height: PageGeometry.marginTop)
        textContainer?.containerSize = NSSize(width: PageGeometry.contentWidth,
                                              height: .greatestFiniteMagnitude)
        textContainer?.widthTracksTextView = false
        textContainer?.lineFragmentPadding = 0
        minSize = NSSize(width: PageGeometry.width, height: 0)
        maxSize = NSSize(width: PageGeometry.width, height: .greatestFiniteMagnitude)
        setFrameSize(NSSize(width: PageGeometry.width, height: frame.height))
        isHorizontallyResizable = true
        isVerticallyResizable = true
        // Contiguous layout keeps page counts honest as the script grows.
        layoutManager?.allowsNonContiguousLayout = false
        textStorage?.delegate = self
        setTypingType(currentType)
    }

    /// Puts the text column at the real page margins: 1.5" left, 1" right.
    override var textContainerOrigin: NSPoint {
        NSPoint(x: PageGeometry.marginLeft, y: PageGeometry.marginTop)
    }

    /// The page is always 8.5" wide however wide the window gets; the clip view
    /// centres it and only the height follows the text.
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(NSSize(width: PageGeometry.width, height: newSize.height))
    }

    // MARK: - Element lookup

    var currentParagraphRange: NSRange {
        (string as NSString).paragraphRange(for: selectedRange())
    }

    func elementType(at location: Int) -> ElementType {
        guard let storage = textStorage, storage.length > 0 else { return typingType ?? .sceneHeading }
        let index = min(max(0, location), storage.length - 1)
        if let raw = storage.attribute(.foolscapElement, at: index, effectiveRange: nil) as? Int,
           let type = ElementType(rawValue: raw) {
            return type
        }
        return .action
    }

    private var typingType: ElementType? {
        guard let raw = typingAttributes[.foolscapElement] as? Int else { return nil }
        return ElementType(rawValue: raw)
    }

    func dualColumn(at location: Int) -> DualColumn {
        guard let storage = textStorage, storage.length > 0 else {
            return DualColumn(rawValue: typingAttributes[.foolscapDual] as? Int ?? 0) ?? .none
        }
        let index = min(max(0, location), storage.length - 1)
        let raw = storage.attribute(.foolscapDual, at: index, effectiveRange: nil) as? Int ?? 0
        return DualColumn(rawValue: raw) ?? .none
    }

    /// The dual dialogue column the caret is in, if any.
    var currentDualColumn: DualColumn {
        let paragraph = currentParagraphRange
        if paragraph.length == 0 {
            return DualColumn(rawValue: typingAttributes[.foolscapDual] as? Int ?? 0) ?? .none
        }
        return dualColumn(at: paragraph.location)
    }

    private func tableBlock(at location: Int) -> NSTextTableBlock? {
        guard let storage = textStorage, storage.length > 0 else {
            return ScriptRenderer.block(in: typingAttributes)
        }
        let index = min(max(0, location), storage.length - 1)
        let style = storage.attribute(.paragraphStyle, at: index, effectiveRange: nil) as? NSParagraphStyle
        return style?.textBlocks.first as? NSTextTableBlock
    }

    /// The element the caret is currently sitting in.
    var currentType: ElementType {
        let paragraph = currentParagraphRange
        let text = string as NSString
        let isEmptyParagraph = paragraph.length == 0
            || (paragraph.length == 1 && text.character(at: paragraph.location) == 0x0A)
        if isEmptyParagraph, let typing = typingType { return typing }
        return elementType(at: paragraph.location)
    }

    func setTypingType(_ type: ElementType,
                       dual: DualColumn = .none,
                       block: NSTextTableBlock? = nil) {
        typingAttributes = ScriptRenderer.attributes(for: type, dual: dual, block: block)
    }

    /// Body of a paragraph without its trailing newline.
    private func bodyRange(of paragraph: NSRange) -> NSRange {
        var body = paragraph
        let text = string as NSString
        if body.length > 0, text.character(at: NSMaxRange(body) - 1) == 0x0A {
            body.length -= 1
        }
        return body
    }

    // MARK: - Styling

    private func applyStyle(_ type: ElementType,
                            dual: DualColumn = .none,
                            block: NSTextTableBlock? = nil,
                            to range: NSRange) {
        guard let storage = textStorage, range.length > 0 else { return }
        storage.beginEditing()
        storage.setAttributes(ScriptRenderer.attributes(for: type, dual: dual, block: block,
                                                        atStart: range.location == 0),
                              range: range)
        storage.endEditing()
    }

    /// The run of paragraphs around `location` that are part of one dual pair.
    /// Returns nil when the paragraph is ordinary single-column text.
    private func dualGroupRange(containing location: Int) -> NSRange? {
        let text = string as NSString
        guard text.length > 0 else { return nil }
        let paragraph = text.paragraphRange(for: NSRange(location: min(location, text.length - 1), length: 0))
        guard dualColumn(at: paragraph.location) != .none else { return nil }

        var start = paragraph.location
        while start > 0 {
            let previous = text.paragraphRange(for: NSRange(location: start - 1, length: 0))
            guard dualColumn(at: previous.location) != .none else { break }
            start = previous.location
        }
        var end = NSMaxRange(paragraph)
        while end < text.length {
            let next = text.paragraphRange(for: NSRange(location: end, length: 0))
            guard next.length > 0, dualColumn(at: next.location) != .none else { break }
            end = NSMaxRange(next)
        }
        return NSRange(location: start, length: end - start)
    }

    /// Re-applies fonts and indents for every paragraph touched by `range`.
    /// A dual dialogue pair is always restyled whole, because both of its
    /// columns have to share one table.
    func restyleParagraphs(in range: NSRange) {
        let text = string as NSString
        guard text.length > 0 else { return }
        let clamped = NSRange(location: min(range.location, text.length),
                              length: min(range.length, text.length - min(range.location, text.length)))
        var bounds = text.paragraphRange(for: clamped)

        // Grow out to whole dual groups at either end.
        if let head = dualGroupRange(containing: bounds.location) {
            bounds = NSUnionRange(bounds, head)
        }
        if bounds.length > 0, let tail = dualGroupRange(containing: NSMaxRange(bounds) - 1) {
            bounds = NSUnionRange(bounds, tail)
        }

        var location = bounds.location
        while location < NSMaxRange(bounds) {
            let paragraph = text.paragraphRange(for: NSRange(location: location, length: 0))
            guard paragraph.length > 0 else { break }

            if dualColumn(at: paragraph.location) != .none,
               let group = dualGroupRange(containing: paragraph.location) {
                styleDualGroup(group)
                location = max(NSMaxRange(group), NSMaxRange(paragraph))
                continue
            }

            applyStyle(elementType(at: paragraph.location), to: paragraph)
            location = NSMaxRange(paragraph)
        }
    }

    /// Applies one freshly made table to every paragraph of a dual pair.
    private func styleDualGroup(_ group: NSRange) {
        let text = string as NSString
        let blocks = ScriptRenderer.makeDualBlocks()
        var sawLeft = false
        var sawRight = false

        var location = group.location
        while location < NSMaxRange(group) {
            let paragraph = text.paragraphRange(for: NSRange(location: location, length: 0))
            guard paragraph.length > 0 else { break }
            switch dualColumn(at: paragraph.location) {
            case .left:  sawLeft = true
            case .right: sawRight = true
            case .none:  break
            }
            location = NSMaxRange(paragraph)
        }

        // A half pair is not dual dialogue; fall back to ordinary layout.
        guard sawLeft, sawRight else {
            location = group.location
            while location < NSMaxRange(group) {
                let paragraph = text.paragraphRange(for: NSRange(location: location, length: 0))
                guard paragraph.length > 0 else { break }
                applyStyle(elementType(at: paragraph.location), to: paragraph)
                location = NSMaxRange(paragraph)
            }
            return
        }

        location = group.location
        while location < NSMaxRange(group) {
            let paragraph = text.paragraphRange(for: NSRange(location: location, length: 0))
            guard paragraph.length > 0 else { break }
            let column = dualColumn(at: paragraph.location)
            applyStyle(elementType(at: paragraph.location),
                       dual: column,
                       block: blocks[column == .right ? 1 : 0],
                       to: paragraph)
            location = NSMaxRange(paragraph)
        }
    }

    /// Changes the element type of a paragraph as a single undoable action.
    func changeElementType(to type: ElementType, forParagraphAt location: Int) {
        let text = string as NSString
        var paragraph = text.paragraphRange(for: NSRange(location: min(location, text.length), length: 0))

        if type.isUppercase {
            let body = bodyRange(of: paragraph)
            let existing = text.substring(with: body)
            let uppercased = existing.uppercased()
            if uppercased != existing, shouldChangeText(in: body, replacementString: uppercased) {
                isRestyling = true
                textStorage?.replaceCharacters(in: body, with: uppercased)
                isRestyling = false
                didChangeText()
                let updated = string as NSString
                paragraph = updated.paragraphRange(for: NSRange(location: min(paragraph.location, updated.length), length: 0))
            }
        }

        // Changing type inside a dual pair keeps the paragraph in its column.
        let column = dualColumn(at: paragraph.location)
        let block = column == .none ? nil : tableBlock(at: paragraph.location)
        applyStyle(type, dual: column, block: block, to: paragraph)
        setTypingType(type, dual: column, block: block)

        // An empty parenthetical gets its brackets for free.
        if type == .parenthetical, bodyRange(of: paragraph).length == 0 {
            let insertion = NSRange(location: paragraph.location, length: 0)
            if shouldChangeText(in: insertion, replacementString: "()") {
                isRestyling = true
                let attributes = ScriptRenderer.attributes(for: type, dual: column, block: block)
                textStorage?.replaceCharacters(in: insertion,
                                               with: NSAttributedString(string: "()", attributes: attributes))
                isRestyling = false
                didChangeText()
                setSelectedRange(NSRange(location: paragraph.location + 1, length: 0))
            }
        }

        reportElementChange()
        onScriptChanged?()
        needsDisplay = true
    }

    func changeCurrentElementType(to type: ElementType) {
        changeElementType(to: type, forParagraphAt: currentParagraphRange.location)
    }

    // MARK: - Dual dialogue

    /// The paragraphs of the dialogue block that starts at `cue`: the character
    /// cue itself plus any parentheticals and dialogue that follow it.
    private func dialogueBlockRange(startingAtCue cue: NSRange) -> NSRange {
        let text = string as NSString
        var end = NSMaxRange(cue)
        while end < text.length {
            let next = text.paragraphRange(for: NSRange(location: end, length: 0))
            guard next.length > 0 else { break }
            let type = elementType(at: next.location)
            guard type == .dialogue || type == .parenthetical else { break }
            end = NSMaxRange(next)
        }
        return NSRange(location: cue.location, length: end - cue.location)
    }

    /// Walks back from `location` to the character cue that opened its block.
    private func cueParagraph(before location: Int) -> NSRange? {
        let text = string as NSString
        var probe = location
        while probe > 0 {
            let paragraph = text.paragraphRange(for: NSRange(location: probe - 1, length: 0))
            let type = elementType(at: paragraph.location)
            if type == .character { return paragraph }
            guard type == .dialogue || type == .parenthetical else { return nil }
            probe = paragraph.location
        }
        return nil
    }

    /// True when the caret sits in a block that can be paired with the one above.
    var canToggleDualDialogue: Bool {
        guard textStorage?.length ?? 0 > 0 else { return false }
        if currentDualColumn != .none { return true }
        guard let cue = currentCueParagraph() else { return false }
        return cueParagraph(before: cue.location) != nil
    }

    private func currentCueParagraph() -> NSRange? {
        let paragraph = currentParagraphRange
        guard paragraph.length > 0 else { return nil }
        if elementType(at: paragraph.location) == .character { return paragraph }
        return cueParagraph(before: paragraph.location)
    }

    /// Pairs this dialogue block with the one before it so they play at once,
    /// or splits them back apart if they are already paired.
    func toggleDualDialogue() {
        guard let storage = textStorage, storage.length > 0 else { NSSound.beep(); return }

        // Already dual: unpair the whole group.
        if currentDualColumn != .none,
           let group = dualGroupRange(containing: currentParagraphRange.location) {
            let text = string as NSString
            var location = group.location
            storage.beginEditing()
            while location < NSMaxRange(group) {
                let paragraph = text.paragraphRange(for: NSRange(location: location, length: 0))
                guard paragraph.length > 0 else { break }
                storage.addAttribute(.foolscapDual, value: DualColumn.none.rawValue, range: paragraph)
                location = NSMaxRange(paragraph)
            }
            storage.endEditing()
            isRestyling = true
            restyleParagraphs(in: group)
            isRestyling = false
            finishDualChange()
            return
        }

        guard let rightCue = currentCueParagraph(),
              let leftCue = cueParagraph(before: rightCue.location) else {
            NSSound.beep()
            return
        }

        let leftBlock = dialogueBlockRange(startingAtCue: leftCue)
        let rightBlock = dialogueBlockRange(startingAtCue: rightCue)

        storage.beginEditing()
        storage.addAttribute(.foolscapDual, value: DualColumn.left.rawValue, range: leftBlock)
        storage.addAttribute(.foolscapDual, value: DualColumn.right.rawValue, range: rightBlock)
        storage.endEditing()

        isRestyling = true
        restyleParagraphs(in: NSUnionRange(leftBlock, rightBlock))
        isRestyling = false
        finishDualChange()
    }

    private func finishDualChange() {
        invalidatePageBreaks()
        let paragraph = currentParagraphRange
        if paragraph.length > 0 {
            setTypingType(elementType(at: paragraph.location),
                          dual: dualColumn(at: paragraph.location),
                          block: tableBlock(at: paragraph.location))
        }
        onScriptChanged?()
        needsDisplay = true
    }

    // MARK: - Editing behaviour

    override func insertText(_ insertString: Any, replacementRange: NSRange) {
        var value = (insertString as? String)
            ?? (insertString as? NSAttributedString)?.string
            ?? ""
        let type = currentType

        // Typing the closing bracket of an auto-inserted pair steps over it
        // instead of doubling it up.
        if value == ")", type == .parenthetical, textAfterCaret() == ")" {
            setSelectedRange(NSRange(location: selectedRange().location + 1, length: 0))
            return
        }

        if type.isUppercase { value = value.uppercased() }
        super.insertText(value, replacementRange: replacementRange)
        autoDetectSceneHeading()
        maybeOfferCompletion()
    }

    /// The remainder of the current paragraph after the caret.
    private func textAfterCaret() -> String {
        let caret = selectedRange()
        guard caret.length == 0 else { return "" }
        let body = bodyRange(of: currentParagraphRange)
        guard caret.location <= NSMaxRange(body), caret.location >= body.location else { return "" }
        return (string as NSString).substring(with: NSRange(location: caret.location,
                                                            length: NSMaxRange(body) - caret.location))
    }

    /// Deletes the given range without registering a nested restyle pass.
    private func replaceText(in range: NSRange, with replacement: String) {
        guard shouldChangeText(in: range, replacementString: replacement) else { return }
        isRestyling = true
        textStorage?.replaceCharacters(in: range, with: replacement)
        isRestyling = false
        didChangeText()
    }

    override func insertNewline(_ sender: Any?) {
        // The caret sits inside an auto-inserted bracket pair; step past the
        // closing bracket so Return does not strand it on the next line.
        if currentType == .parenthetical, textAfterCaret() == ")" {
            setSelectedRange(NSRange(location: NSMaxRange(bodyRange(of: currentParagraphRange)), length: 0))
        }

        var paragraph = currentParagraphRange
        let type = currentType
        var body = (string as NSString).substring(with: bodyRange(of: paragraph))
            .trimmingCharacters(in: .whitespaces)

        // An untouched empty parenthetical is discarded rather than left behind.
        if type == .parenthetical, body == "()" {
            replaceText(in: bodyRange(of: paragraph), with: "")
            paragraph = currentParagraphRange
            body = ""
        }

        // Return on an empty non-action line drops back to action, the way
        // Final Draft and Celtx behave, instead of leaving a stranded cue.
        if body.isEmpty, type != .action {
            if paragraph.length > 0 {
                changeElementType(to: .action, forParagraphAt: paragraph.location)
            } else {
                // Nothing in storage to restyle: the line only exists as typing state.
                setTypingType(.action)
                reportElementChange()
            }
            return
        }

        // Carry the dual dialogue column into the next element, but only while
        // still inside the block: Return out to action leaves the pair.
        let column = currentDualColumn
        let block = column == .none ? nil : tableBlock(at: paragraph.location)

        super.insertNewline(sender)

        let next = type.nextOnReturn
        let staysInBlock = next == .dialogue || next == .parenthetical || next == .character
        let nextColumn = staysInBlock ? column : .none
        let nextBlock = staysInBlock ? block : nil

        let newParagraph = currentParagraphRange
        applyStyle(next, dual: nextColumn, block: nextBlock, to: newParagraph)
        setTypingType(next, dual: nextColumn, block: nextBlock)
        reportElementChange()
        onScriptChanged?()
    }

    override func insertTab(_ sender: Any?) {
        changeCurrentElementType(to: currentType.nextInCycle)
    }

    override func insertBacktab(_ sender: Any?) {
        changeCurrentElementType(to: currentType.previousInCycle)
    }

    override func didChangeText() {
        super.didChangeText()
        guard !isRestyling else { return }
        isRestyling = true
        restyleParagraphs(in: lastEditedRange ?? currentParagraphRange)
        isRestyling = false
        lastEditedRange = nil
        invalidatePageBreaks()
        reportElementChange()
        onScriptChanged?()
    }

    override func setSelectedRanges(_ ranges: [NSValue],
                                    affinity: NSSelectionAffinity,
                                    stillSelecting: Bool) {
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        guard !stillSelecting, !isRestyling else { return }
        let paragraph = currentParagraphRange
        if paragraph.length > 0 {
            setTypingType(elementType(at: paragraph.location),
                          dual: dualColumn(at: paragraph.location),
                          block: tableBlock(at: paragraph.location))
        }
        reportElementChange()
    }

    func textStorage(_ textStorage: NSTextStorage,
                     didProcessEditing editedMask: NSTextStorageEditActions,
                     range editedRange: NSRange,
                     changeInLength delta: Int) {
        if editedMask.contains(.editedCharacters) {
            lastEditedRange = editedRange
        }
    }

    private func reportElementChange() {
        let type = currentType
        if type != lastReportedType {
            lastReportedType = type
            onElementChanged?(type)
        }
    }

    private func autoDetectSceneHeading() {
        guard currentType == .action else { return }
        let paragraph = currentParagraphRange
        let body = (string as NSString).substring(with: bodyRange(of: paragraph))
            .trimmingCharacters(in: .whitespaces)
        guard body.count >= 4, Fountain.looksLikeSceneHeading(body) else { return }
        changeElementType(to: .sceneHeading, forParagraphAt: paragraph.location)
    }

    // MARK: - Character name completion

    /// Walks every paragraph in the document, passing its type, text and location.
    private func forEachParagraph(_ body: (ElementType, String, Int) -> Void) {
        guard let storage = textStorage, storage.length > 0 else { return }
        let text = storage.string as NSString
        var location = 0
        while location < text.length {
            let paragraph = text.paragraphRange(for: NSRange(location: location, length: 0))
            guard paragraph.length > 0 else { break }
            let content = text.substring(with: bodyRange(of: paragraph))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            body(elementType(at: paragraph.location), content, paragraph.location)
            location = NSMaxRange(paragraph)
        }
    }

    private func uniqueText(of wanted: ElementType) -> [String] {
        var results: [String] = []
        var seen = Set<String>()
        forEachParagraph { type, text, _ in
            guard type == wanted, !text.isEmpty, !seen.contains(text) else { return }
            seen.insert(text)
            results.append(text)
        }
        return results.sorted()
    }

    /// Every character cue used in the script.
    private func knownCharacterNames() -> [String] { uniqueText(of: .character) }

    override var rangeForUserCompletion: NSRange {
        // Character names contain spaces, so complete against the whole cue.
        if currentType == .character || currentType == .sceneHeading {
            return bodyRange(of: currentParagraphRange)
        }
        return super.rangeForUserCompletion
    }

    override func completions(forPartialWordRange charRange: NSRange,
                              indexOfSelectedItem index: UnsafeMutablePointer<Int>) -> [String]? {
        let partial = (string as NSString).substring(with: charRange).uppercased()
        switch currentType {
        case .character:
            let matches = knownCharacterNames().filter {
                $0.uppercased().hasPrefix(partial) && $0.uppercased() != partial
            }
            return matches.isEmpty ? nil : matches
        case .sceneHeading:
            let stock = ["INT. ", "EXT. ", "INT./EXT. ", "EST. "]
            let locations = knownSceneLocations()
            let all = stock + locations
            let matches = all.filter { $0.uppercased().hasPrefix(partial) && $0.uppercased() != partial }
            return matches.isEmpty ? nil : matches
        default:
            return super.completions(forPartialWordRange: charRange, indexOfSelectedItem: index)
        }
    }

    private func knownSceneLocations() -> [String] { uniqueText(of: .sceneHeading) }

    private func maybeOfferCompletion() {
        guard currentType == .character else { return }
        let partial = (string as NSString).substring(with: bodyRange(of: currentParagraphRange))
        guard partial.count >= 1 else { return }
        let hasMatch = knownCharacterNames().contains {
            $0.uppercased().hasPrefix(partial.uppercased()) && $0.uppercased() != partial.uppercased()
        }
        guard hasMatch else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.currentType == .character else { return }
            self.complete(nil)
        }
    }

    // MARK: - Page break guides

    private var cachedPageBreaks: [CGFloat]?

    func invalidatePageBreaks() { cachedPageBreaks = nil }

    /// Y offsets (in text-container space) where a new page begins.
    func pageBreakOffsets() -> [CGFloat] {
        if let cachedPageBreaks { return cachedPageBreaks }
        let breaks = computePageBreaks()
        cachedPageBreaks = breaks
        return breaks
    }

    private func computePageBreaks() -> [CGFloat] {
        guard let layoutManager, let textContainer else { return [] }
        layoutManager.ensureLayout(for: textContainer)
        var breaks: [CGFloat] = []
        var pageTop: CGFloat = 0
        var glyphIndex = 0
        let glyphCount = layoutManager.numberOfGlyphs

        while glyphIndex < glyphCount {
            var effective = NSRange()
            let fragment = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: &effective)
            if fragment.maxY - pageTop > PageGeometry.contentHeight {
                breaks.append(fragment.minY)
                pageTop = fragment.minY
            }
            guard effective.length > 0 else { break }
            glyphIndex = NSMaxRange(effective)
        }
        return breaks
    }

    var pageCount: Int { max(1, pageBreakOffsets().count + 1) }

    /// The page number the caret sits on.
    var currentPage: Int {
        guard let layoutManager, let textContainer else { return 1 }
        let glyphRange = layoutManager.glyphRange(forCharacterRange: selectedRange(), actualCharacterRange: nil)
        let rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
        let breaks = pageBreakOffsets()
        var page = 1
        for offset in breaks where rect.minY >= offset { page += 1 }
        return page
    }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        let origin = textContainerOrigin
        NSColor(white: 0.72, alpha: 1).setStroke()

        let path = NSBezierPath()
        path.lineWidth = 0.5
        path.setLineDash([4, 4], count: 2, phase: 0)

        for (index, offset) in pageBreakOffsets().enumerated() {
            let y = (offset + origin.y).rounded()
            guard y >= rect.minY - 20, y <= rect.maxY + 20 else { continue }
            path.move(to: NSPoint(x: origin.x, y: y))
            path.line(to: NSPoint(x: origin.x + PageGeometry.contentWidth, y: y))

            let label = "\(index + 2)." as NSString
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 9),
                .foregroundColor: NSColor(white: 0.55, alpha: 1),
            ]
            let size = label.size(withAttributes: attributes)
            label.draw(at: NSPoint(x: origin.x + PageGeometry.contentWidth - size.width, y: y + 2),
                       withAttributes: attributes)
        }
        path.stroke()

        if showsSceneNumbers { drawSceneNumbers(in: rect) }
        if (textStorage?.length ?? 0) == 0 { drawPlaceholder() }
    }

    /// Scene numbers sit out in both margins, the way a shooting script prints.
    private func drawSceneNumbers(in rect: NSRect) {
        guard let layoutManager, let textContainer else { return }
        let origin = textContainerOrigin
        let attributes: [NSAttributedString.Key: Any] = [
            .font: Typeface.regular,
            .foregroundColor: NSColor.black,
        ]

        var number = 0
        forEachParagraph { type, text, location in
            guard type == .sceneHeading, !text.isEmpty else { return }
            number += 1
            let paragraph = (self.string as NSString).paragraphRange(for: NSRange(location: location, length: 0))
            let glyphs = layoutManager.glyphRange(forCharacterRange: paragraph, actualCharacterRange: nil)
            guard glyphs.length > 0 else { return }
            // The used rect excludes the blank line a slug line carries above it.
            let used = layoutManager.lineFragmentUsedRect(forGlyphAt: glyphs.location,
                                                          effectiveRange: nil)
            let y = used.minY + origin.y
            guard y >= rect.minY - 30, y <= rect.maxY + 30 else { return }

            let label = "\(number)" as NSString
            let size = label.size(withAttributes: attributes)
            label.draw(at: NSPoint(x: origin.x - size.width - 18, y: y), withAttributes: attributes)
            label.draw(at: NSPoint(x: origin.x + PageGeometry.contentWidth + 18, y: y),
                       withAttributes: attributes)
        }
    }

    /// A first-run hint, shown only while the script is completely empty.
    private func drawPlaceholder() {
        let origin = textContainerOrigin
        let heading: [NSAttributedString.Key: Any] = [
            .font: Typeface.bold,
            .foregroundColor: NSColor(white: 0.62, alpha: 1),
        ]
        let body: [NSAttributedString.Key: Any] = [
            .font: Typeface.regular,
            .foregroundColor: NSColor(white: 0.68, alpha: 1),
        ]

        ("INT. SOMEWHERE - DAY" as NSString)
            .draw(at: NSPoint(x: origin.x, y: origin.y), withAttributes: heading)

        let lines = [
            "",
            "Start typing a slug line and Foolscap formats it for you.",
            "",
            "Tab            change the element type",
            "Return         start the element that usually comes next",
            "Control-D      pair two speeches as dual dialogue",
            "Command-/      open the help window",
        ]
        var y = origin.y + PageGeometry.lineHeight * 2
        for line in lines {
            (line as NSString).draw(at: NSPoint(x: origin.x, y: y), withAttributes: body)
            y += PageGeometry.lineHeight
        }
    }

    // MARK: - Model conversion

    func loadElements(_ elements: [ScriptElement]) {
        guard let storage = textStorage else { return }
        let result = ScriptRenderer.attributedString(for: elements)
        isRestyling = true
        storage.setAttributedString(result)
        isRestyling = false
        invalidatePageBreaks()
        setSelectedRange(NSRange(location: 0, length: 0))
        setTypingType(elements.first?.type ?? .sceneHeading)
        onScriptChanged?()
    }

    func currentElements() -> [ScriptElement] {
        var elements: [ScriptElement] = []
        forEachParagraph { type, text, location in
            guard !text.isEmpty else { return }
            elements.append(ScriptElement(type: type, text: text,
                                          dual: self.dualColumn(at: location)))
        }
        return elements
    }

    /// Scene headings with the character location of each, for the navigator.
    func sceneList() -> [(text: String, location: Int)] {
        var scenes: [(text: String, location: Int)] = []
        forEachParagraph { type, text, location in
            guard type == .sceneHeading, !text.isEmpty else { return }
            scenes.append((text, location))
        }
        return scenes
    }
}

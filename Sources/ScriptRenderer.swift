import AppKit

/// Which half of a dual dialogue pair a paragraph belongs to.
enum DualColumn: Int {
    case none = 0
    case left = 1
    case right = 2
}

extension NSAttributedString.Key {
    /// Stores the `DualColumn.rawValue` for every character in a paragraph.
    static let foolscapDual = NSAttributedString.Key(rawValue: "FoolscapDualColumn")
}

/// Turns script elements into styled text. The editor and the PDF exporter both
/// go through here so a page on screen and a page on paper cannot drift apart.
enum ScriptRenderer {

    // MARK: - Dual dialogue

    /// Indents inside a dual dialogue cell, in points from the cell's edge.
    private static func dualIndent(for type: ElementType) -> CGFloat {
        switch type {
        case .character:     return 64
        case .parenthetical: return 32
        default:             return 0
        }
    }

    /// One table per dual dialogue pair, and one block per column. Every
    /// paragraph in a column must share its block or each lands in its own cell.
    static func makeDualBlocks() -> [NSTextTableBlock] {
        let table = NSTextTable()
        table.numberOfColumns = 2
        table.layoutAlgorithm = .automaticLayoutAlgorithm
        table.hidesEmptyCells = false
        table.setContentWidth(PageGeometry.contentWidth, type: .absoluteValueType)

        return (0..<2).map { column in
            let block = NSTextTableBlock(table: table, startingRow: 0, rowSpan: 1,
                                         startingColumn: column, columnSpan: 1)
            block.setContentWidth(50, type: .percentageValueType)
            block.setWidth(4, type: .absoluteValueType, for: .padding, edge: .minX)
            block.setWidth(4, type: .absoluteValueType, for: .padding, edge: .maxX)
            return block
        }
    }

    private static func dualParagraphStyle(for type: ElementType,
                                           block: NSTextTableBlock) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = PageGeometry.lineHeight
        style.maximumLineHeight = PageGeometry.lineHeight
        style.lineBreakMode = .byWordWrapping
        style.textBlocks = [block]
        // Zero tail indent means "out to the edge of the cell".
        style.tailIndent = 0
        style.firstLineHeadIndent = dualIndent(for: type)
        style.headIndent = dualIndent(for: type)
        style.paragraphSpacingBefore = type == .character ? PageGeometry.lineHeight : 0
        return style
    }

    // MARK: - Attributes

    static func attributes(for type: ElementType,
                           dual: DualColumn = .none,
                           block: NSTextTableBlock? = nil,
                           atStart: Bool = false) -> [NSAttributedString.Key: Any] {
        guard dual != .none, let block else {
            var plain = type.attributes(atStart: atStart)
            plain[.foolscapDual] = DualColumn.none.rawValue
            return plain
        }
        return [
            .font: type.font,
            .paragraphStyle: dualParagraphStyle(for: type, block: block),
            .foregroundColor: NSColor.black,
            .foolscapElement: type.rawValue,
            .foolscapDual: dual.rawValue,
        ]
    }

    /// Reads the table block already applied to a paragraph, so an edit inside a
    /// dual pair keeps using that pair's table rather than starting a new one.
    static func block(in attributes: [NSAttributedString.Key: Any]) -> NSTextTableBlock? {
        (attributes[.paragraphStyle] as? NSParagraphStyle)?.textBlocks.first as? NSTextTableBlock
    }

    // MARK: - Whole scripts

    /// Groups of consecutive elements that form dual dialogue pairs.
    /// Returns the index ranges so each group can share one table.
    static func dualGroups(in elements: [ScriptElement]) -> [Range<Int>] {
        var groups: [Range<Int>] = []
        var start: Int?
        for (index, element) in elements.enumerated() {
            if element.dual == .none {
                if let begin = start { groups.append(begin..<index) }
                start = nil
            } else if start == nil {
                start = index
            }
        }
        if let begin = start { groups.append(begin..<elements.count) }
        return groups
    }

    static func attributedString(for elements: [ScriptElement]) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let groups = dualGroups(in: elements)

        // A table block per column, for whichever group an element falls in.
        var blocksByIndex: [Int: NSTextTableBlock] = [:]
        for group in groups {
            let blocks = makeDualBlocks()
            for index in group {
                blocksByIndex[index] = elements[index].dual == .right ? blocks[1] : blocks[0]
            }
        }

        for (index, element) in elements.enumerated() {
            let text = index == elements.count - 1 ? element.text : element.text + "\n"
            result.append(NSAttributedString(
                string: text,
                attributes: attributes(for: element.type,
                                       dual: element.dual,
                                       block: blocksByIndex[index],
                                       atStart: index == 0)))
        }

        if result.length == 0 {
            result.append(NSAttributedString(string: "",
                                             attributes: attributes(for: .sceneHeading, atStart: true)))
        }
        return result
    }

    // MARK: - Scene numbers

    /// The scene number shown against each scene heading, in document order.
    static func sceneNumbers(for elements: [ScriptElement]) -> [Int: Int] {
        var numbers: [Int: Int] = [:]
        var next = 1
        for (index, element) in elements.enumerated() where element.type == .sceneHeading {
            numbers[index] = next
            next += 1
        }
        return numbers
    }
}

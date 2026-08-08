import AppKit

extension NSAttributedString.Key {
    /// Stores the `ElementType.rawValue` for every character in a paragraph.
    static let foolscapElement = NSAttributedString.Key(rawValue: "FoolscapElementType")
}

/// US letter spec-script geometry, in points (72pt = 1 inch).
enum PageGeometry {
    static let width: CGFloat = 8.5 * 72          // 612
    static let height: CGFloat = 11 * 72          // 792
    static let marginLeft: CGFloat = 1.5 * 72     // 108
    static let marginRight: CGFloat = 1.0 * 72    // 72
    static let marginTop: CGFloat = 1.0 * 72      // 72
    static let marginBottom: CGFloat = 1.0 * 72   // 72

    /// 6.0 inches == 60 columns of 12pt Courier.
    static let contentWidth: CGFloat = width - marginLeft - marginRight   // 432
    /// 9.0 inches == 54 lines at 6 lines per inch.
    static let contentHeight: CGFloat = height - marginTop - marginBottom // 648

    /// Screenplays are set at 6 lines per inch.
    static let lineHeight: CGFloat = 12
}

enum Typeface {
    static let size: CGFloat = 12

    static let regular: NSFont = {
        for name in ["Courier Prime", "Courier Final Draft", "Courier New", "Courier"] {
            if let font = NSFont(name: name, size: size) { return font }
        }
        return NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
    }()

    static let bold: NSFont = {
        let bolded = NSFontManager.shared.convert(regular, toHaveTrait: .boldFontMask)
        return bolded
    }()
}

enum ElementType: Int, CaseIterable {
    case sceneHeading = 0
    case action = 1
    case character = 2
    case parenthetical = 3
    case dialogue = 4
    case transition = 5

    var displayName: String {
        switch self {
        case .sceneHeading:  return "Scene Heading"
        case .action:        return "Action"
        case .character:     return "Character"
        case .parenthetical: return "Parenthetical"
        case .dialogue:      return "Dialogue"
        case .transition:    return "Transition"
        }
    }

    /// Elements that are always typed in caps.
    var isUppercase: Bool {
        switch self {
        case .sceneHeading, .character, .transition: return true
        default: return false
        }
    }

    /// What pressing Return at the end of this element produces next.
    var nextOnReturn: ElementType {
        switch self {
        case .sceneHeading:  return .action
        case .action:        return .action
        case .character:     return .dialogue
        case .parenthetical: return .dialogue
        case .dialogue:      return .action
        case .transition:    return .sceneHeading
        }
    }

    /// Tab cycles forward through the element list; Shift-Tab cycles back.
    var nextInCycle: ElementType {
        ElementType(rawValue: (rawValue + 1) % ElementType.allCases.count)!
    }

    var previousInCycle: ElementType {
        let count = ElementType.allCases.count
        return ElementType(rawValue: (rawValue - 1 + count) % count)!
    }

    var font: NSFont {
        self == .sceneHeading ? Typeface.bold : Typeface.regular
    }

    /// Indents are measured from the left edge of the text column, which already
    /// sits at the 1.5" page margin.
    var paragraphStyle: NSParagraphStyle { Self.styles[rawValue] }

    private static let styles: [NSParagraphStyle] = ElementType.allCases.map { type in
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = PageGeometry.lineHeight
        style.maximumLineHeight = PageGeometry.lineHeight
        style.lineBreakMode = .byWordWrapping

        switch type {
        case .sceneHeading:
            style.headIndent = 0
            style.firstLineHeadIndent = 0
            style.tailIndent = PageGeometry.contentWidth
            // Two blank lines above a slug line.
            style.paragraphSpacingBefore = PageGeometry.lineHeight * 2
        case .action:
            style.headIndent = 0
            style.firstLineHeadIndent = 0
            style.tailIndent = PageGeometry.contentWidth
            style.paragraphSpacingBefore = PageGeometry.lineHeight
        case .character:
            style.headIndent = 2.2 * 72
            style.firstLineHeadIndent = 2.2 * 72
            style.tailIndent = PageGeometry.contentWidth
            style.paragraphSpacingBefore = PageGeometry.lineHeight
        case .parenthetical:
            style.headIndent = 1.6 * 72
            style.firstLineHeadIndent = 1.6 * 72
            style.tailIndent = 4.0 * 72
            style.paragraphSpacingBefore = 0
        case .dialogue:
            style.headIndent = 1.0 * 72
            style.firstLineHeadIndent = 1.0 * 72
            style.tailIndent = 4.5 * 72
            style.paragraphSpacingBefore = 0
        case .transition:
            // Transitions sit flush against the right margin.
            style.alignment = .right
            style.headIndent = 2.0 * 72
            style.firstLineHeadIndent = 2.0 * 72
            style.tailIndent = PageGeometry.contentWidth
            style.paragraphSpacingBefore = PageGeometry.lineHeight
        }
        return style
    }

    /// The same style with the leading blank line removed, for the paragraph
    /// that opens the script so page one does not start low.
    var paragraphStyleAtStart: NSParagraphStyle { Self.startStyles[rawValue] }

    private static let startStyles: [NSParagraphStyle] = ElementType.allCases.map { type in
        let style = type.paragraphStyle.mutableCopy() as! NSMutableParagraphStyle
        style.paragraphSpacingBefore = 0
        return style
    }

    var attributes: [NSAttributedString.Key: Any] { attributes(atStart: false) }

    func attributes(atStart: Bool) -> [NSAttributedString.Key: Any] {
        [
            .font: font,
            .paragraphStyle: atStart ? paragraphStyleAtStart : paragraphStyle,
            .foregroundColor: NSColor.black,
            .foolscapElement: rawValue,
        ]
    }
}

/// One paragraph of a screenplay: a type, its text, and which half of a dual
/// dialogue pair it belongs to (`.none` for the overwhelming majority).
struct ScriptElement {
    var type: ElementType
    var text: String
    var dual: DualColumn = .none
}

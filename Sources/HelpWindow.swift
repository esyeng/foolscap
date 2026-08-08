import AppKit

/// A single always-available reference window: how to get started, what every
/// key does, and what the app quietly does on your behalf.
final class HelpWindowController: NSWindowController {

    static let shared = HelpWindowController()

    private init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 660),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false)
        window.title = "Foolscap Help"
        window.isReleasedWhenClosed = false
        super.init(window: window)
        buildContent()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show() {
        window?.center()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    // MARK: - Content

    private func buildContent() {
        guard let window else { return }

        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 640, height: 660))
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = true
        textView.backgroundColor = .textBackgroundColor
        textView.textContainerInset = NSSize(width: 28, height: 26)
        textView.textContainer?.lineFragmentPadding = 0
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textStorage?.setAttributedString(Self.referenceText())

        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 640, height: 660))
        scrollView.documentView = textView
        scrollView.hasVerticalScroller = true
        scrollView.autoresizingMask = [.width, .height]
        scrollView.drawsBackground = true

        window.contentView = scrollView
    }

    // MARK: - Text

    private static func title(_ text: String) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.paragraphSpacingBefore = 22
        style.paragraphSpacing = 8
        return NSAttributedString(string: text + "\n", attributes: [
            .font: NSFont.systemFont(ofSize: 15, weight: .semibold),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: style,
        ])
    }

    private static func body(_ text: String) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.paragraphSpacing = 8
        style.lineSpacing = 2
        return NSAttributedString(string: text + "\n", attributes: [
            .font: NSFont.systemFont(ofSize: 12),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: style,
        ])
    }

    /// A left column of keys or terms with an explanation beside it.
    private static func row(_ term: String, _ explanation: String) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.tabStops = [NSTextTab(textAlignment: .left, location: 150)]
        style.headIndent = 150
        style.paragraphSpacing = 3
        let result = NSMutableAttributedString(string: term + "\t", attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: style,
        ])
        result.append(NSAttributedString(string: explanation + "\n", attributes: [
            .font: NSFont.systemFont(ofSize: 12),
            .foregroundColor: NSColor.secondaryLabelColor,
            .paragraphStyle: style,
        ]))
        return result
    }

    static func referenceText() -> NSAttributedString {
        let text = NSMutableAttributedString()

        text.append(NSAttributedString(string: "Foolscap\n", attributes: [
            .font: NSFont.systemFont(ofSize: 24, weight: .bold),
            .foregroundColor: NSColor.labelColor,
        ]))
        text.append(body("A screenplay editor that handles the formatting so you can watch the scene instead of the margins. Your work is saved as Fountain, a plain-text format that opens in Final Draft, Highland, WriterDuet and Celtx, so nothing you write is trapped in here."))

        text.append(title("Getting started"))
        text.append(body("Type a slug line first — begin with INT. or EXT. and Foolscap recognises it and sets it in bold caps. Press Return and you are in action. Press Tab to reach a character cue, type the name, press Return, and you are in dialogue. That loop covers most of a screenplay."))
        text.append(body("The pop-up at the bottom left always names the element you are in, and changes it if you pick from it."))

        text.append(title("Elements"))
        text.append(row("Scene Heading", "Where and when. INT. KITCHEN - NIGHT. Bold caps, at the left margin."))
        text.append(row("Action", "What we see. Full width, present tense."))
        text.append(row("Character", "Who speaks. Caps, indented 2.2 inches."))
        text.append(row("Parenthetical", "How a line is delivered. (quietly). Use sparingly."))
        text.append(row("Dialogue", "What they say. A 3.5 inch column under the cue."))
        text.append(row("Transition", "CUT TO:, FADE OUT. Flush against the right margin."))

        text.append(title("Keys"))
        text.append(row("Tab", "Next element type"))
        text.append(row("Shift-Tab", "Previous element type"))
        text.append(row("Return", "End this element and start the one that usually follows"))
        text.append(row("Command 1-6", "Jump straight to an element type"))
        text.append(row("Control-D", "Pair this speech with the one above as dual dialogue"))
        text.append(row("Shift-Command-N", "Show or hide scene numbers"))
        text.append(row("Command-F", "Find"))
        text.append(row("Shift-Command-E", "Export a PDF"))
        text.append(row("Command-P", "Print"))
        text.append(row("Command-/", "Open this window"))

        text.append(title("What Foolscap does on its own"))
        text.append(row("INT. / EXT.", "Typing either at the start of an action line makes it a scene heading."))
        text.append(row("Capitals", "Scene headings, character cues and transitions are always capitalised."))
        text.append(row("Brackets", "Switching to a parenthetical inserts ( ) and puts the caret inside. Leave it empty and it removes itself."))
        text.append(row("Empty cue", "Return on a character cue you never filled in drops back to action."))
        text.append(row("Names", "Character names you have already used complete themselves as you type a cue."))
        text.append(row("Page breaks", "The dashed lines show where each page ends. The count is in the status bar."))

        text.append(title("Dual dialogue"))
        text.append(body("Two people talking over each other, printed side by side. Write both speeches one after the other in the normal way, put the caret in the second one, and press Control-D. The pair moves into two columns. Control-D again splits them back apart."))
        text.append(body("Foolscap writes this as Fountain's caret marker, so other screenwriting apps read it as dual dialogue too."))

        text.append(title("Scene numbers"))
        text.append(body("Shift-Command-N numbers every scene in order and prints the number in both margins, the way a shooting script does. The numbers are stored in the file as #1#, #2# and so on, and they renumber themselves whenever you add or move a scene."))

        text.append(title("The scene list"))
        text.append(body("Every slug line appears in the sidebar on the left. Click one to jump to it. It is the fastest way to see the shape of what you have written."))

        text.append(title("Title page"))
        text.append(body("File ▸ Title Page… holds the title, credit, author, draft date and contact details. It prints as the first page of an exported PDF, and is skipped entirely if you leave it blank."))

        text.append(title("Saving and sharing"))
        text.append(row(".fountain", "Your script. Plain text, readable anywhere, the format Foolscap saves in."))
        text.append(row("PDF", "For sending out. Standard spec layout, unnumbered first page, title page in front."))
        text.append(row("Plain text", "An indented copy with no markup, for anyone who just wants to read it."))

        text.append(title("Page layout"))
        text.append(body("12pt Courier on US Letter. 1.5 inch left margin, 1 inch on the other three sides, 6 lines to the inch — the standard a reader expects, which is why a page runs about a minute of screen time."))

        return text
    }
}

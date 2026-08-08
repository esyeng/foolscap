import AppKit

/// Drives the editor through a short scene using the same code paths as real
/// typing, checks the elements that come out, and renders the window to a PNG.
/// Run with `Foolscap --uitest [output.png]`.
func runUITest(writingTo path: String?) -> Int32 {
    var failures = 0
    func check(_ condition: Bool, _ description: String) {
        print(condition ? "  ok   \(description)" : "  FAIL \(description)")
        if !condition { failures += 1 }
    }

    let application = NSApplication.shared
    application.setActivationPolicy(.accessory)

    let document = ScreenplayDocument()
    let controller = DocumentWindowController()
    document.addWindowController(controller)
    controller.attach(document: document)

    guard let window = controller.window else {
        print("  FAIL no window")
        return 1
    }
    window.setIsVisible(false)

    let editor = controller.screenplayTextView!
    window.makeFirstResponder(editor)

    func type(_ text: String) { editor.insertText(text, replacementRange: editor.selectedRange()) }

    // A slug line should announce itself as soon as INT./EXT. is recognised.
    type("INT. DINER - NIGHT")
    check(editor.currentType == .sceneHeading, "typing INT. switches to a scene heading")

    editor.insertNewline(nil)
    check(editor.currentType == .action, "Return after a scene heading gives action")

    type("Rain hammers the windows.")
    editor.insertNewline(nil)
    editor.insertTab(nil)
    check(editor.currentType == .character, "Tab from action reaches a character cue")

    type("mara")
    check(editor.currentElements().last?.text == "MARA", "character cues are forced to caps")

    editor.insertNewline(nil)
    check(editor.currentType == .dialogue, "Return after a cue gives dialogue")

    editor.insertBacktab(nil)
    check(editor.currentType == .parenthetical, "Shift-Tab from dialogue gives a parenthetical")
    check(editor.currentElements().last?.text == "()", "an empty parenthetical gets its brackets")

    type("not looking up")
    check(editor.currentElements().last?.text == "(not looking up)", "typing lands inside the brackets")

    editor.insertNewline(nil)
    check(editor.currentType == .dialogue, "Return after a parenthetical returns to dialogue")
    type("You're late.")

    editor.insertNewline(nil)
    check(editor.currentType == .action, "Return after dialogue gives action")

    editor.changeCurrentElementType(to: .transition)
    type("cut to:")
    check(editor.currentElements().last?.text == "CUT TO:", "transitions are forced to caps")

    editor.insertNewline(nil)
    check(editor.currentType == .sceneHeading, "Return after a transition gives a scene heading")
    type("EXT. PARKING LOT - CONTINUOUS")

    // Return on an empty cue should fall back to action rather than strand it.
    editor.insertNewline(nil)
    editor.insertTab(nil)
    check(editor.currentType == .character, "Tab reaches a cue again")
    editor.insertNewline(nil)
    check(editor.currentType == .action, "Return on an empty cue falls back to action")

    let expected: [ElementType] = [.sceneHeading, .action, .character, .parenthetical,
                                   .dialogue, .transition, .sceneHeading]
    let produced = editor.currentElements().map(\.type)
    if produced != expected {
        print("  --   produced:")
        for element in editor.currentElements() {
            print("       \(element.type.displayName.padding(toLength: 15, withPad: " ", startingAt: 0)) |\(element.text)|")
        }
    }
    check(produced == expected, "element sequence is \(produced.map(\.displayName))")

    check(editor.sceneList().count == 2, "scene navigator lists \(editor.sceneList().count) scenes")
    check(editor.pageCount == 1, "short scene fits on one page")

    // Round trip the live editor contents through Fountain.
    var script = Screenplay()
    script.elements = editor.currentElements()
    let reparsed = Fountain.parse(Fountain.write(script))
    check(reparsed.elements.map(\.type) == expected, "typed scene survives a Fountain round trip")

    // --- Dual dialogue from the keyboard ---
    // Kept so the typed scene can be restored for the save/reopen check.
    let typedElements = editor.currentElements()
    editor.loadElements([
        ScriptElement(type: .sceneHeading, text: "INT. KITCHEN - DAY"),
        ScriptElement(type: .character, text: "MARA"),
        ScriptElement(type: .dialogue, text: "You never listen."),
        ScriptElement(type: .character, text: "DEAN"),
        ScriptElement(type: .dialogue, text: "That is not fair."),
        ScriptElement(type: .action, text: "They both stop."),
    ])

    // Put the caret in the second speech and pair it with the first.
    let deanCue = editor.string.range(of: "DEAN").map {
        editor.string.distance(from: editor.string.startIndex, to: $0.lowerBound)
    }
    check(deanCue != nil, "found the second character cue")
    editor.setSelectedRange(NSRange(location: deanCue ?? 0, length: 0))
    check(editor.canToggleDualDialogue, "the second speech can be paired with the first")

    editor.toggleDualDialogue()
    let paired = editor.currentElements().map(\.dual)
    check(paired == [.none, .left, .left, .right, .right, .none],
          "Control-D pairs both speeches, got \(paired.map(\.rawValue))")

    // Both cues must now share a line, in opposite columns.
    func frame(of needle: String) -> NSRect? {
        guard let layoutManager = editor.layoutManager, let container = editor.textContainer,
              let found = editor.string.range(of: needle) else { return nil }
        let start = editor.string.distance(from: editor.string.startIndex, to: found.lowerBound)
        let paragraph = (editor.string as NSString).paragraphRange(for: NSRange(location: start, length: 0))
        let glyphs = layoutManager.glyphRange(forCharacterRange: paragraph, actualCharacterRange: nil)
        return layoutManager.boundingRect(forGlyphRange: glyphs, in: container)
    }
    if let mara = frame(of: "MARA"), let dean = frame(of: "DEAN") {
        check(abs(mara.minY - dean.minY) < 1, "paired cues share a line in the editor")
        check(mara.minX < PageGeometry.contentWidth / 2 && dean.minX > PageGeometry.contentWidth / 2,
              "paired cues sit in opposite columns")
    } else {
        check(false, "could not measure the paired cues")
    }

    // Typing inside a paired speech stays in its column.
    if let deanLine = editor.string.range(of: "That is not fair.") {
        let end = editor.string.distance(from: editor.string.startIndex, to: deanLine.upperBound)
        editor.setSelectedRange(NSRange(location: end, length: 0))
        type(" Really.")
        check(editor.currentDualColumn == .right, "typing inside a paired speech stays in its column")
    }

    editor.setSelectedRange(NSRange(location: deanCue ?? 0, length: 0))
    editor.toggleDualDialogue()
    check(editor.currentElements().allSatisfy { $0.dual == .none },
          "Control-D again splits the pair back apart")

    // --- Scene numbers ---
    editor.showsSceneNumbers = true
    check(editor.showsSceneNumbers, "scene numbering can be switched on")
    editor.showsSceneNumbers = false

    // Back to the typed scene for the remaining checks.
    editor.loadElements(typedElements)

    // --- Help ---
    let help = HelpWindowController.shared
    check(help.window != nil, "the help window builds")
    let reference = HelpWindowController.referenceText().string
    check(reference.count > 1500, "the help reference has real content (\(reference.count) characters)")
    for topic in ["Getting started", "Tab", "Control-D", "Shift-Command-N", "Dual dialogue",
                  "Scene numbers", "Fountain", "Title page"] {
        check(reference.contains(topic), "help covers \(topic)")
    }

    // Save and reopen through the document class, the way the File menu does.
    do {
        let saved = try document.data(ofType: "org.fountain.final-draft-format")
        let reopened = ScreenplayDocument()
        try reopened.read(from: saved, ofType: "org.fountain.final-draft-format")
        check(reopened.elements().map(\.type) == expected, "saving and reopening keeps the elements")
        check(reopened.titlePage.title == document.titlePage.title, "saving and reopening keeps the title page")
    } catch {
        check(false, "save and reopen threw \(error)")
    }

    if let path {
        // Render a document that exercises both new features.
        editor.loadElements([
            ScriptElement(type: .sceneHeading, text: "INT. KITCHEN - DAY"),
            ScriptElement(type: .action, text: "Mara scrubs a pan that is already clean."),
            ScriptElement(type: .character, text: "MARA", dual: .left),
            ScriptElement(type: .dialogue, text: "You never listen to a word I say.", dual: .left),
            ScriptElement(type: .character, text: "DEAN", dual: .right),
            ScriptElement(type: .dialogue, text: "That is not remotely fair.", dual: .right),
            ScriptElement(type: .action, text: "They both stop."),
            ScriptElement(type: .sceneHeading, text: "EXT. DRIVEWAY - MOMENTS LATER"),
            ScriptElement(type: .action, text: "The car does not start."),
        ])
        editor.showsSceneNumbers = true

        // Show the window and let the run loop settle so everything lays out,
        // draws, and the debounced scene list refreshes before capture.
        window.setIsVisible(true)
        window.orderFront(nil)
        RunLoop.current.run(until: Date().addingTimeInterval(1.0))
        window.contentView?.layoutSubtreeIfNeeded()
        window.display()

        // Render the editor itself: the surrounding chrome is layer backed and
        // does not come through a cached bitmap.
        let area = NSRect(x: 0, y: 0, width: editor.frame.width, height: 420)
        let pdf = editor.dataWithPDF(inside: area)
        try? pdf.write(to: URL(fileURLWithPath: path))
        print("  ..   editor rendered to \(path) (\(pdf.count) bytes)")
        print("  ..   window \(Int(window.frame.width))x\(Int(window.frame.height)), "
              + "editor \(Int(editor.frame.width))x\(Int(editor.frame.height)), "
              + "scenes listed: \(editor.sceneList().count)")
    }

    print(failures == 0 ? "\nAll interface checks passed." : "\n\(failures) interface check(s) failed.")
    return failures == 0 ? 0 : 1
}

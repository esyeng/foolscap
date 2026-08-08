import AppKit

// A headless check of the parts that do not need a window: Fountain round
// tripping, pagination and PDF rendering. Run with `Foolscap --selftest`.
func runSelfTest() -> Int32 {
    var failures = 0

    func check(_ condition: Bool, _ description: String) {
        print(condition ? "  ok   \(description)" : "  FAIL \(description)")
        if !condition { failures += 1 }
    }

    let sample = """
    Title: The Long Way Down
    Credit: Written by
    Author: E. Keats
    Draft date: 8 August 2026

    INT. DINER - NIGHT

    Rain hammers the windows. MARA, 30s, nurses a cold coffee.

    MARA
    (not looking up)
    You're late.

    DEAN
    Traffic.

    MARA
    It's always traffic.

    CUT TO:

    EXT. PARKING LOT - CONTINUOUS

    Dean walks to his car. He does not look back.

    FADE OUT.
    """

    let script = Fountain.parse(sample)
    check(script.titlePage.title == "The Long Way Down", "title page title parsed")
    check(script.titlePage.author == "E. Keats", "title page author parsed")

    let types = script.elements.map(\.type)
    check(types.first == .sceneHeading, "first element is a scene heading")
    check(types.contains(.parenthetical), "parenthetical recognised")
    check(types.filter { $0 == .character }.count == 3, "three character cues, got \(types.filter { $0 == .character }.count)")
    check(types.filter { $0 == .dialogue }.count == 3, "three dialogue blocks, got \(types.filter { $0 == .dialogue }.count)")
    check(types.filter { $0 == .transition }.count == 2, "two transitions, got \(types.filter { $0 == .transition }.count)")
    check(types.filter { $0 == .sceneHeading }.count == 2, "two scene headings")

    // Round trip: writing then re-parsing must produce the same elements.
    let written = Fountain.write(script)
    let reparsed = Fountain.parse(written)
    check(reparsed.elements.count == script.elements.count,
          "element count survives a round trip (\(script.elements.count) -> \(reparsed.elements.count))")
    let sameTypes = zip(script.elements, reparsed.elements).allSatisfy { $0.type == $1.type }
    let sameText = zip(script.elements, reparsed.elements).allSatisfy { $0.text == $1.text }
    check(sameTypes, "element types survive a round trip")
    check(sameText, "element text survives a round trip")
    check(reparsed.titlePage.title == script.titlePage.title, "title page survives a round trip")

    // Awkward cases that could be misread on the way back in.
    let tricky = Screenplay(titlePage: TitlePage(), elements: [
        ScriptElement(type: .action, text: "THE DOOR SLAMS."),
        ScriptElement(type: .character, text: "Doctor Nine"),
        ScriptElement(type: .dialogue, text: "(the quiet part)"),
        ScriptElement(type: .sceneHeading, text: "THE VOID"),
        ScriptElement(type: .transition, text: "SMASH"),
    ])
    let trickyRound = Fountain.parse(Fountain.write(tricky))
    check(trickyRound.elements.count == tricky.elements.count,
          "forced elements keep their count (\(trickyRound.elements.count))")
    check(zip(tricky.elements, trickyRound.elements).allSatisfy { $0.type == $1.type },
          "forced elements keep their types")
    check(zip(tricky.elements, trickyRound.elements).allSatisfy { $0.text == $1.text },
          "forced elements keep their text")

    // Pagination and PDF rendering.
    var long: [ScriptElement] = []
    for index in 1...60 {
        long.append(ScriptElement(type: .sceneHeading, text: "INT. ROOM \(index) - DAY"))
        long.append(ScriptElement(type: .action, text: String(repeating: "Someone paces the room. ", count: 6)))
        long.append(ScriptElement(type: .character, text: "MARA"))
        long.append(ScriptElement(type: .dialogue, text: "We have been here before."))
    }
    let pages = PDFExport.pageCount(for: long)
    check(pages > 1, "a long script paginates into \(pages) pages")

    let document = PDFExport.makePDF(elements: script.elements, titlePage: script.titlePage)
    check(document.pageCount >= 2, "PDF has a title page plus content (\(document.pageCount) pages)")
    let outputURL = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("foolscap-selftest.pdf")
    check(document.write(to: outputURL), "PDF written to \(outputURL.path)")
    if let reopened = PDFDocumentReader.text(at: outputURL) {
        check(reopened.contains("MARA"), "rendered PDF contains dialogue text")
    } else {
        check(false, "rendered PDF could be reopened")
    }

    // --- Dual dialogue ---
    let dualSource = """
    INT. KITCHEN - DAY

    MARA
    You never listen to me.

    DEAN ^
    That is not remotely fair.

    They both stop.
    """
    let dualScript = Fountain.parse(dualSource)
    let dualColumns = dualScript.elements.map(\.dual)
    check(dualColumns == [.none, .left, .left, .right, .right, .none],
          "dual dialogue columns parsed as \(dualColumns.map(\.rawValue))")
    check(dualScript.elements[3].text == "DEAN", "the dual marker is stripped from the cue")

    let dualWritten = Fountain.write(dualScript)
    check(dualWritten.contains("DEAN ^"), "dual dialogue is written back with its caret")
    let dualReparsed = Fountain.parse(dualWritten)
    check(dualReparsed.elements.map(\.dual) == dualColumns, "dual dialogue survives a round trip")

    // The real proof: both cues must land on the same line, in different columns.
    func paragraphFrames(for elements: [ScriptElement]) -> [(text: String, rect: NSRect)] {
        let storage = NSTextStorage()
        storage.setAttributedString(ScriptRenderer.attributedString(for: elements))
        let layoutManager = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: PageGeometry.contentWidth,
                                                     height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        layoutManager.addTextContainer(container)
        storage.addLayoutManager(layoutManager)
        layoutManager.ensureLayout(for: container)

        var frames: [(String, NSRect)] = []
        let text = storage.string as NSString
        var location = 0
        while location < text.length {
            let paragraph = text.paragraphRange(for: NSRange(location: location, length: 0))
            guard paragraph.length > 0 else { break }
            let glyphs = layoutManager.glyphRange(forCharacterRange: paragraph, actualCharacterRange: nil)
            frames.append((text.substring(with: paragraph).trimmingCharacters(in: .newlines),
                           layoutManager.boundingRect(forGlyphRange: glyphs, in: container)))
            location = NSMaxRange(paragraph)
        }
        return withExtendedLifetime(storage) { frames }
    }

    let dualFrames = paragraphFrames(for: dualScript.elements)
    if dualFrames.count == 6 {
        let leftCue = dualFrames[1].rect
        let rightCue = dualFrames[3].rect
        check(abs(leftCue.minY - rightCue.minY) < 1,
              "both cues sit on the same line (y \(Int(leftCue.minY)) and \(Int(rightCue.minY)))")
        check(rightCue.minX > PageGeometry.contentWidth / 2,
              "the second speaker is in the right column (x \(Int(rightCue.minX)))")
        check(leftCue.minX < PageGeometry.contentWidth / 2,
              "the first speaker is in the left column (x \(Int(leftCue.minX)))")
        check(dualFrames[5].rect.minY > leftCue.maxY - 1,
              "action after the pair returns below both columns")
        check(dualFrames[5].rect.minX < 2,
              "action after the pair starts back at the left margin (x \(Int(dualFrames[5].rect.minX)))")
    } else {
        check(false, "expected 6 paragraphs in the dual sample, got \(dualFrames.count)")
    }

    // A caret with nothing beside it is not dual dialogue.
    let orphan = Fountain.parse("INT. ROOM - DAY\n\nMARA ^\nAlone in here.\n")
    check(orphan.elements.allSatisfy { $0.dual == .none },
          "a dual marker with no block above it is ignored")

    // --- Scene numbers ---
    let numbered = Fountain.parse("INT. ONE - DAY #1#\n\nAction.\n\nEXT. TWO - NIGHT #2#\n\nMore.\n")
    check(numbered.showsSceneNumbers, "scene numbers in a file switch numbering on")
    check(numbered.elements.first?.text == "INT. ONE - DAY", "the number is stripped from the heading")
    var toNumber = Fountain.parse("INT. ONE - DAY\n\nAction.\n\nEXT. TWO - NIGHT\n\nMore.\n")
    check(!toNumber.showsSceneNumbers, "a file without numbers leaves numbering off")
    toNumber.showsSceneNumbers = true
    let numberedOut = Fountain.write(toNumber)
    check(numberedOut.contains("INT. ONE - DAY #1#") && numberedOut.contains("EXT. TWO - NIGHT #2#"),
          "scene numbers are written in order")
    check(Fountain.parse(numberedOut).elements.map(\.text) == toNumber.elements.map(\.text),
          "numbering does not disturb the text on a round trip")

    let numberedPDF = PDFExport.makePDF(elements: numbered.elements, titlePage: TitlePage(),
                                        showsSceneNumbers: true)
    check(numberedPDF.pageCount == 1, "a numbered script still renders")
    check(numberedPDF.string?.contains("INT. ONE - DAY") ?? false, "numbered PDF keeps its headings")

    let showcaseAlignment = Fountain.parse("""
    INT. KITCHEN - DAY

    Mara scrubs a pan.

    EXT. DRIVEWAY - MOMENTS LATER

    The car does not start.

    INT. CAR - CONTINUOUS

    She tries again.
    """).elements

    // Scene numbers must sit level with their headings, not above or below.
    // Both a negative first offset and a whole blank line of drift have slipped
    // through here before.
    let offsets = PDFExport.sceneNumberOffsets(for: showcaseAlignment)
    let headingFrames = paragraphFrames(for: showcaseAlignment).enumerated()
        .filter { showcaseAlignment[$0.offset].type == .sceneHeading }
        .map(\.element.rect)
    check(offsets.count == headingFrames.count,
          "one scene number for each heading (\(offsets.count) of \(headingFrames.count))")
    check(offsets.allSatisfy { $0 >= 0 }, "no scene number is placed above the page (\(offsets))")
    check(offsets == offsets.sorted(), "scene numbers run down the page in order")
    let drift = zip(offsets, headingFrames).map { abs($0 - $1.minY) }
    check(drift.allSatisfy { $0 < PageGeometry.lineHeight },
          "each scene number sits level with its heading (drift \(drift.map { Int($0) }))")

    // A page exercising both features, kept for eyeballing after layout changes.
    let showcase = Fountain.parse("""
    INT. KITCHEN - DAY

    Mara scrubs a pan that is already clean. Dean stands in the doorway.

    MARA
    (not turning around)
    You never listen to a word I say.

    DEAN ^
    That is not remotely fair and you know it.

    They both stop. The tap runs.

    EXT. DRIVEWAY - MOMENTS LATER

    The car does not start.

    FADE OUT.
    """)
    let showcaseURL = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("foolscap-selftest-features.pdf")
    check(PDFExport.write(elements: showcase.elements, titlePage: TitlePage(),
                          showsSceneNumbers: true, to: showcaseURL),
          "dual dialogue and numbering render to \(showcaseURL.path)")

    // Printing lays the same pages into one tall view.
    let printView = PDFExport.makePrintView(elements: long, titlePage: TitlePage())
    var printRange = NSRange()
    let knowsRange = printView.knowsPageRange(&printRange)
    check(knowsRange && printRange.length == pages,
          "print view reports \(printRange.length) pages against \(pages) laid out")

    print(failures == 0 ? "\nAll checks passed." : "\n\(failures) check(s) failed.")
    return failures == 0 ? 0 : 1
}

if CommandLine.arguments.contains("--selftest") {
    exit(runSelfTest())
}

if let flag = CommandLine.arguments.firstIndex(of: "--uitest") {
    let output = CommandLine.arguments.count > flag + 1 ? CommandLine.arguments[flag + 1] : nil
    exit(runUITest(writingTo: output))
}

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.setActivationPolicy(.regular)
application.activate(ignoringOtherApps: true)
application.run()

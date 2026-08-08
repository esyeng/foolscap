import Foundation

struct TitlePage {
    var title: String = ""
    var credit: String = "Written by"
    var author: String = ""
    var source: String = ""
    var draftDate: String = ""
    var contact: String = ""

    var isEmpty: Bool {
        title.isEmpty && author.isEmpty && source.isEmpty
            && draftDate.isEmpty && contact.isEmpty
    }
}

struct Screenplay {
    var titlePage = TitlePage()
    var elements: [ScriptElement] = []
    /// Scene numbers are written into the file as `#1#` when this is on.
    var showsSceneNumbers = false
}

/// Reader/writer for the Fountain plain-text screenplay format.
/// Covers the subset the editor can represent, and round-trips it exactly.
enum Fountain {

    static let sceneOpeners = ["INT.", "EXT.", "EST.", "INT ", "EXT ", "I/E.", "I/E ", "INT/", "EXT/"]

    static func looksLikeSceneHeading(_ line: String) -> Bool {
        let upper = line.uppercased()
        return sceneOpeners.contains { upper.hasPrefix($0) }
    }

    static func looksLikeTransition(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed == trimmed.uppercased(), !trimmed.isEmpty else { return false }
        if trimmed.hasSuffix("TO:") { return true }
        return ["FADE OUT.", "FADE OUT", "CUT TO BLACK.", "THE END"].contains(trimmed)
    }

    /// Splits the trailing `^` that marks the right half of a dual dialogue pair.
    static func stripDualMarker(_ line: String) -> (text: String, isDual: Bool) {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasSuffix("^") else { return (trimmed, false) }
        return (String(trimmed.dropLast()).trimmingCharacters(in: .whitespaces), true)
    }

    /// Splits a trailing `#12#` scene number off a slug line.
    static func stripSceneNumber(_ line: String) -> (text: String, number: String?) {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasSuffix("#") else { return (trimmed, nil) }
        let body = trimmed.dropLast()
        guard let hash = body.lastIndex(of: "#") else { return (trimmed, nil) }
        let number = String(body[body.index(after: hash)...])
        let head = String(body[..<hash]).trimmingCharacters(in: .whitespaces)
        guard !number.isEmpty, !head.isEmpty else { return (trimmed, nil) }
        return (head, number)
    }

    /// A character cue is an all-caps line, optionally with a (V.O.)-style extension.
    static func looksLikeCharacter(_ line: String) -> Bool {
        let trimmed = stripDualMarker(line).text
        guard !trimmed.isEmpty else { return false }
        guard trimmed == trimmed.uppercased() else { return false }
        // Must contain at least one letter, and not end in punctuation that
        // would make it read as action.
        guard trimmed.rangeOfCharacter(from: .letters) != nil else { return false }
        if trimmed.hasSuffix(":") { return false }
        // Strip a trailing parenthetical extension before further checks.
        var name = trimmed
        if let open = name.firstIndex(of: "("), name.hasSuffix(")") {
            name = String(name[name.startIndex..<open]).trimmingCharacters(in: .whitespaces)
        }
        return !name.isEmpty && name.count <= 40
    }

    // MARK: - Parsing

    static func parse(_ source: String) -> Screenplay {
        var script = Screenplay()
        var lines = source.replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")

        // --- Title page: key/value pairs before the first blank line ---
        if let firstColon = lines.first?.range(of: ":"), !lines.isEmpty,
           isTitlePageKey(String(lines[0][lines[0].startIndex..<firstColon.lowerBound])) {
            var index = 0
            var pendingKey: String?
            var pendingValue: [String] = []

            func flush() {
                guard let key = pendingKey else { return }
                let value = pendingValue.joined(separator: "\n")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                switch key.lowercased() {
                case "title":      script.titlePage.title = value
                case "credit":     script.titlePage.credit = value
                case "author", "authors", "written by": script.titlePage.author = value
                case "source":     script.titlePage.source = value
                case "draft date", "date": script.titlePage.draftDate = value
                case "contact", "contact info": script.titlePage.contact = value
                default: break
                }
                pendingKey = nil
                pendingValue = []
            }

            while index < lines.count {
                let line = lines[index]
                if line.trimmingCharacters(in: .whitespaces).isEmpty { index += 1; break }
                if let colon = line.range(of: ":"),
                   isTitlePageKey(String(line[line.startIndex..<colon.lowerBound])) {
                    flush()
                    pendingKey = String(line[line.startIndex..<colon.lowerBound])
                        .trimmingCharacters(in: .whitespaces)
                    let rest = String(line[colon.upperBound...]).trimmingCharacters(in: .whitespaces)
                    if !rest.isEmpty { pendingValue.append(rest) }
                } else if pendingKey != nil {
                    pendingValue.append(line.trimmingCharacters(in: .whitespaces))
                } else {
                    break
                }
                index += 1
            }
            flush()
            lines = Array(lines.dropFirst(index))
        }

        // --- Body ---
        var elements: [ScriptElement] = []
        var index = 0
        // Set while reading the right half of a dual dialogue pair, so its
        // parentheticals and dialogue join the same column as its cue.
        var dualRightActive = false

        func previousType() -> ElementType? { elements.last?.type }

        /// The cue that opened the previous dialogue block, and its block.
        func markPreviousBlockAsLeft() {
            var cue = elements.count - 1
            while cue >= 0, elements[cue].type == .dialogue || elements[cue].type == .parenthetical {
                cue -= 1
            }
            guard cue >= 0, elements[cue].type == .character else { return }
            for index in cue..<elements.count { elements[index].dual = .left }
        }

        func addCharacter(_ text: String) {
            let (name, isDual) = stripDualMarker(text)
            if isDual {
                markPreviousBlockAsLeft()
                // A right column with no left half beside it is not dual at all.
                dualRightActive = elements.last?.dual == .left
            } else {
                dualRightActive = false
            }
            elements.append(ScriptElement(type: .character, text: name,
                                          dual: dualRightActive ? .right : .none))
        }

        func addSceneHeading(_ text: String, forced: Bool) {
            let (heading, number) = stripSceneNumber(text)
            if number != nil { script.showsSceneNumbers = true }
            dualRightActive = false
            elements.append(ScriptElement(type: .sceneHeading,
                                          text: forced ? heading : heading.uppercased()))
        }

        while index < lines.count {
            let raw = lines[index]
            // A zero-width space is our marker for "this line is literal dialogue".
            let line = raw.replacingOccurrences(of: "\u{200B}", with: "")
                .trimmingCharacters(in: .whitespaces)
            let wasProtected = raw.contains("\u{200B}")
            index += 1

            if wasProtected, !line.isEmpty {
                elements.append(ScriptElement(type: .dialogue, text: line))
                continue
            }

            if line.isEmpty { continue }

            // Boneyard and notes: keep the text, treat as action.
            if line.hasPrefix("/*") || line.hasPrefix("=") || line.hasPrefix("#") {
                // Synopses and section headers are structural notes; keep them as action
                // so nothing is silently lost on a round trip.
                let stripped = line.hasPrefix("#") || line.hasPrefix("=")
                    ? String(line.dropFirst(line.prefix(while: { $0 == "#" || $0 == "=" }).count))
                        .trimmingCharacters(in: .whitespaces)
                    : line
                if !stripped.isEmpty { elements.append(ScriptElement(type: .action, text: stripped)) }
                continue
            }

            // Forced element markers.
            if line.hasPrefix(".") && !line.hasPrefix("..") {
                addSceneHeading(String(line.dropFirst()).trimmingCharacters(in: .whitespaces), forced: true)
                continue
            }
            if line.hasPrefix("!") {
                dualRightActive = false
                elements.append(ScriptElement(type: .action, text: String(line.dropFirst())))
                continue
            }
            if line.hasPrefix("@") {
                addCharacter(String(line.dropFirst()).trimmingCharacters(in: .whitespaces))
                continue
            }
            if line.hasPrefix(">") {
                var text = String(line.dropFirst()).trimmingCharacters(in: .whitespaces)
                if text.hasSuffix("<") { text = String(text.dropLast()).trimmingCharacters(in: .whitespaces) }
                dualRightActive = false
                elements.append(ScriptElement(type: .transition, text: text))
                continue
            }

            if looksLikeSceneHeading(line) {
                addSceneHeading(line, forced: false)
                continue
            }

            if looksLikeTransition(line) {
                dualRightActive = false
                elements.append(ScriptElement(type: .transition, text: line.uppercased()))
                continue
            }

            // Inside a dialogue block?
            let inDialogueBlock = previousType() == .character || previousType() == .parenthetical
                || (previousType() == .dialogue && !lineBefore(index - 1, lines).isEmpty)

            if line.hasPrefix("(") && line.hasSuffix(")") && inDialogueBlock {
                elements.append(ScriptElement(type: .parenthetical, text: line,
                                              dual: dualRightActive ? .right : .none))
                continue
            }

            if inDialogueBlock {
                elements.append(ScriptElement(type: .dialogue, text: line,
                                              dual: dualRightActive ? .right : .none))
                continue
            }

            // A character cue is an all-caps line immediately followed by content.
            if looksLikeCharacter(line), index < lines.count,
               !lines[index].trimmingCharacters(in: .whitespaces).isEmpty {
                addCharacter(line)
                continue
            }

            dualRightActive = false
            elements.append(ScriptElement(type: .action, text: line))
        }

        script.elements = elements
        return script
    }

    private static func lineBefore(_ index: Int, _ lines: [String]) -> String {
        guard index - 1 >= 0, index - 1 < lines.count else { return "" }
        return lines[index - 1].trimmingCharacters(in: .whitespaces)
    }

    private static func isTitlePageKey(_ key: String) -> Bool {
        let known = ["title", "credit", "author", "authors", "written by", "source",
                     "draft date", "date", "contact", "contact info", "notes", "copyright", "revision"]
        return known.contains(key.trimmingCharacters(in: .whitespaces).lowercased())
    }

    // MARK: - Writing

    static func write(_ script: Screenplay) -> String {
        var out = ""

        let page = script.titlePage
        if !page.isEmpty {
            if !page.title.isEmpty    { out += "Title: \(page.title)\n" }
            if !page.credit.isEmpty   { out += "Credit: \(page.credit)\n" }
            if !page.author.isEmpty   { out += "Author: \(page.author)\n" }
            if !page.source.isEmpty   { out += "Source: \(page.source)\n" }
            if !page.draftDate.isEmpty { out += "Draft date: \(page.draftDate)\n" }
            if !page.contact.isEmpty  { out += "Contact: \(page.contact)\n" }
            out += "\n"
        }

        var previous: ElementType?
        var sceneNumber = 0
        for element in script.elements {
            let text = element.text.trimmingCharacters(in: .whitespaces)
            if element.type == .sceneHeading { sceneNumber += 1 }

            // Blank line between blocks, but never inside a character/dialogue block.
            let continuesDialogue = (element.type == .dialogue || element.type == .parenthetical)
                && (previous == .character || previous == .parenthetical || previous == .dialogue)
            if previous != nil && !continuesDialogue { out += "\n" }

            if text.isEmpty { previous = element.type; continue }

            switch element.type {
            case .sceneHeading:
                out += looksLikeSceneHeading(text) ? text : ".\(text)"
                if script.showsSceneNumbers { out += " #\(sceneNumber)#" }
            case .action:
                // An all-caps action line would be re-read as a character cue.
                out += (text == text.uppercased() && text.rangeOfCharacter(from: .letters) != nil)
                    ? "!\(text)" : text
            case .character:
                out += looksLikeCharacter(text) ? text : "@\(text)"
                // The right half of a dual dialogue pair carries the caret.
                if element.dual == .right { out += " ^" }
            case .parenthetical:
                var value = text
                if !value.hasPrefix("(") { value = "(" + value }
                if !value.hasSuffix(")") { value += ")" }
                out += value
            case .dialogue:
                // Dialogue that would parse as something else needs protecting.
                if text.hasPrefix("(") || looksLikeSceneHeading(text) || looksLikeTransition(text) {
                    out += "\u{200B}" + text   // zero-width space keeps it inside the block
                } else {
                    out += text
                }
            case .transition:
                out += looksLikeTransition(text) ? text : "> \(text)"
            }
            out += "\n"
            previous = element.type
        }

        return out
    }
}

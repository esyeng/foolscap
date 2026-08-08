import AppKit
import PDFKit

@objc(ScreenplayDocument)
final class ScreenplayDocument: NSDocument {

    var titlePage = TitlePage()
    /// Set once the window controller exists; the text view owns the live text.
    weak var textView: ScreenplayTextView?
    /// Holds parsed content until a text view is ready to receive it.
    private var pendingElements: [ScriptElement]?

    override class var autosavesInPlace: Bool { true }

    override func makeWindowControllers() {
        let controller = DocumentWindowController()
        addWindowController(controller)
        controller.attach(document: self)
        controller.screenplayTextView.showsSceneNumbers = pendingSceneNumbers
        if let elements = pendingElements {
            controller.screenplayTextView.loadElements(elements)
            pendingElements = nil
        }
        controller.sceneNumbersChanged()
        updateDisplayName()
    }

    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        switch item.action {
        case #selector(toggleSceneNumbers(_:)):
            (item as? NSMenuItem)?.state = showsSceneNumbers ? .on : .off
            return true
        case #selector(toggleDualDialogue(_:)):
            guard let textView else { return false }
            (item as? NSMenuItem)?.state = textView.currentDualColumn != .none ? .on : .off
            return textView.canToggleDualDialogue
        default:
            return super.validateUserInterfaceItem(item)
        }
    }

    func elements() -> [ScriptElement] {
        textView?.currentElements() ?? pendingElements ?? []
    }

    func updateDisplayName() {
        guard !titlePage.title.isEmpty else { return }
        for controller in windowControllers {
            controller.window?.title = fileURL == nil
                ? titlePage.title
                : "\(titlePage.title) — \(fileURL!.lastPathComponent)"
        }
    }

    // MARK: - Reading and writing

    /// Mirrors the text view's setting so it survives save and reopen.
    var showsSceneNumbers: Bool {
        get { textView?.showsSceneNumbers ?? pendingSceneNumbers }
        set {
            pendingSceneNumbers = newValue
            textView?.showsSceneNumbers = newValue
        }
    }
    private var pendingSceneNumbers = false

    override func data(ofType typeName: String) throws -> Data {
        var script = Screenplay()
        script.titlePage = titlePage
        script.elements = elements()
        script.showsSceneNumbers = showsSceneNumbers
        guard let data = Fountain.write(script).data(using: .utf8) else {
            throw NSError(domain: NSCocoaErrorDomain, code: NSFileWriteUnknownError)
        }
        return data
    }

    override func read(from data: Data, ofType typeName: String) throws {
        guard let text = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1) else {
            throw NSError(domain: NSCocoaErrorDomain, code: NSFileReadCorruptFileError)
        }
        let script = Fountain.parse(text)
        titlePage = script.titlePage
        showsSceneNumbers = script.showsSceneNumbers
        if let textView {
            textView.loadElements(script.elements)
        } else {
            pendingElements = script.elements
        }
        undoManager?.removeAllActions()
    }

    // MARK: - Commands

    @IBAction func exportPDF(_ sender: Any?) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = suggestedBaseName() + ".pdf"
        panel.canCreateDirectories = true
        panel.title = "Export PDF"

        let finish: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard let self, response == .OK, let url = panel.url else { return }
            if !PDFExport.write(elements: self.elements(), titlePage: self.titlePage,
                                showsSceneNumbers: self.showsSceneNumbers, to: url) {
                self.presentAlert("Could not write the PDF.",
                                  info: "Check that you have permission to write to that folder.")
            }
        }

        if let window = windowControllers.first?.window {
            panel.beginSheetModal(for: window, completionHandler: finish)
        } else {
            finish(panel.runModal())
        }
    }

    /// Plain text with no Fountain markup, for sending to readers who want a doc.
    @IBAction func exportPlainText(_ sender: Any?) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = suggestedBaseName() + ".txt"
        panel.title = "Export Plain Text"

        let finish: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard let self, response == .OK, let url = panel.url else { return }
            let text = self.elements().map { element -> String in
                switch element.type {
                case .character:     return String(repeating: " ", count: 22) + element.text
                case .parenthetical: return String(repeating: " ", count: 16) + element.text
                case .dialogue:      return String(repeating: " ", count: 10) + element.text
                case .transition:    return String(repeating: " ", count: 40) + element.text
                default:             return element.text
                }
            }.joined(separator: "\n\n")
            do {
                try text.write(to: url, atomically: true, encoding: .utf8)
            } catch {
                self.presentAlert("Could not write the file.", info: error.localizedDescription)
            }
        }

        if let window = windowControllers.first?.window {
            panel.beginSheetModal(for: window, completionHandler: finish)
        } else {
            finish(panel.runModal())
        }
    }

    override func printOperation(withSettings printSettings: [NSPrintInfo.AttributeKey: Any])
        throws -> NSPrintOperation {
        let info = NSPrintInfo(dictionary: printSettings)
        info.paperSize = NSSize(width: PageGeometry.width, height: PageGeometry.height)
        // The pages already carry their own margins.
        info.topMargin = 0
        info.bottomMargin = 0
        info.leftMargin = 0
        info.rightMargin = 0
        info.horizontalPagination = .clip
        info.verticalPagination = .clip
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false

        let view = PDFExport.makePrintView(elements: elements(), titlePage: titlePage,
                                           showsSceneNumbers: showsSceneNumbers)
        let operation = NSPrintOperation(view: view, printInfo: info)
        operation.jobTitle = suggestedBaseName()
        return operation
    }

    /// Numbers every scene and prints the numbers in both margins.
    @IBAction func toggleSceneNumbers(_ sender: Any?) {
        showsSceneNumbers.toggle()
        updateChangeCount(.changeDone)
        for controller in windowControllers {
            (controller as? DocumentWindowController)?.sceneNumbersChanged()
        }
    }

    /// Pairs the speech at the caret with the one above it.
    @IBAction func toggleDualDialogue(_ sender: Any?) {
        textView?.toggleDualDialogue()
    }

    @IBAction func showTitlePage(_ sender: Any?) {
        guard let window = windowControllers.first?.window else { return }
        TitlePageSheet.present(in: window, info: titlePage) { [weak self] updated in
            guard let self else { return }
            self.titlePage = updated
            self.updateChangeCount(.changeDone)
            self.updateDisplayName()
        }
    }

    private func suggestedBaseName() -> String {
        if !titlePage.title.isEmpty { return titlePage.title }
        if let url = fileURL { return url.deletingPathExtension().lastPathComponent }
        return "Untitled"
    }

    private func presentAlert(_ message: String, info: String) {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = info
        alert.alertStyle = .warning
        if let window = windowControllers.first?.window {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
    }
}

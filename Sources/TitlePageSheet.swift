import AppKit

/// Simple sheet for the Fountain title-page fields.
enum TitlePageSheet {

    private final class SheetController: NSViewController {
        var fields: [String: NSTextField] = [:]
        var contactField: NSTextView!
        var info: TitlePage
        let onSave: (TitlePage) -> Void

        init(info: TitlePage, onSave: @escaping (TitlePage) -> Void) {
            self.info = info
            self.onSave = onSave
            super.init(nibName: nil, bundle: nil)
        }
        required init?(coder: NSCoder) { fatalError("not used") }

        override func loadView() {
            let root = NSView(frame: NSRect(x: 0, y: 0, width: 460, height: 330))
            let rows: [(String, String)] = [
                ("Title", info.title),
                ("Credit", info.credit),
                ("Author", info.author),
                ("Source", info.source),
                ("Draft date", info.draftDate),
            ]

            var y: CGFloat = 288
            for (label, value) in rows {
                let caption = NSTextField(labelWithString: label)
                caption.frame = NSRect(x: 20, y: y, width: 90, height: 20)
                caption.alignment = .right
                caption.font = NSFont.systemFont(ofSize: 12)
                root.addSubview(caption)

                let field = NSTextField(string: value)
                field.frame = NSRect(x: 120, y: y - 2, width: 320, height: 22)
                root.addSubview(field)
                fields[label] = field
                y -= 32
            }

            let contactCaption = NSTextField(labelWithString: "Contact")
            contactCaption.frame = NSRect(x: 20, y: y - 4, width: 90, height: 20)
            contactCaption.alignment = .right
            contactCaption.font = NSFont.systemFont(ofSize: 12)
            root.addSubview(contactCaption)

            let contactScroll = NSScrollView(frame: NSRect(x: 120, y: y - 74, width: 320, height: 92))
            contactField = NSTextView(frame: contactScroll.bounds)
            contactField.string = info.contact
            contactField.font = NSFont.systemFont(ofSize: 12)
            contactField.isRichText = false
            contactField.isVerticallyResizable = true
            contactScroll.documentView = contactField
            contactScroll.hasVerticalScroller = true
            contactScroll.borderType = .bezelBorder
            root.addSubview(contactScroll)

            let save = NSButton(title: "Save", target: self, action: #selector(save(_:)))
            save.frame = NSRect(x: 350, y: 16, width: 90, height: 30)
            save.bezelStyle = .rounded
            save.keyEquivalent = "\r"
            root.addSubview(save)

            let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancel(_:)))
            cancel.frame = NSRect(x: 252, y: 16, width: 90, height: 30)
            cancel.bezelStyle = .rounded
            cancel.keyEquivalent = "\u{1b}"
            root.addSubview(cancel)

            view = root
        }

        @objc func save(_ sender: Any?) {
            var updated = info
            updated.title = fields["Title"]?.stringValue ?? ""
            updated.credit = fields["Credit"]?.stringValue ?? ""
            updated.author = fields["Author"]?.stringValue ?? ""
            updated.source = fields["Source"]?.stringValue ?? ""
            updated.draftDate = fields["Draft date"]?.stringValue ?? ""
            updated.contact = contactField.string
            onSave(updated)
            dismissSheet()
        }

        @objc func cancel(_ sender: Any?) { dismissSheet() }

        private func dismissSheet() {
            presentingViewController?.dismiss(self)
            view.window?.sheetParent?.endSheet(view.window!)
        }
    }

    static func present(in window: NSWindow, info: TitlePage, onSave: @escaping (TitlePage) -> Void) {
        let controller = SheetController(info: info, onSave: onSave)
        window.contentViewController?.presentAsSheet(controller)
    }
}

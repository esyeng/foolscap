import AppKit

/// Keeps the fixed-width page centred when the window is wider than the paper.
final class CenteringClipView: NSClipView {
    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        var rect = super.constrainBoundsRect(proposedBounds)
        guard let documentView else { return rect }
        let documentFrame = documentView.frame
        if documentFrame.width < rect.width {
            rect.origin.x = (documentFrame.width - rect.width) / 2
        }
        if documentFrame.height < rect.height {
            rect.origin.y = (documentFrame.height - rect.height) / 2
        }
        return rect
    }
}

final class DocumentWindowController: NSWindowController, NSWindowDelegate,
                                     NSTableViewDataSource, NSTableViewDelegate {

    private(set) var screenplayTextView: ScreenplayTextView!
    private var sceneTable: NSTableView!
    private var statusLabel: NSTextField!
    private var hintLabel: NSTextField!
    private var helpButton: NSButton!
    private var elementPopUp: NSPopUpButton!
    private var scenes: [(text: String, location: Int)] = []
    private var refreshTimer: Timer?

    private var screenplayDocument: ScreenplayDocument? { document as? ScreenplayDocument }

    convenience init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1000, height: 780),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false)
        window.title = "Untitled"
        window.tabbingMode = .preferred
        self.init(window: window)
        shouldCascadeWindows = false
        window.delegate = self
        buildInterface()
        // Applied after the interface is built so a size the writer chose wins,
        // and the default is only used the first time the app runs.
        if !window.setFrameUsingName(Self.frameAutosaveName) { window.center() }
        window.setFrameAutosaveName(Self.frameAutosaveName)
    }

    private static let frameAutosaveName = "FoolscapDocumentWindow"

    func attach(document: ScreenplayDocument) {
        document.textView = screenplayTextView
        refreshOutline()
    }

    override func windowDidLoad() {
        super.windowDidLoad()
        window?.makeFirstResponder(screenplayTextView)
    }

    // MARK: - Interface

    private func buildInterface() {
        guard let window else { return }

        // --- Editor ---
        let textView = ScreenplayTextView(frame: NSRect(x: 0, y: 0,
                                                        width: PageGeometry.width,
                                                        height: PageGeometry.contentHeight))
        textView.configure()
        screenplayTextView = textView

        let scrollView = NSScrollView()
        let clipView = CenteringClipView()
        clipView.drawsBackground = true
        clipView.backgroundColor = NSColor(calibratedWhite: 0.82, alpha: 1)
        scrollView.contentView = clipView
        scrollView.documentView = textView
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = NSColor(calibratedWhite: 0.82, alpha: 1)
        // The paper is always white, even in dark mode.
        scrollView.appearance = NSAppearance(named: .aqua)
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        let editorContainer = NSView()
        editorContainer.translatesAutoresizingMaskIntoConstraints = false
        editorContainer.addSubview(scrollView)

        // --- Status bar ---
        let statusBar = NSView()
        statusBar.translatesAutoresizingMaskIntoConstraints = false

        elementPopUp = NSPopUpButton(frame: .zero, pullsDown: false)
        elementPopUp.translatesAutoresizingMaskIntoConstraints = false
        elementPopUp.bezelStyle = .rounded
        elementPopUp.controlSize = .small
        elementPopUp.font = NSFont.systemFont(ofSize: 11)
        for type in ElementType.allCases {
            elementPopUp.addItem(withTitle: type.displayName)
            elementPopUp.lastItem?.tag = type.rawValue
        }
        elementPopUp.target = self
        elementPopUp.action = #selector(elementPopUpChanged(_:))
        elementPopUp.toolTip = "The element the caret is in. Tab and Shift-Tab step through these, "
            + "Return starts whichever one usually comes next."
        for item in elementPopUp.itemArray {
            item.toolTip = ElementType(rawValue: item.tag).map(Self.elementHint) ?? nil
        }

        statusLabel = NSTextField(labelWithString: "1 page")
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.font = NSFont.systemFont(ofSize: 11)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.toolTip = "Where the caret falls once the script is paginated. "
            + "One page is roughly one minute of screen time."

        hintLabel = NSTextField(labelWithString: "")
        hintLabel.translatesAutoresizingMaskIntoConstraints = false
        hintLabel.font = NSFont.systemFont(ofSize: 11)
        hintLabel.textColor = .tertiaryLabelColor
        hintLabel.lineBreakMode = .byTruncatingTail

        helpButton = NSButton(title: "?", target: self, action: #selector(showHelpWindow(_:)))
        helpButton.translatesAutoresizingMaskIntoConstraints = false
        helpButton.bezelStyle = .helpButton
        helpButton.toolTip = "Getting started, every shortcut, and what Foolscap formats for you."

        statusBar.addSubview(elementPopUp)
        statusBar.addSubview(hintLabel)
        statusBar.addSubview(statusLabel)
        statusBar.addSubview(helpButton)

        // --- Scene navigator ---
        sceneTable = NSTableView()
        sceneTable.headerView = nil
        sceneTable.rowSizeStyle = .small
        sceneTable.style = .inset
        sceneTable.usesAlternatingRowBackgroundColors = false
        sceneTable.dataSource = self
        sceneTable.delegate = self
        sceneTable.target = self
        sceneTable.action = #selector(sceneClicked(_:))
        sceneTable.toolTip = "Every scene heading in the script. Click one to jump to it."
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("scene"))
        column.title = "Scenes"
        column.width = 220
        sceneTable.addTableColumn(column)

        let sidebarScroll = NSScrollView()
        sidebarScroll.documentView = sceneTable
        sidebarScroll.hasVerticalScroller = true
        sidebarScroll.drawsBackground = false
        sidebarScroll.translatesAutoresizingMaskIntoConstraints = false

        let sidebar = NSView()
        sidebar.translatesAutoresizingMaskIntoConstraints = false
        let sidebarHeader = NSTextField(labelWithString: "SCENES")
        sidebarHeader.font = NSFont.systemFont(ofSize: 10, weight: .semibold)
        sidebarHeader.textColor = .tertiaryLabelColor
        sidebarHeader.translatesAutoresizingMaskIntoConstraints = false
        sidebar.addSubview(sidebarHeader)
        sidebar.addSubview(sidebarScroll)

        // --- Split ---
        let split = NSSplitViewController()
        let sidebarItem = NSSplitViewItem(sidebarWithViewController: hosting(sidebar))
        sidebarItem.minimumThickness = 170
        sidebarItem.maximumThickness = 340
        sidebarItem.canCollapse = true

        let editorItem = NSSplitViewItem(viewController: hosting(editorContainer))
        editorItem.minimumThickness = 460

        split.addSplitViewItem(sidebarItem)
        split.addSplitViewItem(editorItem)

        let root = NSView(frame: NSRect(x: 0, y: 0, width: 1000, height: 780))
        split.view.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(split.view)
        root.addSubview(statusBar)

        let container = hosting(root)
        container.addChild(split)
        window.contentViewController = container

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: editorContainer.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: editorContainer.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: editorContainer.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: editorContainer.trailingAnchor),

            sidebarHeader.topAnchor.constraint(equalTo: sidebar.topAnchor, constant: 8),
            sidebarHeader.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 14),
            sidebarScroll.topAnchor.constraint(equalTo: sidebarHeader.bottomAnchor, constant: 6),
            sidebarScroll.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor),
            sidebarScroll.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor),
            sidebarScroll.bottomAnchor.constraint(equalTo: sidebar.bottomAnchor),

            elementPopUp.leadingAnchor.constraint(equalTo: statusBar.leadingAnchor, constant: 12),
            elementPopUp.centerYAnchor.constraint(equalTo: statusBar.centerYAnchor),
            elementPopUp.widthAnchor.constraint(equalToConstant: 150),
            hintLabel.leadingAnchor.constraint(equalTo: elementPopUp.trailingAnchor, constant: 12),
            hintLabel.centerYAnchor.constraint(equalTo: statusBar.centerYAnchor),
            hintLabel.trailingAnchor.constraint(lessThanOrEqualTo: statusLabel.leadingAnchor, constant: -12),
            helpButton.trailingAnchor.constraint(equalTo: statusBar.trailingAnchor, constant: -12),
            helpButton.centerYAnchor.constraint(equalTo: statusBar.centerYAnchor),
            statusLabel.trailingAnchor.constraint(equalTo: helpButton.leadingAnchor, constant: -12),
            statusLabel.centerYAnchor.constraint(equalTo: statusBar.centerYAnchor),

            split.view.topAnchor.constraint(equalTo: root.topAnchor),
            split.view.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            split.view.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            split.view.bottomAnchor.constraint(equalTo: statusBar.topAnchor),
            statusBar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            statusBar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            statusBar.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            statusBar.heightAnchor.constraint(equalToConstant: 28),
        ])

        textView.onScriptChanged = { [weak self] in self?.scheduleRefresh() }
        textView.onElementChanged = { [weak self] type in
            self?.elementPopUp.selectItem(withTag: type.rawValue)
            self?.updateStatus()
        }
    }

    private func hosting(_ view: NSView) -> NSViewController {
        let controller = NSViewController()
        controller.view = view
        return controller
    }

    // MARK: - Refresh

    private func scheduleRefresh() {
        refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: false) { [weak self] _ in
            self?.refreshOutline()
        }
        updateStatus()
    }

    private func refreshOutline() {
        scenes = screenplayTextView.sceneList()
        sceneTable.reloadData()
        updateStatus()
        screenplayTextView.needsDisplay = true
    }

    private func updateStatus() {
        let pages = screenplayTextView.pageCount
        let page = min(screenplayTextView.currentPage, pages)
        let sceneCount = scenes.count
        let scenePart = sceneCount == 1 ? "1 scene" : "\(sceneCount) scenes"
        var status = "Page \(page) of \(pages)  ·  \(scenePart)"
        if screenplayTextView.showsSceneNumbers { status += "  ·  numbered" }
        statusLabel.stringValue = status
        hintLabel.stringValue = Self.elementHint(screenplayTextView.currentType)
    }

    /// A one line reminder of what the current element is for.
    static func elementHint(_ type: ElementType) -> String {
        switch type {
        case .sceneHeading:  return "Where and when. Return starts the action."
        case .action:        return "What we see. Tab reaches a character cue."
        case .character:     return "Who speaks. Return starts their dialogue."
        case .parenthetical: return "How it is delivered. Keep it short."
        case .dialogue:      return "What they say. Control-D pairs it with the speech above."
        case .transition:    return "Return starts the next scene heading."
        }
    }

    /// Called when scene numbering is switched on or off.
    func sceneNumbersChanged() {
        screenplayTextView.needsDisplay = true
        updateStatus()
    }

    @objc private func showHelpWindow(_ sender: Any?) {
        HelpWindowController.shared.show()
    }

    // MARK: - Actions

    @objc private func elementPopUpChanged(_ sender: NSPopUpButton) {
        guard let type = ElementType(rawValue: sender.selectedTag()) else { return }
        screenplayTextView.changeCurrentElementType(to: type)
        window?.makeFirstResponder(screenplayTextView)
    }

    @objc private func sceneClicked(_ sender: Any?) {
        let row = sceneTable.clickedRow >= 0 ? sceneTable.clickedRow : sceneTable.selectedRow
        guard row >= 0, row < scenes.count else { return }
        let location = scenes[row].location
        screenplayTextView.setSelectedRange(NSRange(location: location, length: 0))
        screenplayTextView.scrollRangeToVisible(NSRange(location: location, length: 0))
        window?.makeFirstResponder(screenplayTextView)
    }

    @objc func setElementTypeFromMenu(_ sender: NSMenuItem) {
        guard let type = ElementType(rawValue: sender.tag) else { return }
        screenplayTextView.changeCurrentElementType(to: type)
    }

    // MARK: - Table

    func numberOfRows(in tableView: NSTableView) -> Int { scenes.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let identifier = NSUserInterfaceItemIdentifier("sceneCell")
        let cell = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTableCellView
            ?? {
                let view = NSTableCellView()
                view.identifier = identifier
                let field = NSTextField(labelWithString: "")
                field.translatesAutoresizingMaskIntoConstraints = false
                field.lineBreakMode = .byTruncatingTail
                field.font = NSFont.systemFont(ofSize: 11)
                view.addSubview(field)
                view.textField = field
                NSLayoutConstraint.activate([
                    field.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 4),
                    field.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -4),
                    field.centerYAnchor.constraint(equalTo: view.centerYAnchor),
                ])
                return view
            }()
        cell.textField?.stringValue = scenes[row].text
        cell.toolTip = screenplayTextView.showsSceneNumbers
            ? "Scene \(row + 1): \(scenes[row].text)"
            : scenes[row].text
        return cell
    }

    // NSWindowController already forwards windowWillReturnUndoManager: to its
    // document, so the text view picks up the document's undo stack for free.
}

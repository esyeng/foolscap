import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = buildMenu()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    @objc func showHelp(_ sender: Any?) {
        HelpWindowController.shared.show()
    }

    // MARK: - Menu

    private func buildMenu() -> NSMenu {
        let appName = "Foolscap"
        let main = NSMenu()

        // --- Application ---
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About \(appName)", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide \(appName)", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit \(appName)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        // --- File ---
        let fileItem = NSMenuItem()
        let fileMenu = NSMenu(title: "File")
        fileMenu.addItem(withTitle: "New", action: #selector(NSDocumentController.newDocument(_:)), keyEquivalent: "n")
        fileMenu.addItem(withTitle: "Open…", action: #selector(NSDocumentController.openDocument(_:)), keyEquivalent: "o")

        let recents = NSMenuItem(title: "Open Recent", action: nil, keyEquivalent: "")
        let recentsMenu = NSMenu(title: "Open Recent")
        // AppKit fills this menu in only when it carries this internal name.
        let setMenuName = NSSelectorFromString("_setMenuName:")
        if recentsMenu.responds(to: setMenuName) {
            recentsMenu.perform(setMenuName, with: "NSRecentDocumentsMenu")
        }
        recents.submenu = recentsMenu
        fileMenu.addItem(recents)

        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileMenu.addItem(withTitle: "Save", action: #selector(NSDocument.save(_:)), keyEquivalent: "s")
        let saveAs = fileMenu.addItem(withTitle: "Save As…", action: #selector(NSDocument.saveAs(_:)), keyEquivalent: "S")
        saveAs.keyEquivalentModifierMask = [.command, .shift]
        fileMenu.addItem(withTitle: "Revert to Saved", action: #selector(NSDocument.revertToSaved(_:)), keyEquivalent: "")
        fileMenu.addItem(.separator())
        let titlePageItem = fileMenu.addItem(withTitle: "Title Page…",
                                             action: #selector(ScreenplayDocument.showTitlePage(_:)),
                                             keyEquivalent: "")
        titlePageItem.toolTip = "Title, author and contact details. Prints as the first page of a PDF." 
        let exportPDF = fileMenu.addItem(withTitle: "Export PDF…", action: #selector(ScreenplayDocument.exportPDF(_:)), keyEquivalent: "e")
        exportPDF.keyEquivalentModifierMask = [.command, .shift]
        exportPDF.toolTip = "Standard spec layout, with the title page in front."
        let exportText = fileMenu.addItem(withTitle: "Export Plain Text…",
                                          action: #selector(ScreenplayDocument.exportPlainText(_:)),
                                          keyEquivalent: "")
        exportText.toolTip = "An indented copy with no markup, for someone who just wants to read it." 
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "Print…", action: #selector(NSDocument.printDocument(_:)), keyEquivalent: "p")
        fileItem.submenu = fileMenu
        main.addItem(fileItem)

        // --- Edit ---
        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenu.addItem(.separator())

        let find = NSMenuItem(title: "Find", action: nil, keyEquivalent: "")
        let findMenu = NSMenu(title: "Find")
        let findItem = findMenu.addItem(withTitle: "Find…", action: #selector(NSTextView.performFindPanelAction(_:)), keyEquivalent: "f")
        findItem.tag = Int(NSFindPanelAction.showFindPanel.rawValue)
        let findNext = findMenu.addItem(withTitle: "Find Next", action: #selector(NSTextView.performFindPanelAction(_:)), keyEquivalent: "g")
        findNext.tag = Int(NSFindPanelAction.next.rawValue)
        let findPrevious = findMenu.addItem(withTitle: "Find Previous", action: #selector(NSTextView.performFindPanelAction(_:)), keyEquivalent: "G")
        findPrevious.tag = Int(NSFindPanelAction.previous.rawValue)
        findPrevious.keyEquivalentModifierMask = [.command, .shift]
        find.submenu = findMenu
        editMenu.addItem(find)
        editItem.submenu = editMenu
        main.addItem(editItem)

        // --- Format ---
        let formatItem = NSMenuItem()
        let formatMenu = NSMenu(title: "Format")
        let elementHints: [ElementType: String] = [
            .sceneHeading:  "Where and when a scene happens. Bold caps at the left margin.",
            .action:        "What we see happen. Full width.",
            .character:     "Who is speaking. Set in caps, indented 2.2 inches.",
            .parenthetical: "How a line is delivered. Brackets are added for you.",
            .dialogue:      "What they say, in a 3.5 inch column.",
            .transition:    "CUT TO:, FADE OUT. Flush right.",
        ]
        for type in ElementType.allCases {
            let item = formatMenu.addItem(withTitle: type.displayName,
                                          action: #selector(DocumentWindowController.setElementTypeFromMenu(_:)),
                                          keyEquivalent: "\(type.rawValue + 1)")
            item.tag = type.rawValue
            item.toolTip = elementHints[type]
        }
        formatMenu.addItem(.separator())

        let dual = formatMenu.addItem(withTitle: "Dual Dialogue",
                                      action: #selector(ScreenplayDocument.toggleDualDialogue(_:)),
                                      keyEquivalent: "d")
        dual.keyEquivalentModifierMask = [.control]
        dual.toolTip = "Print this speech beside the one above it, for characters talking at once."

        let sceneNumbers = formatMenu.addItem(withTitle: "Scene Numbers",
                                              action: #selector(ScreenplayDocument.toggleSceneNumbers(_:)),
                                              keyEquivalent: "N")
        sceneNumbers.keyEquivalentModifierMask = [.command, .shift]
        sceneNumbers.toolTip = "Number every scene and print the numbers in both margins."

        formatMenu.addItem(.separator())
        let nextElement = formatMenu.addItem(withTitle: "Next Element", action: nil, keyEquivalent: "")
        nextElement.isEnabled = false
        nextElement.toolTip = "Press Tab in the editor."
        let previousElement = formatMenu.addItem(withTitle: "Previous Element", action: nil, keyEquivalent: "")
        previousElement.isEnabled = false
        previousElement.toolTip = "Press Shift-Tab in the editor."
        formatItem.submenu = formatMenu
        main.addItem(formatItem)

        // --- Window ---
        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(.separator())
        windowMenu.addItem(withTitle: "Bring All to Front", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        windowItem.submenu = windowMenu
        main.addItem(windowItem)
        NSApp.windowsMenu = windowMenu

        // --- Help ---
        let helpItem = NSMenuItem()
        let helpMenu = NSMenu(title: "Help")
        let helpEntry = helpMenu.addItem(withTitle: "Foolscap Help",
                                         action: #selector(showHelp(_:)),
                                         keyEquivalent: "/")
        helpEntry.target = self
        helpEntry.toolTip = "Getting started, every shortcut, and what Foolscap formats for you."
        helpItem.submenu = helpMenu
        main.addItem(helpItem)
        NSApp.helpMenu = helpMenu

        return main
    }
}

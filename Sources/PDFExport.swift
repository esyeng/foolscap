import AppKit
import PDFKit

/// Reads text back out of a PDF, used by the self test.
enum PDFDocumentReader {
    static func text(at url: URL) -> String? {
        PDFDocument(url: url)?.string
    }
}

/// Lays a screenplay out into fixed-height pages and renders them to PDF.
enum PDFExport {

    /// A laid-out page: where it starts in the text column, and which glyphs it holds.
    private struct LaidOutPage {
        var top: CGFloat
        var glyphRange: NSRange
    }

    /// Builds an independent text layout so export never depends on screen state.
    private static func makeLayout(for elements: [ScriptElement])
        -> (NSTextStorage, NSLayoutManager, NSTextContainer) {
        let storage = NSTextStorage()
        storage.setAttributedString(ScriptRenderer.attributedString(for: elements))
        let layoutManager = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: PageGeometry.contentWidth,
                                                     height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        container.widthTracksTextView = false
        layoutManager.addTextContainer(container)
        storage.addLayoutManager(layoutManager)
        layoutManager.ensureLayout(for: container)
        return (storage, layoutManager, container)
    }

    private static func paginate(_ layoutManager: NSLayoutManager) -> [LaidOutPage] {
        var pages: [LaidOutPage] = []
        var pageTop: CGFloat = 0
        var pageStartGlyph = 0
        var glyphIndex = 0
        let glyphCount = layoutManager.numberOfGlyphs

        guard glyphCount > 0 else { return [LaidOutPage(top: 0, glyphRange: NSRange(location: 0, length: 0))] }

        while glyphIndex < glyphCount {
            var effective = NSRange()
            let fragment = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: &effective)
            if fragment.maxY - pageTop > PageGeometry.contentHeight, glyphIndex > pageStartGlyph {
                pages.append(LaidOutPage(top: pageTop,
                                         glyphRange: NSRange(location: pageStartGlyph,
                                                             length: glyphIndex - pageStartGlyph)))
                pageTop = fragment.minY
                pageStartGlyph = glyphIndex
            }
            guard effective.length > 0 else { break }
            glyphIndex = NSMaxRange(effective)
        }
        pages.append(LaidOutPage(top: pageTop,
                                 glyphRange: NSRange(location: pageStartGlyph,
                                                     length: glyphCount - pageStartGlyph)))
        return pages
    }

    static func pageCount(for elements: [ScriptElement]) -> Int {
        let (storage, layoutManager, _) = makeLayout(for: elements)
        // The layout manager only holds a back-pointer to its storage, so the
        // storage has to outlive every use of the layout.
        return withExtendedLifetime(storage) { paginate(layoutManager).count }
    }

    // MARK: - Page rendering

    private final class ScriptPageView: NSView {
        let layoutManager: NSLayoutManager
        let glyphRange: NSRange
        let contentTop: CGFloat
        let pageNumber: Int?
        /// Scene number and its y offset in the text column, when numbering is on.
        var sceneNumbers: [(number: Int, top: CGFloat)] = []

        init(layoutManager: NSLayoutManager, glyphRange: NSRange, contentTop: CGFloat, pageNumber: Int?) {
            self.layoutManager = layoutManager
            self.glyphRange = glyphRange
            self.contentTop = contentTop
            self.pageNumber = pageNumber
            super.init(frame: NSRect(x: 0, y: 0, width: PageGeometry.width, height: PageGeometry.height))
        }

        required init?(coder: NSCoder) { fatalError("not used") }

        override var isFlipped: Bool { true }

        override func draw(_ dirtyRect: NSRect) {
            NSColor.white.setFill()
            bounds.fill()

            if let pageNumber {
                let label = "\(pageNumber)." as NSString
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: Typeface.regular,
                    .foregroundColor: NSColor.black,
                ]
                let size = label.size(withAttributes: attributes)
                label.draw(at: NSPoint(x: PageGeometry.width - PageGeometry.marginRight - size.width,
                                       y: PageGeometry.marginTop / 2),
                           withAttributes: attributes)
            }

            guard glyphRange.length > 0 else { return }
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(rect: NSRect(x: PageGeometry.marginLeft,
                                      y: PageGeometry.marginTop,
                                      width: PageGeometry.contentWidth,
                                      height: PageGeometry.contentHeight)).setClip()
            let origin = NSPoint(x: PageGeometry.marginLeft, y: PageGeometry.marginTop - contentTop)
            layoutManager.drawBackground(forGlyphRange: glyphRange, at: origin)
            layoutManager.drawGlyphs(forGlyphRange: glyphRange, at: origin)
            NSGraphicsContext.restoreGraphicsState()

            drawSceneNumbers(origin: origin)
        }

        /// Scene numbers print in both margins, outside the text column.
        private func drawSceneNumbers(origin: NSPoint) {
            guard !sceneNumbers.isEmpty else { return }
            let attributes: [NSAttributedString.Key: Any] = [
                .font: Typeface.regular,
                .foregroundColor: NSColor.black,
            ]
            for scene in sceneNumbers {
                // Only number the headings that actually fall on this page.
                guard scene.top >= contentTop - 1,
                      scene.top < contentTop + PageGeometry.contentHeight else { continue }
                let y = scene.top + origin.y
                let label = "\(scene.number)" as NSString
                let size = label.size(withAttributes: attributes)
                label.draw(at: NSPoint(x: PageGeometry.marginLeft - size.width - 18, y: y),
                           withAttributes: attributes)
                label.draw(at: NSPoint(x: PageGeometry.marginLeft + PageGeometry.contentWidth + 18, y: y),
                           withAttributes: attributes)
            }
        }
    }

    /// Locates every scene heading in a laid out script, for margin numbering.
    private static func sceneNumberPositions(elements: [ScriptElement],
                                             storage: NSTextStorage,
                                             layoutManager: NSLayoutManager,
                                             container: NSTextContainer) -> [(number: Int, top: CGFloat)] {
        var positions: [(number: Int, top: CGFloat)] = []
        var number = 0
        var location = 0
        var index = 0
        let text = storage.string as NSString

        while location < text.length, index < elements.count {
            let paragraph = text.paragraphRange(for: NSRange(location: location, length: 0))
            guard paragraph.length > 0 else { break }
            if elements[index].type == .sceneHeading {
                number += 1
                let glyphs = layoutManager.glyphRange(forCharacterRange: paragraph, actualCharacterRange: nil)
                if glyphs.length > 0 {
                    // The used rect, not the glyph bounds (which can sit above
                    // the line) and not the whole fragment (which includes the
                    // blank line a slug line carries above it).
                    let used = layoutManager.lineFragmentUsedRect(forGlyphAt: glyphs.location,
                                                                  effectiveRange: nil)
                    positions.append((number, used.minY))
                }
            }
            location = NSMaxRange(paragraph)
            index += 1
        }
        return positions
    }

    private final class TitlePageView: NSView {
        let info: TitlePage
        init(info: TitlePage) {
            self.info = info
            super.init(frame: NSRect(x: 0, y: 0, width: PageGeometry.width, height: PageGeometry.height))
        }
        required init?(coder: NSCoder) { fatalError("not used") }
        override var isFlipped: Bool { true }

        override func draw(_ dirtyRect: NSRect) {
            NSColor.white.setFill()
            bounds.fill()

            let centered = NSMutableParagraphStyle()
            centered.alignment = .center
            centered.minimumLineHeight = PageGeometry.lineHeight
            centered.maximumLineHeight = PageGeometry.lineHeight

            let left = NSMutableParagraphStyle()
            left.minimumLineHeight = PageGeometry.lineHeight
            left.maximumLineHeight = PageGeometry.lineHeight

            func draw(_ text: String, at y: CGFloat, style: NSParagraphStyle, x: CGFloat, width: CGFloat, bold: Bool = false) {
                guard !text.isEmpty else { return }
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: bold ? Typeface.bold : Typeface.regular,
                    .foregroundColor: NSColor.black,
                    .paragraphStyle: style,
                ]
                (text as NSString).draw(in: NSRect(x: x, y: y, width: width, height: 200),
                                        withAttributes: attributes)
            }

            let columnX = PageGeometry.marginLeft
            let columnWidth = PageGeometry.contentWidth

            var y = PageGeometry.height * 0.32
            draw(info.title.uppercased(), at: y, style: centered, x: columnX, width: columnWidth, bold: true)
            y += PageGeometry.lineHeight * 4
            draw(info.credit, at: y, style: centered, x: columnX, width: columnWidth)
            y += PageGeometry.lineHeight * 2
            draw(info.author, at: y, style: centered, x: columnX, width: columnWidth)
            if !info.source.isEmpty {
                y += PageGeometry.lineHeight * 3
                draw(info.source, at: y, style: centered, x: columnX, width: columnWidth)
            }

            var bottom = PageGeometry.height - PageGeometry.marginBottom - PageGeometry.lineHeight * 4
            if !info.contact.isEmpty {
                let lines = info.contact.components(separatedBy: "\n")
                bottom -= CGFloat(lines.count - 1) * PageGeometry.lineHeight
                draw(info.contact, at: bottom, style: left, x: columnX, width: columnWidth / 2)
            }
            if !info.draftDate.isEmpty {
                draw(info.draftDate, at: PageGeometry.height - PageGeometry.marginBottom - PageGeometry.lineHeight * 2,
                     style: left, x: columnX, width: columnWidth / 2)
            }
        }
    }

    /// Where each scene number is drawn, in text column coordinates.
    /// Exposed so the self test can check the numbers line up with the headings.
    static func sceneNumberOffsets(for elements: [ScriptElement]) -> [CGFloat] {
        let (storage, layoutManager, container) = makeLayout(for: elements)
        return withExtendedLifetime(storage) {
            sceneNumberPositions(elements: elements, storage: storage,
                                 layoutManager: layoutManager, container: container).map(\.top)
        }
    }

    // MARK: - Printing

    /// All pages stacked in one tall view, carved back up by `rectForPage`.
    final class PrintView: NSView {
        private let storage: NSTextStorage
        private let layoutManager: NSLayoutManager
        private let pages: [LaidOutPage]
        private let titlePage: TitlePage
        private let scenePositions: [(number: Int, top: CGFloat)]
        private var hasTitlePage: Bool { !titlePage.isEmpty }
        private var totalPages: Int { pages.count + (hasTitlePage ? 1 : 0) }

        init(elements: [ScriptElement], titlePage: TitlePage, showsSceneNumbers: Bool) {
            let (storage, layoutManager, container) = PDFExport.makeLayout(for: elements)
            self.storage = storage
            self.layoutManager = layoutManager
            self.pages = PDFExport.paginate(layoutManager)
            self.titlePage = titlePage
            self.scenePositions = showsSceneNumbers
                ? PDFExport.sceneNumberPositions(elements: elements, storage: storage,
                                                 layoutManager: layoutManager, container: container)
                : []
            super.init(frame: .zero)
            setFrameSize(NSSize(width: PageGeometry.width,
                                height: PageGeometry.height * CGFloat(totalPages)))
        }

        required init?(coder: NSCoder) { fatalError("not used") }

        override var isFlipped: Bool { true }

        override func knowsPageRange(_ range: NSRangePointer) -> Bool {
            range.pointee = NSRange(location: 1, length: totalPages)
            return true
        }

        override func rectForPage(_ page: Int) -> NSRect {
            NSRect(x: 0, y: CGFloat(page - 1) * PageGeometry.height,
                   width: PageGeometry.width, height: PageGeometry.height)
        }

        override func draw(_ dirtyRect: NSRect) {
            NSColor.white.setFill()
            dirtyRect.fill()

            for index in 0..<totalPages {
                let pageRect = rectForPage(index + 1)
                guard pageRect.intersects(dirtyRect) else { continue }

                NSGraphicsContext.saveGraphicsState()
                let shift = NSAffineTransform()
                shift.translateX(by: 0, yBy: pageRect.minY)
                shift.concat()

                if hasTitlePage, index == 0 {
                    TitlePageView(info: titlePage).draw(NSRect(x: 0, y: 0,
                                                               width: PageGeometry.width,
                                                               height: PageGeometry.height))
                } else {
                    let page = pages[index - (hasTitlePage ? 1 : 0)]
                    let number = index - (hasTitlePage ? 1 : 0)
                    let view = ScriptPageView(layoutManager: layoutManager,
                                              glyphRange: page.glyphRange,
                                              contentTop: page.top,
                                              pageNumber: number == 0 ? nil : number + 1)
                    view.sceneNumbers = scenePositions
                    view.draw(NSRect(x: 0, y: 0, width: PageGeometry.width, height: PageGeometry.height))
                }
                NSGraphicsContext.restoreGraphicsState()
            }
        }
    }

    static func makePrintView(elements: [ScriptElement],
                              titlePage: TitlePage,
                              showsSceneNumbers: Bool = false) -> PrintView {
        PrintView(elements: elements, titlePage: titlePage, showsSceneNumbers: showsSceneNumbers)
    }

    // MARK: - Entry point

    static func makePDF(elements: [ScriptElement],
                        titlePage: TitlePage,
                        showsSceneNumbers: Bool = false) -> PDFDocument {
        let (storage, layoutManager, container) = makeLayout(for: elements)
        let scenePositions = showsSceneNumbers
            ? sceneNumberPositions(elements: elements, storage: storage,
                                   layoutManager: layoutManager, container: container)
            : []
        let output = PDFDocument()
        var pageIndex = 0

        func append(_ view: NSView) {
            let data = view.dataWithPDF(inside: view.bounds)
            if let document = PDFDocument(data: data), let page = document.page(at: 0) {
                output.insert(page, at: pageIndex)
                pageIndex += 1
            }
        }

        // The layout manager only holds a back-pointer to its storage, so the
        // storage has to outlive every page we draw.
        withExtendedLifetime(storage) {
            if !titlePage.isEmpty {
                append(TitlePageView(info: titlePage))
            }
            for (index, page) in paginate(layoutManager).enumerated() {
                let view = ScriptPageView(layoutManager: layoutManager,
                                          glyphRange: page.glyphRange,
                                          contentTop: page.top,
                                          // Page one of a screenplay carries no number.
                                          pageNumber: index == 0 ? nil : index + 1)
                view.sceneNumbers = scenePositions
                append(view)
            }
        }
        return output
    }

    @discardableResult
    static func write(elements: [ScriptElement],
                      titlePage: TitlePage,
                      showsSceneNumbers: Bool = false,
                      to url: URL) -> Bool {
        makePDF(elements: elements, titlePage: titlePage,
                showsSceneNumbers: showsSceneNumbers).write(to: url)
    }
}

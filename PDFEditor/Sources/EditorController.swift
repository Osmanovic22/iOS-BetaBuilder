import SwiftUI
import PDFKit

enum Tool: String, CaseIterable, Identifiable {
    case select, draw, text, note, erase

    var id: String { rawValue }

    var label: String {
        switch self {
        case .select: return "Select"
        case .draw: return "Draw"
        case .text: return "Text"
        case .note: return "Note"
        case .erase: return "Erase"
        }
    }

    var symbol: String {
        switch self {
        case .select: return "hand.point.up.left"
        case .draw: return "pencil.tip"
        case .text: return "textformat"
        case .note: return "note.text"
        case .erase: return "eraser"
        }
    }

    var hint: String {
        switch self {
        case .select: return "Scroll, select text and fill in forms."
        case .draw: return "Drag to draw or sign. Switch to Select to scroll."
        case .text: return "Tap to add a text box, or tap one to edit it."
        case .note: return "Tap to add a note, or tap one to edit it."
        case .erase: return "Tap an annotation to delete it."
        }
    }
}

struct TextEditRequest: Identifiable {
    let id = UUID()
    let annotation: PDFAnnotation
    let page: PDFPage
    let isNew: Bool
    let initialText: String
}

/// Owns the PDFView and performs every edit, registering an undo action for each.
@MainActor
final class EditorController: ObservableObject {
    let document: PDFFile
    weak var pdfView: PDFView?
    var undoManager: UndoManager?

    @Published var tool: Tool = .select
    @Published var inkColor: Color = .blue
    @Published var inkWidth: CGFloat = 2.5
    @Published var currentPageIndex = 0
    @Published var hasSelection = false
    @Published var revision = 0
    @Published var isLocked: Bool
    @Published var searchText = ""
    @Published var searchResults: [PDFSelection] = []
    @Published var searchPosition = 0
    @Published var textEdit: TextEditRequest?

    nonisolated(unsafe) private var observers: [NSObjectProtocol] = []

    init(document: PDFFile) {
        self.document = document
        self.isLocked = document.pdf.isLocked
    }

    deinit {
        let center = NotificationCenter.default
        observers.forEach { center.removeObserver($0) }
    }

    var pdf: PDFDocument { document.pdf }
    var currentPage: PDFPage? { pdfView?.currentPage ?? pdf.page(at: 0) }

    // MARK: - View setup

    func makeView() -> PDFView {
        let view = PDFView()
        view.document = pdf
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displaysPageBreaks = true
        pdfView = view

        let center = NotificationCenter.default
        observers.forEach { center.removeObserver($0) }
        observers = [
            center.addObserver(forName: .PDFViewPageChanged, object: view, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.syncCurrentPage() }
            },
            center.addObserver(forName: .PDFViewSelectionChanged, object: view, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.syncSelection() }
            }
        ]
        return view
    }

    private func syncSelection() {
        let text = pdfView?.currentSelection?.string ?? ""
        hasSelection = !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func syncCurrentPage() {
        guard let page = pdfView?.currentPage else { return }
        let index = pdf.index(for: page)
        if index != NSNotFound, index != currentPageIndex { currentPageIndex = index }
    }

    func unlock(password: String) -> Bool {
        guard pdf.unlock(withPassword: password) else { return false }
        isLocked = false
        pdfView?.document = nil
        pdfView?.document = pdf
        revision += 1
        return true
    }

    // MARK: - Undo

    /// Records an undoable change. Redo is registered automatically by flipping the closures.
    func record(_ name: String, undo: @escaping () -> Void, redo: @escaping () -> Void) {
        undoManager?.registerUndo(withTarget: self) { target in
            MainActor.assumeIsolated {
                undo()
                target.record(name, undo: redo, redo: undo)
            }
        }
        undoManager?.setActionName(name)
        changed()
    }

    private func changed() {
        revision += 1
        pdfView?.layoutDocumentView()
        syncCurrentPage()
    }

    // MARK: - Navigation and view

    func go(to index: Int) {
        guard let page = pdf.page(at: index) else { return }
        pdfView?.go(to: page)
        currentPageIndex = index
    }

    func zoomIn() { pdfView?.zoomIn(nil) }
    func zoomOut() { pdfView?.zoomOut(nil) }
    func zoomToFit() {
        guard let view = pdfView else { return }
        view.scaleFactor = view.scaleFactorForSizeToFit
        view.autoScales = true
    }

    func setDisplayMode(_ mode: PDFDisplayMode) {
        pdfView?.displayMode = mode
        revision += 1
    }

    // MARK: - Coordinates

    /// SwiftUI's overlay uses a top-left origin. On macOS PDFView is not flipped.
    private func viewPoint(_ point: CGPoint) -> CGPoint {
        #if os(macOS)
        guard let view = pdfView, !view.isFlipped else { return point }
        return CGPoint(x: point.x, y: view.bounds.height - point.y)
        #else
        return point
        #endif
    }

    private func locate(_ overlayPoint: CGPoint, nearest: Bool = false) -> (page: PDFPage, point: CGPoint)? {
        guard let view = pdfView else { return nil }
        let point = viewPoint(overlayPoint)
        guard let page = view.page(for: point, nearest: nearest) else { return nil }
        return (page: page, point: view.convert(point, to: page))
    }

    // MARK: - Annotations

    func add(_ annotation: PDFAnnotation, to page: PDFPage, name: String) {
        page.addAnnotation(annotation)
        record(name,
               undo: { page.removeAnnotation(annotation) },
               redo: { page.addAnnotation(annotation) })
    }

    func remove(_ annotation: PDFAnnotation) {
        guard let page = annotation.page else { return }
        page.removeAnnotation(annotation)
        record("Delete Annotation",
               undo: { page.addAnnotation(annotation) },
               redo: { page.removeAnnotation(annotation) })
    }

    /// Highlight, underline or strike out the current text selection.
    func markup(_ subtype: PDFAnnotationSubtype) {
        guard let selection = pdfView?.currentSelection else { return }
        let color: PlatformColor
        let name: String
        switch subtype {
        case .underline: color = .systemBlue; name = "Underline"
        case .strikeOut: color = .systemRed; name = "Strikethrough"
        default: color = PlatformColor.systemYellow.withAlphaComponent(0.5); name = "Highlight"
        }

        var added: [(PDFAnnotation, PDFPage)] = []
        for line in selection.selectionsByLine() {
            for page in line.pages {
                let bounds = line.bounds(for: page)
                guard bounds.width > 0, bounds.height > 0 else { continue }
                let annotation = PDFAnnotation(bounds: bounds, forType: subtype, withProperties: nil)
                annotation.color = color
                page.addAnnotation(annotation)
                added.append((annotation, page))
            }
        }
        guard !added.isEmpty else { return }
        pdfView?.clearSelection()
        record(name,
               undo: { added.forEach { $0.1.removeAnnotation($0.0) } },
               redo: { added.forEach { $0.1.addAnnotation($0.0) } })
    }

    /// Converts a stroke drawn on the overlay into an ink annotation.
    func addInk(_ overlayPoints: [CGPoint]) {
        guard overlayPoints.count > 1,
              let view = pdfView,
              let page = locate(overlayPoints[0], nearest: true)?.page else { return }

        let points = overlayPoints.map { view.convert(viewPoint($0), to: page) }
        let xs = points.map(\.x), ys = points.map(\.y)
        let pad = inkWidth * 2
        let bounds = CGRect(x: xs.min()! - pad, y: ys.min()! - pad,
                            width: xs.max()! - xs.min()! + pad * 2,
                            height: ys.max()! - ys.min()! + pad * 2)

        // Ink paths are in annotation space, relative to the bounds origin.
        let path = PlatformBezierPath()
        path.move(to: CGPoint(x: points[0].x - bounds.minX, y: points[0].y - bounds.minY))
        for point in points.dropFirst() {
            path.addLine(to: CGPoint(x: point.x - bounds.minX, y: point.y - bounds.minY))
        }

        let annotation = PDFAnnotation(bounds: bounds, forType: .ink, withProperties: nil)
        annotation.add(path)
        let border = PDFBorder()
        border.lineWidth = inkWidth
        annotation.border = border
        annotation.color = PlatformColor(inkColor)
        add(annotation, to: page, name: "Draw")
    }

    func handleTap(at overlayPoint: CGPoint) {
        guard let location = locate(overlayPoint) else { return }
        let page = location.page, point = location.point
        let hit = page.annotation(at: point)

        switch tool {
        case .erase:
            if let hit, !hit.isKind("Widget"), !hit.isKind("Link") { remove(hit) }

        case .text:
            if let hit, hit.isKind("FreeText") {
                textEdit = TextEditRequest(annotation: hit, page: page, isNew: false, initialText: hit.contents ?? "")
            } else {
                let annotation = PDFAnnotation(bounds: CGRect(x: point.x, y: point.y - 24, width: 200, height: 24),
                                               forType: .freeText, withProperties: nil)
                annotation.font = PlatformFont.systemFont(ofSize: 14)
                annotation.fontColor = PlatformColor(inkColor)
                annotation.color = .clear
                textEdit = TextEditRequest(annotation: annotation, page: page, isNew: true, initialText: "")
            }

        case .note:
            if let hit, hit.isKind("Text") {
                textEdit = TextEditRequest(annotation: hit, page: page, isNew: false, initialText: hit.contents ?? "")
            } else {
                let annotation = PDFAnnotation(bounds: CGRect(x: point.x - 12, y: point.y - 12, width: 24, height: 24),
                                               forType: .text, withProperties: nil)
                annotation.iconType = .comment
                annotation.color = .systemYellow
                textEdit = TextEditRequest(annotation: annotation, page: page, isNew: true, initialText: "")
            }

        case .select, .draw:
            break
        }
    }

    /// Applies the result of the text sheet. `nil` means the user cancelled.
    func commitText(_ request: TextEditRequest, text: String?) {
        textEdit = nil
        guard let text else { return }
        let annotation = request.annotation
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

        if request.isNew {
            guard !trimmed.isEmpty else { return }
            annotation.contents = text
            if annotation.isKind("FreeText") { annotation.bounds = fittedBounds(for: annotation, text: text) }
            add(annotation, to: request.page, name: annotation.isKind("FreeText") ? "Add Text" : "Add Note")
            return
        }

        if trimmed.isEmpty { remove(annotation); return }
        let oldText = annotation.contents ?? ""
        let oldBounds = annotation.bounds
        annotation.contents = text
        if annotation.isKind("FreeText") { annotation.bounds = fittedBounds(for: annotation, text: text) }
        let newBounds = annotation.bounds
        record("Edit Text",
               undo: { annotation.contents = oldText; annotation.bounds = oldBounds },
               redo: { annotation.contents = text; annotation.bounds = newBounds })
    }

    /// Grows a text box to fit its text, keeping its top-left corner in place.
    private func fittedBounds(for annotation: PDFAnnotation, text: String) -> CGRect {
        let font = annotation.font ?? PlatformFont.systemFont(ofSize: 14)
        let size = (text as NSString).boundingRect(
            with: CGSize(width: 320, height: CGFloat.greatestFiniteMagnitude),
            options: .usesLineFragmentOrigin,
            attributes: [.font: font],
            context: nil).size
        let width = ceil(size.width) + 12
        let height = ceil(size.height) + 8
        let old = annotation.bounds
        return CGRect(x: old.minX, y: old.maxY - height, width: width, height: height)
    }

    // MARK: - Pages

    func index(of page: PDFPage) -> Int? {
        let index = pdf.index(for: page)
        return index == NSNotFound ? nil : index
    }

    func rotate(_ page: PDFPage, by degrees: Int) {
        let old = page.rotation
        let new = ((old + degrees) % 360 + 360) % 360
        page.rotation = new
        record("Rotate Page", undo: { page.rotation = old }, redo: { page.rotation = new })
    }

    func delete(_ page: PDFPage) {
        guard pdf.pageCount > 1, let index = index(of: page) else { return }
        let pdf = self.pdf
        pdf.removePage(at: index)
        record("Delete Page",
               undo: { pdf.insert(page, at: index) },
               redo: { pdf.removePage(at: pdf.index(for: page)) })
    }

    func insert(_ pages: [PDFPage], at index: Int, name: String) {
        guard !pages.isEmpty else { return }
        let pdf = self.pdf
        let start = min(max(index, 0), pdf.pageCount)
        for (offset, page) in pages.enumerated() { pdf.insert(page, at: start + offset) }
        record(name,
               undo: { pages.forEach { pdf.removePage(at: pdf.index(for: $0)) } },
               redo: { for (offset, page) in pages.enumerated() { pdf.insert(page, at: start + offset) } })
        go(to: start)
    }

    func insertBlankPage(after page: PDFPage?) {
        let size = page?.bounds(for: .mediaBox).size ?? CGSize(width: 612, height: 792)
        let index = page.flatMap { self.index(of: $0) }.map { $0 + 1 } ?? pdf.pageCount
        insert([PDFFile.blankPage(size: size)], at: index, name: "Insert Page")
    }

    func duplicate(_ page: PDFPage) {
        guard let index = index(of: page), let copy = page.copy() as? PDFPage else { return }
        insert([copy], at: index + 1, name: "Duplicate Page")
    }

    func importPages(from url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let other = PDFDocument(url: url) else { return }
        let pages = (0..<other.pageCount).compactMap { other.page(at: $0)?.copy() as? PDFPage }
        let after = currentPage.flatMap { index(of: $0) } ?? (pdf.pageCount - 1)
        insert(pages, at: after + 1, name: "Insert Pages")
    }

    func move(_ page: PDFPage, by offset: Int) {
        guard let from = index(of: page) else { return }
        movePage(from: from, to: from + offset)
    }

    /// For List.onMove, whose destination counts positions before removal.
    func movePages(from source: IndexSet, to destination: Int) {
        guard let from = source.first else { return }
        movePage(from: from, to: destination > from ? destination - 1 : destination)
    }

    func movePage(from: Int, to: Int) {
        guard from != to, (0..<pdf.pageCount).contains(to), let page = pdf.page(at: from) else { return }
        let pdf = self.pdf
        pdf.removePage(at: from)
        pdf.insert(page, at: to)
        record("Move Page",
               undo: { pdf.removePage(at: to); pdf.insert(page, at: from) },
               redo: { pdf.removePage(at: from); pdf.insert(page, at: to) })
    }

    // MARK: - Search

    func search() {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let results = query.isEmpty ? [] : pdf.findString(query, withOptions: [.caseInsensitive, .diacriticInsensitive])
        results.forEach { $0.color = .systemYellow }
        searchResults = results
        searchPosition = 0
        pdfView?.highlightedSelections = results.isEmpty ? nil : results
        showSearchResult()
    }

    func clearSearch() {
        searchResults = []
        searchPosition = 0
        pdfView?.highlightedSelections = nil
    }

    func stepSearch(_ step: Int) {
        guard !searchResults.isEmpty else { return }
        searchPosition = (searchPosition + step + searchResults.count) % searchResults.count
        showSearchResult()
    }

    private func showSearchResult() {
        guard searchResults.indices.contains(searchPosition) else { return }
        let selection = searchResults[searchPosition]
        pdfView?.setCurrentSelection(selection, animate: true)
        pdfView?.go(to: selection)
    }
}

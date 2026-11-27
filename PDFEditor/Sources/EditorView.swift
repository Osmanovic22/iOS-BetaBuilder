import SwiftUI
import PDFKit

struct EditorView: View {
    @StateObject private var controller: EditorController
    @Environment(\.undoManager) private var undoManager
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    @State private var showSidebar = true
    @State private var showPageSheet = false
    @State private var showImporter = false

    init(document: PDFFile) {
        _controller = StateObject(wrappedValue: EditorController(document: document))
    }

    private var isCompact: Bool {
        #if os(iOS)
        return sizeClass == .compact
        #else
        return false
        #endif
    }

    var body: some View {
        Group {
            if controller.isLocked {
                UnlockView(controller: controller)
            } else {
                editor
            }
        }
        .onAppear { controller.undoManager = undoManager }
        .onChange(of: undoManager) { controller.undoManager = undoManager }
    }

    private var editor: some View {
        HStack(spacing: 0) {
            if showSidebar && !isCompact {
                PageSidebar(controller: controller)
                    .frame(width: 160)
                Divider()
            }
            VStack(spacing: 0) {
                if controller.tool != .select { ToolOptionsBar(controller: controller) }
                ZStack {
                    PDFKitView(controller: controller)
                    if controller.tool == .draw || controller.tool == .text
                        || controller.tool == .note || controller.tool == .erase {
                        AnnotationOverlay(controller: controller)
                    }
                }
                if !controller.searchResults.isEmpty { SearchResultsBar(controller: controller) }
            }
        }
        .toolbar { toolbarContent }
        .searchable(text: $controller.searchText, prompt: "Search document")
        .onSubmit(of: .search) { controller.search() }
        .onChange(of: controller.searchText) {
            if controller.searchText.isEmpty { controller.clearSearch() }
        }
        .sheet(item: $controller.textEdit) { request in
            TextEditSheet(request: request) { controller.commitText(request, text: $0) }
        }
        .sheet(isPresented: $showPageSheet) {
            NavigationStack {
                PageSidebar(controller: controller) { showPageSheet = false }
                    .navigationTitle("Pages")
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showPageSheet = false }
                        }
                    }
            }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.pdf]) { result in
            if case .success(let url) = result { controller.importPages(from: url) }
        }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        #if os(macOS)
        ToolbarItem(placement: .navigation) {
            Button { showSidebar.toggle() } label: { Label("Pages", systemImage: "sidebar.left") }
                .help("Show or hide page thumbnails")
        }
        ToolbarItem(placement: .principal) { toolPicker }
        ToolbarItemGroup(placement: .primaryAction) {
            markupMenu
            pageMenu
            viewMenu
        }
        #else
        ToolbarItemGroup(placement: .primaryAction) {
            undoButtons
            markupMenu
            pageMenu
            viewMenu
        }
        ToolbarItem(placement: .topBarLeading) {
            Button {
                if isCompact { showPageSheet = true } else { showSidebar.toggle() }
            } label: { Label("Pages", systemImage: "sidebar.left") }
        }
        ToolbarItem(placement: .bottomBar) { toolPicker }
        #endif
    }

    private var toolPicker: some View {
        Picker("Tool", selection: $controller.tool) {
            ForEach(Tool.allCases) { tool in
                Label(tool.label, systemImage: tool.symbol).tag(tool)
            }
        }
        .pickerStyle(.segmented)
        .labelStyle(.iconOnly)
        .help(controller.tool.hint)
    }

    private var markupMenu: some View {
        Menu {
            Button { controller.markup(.highlight) } label: { Label("Highlight", systemImage: "highlighter") }
            Button { controller.markup(.underline) } label: { Label("Underline", systemImage: "underline") }
            Button { controller.markup(.strikeOut) } label: { Label("Strikethrough", systemImage: "strikethrough") }
        } label: {
            Label("Markup", systemImage: "highlighter")
        }
        .disabled(!controller.hasSelection)
        .help("Select text first, then highlight, underline or strike it through")
    }

    private var pageMenu: some View {
        Menu {
            if let page = controller.currentPage {
                PageActions(controller: controller, page: page)
                Divider()
            }
            Button { showImporter = true } label: {
                Label("Insert Pages from PDF…", systemImage: "doc.on.doc")
            }
        } label: {
            Label("Page", systemImage: "doc.text")
        }
    }

    private var viewMenu: some View {
        Menu {
            Button { controller.zoomIn() } label: { Label("Zoom In", systemImage: "plus.magnifyingglass") }
            Button { controller.zoomOut() } label: { Label("Zoom Out", systemImage: "minus.magnifyingglass") }
            Button { controller.zoomToFit() } label: { Label("Fit to Window", systemImage: "arrow.up.left.and.arrow.down.right") }
            Divider()
            Button { controller.setDisplayMode(.singlePageContinuous) } label: { Label("Single Page", systemImage: "rectangle.portrait") }
            Button { controller.setDisplayMode(.twoUpContinuous) } label: { Label("Two Pages", systemImage: "rectangle.split.2x1") }
        } label: {
            Label("View", systemImage: "eye")
        }
    }

    #if os(iOS)
    // macOS gets Undo and Redo from the Edit menu and ⌘Z automatically.
    @ViewBuilder
    private var undoButtons: some View {
        let _ = controller.revision  // refresh enabled state after each edit
        Button { undoManager?.undo() } label: { Label("Undo", systemImage: "arrow.uturn.backward") }
            .disabled(!(undoManager?.canUndo ?? false))
        Button { undoManager?.redo() } label: { Label("Redo", systemImage: "arrow.uturn.forward") }
            .disabled(!(undoManager?.canRedo ?? false))
    }
    #endif
}

// MARK: - Supporting views

private struct ToolOptionsBar: View {
    @ObservedObject var controller: EditorController
    private let swatches: [Color] = [.black, .blue, .red, .green, .orange, .purple]

    var body: some View {
        HStack(spacing: 12) {
            Text(controller.tool.hint)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 8)
            if controller.tool == .draw || controller.tool == .text {
                ForEach(swatches, id: \.self) { color in
                    Button { controller.inkColor = color } label: {
                        Circle()
                            .fill(color)
                            .frame(width: 20, height: 20)
                            .overlay(Circle().stroke(Color.primary, lineWidth: controller.inkColor == color ? 2 : 0).padding(-3))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Colour")
                }
                ColorPicker("Colour", selection: $controller.inkColor, supportsOpacity: false)
                    .labelsHidden()
            }
            if controller.tool == .draw {
                Slider(value: $controller.inkWidth, in: 1...12) { Text("Line width") }
                    .frame(width: 110)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }
}

private struct SearchResultsBar: View {
    @ObservedObject var controller: EditorController

    var body: some View {
        HStack {
            Text("\(controller.searchPosition + 1) of \(controller.searchResults.count) matches")
                .font(.callout)
                .monospacedDigit()
            Spacer()
            Button { controller.stepSearch(-1) } label: { Label("Previous", systemImage: "chevron.up") }
            Button { controller.stepSearch(1) } label: { Label("Next", systemImage: "chevron.down") }
        }
        .labelStyle(.iconOnly)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }
}

struct TextEditSheet: View {
    let request: TextEditRequest
    let onFinish: (String?) -> Void
    @State private var text: String

    init(request: TextEditRequest, onFinish: @escaping (String?) -> Void) {
        self.request = request
        self.onFinish = onFinish
        _text = State(initialValue: request.initialText)
    }

    private var title: String {
        let kind = request.annotation.isKind("FreeText") ? "Text Box" : "Note"
        return request.isNew ? "New \(kind)" : "Edit \(kind)"
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 8) {
                TextEditor(text: $text)
                    .font(.body)
                    .frame(minHeight: 140)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
                if !request.isNew {
                    Text("Clear the text and save to delete it.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding()
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { onFinish(nil) } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { onFinish(text) } }
            }
        }
        .frame(minWidth: 380, minHeight: 260)
    }
}

private struct UnlockView: View {
    @ObservedObject var controller: EditorController
    @State private var password = ""
    @State private var failed = false

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "lock.doc")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
            Text("This PDF is password protected")
                .font(.title3.weight(.semibold))
            SecureField("Password", text: $password)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 280)
                .onSubmit(unlock)
            if failed {
                Text("That password didn't work.")
                    .font(.callout)
                    .foregroundStyle(.red)
            }
            Button("Unlock", action: unlock)
                .buttonStyle(.borderedProminent)
                .disabled(password.isEmpty)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func unlock() {
        failed = !controller.unlock(password: password)
    }
}

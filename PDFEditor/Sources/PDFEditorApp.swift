import SwiftUI

@main
struct PDFEditorApp: App {
    var body: some Scene {
        // DocumentGroup gives Open / Save / Save As / Recents on macOS and the
        // Files-style document browser on iOS and iPadOS, with autosave on both.
        DocumentGroup(newDocument: { PDFFile() }) { file in
            EditorView(document: file.document)
        }
    }
}

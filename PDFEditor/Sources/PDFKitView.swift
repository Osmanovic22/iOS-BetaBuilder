import SwiftUI
import PDFKit

/// Hosts PDFKit's PDFView. The controller creates and owns the view so the
/// toolbar can drive it.
#if os(macOS)
struct PDFKitView: NSViewRepresentable {
    let controller: EditorController
    func makeNSView(context: Context) -> PDFView { controller.makeView() }
    func updateNSView(_ view: PDFView, context: Context) {}
}
#else
struct PDFKitView: UIViewRepresentable {
    let controller: EditorController
    func makeUIView(context: Context) -> PDFView {
        let view = controller.makeView()
        view.backgroundColor = .secondarySystemBackground
        return view
    }
    func updateUIView(_ view: PDFView, context: Context) {}
}
#endif

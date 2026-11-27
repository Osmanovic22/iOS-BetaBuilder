import SwiftUI
import PDFKit
import UniformTypeIdentifiers

/// The document model. PDFDocument is a reference type that PDFKit mutates in
/// place, so this is a ReferenceFileDocument. Every edit registers an undo
/// action, which is also how SwiftUI learns the document needs saving.
final class PDFFile: ReferenceFileDocument {
    static var readableContentTypes: [UTType] { [.pdf] }
    static var writableContentTypes: [UTType] { [.pdf] }

    let pdf: PDFDocument

    init() {
        pdf = PDFDocument()
        pdf.insert(PDFFile.blankPage(), at: 0)
    }

    required init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents,
              let document = PDFDocument(data: data) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        pdf = document
    }

    func snapshot(contentType: UTType) throws -> Data {
        guard let data = pdf.dataRepresentation() else {
            throw CocoaError(.fileWriteUnknown)
        }
        return data
    }

    func fileWrapper(snapshot: Data, configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: snapshot)
    }

    /// A vector blank page (US Letter by default), drawn with Core Graphics so it
    /// works the same on macOS and iOS.
    static func blankPage(size: CGSize = CGSize(width: 612, height: 792)) -> PDFPage {
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: size)
        if let consumer = CGDataConsumer(data: data as CFMutableData),
           let context = CGContext(consumer: consumer, mediaBox: &box, nil) {
            context.beginPDFPage(nil)
            context.endPDFPage()
            context.closePDF()
        }
        if let page = PDFDocument(data: data as Data)?.page(at: 0),
           let copy = page.copy() as? PDFPage {
            return copy
        }
        return PDFPage()
    }
}

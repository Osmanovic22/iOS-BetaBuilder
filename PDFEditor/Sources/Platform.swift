import SwiftUI
import PDFKit

#if os(macOS)
import AppKit
typealias PlatformColor = NSColor
typealias PlatformImage = NSImage
typealias PlatformFont = NSFont
typealias PlatformBezierPath = NSBezierPath

extension Image {
    init(platformImage: NSImage) { self.init(nsImage: platformImage) }
}

extension NSBezierPath {
    func addLine(to point: CGPoint) { line(to: point) }
}
#else
import UIKit
typealias PlatformColor = UIColor
typealias PlatformImage = UIImage
typealias PlatformFont = UIFont
typealias PlatformBezierPath = UIBezierPath

extension Image {
    init(platformImage: UIImage) { self.init(uiImage: platformImage) }
}
#endif

extension PDFAnnotation {
    /// PDFKit reports subtypes without the leading slash, e.g. "FreeText", "Ink", "Widget".
    func isKind(_ name: String) -> Bool { type == name }
}

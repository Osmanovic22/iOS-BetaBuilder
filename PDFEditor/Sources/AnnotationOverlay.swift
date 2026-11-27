import SwiftUI

/// Sits over the PDF while a drawing or placing tool is active. It catches
/// strokes and taps and hands them to the controller, which converts them to
/// page coordinates.
struct AnnotationOverlay: View {
    @ObservedObject var controller: EditorController
    @State private var stroke: [CGPoint] = []

    var body: some View {
        let surface = ZStack {
            Color.clear.contentShape(Rectangle())
            Path { path in path.addLines(stroke) }
                .stroke(controller.inkColor,
                        style: StrokeStyle(lineWidth: controller.inkWidth * (controller.pdfView?.scaleFactor ?? 1),
                                           lineCap: .round, lineJoin: .round))
        }

        if controller.tool == .draw {
            surface.gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { stroke.append($0.location) }
                    .onEnded { _ in
                        controller.addInk(stroke)
                        stroke = []
                    }
            )
        } else {
            surface.gesture(
                SpatialTapGesture().onEnded { controller.handleTap(at: $0.location) }
            )
        }
    }
}

import SwiftUI
import PDFKit

struct PageSidebar: View {
    @ObservedObject var controller: EditorController
    var onSelect: () -> Void = {}

    var body: some View {
        ScrollViewReader { proxy in
            List {
                ForEach(0..<controller.pdf.pageCount, id: \.self) { index in
                    if let page = controller.pdf.page(at: index) {
                        PageThumbnail(page: page,
                                      number: index + 1,
                                      isCurrent: index == controller.currentPageIndex,
                                      revision: controller.revision)
                            .id(index)
                            .onTapGesture {
                                controller.go(to: index)
                                onSelect()
                            }
                            .contextMenu { PageActions(controller: controller, page: page) }
                    }
                }
                .onMove { controller.movePages(from: $0, to: $1) }
            }
            .listStyle(.plain)
            .onChange(of: controller.currentPageIndex) {
                withAnimation { proxy.scrollTo(controller.currentPageIndex) }
            }
        }
    }
}

private struct PageThumbnail: View {
    let page: PDFPage
    let number: Int
    let isCurrent: Bool
    let revision: Int   // changes after every edit so the thumbnail redraws

    var body: some View {
        VStack(spacing: 4) {
            Image(platformImage: page.thumbnail(of: CGSize(width: 240, height: 320), for: .cropBox))
                .resizable()
                .scaledToFit()
                .frame(maxHeight: 150)
                .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
                .overlay(
                    RoundedRectangle(cornerRadius: 3)
                        .stroke(isCurrent ? Color.accentColor : .clear, lineWidth: 3)
                )
            Text("\(number)")
                .font(.caption)
                .foregroundStyle(isCurrent ? Color.accentColor : .secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Page \(number)")
    }
}

/// Page commands, shared by the thumbnail context menu and the Page toolbar menu.
struct PageActions: View {
    @ObservedObject var controller: EditorController
    let page: PDFPage

    var body: some View {
        let index = controller.index(of: page) ?? 0
        Button { controller.rotate(page, by: -90) } label: { Label("Rotate Left", systemImage: "rotate.left") }
        Button { controller.rotate(page, by: 90) } label: { Label("Rotate Right", systemImage: "rotate.right") }
        Divider()
        Button { controller.insertBlankPage(after: page) } label: { Label("Insert Blank Page After", systemImage: "doc.badge.plus") }
        Button { controller.duplicate(page) } label: { Label("Duplicate Page", systemImage: "plus.square.on.square") }
        Divider()
        Button { controller.move(page, by: -1) } label: { Label("Move Up", systemImage: "arrow.up") }
            .disabled(index == 0)
        Button { controller.move(page, by: 1) } label: { Label("Move Down", systemImage: "arrow.down") }
            .disabled(index >= controller.pdf.pageCount - 1)
        Divider()
        Button(role: .destructive) { controller.delete(page) } label: { Label("Delete Page", systemImage: "trash") }
            .disabled(controller.pdf.pageCount <= 1)
    }
}

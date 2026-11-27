# PDF Editor (macOS, iOS and iPadOS)

A native SwiftUI document app for reading and editing PDFs, built on Apple's PDFKit.
The same source runs on Mac, iPhone and iPad.

## Features

**Reading**
- Open any PDF from Finder or Files (iCloud Drive, On My iPhone and so on). Recents and autosave come from the system.
- Page thumbnails sidebar (a sheet on iPhone), zoom, fit to window, and single or two-page layout
- Full-text search with next and previous match
- Unlocks password-protected PDFs

**Editing**
- Highlight, underline and strike through selected text
- Freehand drawing in any colour and width, e.g. for signatures
- Text boxes: tap to place, tap again to edit
- Sticky notes: tap to place, tap again to edit
- Eraser: tap any annotation to delete it
- Fill in interactive PDF forms (Select tool)
- Pages: rotate, insert blank, duplicate, move up or down (drag to reorder on Mac), delete, and insert pages from another PDF
- Undo and redo for every edit (⌘Z / ⇧⌘Z on Mac, toolbar buttons on iOS)
- New blank documents (File > New on Mac, the + button in the iOS browser)

Edits are saved into the PDF as standard annotations, so they show up in Preview, Acrobat and other readers.

## Build

Requires Xcode 15.3 or later, and macOS 14 / iOS 17 or later to run.

### Option A: XcodeGen (recommended)
```sh
brew install xcodegen
cd PDFEditor
xcodegen
open PDFEditor.xcodeproj
```
Pick the **PDFEditor_macOS** or **PDFEditor_iOS** scheme. For a real iPhone or iPad,
choose your team under Signing & Capabilities and change the bundle identifier
from `com.example.pdfeditor` to your own.

### Option B: plain Xcode project
1. In Xcode, choose File > New > Project > Multiplatform > **Document App**.
2. Delete the template's Swift files and drag in everything in `Sources/`.
3. In the target's Info tab, set the Document Type and Imported Type Identifier to `com.adobe.pdf`.
4. On macOS, check that App Sandbox has User Selected File set to Read/Write.

## Code map
| File | Purpose |
| --- | --- |
| `PDFEditorApp.swift` | App entry, `DocumentGroup` for open, save and new |
| `PDFFile.swift` | Document model: reads and writes PDF data |
| `EditorController.swift` | All editing logic (annotations, pages, search), each step undoable |
| `EditorView.swift` | Main screen, toolbar, text sheet and unlock screen |
| `PageSidebar.swift` | Thumbnails and page actions |
| `AnnotationOverlay.swift` | Captures drawing strokes and taps for the annotation tools |
| `PDFKitView.swift` | Wraps PDFKit's `PDFView` for SwiftUI |
| `Platform.swift` | UIKit/AppKit type aliases |

## Known limits
- Existing text in the PDF can't be retyped. Like Preview, this app adds content on top (text boxes, drawings, notes) rather than rewriting the original page text.
- While Draw is active, one-finger drags draw instead of scroll. Switch back to Select to scroll and zoom.
- Saving an unlocked password-protected PDF writes it without the password.

import AppKit
import PDFKit

/// A note on paper: what is seen in the editor, in black on white.
@MainActor
enum NotePDF {
    private static let margin: CGFloat = 56

    static func write(_ text: String, pictures: NoteBook, to url: URL) throws {
        let info = NSPrintInfo()
        // The paper used where the user lives.
        info.paperSize = NSPrintInfo.shared.paperSize
        info.topMargin = margin
        info.bottomMargin = margin
        info.leftMargin = margin
        info.rightMargin = margin
        info.horizontalPagination = .fit
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false
        info.jobDisposition = .save
        let draft = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: draft) }
        info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = draft

        let view = MarkdownTextView()
        view.pictures = pictures
        view.look = .paper
        view.textContainerInset = .zero
        view.frame = CGRect(x: 0, y: 0, width: info.paperSize.width - 2 * margin, height: 100)
        view.show(text)
        view.sizeToFit()

        let print = NSPrintOperation(view: view, printInfo: info)
        print.showsPrintPanel = false
        print.showsProgressPanel = false
        guard print.run(), let document = PDFDocument(url: draft) else { throw CocoaError(.fileWriteUnknown) }
        // macOS may write there the name of the user.
        document.documentAttributes = [:]
        guard document.write(to: url) else { throw CocoaError(.fileWriteUnknown) }
    }
}

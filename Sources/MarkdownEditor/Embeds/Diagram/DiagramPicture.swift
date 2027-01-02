import AppKit

/// A rendered diagram, as the PDF it was drawn to.
///
/// WebKit splits a PDF taller than 14,400 pt into pages, which here stand one below the other. It is
/// the drawing itself and not an `NSImage` of it, which keeps a bitmap for as long as it exists after
/// each size it is drawn at.
@MainActor
final class DiagramPicture {
    let size: CGSize
    private let pdf: NSPDFImageRep
    private let pageHeights: [CGFloat]

    init?(data: Data) {
        guard let pdf = NSPDFImageRep(data: data) else { return nil }
        pageHeights = (0..<pdf.pageCount).map { page in
            pdf.currentPage = page
            return pdf.bounds.height
        }
        size = CGSize(width: pdf.bounds.width, height: pageHeights.reduce(0, +))
        self.pdf = pdf
    }

    /// Draws the diagram into `rect`, leaving out the pages that do not reach into `dirtyRect`.
    func draw(in rect: CGRect, dirtyRect: CGRect) {
        let scale = rect.height / size.height
        var top = rect.maxY
        for (page, height) in pageHeights.enumerated() {
            top -= height * scale
            let pageRect = CGRect(x: rect.minX, y: top, width: rect.width, height: height * scale)
            guard pageRect.intersects(dirtyRect) else { continue }
            pdf.currentPage = page
            pdf.draw(in: pageRect)
        }
    }
}

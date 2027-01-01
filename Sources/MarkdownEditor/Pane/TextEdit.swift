import Foundation
import MarkdownCore

struct TextEdit: Sendable {
    /// The replaced range, in the text as it was before this edit.
    let range: NSRange
    let replacement: String

    var change: TextChange {
        TextChange(range: range, newLength: (replacement as NSString).length)
    }
}

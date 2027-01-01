/// Puts the pieces of a table cell together into the text a browser would show for them.
struct CellText {
    private var text = ""
    private var owesSpace = false

    /// White space in `prose` runs together into one space, and none is left at either end of a line.
    mutating func append(_ prose: String) {
        for scalar in prose.unicodeScalars {
            // Only HTML's white space: a no-break space stays.
            switch scalar {
            case " ", "\t", "\n", "\r", "\u{C}":
                owesSpace = true
            default:
                settleSpace()
                text.unicodeScalars.append(scalar)
            }
        }
    }

    /// Text that keeps its white space.
    mutating func appendVerbatim(_ verbatim: String) {
        settleSpace()
        text += verbatim
    }

    mutating func breakLine() {
        owesSpace = false
        text += "\n"
    }

    var finished: String {
        // A break on its own makes a line with nothing on it, which an empty cell does not have.
        if text == "\n" { return "\u{200B}" }
        // A last break only ends its line; it does not start another.
        return text.last == "\n" ? String(text.dropLast()) : text
    }

    private mutating func settleSpace() {
        if owesSpace, let last = text.last, last != "\n" {
            text += " "
        }
        owesSpace = false
    }
}

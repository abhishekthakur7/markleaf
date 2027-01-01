import AppKit

/// Between places in TextKit's terms and in UTF-16 code units from the start of the text.
extension NSTextContentStorage {
    func location(at offset: Int) -> (any NSTextLocation)? {
        location(documentRange.location, offsetBy: offset)
    }

    func offset(of location: any NSTextLocation) -> Int {
        offset(from: documentRange.location, to: location)
    }
}

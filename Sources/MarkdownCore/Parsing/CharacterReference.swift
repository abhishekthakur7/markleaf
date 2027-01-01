import cmark_gfm

/// An entity or numeric character reference, decoded by cmark's own table and rules.
struct CharacterReference {
    let character: String
    /// How many bytes it takes up after its `&`.
    let length: Int

    /// `bytes` is what follows a `&`.
    init?(after bytes: ArraySlice<UInt8>) {
        var decoded = cmark_strbuf()
        cmark_strbuf_init(cmark_get_default_mem_allocator(), &decoded, 0)
        defer { cmark_strbuf_free(&decoded) }
        let length = bytes.withUnsafeBufferPointer { houdini_unescape_ent(&decoded, $0.baseAddress, bufsize_t($0.count)) }
        guard length > 0 else { return nil }
        character = String(decoding: UnsafeBufferPointer(start: decoded.ptr, count: Int(decoded.size)), as: UTF8.self)
        self.length = Int(length)
    }
}

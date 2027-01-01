/// A long document with parts of very different heights, so that a wrong guess at the height of what is
/// out of view shows. Tables, code and wrapping text make those parts hard for TextKit to estimate.
func unevenDocument(sections: Int) -> String {
    (1...sections).map { section in
        """
        ## Section \(section)

        \(String(repeating: "Some *words* that wrap. ", count: section % 40 < 20 ? 30 : 2))

        | a | b |
        |---|---|
        | 1 | 2 |

        ```
        \(String(repeating: "code\n", count: section % 7))```

        """
    }.joined(separator: "\n")
}

import MarkdownEditor

extension FontFace {
    static let monospaced: [FontFace] = [.system(.mono), .family("Menlo"), .family("Monaco"), .family("Courier New")]

    /// The faces offered for files that are not Markdown, in groups, as far as they are installed.
    static var plainTextChoices: [[FontFace]] {
        [monospaced, [.system(.sans), .system(.serif)]]
            .map { $0.filter(\.isInstalled) }
            .filter { !$0.isEmpty }
    }
}

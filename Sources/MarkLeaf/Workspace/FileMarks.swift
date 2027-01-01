/// What a list of files says of one of them, going by the tab that shows it. A file with no tab has no
/// marks.
struct FileMarks: Equatable {
    var isFront = false
    var isPreview = false
    /// Its tab is one that stays.
    var isKept = false
    var isUnsaved = false
}

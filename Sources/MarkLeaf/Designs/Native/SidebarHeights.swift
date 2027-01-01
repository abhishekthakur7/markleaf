import Foundation

/// How the stacked sidebar shares its height between the files and the outline.
struct SidebarHeights {
    static let filesHeading: CGFloat = 30
    static let outlineHeading: CGFloat = 34
    /// Between the files and the outline, where the divider is dragged.
    static let gap: CGFloat = 10
    /// Beside and below the outline.
    static let panelMargin: CGFloat = 6
    /// What a divider being dragged leaves to either side.
    private static let least = 3 * FileList.rowHeight

    /// The files' list, without its heading.
    private(set) var files: CGFloat
    /// The outline with its heading, or zero without one.
    private(set) var outline: CGFloat = 0
    /// What the two have between them when both are unfolded.
    private(set) var shared: CGFloat = 0

    init(total: CGFloat, filesShare: Double, showsFiles: Bool, showsOutline: Bool, hasOutline: Bool) {
        let room = max(0, total - Self.filesHeading - (hasOutline ? Self.gap + Self.panelMargin : 0))
        files = showsFiles ? room : 0
        guard hasOutline else { return }
        if !showsOutline {
            outline = Self.outlineHeading
            files = showsFiles ? max(0, room - outline) : 0
        } else if !showsFiles {
            outline = room
        } else {
            shared = room
            files = Self.clamp(room * filesShare, in: room)
            outline = room - files
        }
    }

    /// The files' share of the height when the divider is dragged to leave them `height`.
    func share(leavingFiles height: CGFloat) -> Double {
        shared > 0 ? Self.clamp(height, in: shared) / shared : 0.5
    }

    private static func clamp(_ files: CGFloat, in room: CGFloat) -> CGFloat {
        room < 2 * least ? room / 2 : min(max(files, least), room - least)
    }
}

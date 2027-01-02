import MarkdownEditor
import SwiftUI

/// The document on its page, which runs to the edges of the window under whatever lies over it.
struct DocumentPage: View {
    let model: AppModel
    /// How much at the bottom of the page something lies over, for the text to be scrolled clear of.
    var coveredBottom: CGFloat = 0

    private var session: DocumentSession { model.workspace.front }

    var body: some View {
        let colors = PageColors(model.settings.style.palette)
        DocumentHost(controller: session.documentController, coveredBottom: coveredBottom)
            .ignoresSafeArea()
            .overlay {
                // Without a text there is an empty text view, whose scroll bar would show.
                if !session.hasText {
                    Color.clear.background(colors.page)
                }
            }
            .overlay {
                switch session.pageNotice {
                case .noDocument:
                    ContentUnavailableView(
                        "No Document",
                        systemImage: "doc.text",
                        description: Text("Open a file or a folder with ⌘O.")
                    )
                case .opening(let name):
                    OpeningNotice(name: name, colors: colors)
                case .cannotDisplay(let name):
                    ContentUnavailableView(
                        "“\(name)” can’t be displayed",
                        systemImage: "doc",
                        description: Text("MarkLeaf shows Markdown and plain-text files.")
                    )
                case nil:
                    EmptyView()
                }
            }
            .background(colors.page)
    }
}

/// A spinner and the name of the file on its way, on a card over whatever the page shows.
private struct OpeningNotice: View {
    let name: String
    let colors: PageColors

    @Environment(\.colorScheme) private var colorScheme

    private var message: String { "Opening “\(name)”…" }

    var body: some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
                .accessibilityHidden(true)
            Text(message)
                .foregroundStyle(colors.text)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background {
            RoundedRectangle(cornerRadius: 10)
                .fill(colors.raised(in: colorScheme))
                .stroke(colors.separator, lineWidth: 0.5)
                .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
        }
        .padding(24)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
        .onChange(of: name, initial: true) {
            AccessibilityNotification.Announcement(message).post()
        }
    }
}

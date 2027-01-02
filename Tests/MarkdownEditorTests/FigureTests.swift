import AVKit
import AppKit
import MarkdownCore
@testable import MarkdownEditor
import Testing
import os

/// How large a picture is drawn, and how large the image it is drawn from is.
private struct ShownPicture {
    let size: CGSize
    let imageWidth: Int
    let imageHeight: Int
}

/// `view` itself or the first within it of the given type.
@MainActor
func firstView<View: NSView>(_ type: View.Type, in view: NSView) -> View? {
    view as? View ?? view.subviews.lazy.compactMap { firstView(type, in: $0) }.first
}

@MainActor
private func shownPicture(in pane: MarkdownPane, of document: DocumentProbe) async throws -> ShownPicture {
    var shown: ShownPicture?
    _ = await waitUntil {
        document.renderNow()
        guard let picture = firstView(ImageView.self, in: pane.textView),
              let image = picture.layer?.contents as? IOSurface
        else { return false }
        shown = ShownPicture(size: picture.frame.size, imageWidth: image.width, imageHeight: image.height)
        return true
    }
    return try #require(shown)
}

/// Scrolls the line at `offset` to the top and draws until a view of the given type is there, without
/// letting go of the main thread: nothing has been decoded yet when this returns.
@MainActor
private func scrolledIntoView<View: NSView>(_ type: View.Type, at offset: Int, of document: DocumentProbe) throws -> View {
    document.scrollToCharacter(offset)
    var found: View?
    for _ in 0..<5 where found?.window == nil {
        document.renderNow()
        found = firstView(type, in: document.controller.primary.textView)
    }
    return try #require(found)
}

/// Stands in for YouTube's player.
private final class StubPlayer: NSView, PlayerView {
    let video: YouTubeVideo
    let fail: @MainActor (_ hasPlayed: Bool) -> Void
    private(set) var hasEnded = false

    init(video: YouTubeVideo, fail: @escaping @MainActor (Bool) -> Void) {
        self.video = video
        self.fail = fail
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var acceptsFirstResponder: Bool { true }

    func end() {
        hasEnded = true
    }
}

/// Presses play and returns what then plays.
@MainActor
private func play(_ preview: PosterView) throws -> any PlayerView {
    preview.playButton.performClick(nil)
    return try #require(preview.subviews.lazy.compactMap { $0 as? any PlayerView }.first)
}

/// What can keep a picture from being loaded.
enum Trouble {
    case missing, unreadable, goneBeforeDecoding, cutShort, cutShortBeforeDecoding
    case pipe, linkToPipe, pipeBeforeDecoding
    case linkToNothing
}

/// Some of these empty the cache that all pictures share and others count on what is in it, and only
/// one video plays at a time, so they take turns.
@MainActor
@Suite(.serialized) struct FigureTests {
    @Test func alternativeTextIsACaption() async {
        let provider = MediaEmbedProvider()
        let theme = Theme(DocumentStyle(design: .native))
        var heights: [CGFloat] = []
        var estimates: [CGFloat] = []
        for alternativeText in ["", "   ", "A caption"] {
            let text = "![\(alternativeText)](missing.png)\n"
            let document = await openDocument(text, baseURL: FileManager.default.temporaryDirectory, width: 1000)
            heights.append(document.layoutEntireDocument())
            let block = MarkdownParser.parse(text).blocks[0]
            estimates.append(provider.estimatedHeight(of: block, in: theme, pageWidth: 1000))
        }
        for measured in [heights, estimates] {
            #expect(measured[1] == measured[0])
            #expect(measured[2] > measured[0])
        }
    }

    /// Beside a Latin one of the same length, as the estimate is only a guess at either.
    @Test func aCaptionOfWideCharactersIsEstimatedAsWiderThanALatinOne() {
        let theme = Theme(DocumentStyle(design: .native))
        let estimate = TextHeightEstimate(theme.figure.captionText)
        func height(_ character: String) -> CGFloat {
            FigureAttachment.estimatedHeight(
                alternativeText: String(repeating: character, count: 200), pictureHeight: 300, caption: estimate,
                theme: theme, pageWidth: 1000
            )
        }
        #expect(height("国") > height("a"))
    }

    @Test(arguments: [
        (heightBefore: Int?.none, isLoadedFromAnotherFolder: false, isThroughALink: false),
        (heightBefore: 100, isLoadedFromAnotherFolder: false, isThroughALink: false),
        (heightBefore: 100, isLoadedFromAnotherFolder: true, isThroughALink: false),
        (heightBefore: 100, isLoadedFromAnotherFolder: false, isThroughALink: true),
    ])
    func aPictureShowsWhatIsAtItsPathNow(
        heightBefore: Int?, isLoadedFromAnotherFolder: Bool, isThroughALink: Bool
    ) async throws {
        let text = "![](picture.png)\n"
        let file = isThroughALink ? "target.png" : "picture.png"
        let first = try TestImages()
        if isThroughALink {
            try FileManager.default.createSymbolicLink(
                at: first.directory.appendingPathComponent("picture.png"),
                withDestinationURL: first.directory.appendingPathComponent(file)
            )
        }
        if let heightBefore {
            try first.write(file, width: 300, height: heightBefore)
        }
        let document = await openDocument(text, baseURL: first.directory)
        _ = document.layoutEntireDocument()
        if heightBefore != nil {
            _ = try await shownPicture(in: document.controller.primary, of: document)
        }

        let second = isLoadedFromAnotherFolder ? try TestImages() : first
        try second.write(file, width: 300, height: 200)
        await document.controller.load(text: text, baseURL: second.directory)
        document.renderNow()
        let fresh = await openDocument(text, baseURL: second.directory)
        #expect(document.layoutEntireDocument() == fresh.layoutEntireDocument())
        let shown = try await shownPicture(in: document.controller.primary, of: document)
        #expect(shown.imageHeight == 200)
    }

    @Test(arguments: [false, true])
    func aDocumentMovedToAnotherFolderShowsThePicturesThere(isBesideAPreview: Bool) async throws {
        let first = try TestImages(), second = try TestImages()
        try first.write("picture.png", width: 300, height: 100)
        try second.write("picture.png", width: 300, height: 200)
        let document = await openDocument("Above\n\n![](picture.png)\n", liveEditLineLimit: 1, baseURL: first.directory)
        if isBesideAPreview {
            await document.controller.setPresentation(.editing)
        }
        let pane = document.controller.preview ?? document.controller.primary
        _ = try await shownPicture(in: pane, of: document)

        document.controller.move(to: second.directory)
        _ = await waitUntil {
            document.renderNow()
            return (firstView(ImageView.self, in: pane.textView)?.layer?.contents as? IOSurface)?.height == 200
        }
        #expect(try await shownPicture(in: pane, of: document).imageHeight == 200)
    }

    @Test(arguments: [false, true])
    func editingBesideAPreviewDoesNotChangeWhatAPictureShows(isAddedWhileEditing: Bool) async throws {
        let images = try TestImages()
        try images.write("picture.png", width: 200, height: 100)
        let reference = "![](picture.png)\n"
        let text = "Above\n\n" + (isAddedWhileEditing ? "" : reference)
        let document = await openDocument(text, liveEditLineLimit: 1, baseURL: images.directory)
        let reading = document.controller.primary

        if isAddedWhileEditing {
            await document.controller.setPresentation(.editing)
            document.placeCaret(at: text.utf16.count)
            document.type(reference)
        }
        let first = try await shownPicture(in: document.controller.preview ?? reading, of: document)
        try images.write("picture.png", width: 200, height: 300)
        func expectAsBefore(in pane: MarkdownPane) async throws {
            let shown = try await shownPicture(in: pane, of: document)
            #expect(shown.size == first.size)
            #expect(shown.imageHeight == first.imageHeight)
        }

        if !isAddedWhileEditing {
            await document.controller.setPresentation(.editing)
            try await expectAsBefore(in: try #require(document.controller.preview))
        }
        await document.controller.setPresentation(.reading)
        try await expectAsBefore(in: reading)
    }

    @Test(arguments: [
        (file: "float.tiff", width: 300, height: 100, isFloatingPoint: true, shownHeight: 100),
        // A divider, which comes to a fraction of a point.
        (file: "divider.png", width: 4000, height: 1, isFloatingPoint: false, shownHeight: 1),
    ])
    func anUnusualPictureIsShown(
        file: String, width: Int, height: Int, isFloatingPoint: Bool, shownHeight: Int
    ) async throws {
        let images = try TestImages()
        try images.writePicture(file, width: width, height: height, isFloatingPoint: isFloatingPoint)
        let document = await openDocument("![](\(file))\n", baseURL: images.directory)
        let shown = try await shownPicture(in: document.controller.primary, of: document)
        #expect(shown.size.height == CGFloat(shownHeight))
    }

    /// Wide, tall and very tall. Only the budget of pixels keeps one from being decoded as sharp as it is shown.
    @Test(arguments: [(width: 4000, height: 1000), (width: 1170, height: 2532), (width: 1000, height: 8000)])
    func aPictureIsDecodedAsSharpAsItIsShown(width: Int, height: Int) async throws {
        let images = try TestImages()
        try images.write("picture.png", width: width, height: height)
        // Narrow at first, so that what is then kept for the file is not sharp enough for the wider page.
        let document = await openDocument("![](picture.png)\n", baseURL: images.directory, width: 400)
        let budget = 1600.0 * 1600
        func expectSharp() async throws {
            let scale = document.window.backingScaleFactor
            var shown = try await shownPicture(in: document.controller.primary, of: document)
            var expected: CGFloat = 0
            _ = await waitUntil {
                document.renderNow()
                guard let picture = firstView(ImageView.self, in: document.controller.primary.textView),
                      let image = picture.layer?.contents as? IOSurface
                else { return false }
                shown = ShownPicture(size: picture.frame.size, imageWidth: image.width, imageHeight: image.height)
                let most = min(1, (budget / Double(width * height)).squareRoot())
                expected = min(shown.size.width * scale, CGFloat(width) * most)
                return abs(CGFloat(image.width) - expected) <= 2
            }
            #expect(abs(CGFloat(shown.imageWidth) - expected) <= 2)
            #expect(Double(shown.imageWidth * shown.imageHeight) <= budget)
        }
        try await expectSharp()
        document.resizeWindow(width: 900, height: 600)
        try await expectSharp()
    }

    /// The second size leaves the figure as large as it was, with only the picture in it narrower.
    @Test(arguments: [(width: 300, height: 250), (width: 150, height: 100)])
    func aChangedPictureReadAgainIsGivenAFrameOfItsOwn(width: Int, height: Int) async throws {
        let images = try TestImages()
        try images.write("picture.png", width: 300, height: 100)
        let text = "![](picture.png)\n\nBelow\n"
        let document = await openDocument(text, liveEditLineLimit: 1, baseURL: images.directory)
        _ = try await shownPicture(in: document.controller.primary, of: document)

        try images.write("picture.png", width: width, height: height)
        document.emptyPictureCache()
        await document.controller.setPresentation(.editing)
        let preview = try #require(document.controller.preview)
        #expect(await waitUntil {
            document.renderNow()
            let picture = firstView(ImageView.self, in: preview.textView)
            return picture?.layer?.contents != nil && picture?.frame.size == CGSize(width: width, height: height)
        })
    }

    @Test(arguments: [false, true])
    func aChangedPictureReadAgainAboveTheViewLeavesTheReadingPlace(isAlreadyReadElsewhere: Bool) async throws {
        let images = try TestImages()
        let url = try images.write("picture.png", width: 300, height: 100)
        let text = "![](picture.png)\n\n" + (1...200).map { "Paragraph \($0).\n\n" }.joined()
        let document = await openDocument(text, baseURL: images.directory)
        _ = try await shownPicture(in: document.controller.primary, of: document)
        let heightBefore = document.height(ofLineAt: 0)

        weak let held = document.heldPicture(at: url)
        document.scrollToCharacter(offset(of: "Paragraph 150.", in: text))
        // Which way the view is moving is noted a moment after it has moved.
        try await Task.sleep(for: .milliseconds(100))
        document.emptyPictureCache()
        #expect(await waitUntil {
            document.renderNow()
            return held == nil
        })
        try images.write("picture.png", width: 300, height: 300)
        if isAlreadyReadElsewhere {
            let other = await openDocument(text, baseURL: images.directory)
            _ = try await shownPicture(in: other.controller.primary, of: other)
        }

        let place = offset(of: "Paragraph 8.", in: text)
        document.scrollToCharacter(place)
        let position = try #require(document.position(ofLineAt: place))
        #expect(await waitUntil {
            document.renderNow()
            return abs(document.height(ofLineAt: 0) - heightBefore - 200) < 1
        })
        #expect(document.topCharacterOffset == place)
        let now = try #require(document.position(ofLineAt: place))
        #expect(abs(now.x - position.x) < 0.5 && abs(now.y - position.y) < 0.5)
    }

    @Test func aPictureReplacedBeforeItIsDecodedGetsAFrameOfItsOwn() async throws {
        let images = try TestImages()
        try images.write("picture.png", width: 300, height: 100)
        let text = String(repeating: "A paragraph of text.\n\n", count: 200) + "![](picture.png)\n"
        let document = await openDocument(text, baseURL: images.directory)
        let picture = try scrolledIntoView(ImageView.self, at: offset(of: "![]", in: text), of: document)
        try images.write("picture.png", width: 300, height: 250)

        #expect(picture.layer?.contents == nil)
        let shown = try await shownPicture(in: document.controller.primary, of: document)
        #expect(shown.imageHeight == 250)
        #expect(shown.size == CGSize(width: 300, height: 250))
    }

    @Test(arguments: [
        ("picture.png", Trouble.missing),
        ("picture.png", .unreadable),
        ("picture.png", .goneBeforeDecoding),
        ("picture.png", .cutShort),
        ("picture.png", .cutShortBeforeDecoding),
        ("photo.jpg", .cutShort),
        ("photo.heic", .cutShort),
        ("clip.mp4", .missing),
        ("clip.mp4", .cutShort),
        ("picture.png", .pipe),
        ("picture.png", .linkToPipe),
        ("picture.png", .pipeBeforeDecoding),
        ("picture.png", .linkToNothing),
        ("clip.mp4", .pipe),
    ])
    func aPictureThatCouldNotBeLoadedIsShownOnceItsFileCanBe(file: String, trouble: Trouble) async throws {
        let images = try TestImages()
        let url = images.directory.appendingPathComponent(file)
        let video = file.hasSuffix("mp4") ? try await images.writeVideo("source.mp4", width: 320, height: 180) : nil
        var pipe: WatchedPipe?
        func writeFile() throws {
            // Writing into a pipe would wait for a reader.
            let written = trouble == .linkToNothing ? "target.png" : file
            try? FileManager.default.removeItem(at: images.directory.appendingPathComponent(written))
            if let video {
                try FileManager.default.copyItem(at: video, to: url)
            } else {
                try images.writePicture(written, width: 300, height: 100)
            }
        }
        switch trouble {
        case .missing:
            break
        case .linkToNothing:
            try FileManager.default.createSymbolicLink(
                at: url, withDestinationURL: images.directory.appendingPathComponent("target.png")
            )
        case .pipe:
            pipe = try WatchedPipe(at: url)
        case .linkToPipe:
            let target = images.directory.appendingPathComponent("pipe")
            pipe = try WatchedPipe(at: target)
            try FileManager.default.createSymbolicLink(at: url, withDestinationURL: target)
        case .unreadable, .goneBeforeDecoding, .cutShort, .cutShortBeforeDecoding, .pipeBeforeDecoding:
            try writeFile()
        }
        if trouble == .cutShort {
            try images.cutShort(url)
        }
        if trouble == .unreadable {
            try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: url.path)
        }
        let text = String(repeating: "A paragraph of text.\n\n", count: 200) + "![](\(file))\n\n"
            + String(repeating: "A paragraph of text.\n\n", count: 200)
        let document = await openDocument(text, baseURL: images.directory)
        let textView = document.controller.primary.textView
        let place = offset(of: "![]", in: text)
        if [.goneBeforeDecoding, .cutShortBeforeDecoding, .pipeBeforeDecoding].contains(trouble) {
            _ = try scrolledIntoView(ImageView.self, at: place, of: document)
            if trouble == .cutShortBeforeDecoding {
                try images.cutShort(url)
            } else {
                try FileManager.default.removeItem(at: url)
                if trouble == .pipeBeforeDecoding {
                    pipe = try WatchedPipe(at: url)
                }
            }
        } else {
            document.scrollToCharacter(place)
        }
        #expect(await waitUntil {
            document.renderNow()
            return firstView(MissingPictureView.self, in: textView)?.window != nil
        })

        #expect(pipe?.wasOpened != true)

        // Nothing is tried, and so nothing laid out again, while the file stays as it is.
        let line = try #require(document.topLine)
        try await Task.sleep(for: .milliseconds(100))
        document.renderNow()
        #expect(document.topLine === line)

        document.scroll(toY: 0)
        #expect(await waitUntil {
            document.renderNow()
            return firstView(MissingPictureView.self, in: textView) == nil
        })
        if trouble == .unreadable {
            try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
        } else {
            pipe?.stop()
            try writeFile()
        }
        document.scrollToCharacter(place)

        #expect(await waitUntil {
            document.renderNow()
            return firstView(ImageView.self, in: textView)?.layer?.contents != nil
        })
        let picture = try #require(firstView(ImageView.self, in: textView))
        if !file.hasSuffix("mp4") {
            #expect(picture.frame.size == CGSize(width: 300, height: 100))
        }
        #expect(firstView(MissingPictureView.self, in: textView) == nil)
        #expect(document.topCharacterOffset == place)
    }

    /// Cameras put more after the end of some pictures. The last has lost its end, and goes on for
    /// further than is looked through for one.
    @Test(arguments: [
        (file: "picture.png", width: 300, height: 100, losesItsEnd: false, more: 100),
        (file: "photo.jpg", width: 300, height: 100, losesItsEnd: false, more: 100),
        (file: "photo.jpg", width: 1600, height: 1000, losesItsEnd: false, more: 100),
        (file: "photo.jpg", width: 300, height: 100, losesItsEnd: true, more: 17 << 20),
    ])
    func aPictureWithMoreAfterItsEndIsShown(
        file: String, width: Int, height: Int, losesItsEnd: Bool, more: Int
    ) async throws {
        let images = try TestImages()
        let url = try images.writePicture(file, width: width, height: height)
        var data = try Data(contentsOf: url)
        if losesItsEnd {
            data.removeLast(2)
        }
        try (data + Data(repeating: 7, count: more)).write(to: url)
        let document = await openDocument("![](\(file))\n", baseURL: images.directory)
        let shown = try await shownPicture(in: document.controller.primary, of: document)
        #expect(abs(shown.size.width / shown.size.height - CGFloat(width) / CGFloat(height)) < 0.01)
    }

    /// As of a file on a volume that is slow to answer.
    @Test func aPictureNotReadAtOnceTakesItsSizeOnceItHasBeen() async throws {
        let images = try TestImages()
        let url = try images.write("picture.png", width: 300, height: 100)
        let attachment = ImageAttachment(alternativeText: "", url: url, patience: .nanoseconds(0))
        var changes = 0
        attachment.onChange = { changes += 1 }
        attachment.prepare(in: EmbedLook(theme: Theme(DocumentStyle(design: .native)), isDark: false))
        #expect(attachment.size(fitting: 500).height == EmbedAttachment.estimatedPictureHeight)
        #expect(changes == 0)

        #expect(await waitUntil { changes == 1 })
        #expect(attachment.size(fitting: 500).height == 100)
    }

    /// Posting the notification stands for the reader coming back from wherever they replaced the file.
    @Test(arguments: [true, false])
    func aPictureReplacedWhileTheReaderWasAwayIsShownOnReturn(isInViewMeanwhile: Bool) async throws {
        let images = try TestImages()
        try images.write("picture.png", width: 300, height: 100)
        let text = "![](picture.png)\n\n" + String(repeating: "A paragraph of text.\n\n", count: 200)
        let document = await openDocument(text, baseURL: images.directory)
        let textView = document.controller.primary.textView
        _ = try await shownPicture(in: document.controller.primary, of: document)
        if !isInViewMeanwhile {
            document.scroll(toY: 3000)
            #expect(await waitUntil {
                document.renderNow()
                return firstView(ImageView.self, in: textView) == nil
            })
        }

        try images.write("picture.png", width: 300, height: 250)
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: document.window)
        document.scroll(toY: 0)

        #expect(await waitUntil {
            document.renderNow()
            let picture = firstView(ImageView.self, in: textView)
            return picture?.frame.size == CGSize(width: 300, height: 250)
                && (picture?.layer?.contents as? IOSurface)?.height == 250
        })
    }

    /// What can become of a file whose picture is being shown.
    enum Loss { case deleted, overwrittenWithRubbish, overwrittenWithSound }

    @Test(arguments: [
        ("picture.png", Loss.deleted),
        ("picture.png", .overwrittenWithRubbish),
        ("clip.mp4", .deleted),
        ("clip.mp4", .overwrittenWithSound),
    ])
    func aPictureWhoseFileIsLostIsNotShownOnReturn(file: String, loss: Loss) async throws {
        let images = try TestImages()
        let url = images.directory.appendingPathComponent(file)
        let isVideo = file.hasSuffix("mp4")
        let first = isVideo
            ? try await images.writeVideo("first.mp4", width: 320, height: 180)
            : try images.write("first.png", width: 320, height: 180)
        let second = isVideo
            ? try await images.writeVideo("second.mp4", width: 640, height: 360)
            : try images.write("second.png", width: 640, height: 360)
        try FileManager.default.copyItem(at: first, to: url)
        let document = await openDocument("![](\(file))\n", baseURL: images.directory)
        let textView = document.controller.primary.textView
        var shown: IOSurface? { firstView(ImageView.self, in: textView)?.layer?.contents as? IOSurface }
        func wait(until condition: () -> Bool) async -> Bool {
            await waitUntil {
                document.renderNow()
                return condition()
            }
        }
        #expect(await wait { shown != nil })

        try FileManager.default.removeItem(at: url)
        switch loss {
        case .deleted: break
        case .overwrittenWithRubbish: try Data(repeating: 7, count: 100).write(to: url)
        case .overwrittenWithSound: try images.writeSound(file)
        }
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: document.window)

        // Sound alone can be played, so it has its view still, with no frame in it.
        if loss == .overwrittenWithSound {
            #expect(await wait { shown == nil })
            #expect(firstView(VideoView.self, in: textView) != nil)
        } else {
            #expect(await wait { firstView(MissingPictureView.self, in: textView) != nil })
            try? FileManager.default.removeItem(at: url)
            try FileManager.default.copyItem(at: second, to: url)
            #expect(await wait { shown?.width == 640 })
        }
    }

    /// It is there in part first, as while it is being copied.
    @Test(arguments: ["picture.png", "clip.mp4"])
    func aFileThatArrivesWhileItsNoticeIsInViewIsShown(file: String) async throws {
        let images = try TestImages()
        let whole = file.hasSuffix("mp4")
            ? try await images.writeVideo("source.mp4", width: 320, height: 180)
            : try images.write("source.png", width: 300, height: 100)
        let url = images.directory.appendingPathComponent(file)
        let document = await openDocument("![](\(file))\n", baseURL: images.directory)
        let textView = document.controller.primary.textView
        #expect(await waitUntil {
            document.renderNow()
            return firstView(MissingPictureView.self, in: textView)?.window != nil
        })
        let line = try #require(document.topLine)

        try Data(repeating: 7, count: 100).write(to: url)
        // Past the next look for it.
        try await Task.sleep(for: .milliseconds(1500))
        document.renderNow()
        #expect(document.topLine === line)

        try Data(contentsOf: whole).write(to: url)
        #expect(await waitUntil {
            document.renderNow()
            return firstView(ImageView.self, in: textView)?.layer?.contents != nil
        })
        #expect(firstView(MissingPictureView.self, in: textView) == nil)
    }

    /// As reading does to a file that is in iCloud and has not been downloaded.
    @Test func aFileThatChangesAsItIsReadIsReadAgain() async throws {
        let images = try TestImages()
        let url = try images.write("clip.mp4", width: 30, height: 10)
        let frame = try #require(ImageFile.source(at: url).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
        var reads = 0
        let picture = HeldPicture(url: url) { url, _ in
            await ImageCache.shared.image(of: url) {
                reads += 1
                if reads == 1 {
                    try? FileManager.default.setAttributes([.modificationDate: Date.distantPast], ofItemAtPath: url.path)
                }
                return frame
            }
        }
        let holder = NSObject()
        var arrived: IOSurface?
        picture.hold(for: holder, width: 30) { arrived = $0 }

        #expect(await waitUntil { arrived != nil })
        picture.release(for: holder)
    }

    /// The other file is one of `/dev`, which is a volume apart from the one with the temporary folder.
    @Test func aVolumeThatStopsAnsweringHoldsUpOnlyItsOwnPictures() async throws {
        let images = try TestImages()
        let here = try images.write("picture.png", width: 10, height: 10)
        let elsewhere = URL(fileURLWithPath: "/dev/null")
        let cache = ImageCache()
        let isStalled = OSAllocatedUnfairLock(initialState: false)
        let answer = DispatchSemaphore(value: 0)
        let stalled = Task {
            await cache.image(at: elsewhere, sharpAt: 10) { _ in
                isStalled.withLock { $0 = true }
                _ = answer.wait(timeout: .now() + 60)
                return nil
            }?.sharpWidth
        }
        #expect(await waitUntil { isStalled.withLock { $0 } })

        var isShown = false
        let shown = Task { isShown = await cache.image(at: here, sharpAt: 10) != nil }

        #expect(await waitUntil { isShown })
        answer.signal()
        _ = await (stalled.value, shown.value)
    }

    /// As of a video on a volume that is slow to answer.
    @Test func pressingPlayDoesNotWaitForTheFile() async throws {
        startApplication()
        let images = try TestImages()
        let url = try await images.writeVideo("clip.mp4", width: 320, height: 180)
        let preview = VideoView(
            poster: HeldPicture(url: url) { _, _ in nil }, cornerRadius: 0, failureNotice: "", isUnplayable: false,
            patience: .nanoseconds(0)
        )
        let window = NSWindow(contentRect: .zero, styleMask: [], backing: .buffered, defer: false)
        window.contentView?.addSubview(preview)

        let player = try #require(try play(preview) as? AVPlayerView)

        #expect(player.player?.currentItem == nil)
        #expect(await waitUntil { player.player?.currentItem != nil })
        preview.stop()
    }

    /// No frame can be had of it, but it can be played.
    @Test func aVideoOfSoundAloneIsNotTakenToBeBroken() async throws {
        let images = try TestImages()
        try images.writeSound("sound.mp4")
        try Data(repeating: 7, count: 100).write(to: images.directory.appendingPathComponent("broken.mp4"))
        let document = await openDocument("![](broken.mp4)\n\n![](sound.mp4)\n", baseURL: images.directory)
        let textView = document.controller.primary.textView
        #expect(await waitUntil {
            document.renderNow()
            return firstView(MissingPictureView.self, in: textView) != nil
        })
        // What would be said of the other has had as long to arrive.
        try await Task.sleep(for: .milliseconds(200))
        document.renderNow()
        #expect(firstView(VideoView.self, in: textView) != nil)
    }

    /// A remote one is known to be broken without being played, and a local one here only once it is.
    @Test(arguments: [false, true])
    func aVideoThatCannotBePlayedSaysSoAndCanBeTriedAgain(isRemote: Bool) async throws {
        let images = try TestImages()
        let url = try await images.writeVideo("clip.mp4", width: 320, height: 180)
        let video = try Data(contentsOf: url)
        // Nothing listens at the discard port of this machine.
        let source = isRemote ? "http://127.0.0.1:9/clip.mp4" : "clip.mp4"
        let document = await openDocument("![](\(source))\n", baseURL: images.directory)
        let textView = document.controller.primary.textView
        var preview: VideoView? { firstView(VideoView.self, in: textView) }
        var notice: String? {
            let label = preview.flatMap { firstView(NSTextField.self, in: $0) }
            return label?.isHidden == false ? label?.stringValue : nil
        }
        func wait(until condition: () -> Bool) async -> Bool {
            await waitUntil {
                document.renderNow()
                return condition()
            }
        }
        if isRemote {
            #expect(await wait { notice != nil })
        } else {
            #expect(await wait { preview.flatMap { firstView(ImageView.self, in: $0) }?.layer?.contents != nil })
            try Data(repeating: 7, count: 100).write(to: url)
            #expect(notice == nil)
        }

        try #require(preview).playButton.performClick(nil)
        #expect(await wait { preview?.isPlaying == false && notice == "Could not load clip.mp4" })
        #expect(preview?.playButton.isHidden == false)

        if !isRemote {
            try video.write(to: url)
            try #require(preview).playButton.performClick(nil)
            try await Task.sleep(for: .milliseconds(300))
            document.renderNow()
            #expect(preview?.isPlaying == true)
            #expect(notice == nil)
        }
    }

    /// A decoded picture is too large to hold for parts of a document that are not being looked at.
    @Test(arguments: [("picture.png", false), ("picture.png", true), ("clip.mp4", false)])
    func picturesAreHeldOnlyWhileInView(file: String, afterSelectingAll: Bool) async throws {
        let images = try TestImages()
        let url = file.hasSuffix("mp4")
            ? try await images.writeVideo(file, width: 320, height: 180)
            : try images.write(file, width: 300, height: 200)
        let text = String(repeating: "A paragraph of text.\n\n", count: 400) + "![picture](\(file))\n"
        let document = await openDocument(text, baseURL: images.directory)
        if afterSelectingAll {
            document.selectAll()
            document.renderNow()
        }
        try await Task.sleep(for: .milliseconds(200))
        #expect(document.heldPicture(at: url) == nil)

        document.scrollToCharacter(offset(of: "![picture]", in: text))
        weak var picture: IOSurface?
        #expect(await waitUntil {
            document.renderNow()
            picture = document.heldPicture(at: url)
            return picture != nil
        })

        // With the cache emptied, only what is in view keeps the picture.
        document.emptyPictureCache()
        try await Task.sleep(for: .milliseconds(100))
        #expect(picture != nil)

        document.scroll(toY: 0)
        #expect(await waitUntil {
            document.renderNow()
            return picture == nil
        })
    }

    /// What can end a video that is playing.
    enum Interruption { case anotherVideoStarts, scrollingFarAway, theWindowCloses }

    private nonisolated static let videoOnYouTube = "https://youtu.be/dQw4w9WgXcQ"

    @Test(arguments: [
        (videoOnYouTube, Interruption.anotherVideoStarts),
        (videoOnYouTube, .scrollingFarAway),
        (videoOnYouTube, .theWindowCloses),
        ("clip.mp4", .theWindowCloses),
    ])
    func aPlayingVideoStops(source: String, on interruption: Interruption) async throws {
        let images = try TestImages()
        try await images.writeVideo("clip.mp4", width: 320, height: 180)
        let text = "![](\(source))\n\n![](clip.mp4)\n\n" + String(repeating: "A paragraph of text.\n\n", count: 200)
        let access = YouTubeAccess(
            fetch: { _ in nil }, open: { _ in }, player: { video, _, fail in StubPlayer(video: video, fail: fail) }
        )
        // Tall enough to have both videos in view.
        let document = await openDocument(text, baseURL: images.directory, height: 1200, youTube: access)
        let textView = document.controller.primary.textView
        func preview<Preview: PosterView>(_ type: Preview.Type) async throws -> Preview {
            #expect(await waitUntil {
                document.renderNow()
                return firstView(type, in: textView) != nil
            })
            return try #require(firstView(type, in: textView))
        }
        let isLocal = source.hasSuffix("mp4")
        let player = try play(isLocal ? try await preview(VideoView.self) : try await preview(YouTubeView.self))

        switch interruption {
        case .anotherVideoStarts: _ = try play(try await preview(VideoView.self))
        case .scrollingFarAway: document.scrollToCharacter(offset(of: "A paragraph", in: text) + 3000)
        case .theWindowCloses:
            document.window.isReleasedWhenClosed = false
            document.window.close()
        }

        #expect(await waitUntil {
            document.renderNow()
            return player.superview == nil
        })
        #expect((player as? AVPlayerView)?.player == nil)
        #expect((player as? StubPlayer)?.hasEnded != false)
    }

    /// What has every line of a document built anew, in the same text view or another.
    enum Redisplay {
        case appearanceChange, textSizeChange, narrowerPage
        case editingInPlaceStarts, editingInPlaceEnds, editingStarts, editingEnds
    }

    @Test(arguments: [
        Redisplay.appearanceChange, .textSizeChange, .narrowerPage,
        .editingInPlaceStarts, .editingInPlaceEnds, .editingStarts, .editingEnds,
    ])
    func aPlayingVideoGoesOnThrough(_ redisplay: Redisplay) async throws {
        let access = YouTubeAccess(
            fetch: { _ in nil }, open: { _ in }, player: { video, _, fail in StubPlayer(video: video, fail: fail) }
        )
        let isBesideSource = redisplay == .editingStarts || redisplay == .editingEnds
        let document = await openDocument(
            // Not at the start, where the caret would have it shown as source. Only this design has
            // pictures reach past the column where there is room.
            "Intro.\n\n![A song](\(Self.videoOnYouTube))\n", liveEditLineLimit: isBesideSource ? 1 : nil,
            style: DocumentStyle(design: .editorial), appearance: .aqua, width: 1200, youTube: access
        )
        if redisplay == .editingInPlaceEnds || redisplay == .editingEnds {
            await document.controller.setPresentation(.editing)
        }
        var textView: NSTextView { (document.controller.preview ?? document.controller.primary).textView }
        #expect(await waitUntil {
            document.renderNow()
            return firstView(YouTubeView.self, in: textView) != nil
        })
        let preview = try #require(firstView(YouTubeView.self, in: textView))
        let player = try #require(try play(preview) as? StubPlayer)
        let width = preview.frame.width

        switch redisplay {
        case .appearanceChange: document.window.appearance = NSAppearance(named: .darkAqua)
        case .textSizeChange: document.controller.style.textSize += 6
        case .narrowerPage: document.resizeWindow(width: 500, height: 600)
        case .editingInPlaceStarts, .editingStarts: await document.controller.setPresentation(.editing)
        case .editingInPlaceEnds, .editingEnds: await document.controller.setPresentation(.reading)
        }
        // Views are put in place a turn after their lines are drawn again, and one that is left out of
        // the window stops only some time later.
        for _ in 0..<25 {
            document.renderNow()
            try await Task.sleep(for: .milliseconds(20))
        }

        #expect(firstView(YouTubeView.self, in: textView) === preview)
        #expect(preview.window != nil)
        #expect(player.superview === preview)
        #expect(!player.hasEnded)
        #expect(player.frame == preview.bounds)
        if redisplay == .narrowerPage {
            #expect(preview.frame.width < width)
        }
    }

    @Test(arguments: [
        ("https://www.youtube.com/watch?list=PL1&v=dQw4w9WgXcQ&t=42", "dQw4w9WgXcQ", 42),
        ("http://youtu.be/dQw4w9WgXcQ?t=1m30s", "dQw4w9WgXcQ", 90),
        ("https://youtube.com/shorts/a-b_c-d_e-f", "a-b_c-d_e-f", nil),
        ("https://www.youtube-nocookie.com/embed/dQw4w9WgXcQ?start=90", "dQw4w9WgXcQ", 90),
        ("https://m.youtube.com/live/dQw4w9WgXcQ?t=1h2m3s", "dQw4w9WgXcQ", 3723),
        ("https://youtu.be/dQw4w9WgXcQ?t=soon", "dQw4w9WgXcQ", nil),
        ("https://example.com/watch?v=dQw4w9WgXcQ", nil, nil),
        ("https://youtu.be/dQw4w9WgXc", nil, nil),
        ("https://www.youtube.com/embed/videoseries?list=PL1", nil, nil),
    ])
    func aYouTubeVideoIsKnownByItsAddress(address: String, id: String?, start: Int?) throws {
        let video = YouTubeVideo(try #require(URL(string: address)))
        #expect(video?.id == id)
        #expect(video?.start == start)
    }

    @Test(arguments: [true, false])
    func aYouTubeVideoIsPreviewedAndPlaysInItsPlace(hasThumbnail: Bool) async throws {
        let images = try TestImages()
        // As YouTube's smaller thumbnail is shaped, and with the larger one missing.
        let thumbnail = try Data(contentsOf: images.write("thumbnail.png", width: 480, height: 360))
        var opened: [URL] = []
        var players: [StubPlayer] = []
        let fetched = OSAllocatedUnfairLock(initialState: [String]())
        let access = YouTubeAccess(
            fetch: { url in
                fetched.withLock { $0.append(url.lastPathComponent) }
                return hasThumbnail && url.lastPathComponent == "hqdefault.jpg" ? thumbnail : nil
            },
            open: { opened.append($0) },
            player: { video, _, fail in
                let player = StubPlayer(video: video, fail: fail)
                players.append(player)
                return player
            }
        )
        let address = "https://www.youtube.com/watch?v=\(hasThumbnail ? "dQw4w9WgXcQ" : "aaaaaaaaaaa")&t=42"
        let document = await openDocument("![A song](\(address))\n", youTube: access)
        let textView = document.controller.primary.textView
        #expect(await waitUntil { fetched.withLock { $0.prefix(2) == ["maxresdefault.jpg", "hqdefault.jpg"] } })
        #expect(await waitUntil {
            document.renderNow()
            guard let preview = firstView(YouTubeView.self, in: textView) else { return false }
            return (firstView(ImageView.self, in: preview)?.layer?.contents != nil) == hasThumbnail
        })

        let preview = try #require(firstView(YouTubeView.self, in: textView))
        let frame = preview.frame
        #expect(abs(frame.height - frame.width * 9 / 16) <= 0.5)
        #expect(firstView(MissingPictureView.self, in: textView) == nil)
        let button = try #require(preview.hitTest(CGPoint(x: frame.minX + 5, y: frame.minY + 5)) as? NSButton)
        #expect(button.accessibilityLabel() == "Play YouTube video: A song")
        #expect(players.isEmpty)
        button.performClick(nil)
        document.renderNow()

        let player = try #require(players.first)
        #expect(player.video.id == YouTubeVideo(try #require(URL(string: address)))?.id)
        #expect(player.video.start == 42)
        #expect(player.superview === preview)
        #expect(player.frame == preview.bounds)
        #expect(preview.frame == frame)
        #expect(button.isHidden)
        #expect(opened.isEmpty)

        document.window.makeFirstResponder(player)
        player.fail(false)
        #expect(player.superview == nil)
        #expect(player.hasEnded)
        #expect(!button.isHidden)
        #expect(document.window.firstResponder === textView)
        #expect(opened == [URL(string: address)])

        // One that stops working when it has been playing is not opened elsewhere unasked.
        button.performClick(nil)
        let second = try #require(players.last)
        #expect(second !== player)
        second.fail(true)
        #expect(second.superview == nil)
        #expect(second.hasEnded)
        #expect(!button.isHidden)
        #expect(opened.count == 1)
    }

    @Test(arguments: [
        ("../my%20pictures/a b.png", "file:///notes/drafts/../my%20pictures/a%20b.png"),
        ("/elsewhere/pic.png", "file:///elsewhere/pic.png"),
        ("pic.png?raw=true", "file:///notes/drafts/pic.png"),
        ("pic.png#top", "file:///notes/drafts/pic.png"),
        ("a%23b.png", "file:///notes/drafts/a%23b.png"),
        ("a:b.png", "file:///notes/drafts/a:b.png"),
        ("#top", nil),
        ("https://example.com/pic.png?raw=true", "https://example.com/pic.png?raw=true"),
        ("data:image/png;base64,AAAA", "data:image/png;base64,AAAA"),
    ])
    func aReferenceLeadsWhereItWouldInABrowser(source: String, url: String?) {
        let context = EmbedContext(baseURL: URL(fileURLWithPath: "/notes/drafts", isDirectory: true))
        #expect(context.resolve(source)?.absoluteString == url)
    }
}

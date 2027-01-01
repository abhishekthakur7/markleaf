import AppKit

/// A view that plays until it is told to end.
protocol PlayerView: NSView {
    func end()
}

/// Something that plays, as it looks before it does: a picture with a play button on it. One plays at a
/// time, and only in an open window: otherwise its player is ended and the picture is back.
class PosterView: NSView {
    private static weak var playing: PosterView?
    /// TextKit takes a view out of the window as soon as its line is to be built anew, and puts it
    /// back a layout or two later. Only one that stays out for longer has gone.
    private static let absenceAllowed: Duration = .milliseconds(250)

    /// Counts down while a view that is playing is out of the window.
    private var leaving: Task<Void, Never>?

    let picture: ImageView
    let playButton = NSButton()
    private let noticeLabel = NSTextField(labelWithString: "")
    private var player: (any PlayerView)?
    var isPlaying: Bool { player != nil }
    var onPlay: (() -> Void)?
    /// Why pressing play came to nothing, or is going to, shown until it is pressed again.
    var notice: String? {
        didSet {
            noticeLabel.stringValue = notice ?? ""
            noticeLabel.isHidden = notice == nil
            needsLayout = true
        }
    }

    init(picture held: HeldPicture, cornerRadius: CGFloat, gravity: CALayerContentsGravity) {
        picture = ImageView(picture: held, cornerRadius: 0)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = cornerRadius
        layer?.masksToBounds = true

        picture.layer?.contentsGravity = gravity
        picture.autoresizingMask = [.width, .height]
        addSubview(picture)

        playButton.image = NSImage(systemSymbolName: "play.circle.fill", accessibilityDescription: "Play")
        playButton.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 52, weight: .regular)
        playButton.isBordered = false
        playButton.contentTintColor = .white
        playButton.target = self
        playButton.action = #selector(play)
        addSubview(playButton)

        noticeLabel.textColor = .white
        noticeLabel.backgroundColor = .black.withAlphaComponent(0.7)
        noticeLabel.drawsBackground = true
        noticeLabel.alignment = .center
        noticeLabel.lineBreakMode = .byTruncatingMiddle
        noticeLabel.isHidden = true
        addSubview(noticeLabel)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func layout() {
        super.layout()
        picture.frame = bounds
        player?.frame = bounds
        playButton.sizeToFit()
        playButton.setFrameOrigin(NSPoint(
            x: (bounds.width - playButton.frame.width) / 2,
            y: (bounds.height - playButton.frame.height) / 2
        ))
        noticeLabel.sizeToFit()
        let width = min(noticeLabel.frame.width + 12, bounds.width - 16)
        noticeLabel.frame = NSRect(x: (bounds.width - width) / 2, y: 12, width: width, height: noticeLabel.frame.height)
    }

    /// Takes on another look while what is playing goes on.
    func restyle(_ theme: Theme) {
        layer?.cornerRadius = theme.figure.cornerRadius
    }

    /// The player to put over the picture, already playing or on its way to it.
    func makePlayer() -> any PlayerView {
        fatalError("A subclass makes the player")
    }

    @objc private func play() {
        Self.playing?.stop()
        Self.playing = self
        notice = nil
        let player = makePlayer()
        player.frame = bounds
        addSubview(player)
        self.player = player
        playButton.isHidden = true
        onPlay?()
        // A closed window keeps its views, and a player in one would go on being heard.
        NotificationCenter.default.addObserver(
            self, selector: #selector(stop), name: NSWindow.willCloseNotification, object: window
        )
    }

    @objc final func stop() {
        guard let player else { return }
        returnKeyboard()
        self.player = nil
        player.end()
        player.removeFromSuperview()
        playButton.isHidden = false
        NotificationCenter.default.removeObserver(self, name: NSWindow.willCloseNotification, object: nil)
    }

    /// AppKit leaves the keyboard with no view when the one that has it is taken out.
    private func returnKeyboard() {
        guard let window, let player, (window.firstResponder as? NSView)?.isDescendant(of: player) == true
        else { return }
        window.makeFirstResponder(sequence(first: self as NSView, next: \.superview).first { $0 is NSTextView })
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        // Only now is it still known what has the keyboard.
        if newWindow == nil {
            returnKeyboard()
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        leaving?.cancel()
        guard window == nil, isPlaying else { return }
        // Holds on to the view until then, so that the player is ended.
        leaving = Task {
            try? await Task.sleep(for: Self.absenceAllowed)
            if !Task.isCancelled {
                stop()
            }
        }
    }
}

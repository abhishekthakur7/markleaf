import AppKit
import IOSurface

/// The picture of a file, held for as long as someone asks for it and no longer.
///
/// `load` gives the picture of the file as it is, by way of `ImageCache`. The file is looked at again
/// when the window that shows the picture becomes key, as the reader may be back from replacing it. A
/// picture of the file is given up once the file has changed and there is none to be had of it.
@MainActor
final class HeldPicture: NSObject {
    /// Gives a picture that is sharp at `width` pixels.
    typealias Load = @MainActor (URL, _ width: CGFloat) async -> ImageCache.Picture?
    typealias Report = (ImageCache.FileVersion) -> Void

    let url: URL
    private let load: Load
    private let onFailure: Report
    private let onNewVersion: Report
    private var holders: [ObjectIdentifier: (width: CGFloat, onArrival: (IOSurface?) -> Void)] = [:]
    private var loading: (width: CGFloat, task: Task<Void, Never>)?
    /// Of the last load that came to nothing, which is not made again while it would be the same.
    private var failure: (version: ImageCache.FileVersion, width: CGFloat)?
    private var image: IOSurface?
    private var sharpWidth: CGFloat = 0
    /// Of the picture that was last given out, or that was noted.
    private var version: ImageCache.FileVersion?
    /// The one that shows the picture, or last did.
    private weak var window: NSWindow?
    /// Whether the file may have changed since it was last looked at.
    private var isUnchecked = false
    private var wantedWidth: CGFloat { holders.values.reduce(0) { max($0, $1.width) } }

    /// `onFailure` is given the state the file was in when it was asked for.
    init(
        url: URL, load: @escaping Load, onFailure: @escaping Report = { _ in }, onNewVersion: @escaping Report = { _ in }
    ) {
        self.url = url
        self.load = load
        self.onFailure = onFailure
        self.onNewVersion = onNewVersion
        super.init()
    }

    /// Call with the state of the file that anything read from it which has to suit the picture was
    /// read from. `onNewVersion` is called, never from within `hold`, before a picture of the file in
    /// another state is given out.
    func note(_ current: ImageCache.FileVersion) {
        if version != current {
            image = nil
            sharpWidth = 0
            version = current
        }
    }

    /// Gives the picture that is at hand, and passes one to `onArrival` once it has been loaded, if that
    /// one is not sharp at the greatest `width`, in pixels, that a holder shows it at. A holder that
    /// does not know yet how wide it is passes zero, which has nothing loaded. `onArrival` is passed
    /// `nil` when there turns out to be no picture.
    @discardableResult
    func hold(
        for holder: AnyObject, width: CGFloat, onArrival: @escaping (IOSurface?) -> Void = { _ in }
    ) -> IOSurface? {
        holders[ObjectIdentifier(holder)] = (width, onArrival)
        if let shown = (holder as? NSView)?.window, shown !== window {
            watch(shown)
        }
        // A view made anew, as on entering editing, shows what the last one did for as long as that
        // is kept, even if the file has changed since.
        if image == nil || sharpWidth < wantedWidth {
            if version == nil {
                // Without an answer at once there is nothing to look up, and loading finds out.
                FileRead.start(of: url, ImageCache.FileVersion.init) { [weak self] in
                    self?.version = self?.version ?? $0
                }
            }
            if let version, let cached = ImageCache.shared.cachedPicture(of: version),
               image == nil || cached.sharpWidth > sharpWidth {
                image = cached.image
                sharpWidth = cached.sharpWidth
            }
        }
        loadIfNeeded()
        return image
    }

    func release(for holder: AnyObject) {
        holders[ObjectIdentifier(holder)] = nil
        guard holders.isEmpty else { return }
        loading?.task.cancel()
        loading = nil
        failure = nil
        image = nil
        sharpWidth = 0
    }

    /// What was loaded before `shown` first showed the picture can be from any time back.
    private func watch(_ shown: NSWindow) {
        let center = NotificationCenter.default
        center.removeObserver(self, name: NSWindow.didBecomeKeyNotification, object: nil)
        center.addObserver(
            self, selector: #selector(lookAgain), name: NSWindow.didBecomeKeyNotification, object: shown
        )
        window = shown
        isUnchecked = true
    }

    @objc private func lookAgain() {
        isUnchecked = true
        loadIfNeeded()
    }

    private func loadIfNeeded() {
        let wanted = wantedWidth
        if wanted > 0, isUnchecked || image == nil || sharpWidth < wanted, loading.map({ $0.width < wanted }) ?? true {
            startLoading(sharpAt: wanted)
        }
    }

    private func startLoading(sharpAt width: CGFloat) {
        loading?.task.cancel()
        isUnchecked = false
        loading = (width, Task { [weak self, url, load] in
            var requested = await FileRead.value(of: url, ImageCache.FileVersion.init)
            guard !Task.isCancelled else { return }
            if let self, image != nil, sharpWidth >= width, version == requested {
                loading = nil
                return
            }
            if let failure = self?.failure, failure.version == requested, failure.width >= width {
                self?.loading = nil
                return
            }
            var loaded = await load(url, width)
            // Reading a file can change it, as it does one in iCloud, which is downloaded by being read.
            if loaded == nil, !Task.isCancelled {
                let current = await FileRead.value(of: url, ImageCache.FileVersion.init)
                if current != requested, !Task.isCancelled {
                    requested = current
                    loaded = await load(url, width)
                }
            }
            guard let self, !Task.isCancelled else { return }
            loading = nil
            guard let loaded else {
                failure = (requested, width)
                // One that is there already stays if it is of the file as it is, which then only has no
                // sharper one to give.
                note(requested)
                if image == nil {
                    holders.values.forEach { $0.onArrival(nil) }
                    onFailure(requested)
                }
                return
            }
            failure = nil
            image = loaded.image
            sharpWidth = loaded.sharpWidth
            if version != loaded.version {
                version = loaded.version
                onNewVersion(loaded.version)
            }
            holders.values.forEach { $0.onArrival(loaded.image) }
        })
    }
}

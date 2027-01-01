import Foundation
import IOSurface

/// The picture of a file, held for as long as someone asks for it and no longer.
///
/// `load` gives the picture of the file as it is, by way of `ImageCache`.
@MainActor
final class HeldPicture {
    /// Gives a picture that is sharp at `width` pixels.
    typealias Load = @MainActor (URL, _ width: CGFloat) async -> ImageCache.Picture?
    typealias Report = (ImageCache.FileVersion) -> Void

    let url: URL
    private let load: Load
    private let onFailure: Report
    private let onNewVersion: Report
    private var holders: [ObjectIdentifier: (width: CGFloat, onArrival: (IOSurface) -> Void)] = [:]
    /// The load under way, or the last one if it came to nothing.
    private var loading: (version: ImageCache.FileVersion, width: CGFloat, task: Task<Void, Never>)?
    private var image: IOSurface?
    private var sharpWidth: CGFloat = 0
    /// Of the picture that was last given out, or that `noteVersion` found.
    private var version: ImageCache.FileVersion?

    /// `onFailure` is given the state the file was in when it was asked for.
    init(
        url: URL, load: @escaping Load, onFailure: @escaping Report = { _ in }, onNewVersion: @escaping Report = { _ in }
    ) {
        self.url = url
        self.load = load
        self.onFailure = onFailure
        self.onNewVersion = onNewVersion
    }

    /// Call before reading from the file anything that has to suit the picture. `onNewVersion` is
    /// called, never from within `hold`, before a picture of the file in another state is given out.
    func noteVersion() -> ImageCache.FileVersion {
        let current = ImageCache.FileVersion(url)
        if version != current {
            image = nil
            sharpWidth = 0
            version = current
        }
        return current
    }

    /// Gives the picture that is at hand, and passes one to `onArrival` once it has been loaded, if that
    /// one is not sharp at the greatest `width`, in pixels, that a holder shows it at. A holder that
    /// does not know yet how wide it is passes zero, which has nothing loaded.
    @discardableResult
    func hold(
        for holder: AnyObject, width: CGFloat, onArrival: @escaping (IOSurface) -> Void = { _ in }
    ) -> IOSurface? {
        holders[ObjectIdentifier(holder)] = (width, onArrival)
        let wanted = holders.values.reduce(0) { max($0, $1.width) }
        // A view made anew, as on entering editing, shows what the last one did for as long as that
        // is kept, whatever has happened to the file since.
        if image == nil || sharpWidth < wanted {
            let shown = version ?? ImageCache.FileVersion(url)
            version = shown
            if let cached = ImageCache.shared.cachedPicture(of: shown), image == nil || cached.sharpWidth > sharpWidth {
                image = cached.image
                sharpWidth = cached.sharpWidth
            }
        }
        if wanted > 0, image == nil || sharpWidth < wanted {
            let current = ImageCache.FileVersion(url)
            if loading.map({ $0.version != current || $0.width < wanted }) ?? true {
                startLoading(current, sharpAt: wanted)
            }
        }
        return image
    }

    func release(for holder: AnyObject) {
        holders[ObjectIdentifier(holder)] = nil
        guard holders.isEmpty else { return }
        loading?.task.cancel()
        loading = nil
        image = nil
        sharpWidth = 0
    }

    private func startLoading(_ requested: ImageCache.FileVersion, sharpAt width: CGFloat) {
        loading?.task.cancel()
        loading = (requested, width, Task { [weak self, url, load] in
            let loaded = await load(url, width)
            guard let self, !Task.isCancelled else { return }
            guard let loaded else {
                // A picture that is there already stays when there is no sharper one to be had.
                if image == nil {
                    onFailure(requested)
                }
                return
            }
            loading = nil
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

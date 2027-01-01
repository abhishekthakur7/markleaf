import CoreGraphics

extension CGSize {
    /// Made smaller, keeping its shape, if it is wider than `maximum`.
    func fitted(toWidth maximum: CGFloat) -> CGSize {
        let scale = min(1, maximum / width)
        return CGSize(width: width * scale, height: height * scale)
    }
}

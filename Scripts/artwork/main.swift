import AppKit

// Usage: artwork <icon document> <disk image folder>
// Writes the mark as the layer of the icon document, and the picture behind the disk image window at
// both scales.

let arguments = CommandLine.arguments
guard arguments.count == 3 else {
    FileHandle.standardError.write(Data("Usage: artwork <icon document> <disk image folder>\n".utf8))
    exit(1)
}
let iconDocument = URL(fileURLWithPath: arguments[1])
let diskImage = URL(fileURLWithPath: arguments[2])

// In the document the tile is the whole canvas, and the system cuts its corners.
let tile = AppIconArtwork.tile
let scale = AppIconArtwork.canvas / tile.width
let path = AppIconArtwork.mark
    .map { String(format: "%.2f %.2f", ($0.x - tile.minX) * scale, ($0.y - tile.minY) * scale) }
    .joined(separator: "L")
let layer = """
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">\
    <path d="M\(path)Z" fill="#121212"/></svg>

    """
try layer.write(to: iconDocument.appendingPathComponent("Assets/mark.svg"), atomically: true, encoding: .utf8)

func write(width: Int, height: Int, to url: URL, draw: (CGContext) -> Void) throws {
    guard let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { throw CocoaError(.fileWriteUnknown) }
    draw(context)
    guard let image = context.makeImage(),
          let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    else { throw CocoaError(.fileWriteUnknown) }
    try data.write(to: url)
}

// Finder writes the names under the icons in black or in white with the Mac's appearance, so the
// ground is a middle grey that carries both. The arrow sits between the two icons, which layout.py
// puts at (130, 160) and (530, 160), measured from the top left corner.
let size = CGSize(width: 660, height: 400)
for (scale, name) in [(1, "background.png"), (2, "background@2x.png")] {
    let url = diskImage.appendingPathComponent(name)
    try write(width: Int(size.width) * scale, height: Int(size.height) * scale, to: url) { context in
        context.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        context.setFillColor(CGColor(srgbRed: 0.467, green: 0.467, blue: 0.435, alpha: 1))
        context.fill(CGRect(origin: .zero, size: size))

        let middle = CGPoint(x: size.width / 2, y: size.height - 160)
        context.addLines(between: [
            CGPoint(x: middle.x - 22, y: middle.y + 26), CGPoint(x: middle.x + 22, y: middle.y),
            CGPoint(x: middle.x - 22, y: middle.y - 26), CGPoint(x: middle.x - 7, y: middle.y),
        ])
        context.closePath()
        context.setFillColor(AppIconArtwork.acidGreenColor)
        context.fillPath()
    }
}

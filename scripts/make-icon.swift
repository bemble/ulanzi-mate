// Builds Bundle/AppIcon.icns from Bundle/Icon/logo.jpeg: the square artwork in
// the macOS icon shape (824-point rounded square on a 1024 canvas).
// Run: swift scripts/make-icon.swift   (then commit Bundle/AppIcon.icns)
import AppKit

let source = URL(filePath: "Bundle/Icon/logo.jpeg")
let iconset = URL(filePath: NSTemporaryDirectory()).appending(path: "AppIcon.iconset")
let output = URL(filePath: "Bundle/AppIcon.icns")

guard let image = NSImage(contentsOf: source), let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    fatalError("Cannot read \(source.path)")
}

func render(size: Int) -> Data {
    let scale = CGFloat(size) / 1024
    let context = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.interpolationQuality = .high
    let body = CGRect(x: 100 * scale, y: 100 * scale, width: 824 * scale, height: 824 * scale)
    let path = CGPath(roundedRect: body, cornerWidth: 185 * scale, cornerHeight: 185 * scale, transform: nil)
    context.addPath(path)
    context.clip()
    context.draw(cgImage, in: body)
    let rep = NSBitmapImageRep(cgImage: context.makeImage()!)
    return rep.representation(using: .png, properties: [:])!
}

try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try render(size: base).write(to: iconset.appending(path: "icon_\(base)x\(base).png"))
    try render(size: base * 2).write(to: iconset.appending(path: "icon_\(base)x\(base)@2x.png"))
}

let iconutil = try Process.run(URL(filePath: "/usr/bin/iconutil"), arguments: ["-c", "icns", iconset.path, "-o", output.path])
iconutil.waitUntilExit()
print(iconutil.terminationStatus == 0 ? "Wrote \(output.path)" : "iconutil failed")

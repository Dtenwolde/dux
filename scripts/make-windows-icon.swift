// Makes the icon of DUX for Windows from DuckDB's official icon file, drawn as it is (not redrawn, not
// recoloured, no effect on it): Windows/DUX/Assets/DUX.ico (16 to 256 pixels), DUX.png (64 pixels, for
// the window's title bar) and Document.ico (a database file's icon in Explorer: a sheet with the icon on it). Run on a Mac, from the checkout:  swift scripts/make-windows-icon.swift
// The icon is the yellow disc (ThirdParty/logo/DuckDB_icon-darkmode.svg; see the README beside it), on nothing.
import AppKit

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let source = root.appendingPathComponent("ThirdParty/logo/DuckDB_icon-darkmode.svg")
guard let image = NSImage(contentsOf: source) else { fatalError("no icon at \(source.path)") }

func png(_ pixels: Int) -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                                  hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    bitmap.size = NSSize(width: pixels, height: pixels)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    NSGraphicsContext.current?.imageInterpolation = .high
    image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels), from: .zero, operation: .copy, fraction: 1)
    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using: .png, properties: [:])!
}

/// A database file as Explorer shows it when DUX opens it: a sheet of paper with its corner folded, as Windows
/// draws documents, and the same icon on it, as it is.
func document(_ pixels: Int) -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                                  hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    bitmap.size = NSSize(width: pixels, height: pixels)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    NSGraphicsContext.current?.imageInterpolation = .high
    let unit = CGFloat(pixels) / 32
    let line = max(1, (unit * 0.5).rounded())
    // (On whole pixels, so that the outline is sharp at 16.)
    let left = (unit * 5).rounded() + line / 2, right = (unit * 27).rounded() - line / 2, bottom = (unit * 1).rounded() + line / 2, top = (unit * 31).rounded() - line / 2
    let fold = (unit * 8).rounded()
    let sheet = NSBezierPath()
    sheet.move(to: NSPoint(x: left, y: bottom))
    sheet.line(to: NSPoint(x: right, y: bottom))
    sheet.line(to: NSPoint(x: right, y: top - fold))
    sheet.line(to: NSPoint(x: right - fold, y: top))
    sheet.line(to: NSPoint(x: left, y: top))
    sheet.close()
    NSColor.white.setFill()
    sheet.fill()
    let corner = NSBezierPath()
    corner.move(to: NSPoint(x: right - fold, y: top))
    corner.line(to: NSPoint(x: right - fold, y: top - fold))
    corner.line(to: NSPoint(x: right, y: top - fold))
    corner.close()
    NSColor(white: 0.9, alpha: 1).setFill()
    corner.fill()
    NSColor(white: 0.55, alpha: 1).setStroke()
    sheet.lineWidth = line
    sheet.stroke()
    corner.lineWidth = line
    corner.stroke()
    let side = (unit * 16).rounded()
    image.draw(in: NSRect(x: ((CGFloat(pixels) - side) / 2).rounded(), y: (unit * 5).rounded(), width: side, height: side), from: .zero, operation: .sourceOver, fraction: 1)
    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using: .png, properties: [:])!
}

// An .ico file: a directory of pictures, each of them a PNG.
let sizes = [16, 20, 24, 32, 40, 48, 64, 256]
func icon(_ draw: (Int) -> Data) -> Data {
    let pictures = sizes.map(draw)
    var ico = Data()
    func append<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { ico.append(contentsOf: $0) } }
    append(UInt16(0)); append(UInt16(1)); append(UInt16(sizes.count))
    var offset = 6 + 16 * sizes.count
    for (size, picture) in zip(sizes, pictures) {
        ico.append(UInt8(size == 256 ? 0 : size)); ico.append(UInt8(size == 256 ? 0 : size)); ico.append(0); ico.append(0)
        append(UInt16(1)); append(UInt16(32)); append(UInt32(picture.count)); append(UInt32(offset))
        offset += picture.count
    }
    for picture in pictures { ico.append(picture) }
    return ico
}
let assets = root.appendingPathComponent("Windows/DUX/Assets")
try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
let ico = icon(png)
try ico.write(to: assets.appendingPathComponent("DUX.ico"))
try png(64).write(to: assets.appendingPathComponent("DUX.png"))
try icon(document).write(to: assets.appendingPathComponent("Document.ico"))
print("written: \(assets.path)/DUX.ico (\(ico.count) bytes), DUX.png, Document.ico")

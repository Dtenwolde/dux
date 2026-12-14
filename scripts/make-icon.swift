// Draws the app icon set from the official DuckDB icon.
//
//   swift scripts/make-icon.swift <DuckDB_icon-darkmode.svg> <AppIcon.iconset dir> [sheet.png]
//
// The icon is the official file (ThirdParty/logo), drawn as it is: not redrawn, not recoloured,
// no gradient, no shadow or other effect on it. It stands on a plain tile in the shape of macOS
// app icons, as DuckDB's design manual (https://duckdb.org/design/manual/) asks:
//
// - "Use dark-mode logos [...] on black, charcoal, and dark backgrounds": the tile is the
//   charcoal of the logo files themselves (#1a1a1a), one flat colour, and the icon on it is the
//   variant for dark backgrounds, the yellow disc.
// - "Maintain clearspace equal to the height of 'D' on all sides": in the logo with the word,
//   the D is 0.4395 times as high as the disc (97.899 of 222.74 units in the stacked logo, the
//   same proportion in the inline one). On a tile of 824 units the disc is therefore 438 across,
//   which leaves 193 units (0.4406 of the disc) free on every side. This is the manual's own
//   clear-space figure, in a square.
//
// The tile is Apple's icon grid: 824 of 1024 units, corners of 185.4 units with the system's
// continuous curve, and the faint drop shadow every macOS icon has (it belongs to the tile; the
// icon on it has none). The two smallest sizes, 16 and 32 pixels, are drawn with the tile at 944
// units and without the shadow, in the same proportions, so that the icon keeps its clear space
// and stays readable.
//
// With a third argument, a sheet for looking at the result: 16, 32, 128, 512 and 1024 pixels on
// a light and on a dark desktop.
import AppKit
import SwiftUI

let args = Array(CommandLine.arguments.dropFirst())
guard args.count >= 2, let icon = NSImage(contentsOf: URL(fileURLWithPath: args[0])), icon.isValid else {
    FileHandle.standardError.write(Data("usage: make-icon.swift <DuckDB_icon-darkmode.svg> <iconset dir> [sheet.png]\n".utf8))
    exit(1)
}
let iconset = URL(fileURLWithPath: args[1])
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

let canvas: CGFloat = 1024
let tileUnits: CGFloat = 824
let smallTileUnits: CGFloat = 944
let cornerUnits: CGFloat = 185.4
/// The disc's width as a part of the tile's: 438 of 824, see above.
let discOfTile: CGFloat = 438 / 824
let tileColor = CGColor(srgbRed: 0x1a / 255.0, green: 0x1a / 255.0, blue: 0x1a / 255.0, alpha: 1)

func bitmap(width: Int, height: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = CGSize(width: width, height: height)
    return rep
}

func draw(into rep: NSBitmapImageRep, _ body: (CGContext) -> Void) {
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    context.cgContext.interpolationQuality = .high
    body(context.cgContext)
    NSGraphicsContext.restoreGraphicsState()
}

/// The icon at `pixels` x `pixels`.
func render(pixels: Int) -> NSBitmapImageRep {
    let rep = bitmap(width: pixels, height: pixels)
    draw(into: rep) { cg in
        let small = pixels <= 32
        let unit = CGFloat(pixels) / canvas
        let side = (small ? smallTileUnits : tileUnits) * unit
        let origin = (CGFloat(pixels) - side) / 2
        let tile = CGRect(x: origin, y: origin, width: side, height: side)
        let shape = RoundedRectangle(cornerRadius: side * cornerUnits / tileUnits, style: .continuous).path(in: tile).cgPath
        cg.saveGState()
        if !small { cg.setShadow(offset: CGSize(width: 0, height: -10 * unit), blur: 20 * unit, color: CGColor(gray: 0, alpha: 0.2)) }
        cg.addPath(shape)
        cg.setFillColor(tileColor)
        cg.fillPath()
        cg.restoreGState()
        let disc = side * discOfTile
        let at = (CGFloat(pixels) - disc) / 2
        icon.draw(in: CGRect(x: at, y: at, width: disc, height: disc), from: .zero, operation: .sourceOver, fraction: 1)
    }
    return rep
}

func write(_ rep: NSBitmapImageRep, to url: URL) throws {
    try rep.representation(using: .png, properties: [:])!.write(to: url)
}

for (points, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let name = scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
    try write(render(pixels: points * scale), to: iconset.appendingPathComponent(name))
}

if args.count >= 3 {
    // Two rows, a light and a dark desktop; each size in its own pixels, the two smallest also
    // enlarged eight times (pixel for pixel) beside them.
    let sizes = [16, 32, 128, 512, 1024]
    let gap = 40
    let width = gap + 16 * 8 + gap + 32 * 8 + gap + sizes.reduce(0) { $0 + $1 + gap }
    let rowHeight = 1024 + 2 * gap
    let sheet = bitmap(width: width, height: 2 * rowHeight)
    draw(into: sheet) { cg in
        cg.interpolationQuality = .none
        for (row, background) in [CGFloat(0.93), CGFloat(0.11)].enumerated() {
            let bottom = CGFloat((1 - row) * rowHeight)
            cg.setFillColor(CGColor(gray: background, alpha: 1))
            cg.fill(CGRect(x: 0, y: bottom, width: CGFloat(width), height: CGFloat(rowHeight)))
            var x = CGFloat(gap)
            func place(_ pixels: Int, times: Int) {
                let side = CGFloat(pixels * times)
                cg.draw(render(pixels: pixels).cgImage!, in: CGRect(x: x, y: bottom + CGFloat(gap), width: side, height: side))
                x += side + CGFloat(gap)
            }
            place(16, times: 8)
            place(32, times: 8)
            for pixels in sizes { place(pixels, times: 1) }
        }
    }
    try write(sheet, to: URL(fileURLWithPath: args[2]))
}
print("wrote \(iconset.path)")

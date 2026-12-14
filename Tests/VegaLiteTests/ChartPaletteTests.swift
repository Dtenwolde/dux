// DuckDB's chart colours (Sources/VegaLite/Compile/ChartPalette.swift) held to their rules:
// contrast against what a chart is drawn on, and apart for people who are colour-blind.
import Foundation
import Testing
@testable import VegaLite

private func linear(_ hex: String) -> [Double] {
    let c = ChartColor(hex)!
    return [c.r, c.g, c.b].map { v in let s = v / 255; return s <= 0.04045 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4) }
}
private func luminance(_ hex: String) -> Double { let l = linear(hex); return 0.2126 * l[0] + 0.7152 * l[1] + 0.0722 * l[2] }
/// WCAG's contrast ratio.
private func contrast(_ a: String, _ b: String) -> Double {
    let (x, y) = (luminance(a), luminance(b))
    return (max(x, y) + 0.05) / (min(x, y) + 0.05)
}
/// Machado, Oliveira and Fernandes (2009), severity 1.0, on linear RGB; `nil` is full colour vision.
private let simulations: [String: [[Double]]] = [
    "protanopia": [[0.152286, 1.052583, -0.204868], [0.114503, 0.786281, 0.099216], [-0.003882, -0.048116, 1.051998]],
    "deuteranopia": [[0.367322, 0.860646, -0.227968], [0.280085, 0.672501, 0.047413], [-0.011820, 0.042940, 0.968881]],
    "tritanopia": [[1.255528, -0.076749, -0.178779], [-0.078411, 0.930809, 0.147602], [0.004733, 0.691367, 0.303900]],
]
private func oklab(_ hex: String, seenWith kind: String?) -> [Double] {
    var c = linear(hex)
    if let kind, let m = simulations[kind] { c = m.map { row in min(1, max(0, row[0] * c[0] + row[1] * c[1] + row[2] * c[2])) } }
    let l = cbrt(0.4122214708 * c[0] + 0.5363325363 * c[1] + 0.0514459929 * c[2])
    let m = cbrt(0.2119034982 * c[0] + 0.6806995451 * c[1] + 0.1073969566 * c[2])
    let s = cbrt(0.0883024619 * c[0] + 0.2817188376 * c[1] + 0.6299787005 * c[2])
    return [0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s, 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
            0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s]
}
/// The distance of two colours in OKLab, times 100.
private func distance(_ a: String, _ b: String, seenWith kind: String?) -> Double {
    let (x, y) = (oklab(a, seenWith: kind), oklab(b, seenWith: kind))
    return 100 * sqrt(zip(x, y).reduce(0) { $0 + ($1.0 - $1.1) * ($1.0 - $1.1) })
}
private func leastDistance(_ colors: [String], seenWith kind: String?) -> Double {
    var least = Double.infinity
    for i in colors.indices { for j in colors.indices where j > i { least = min(least, distance(colors[i], colors[j], seenWith: kind)) } }
    return least
}

@Test func theChartColoursStartWithTheBrandsAndAreEight() {
    let light = ChartTheme.duckdb(dark: false), dark = ChartTheme.duckdb(dark: true)
    #expect(Array(dark.category.prefix(4)) == ["#2eafff", "#ff6900", "#7d66ff", "#fff100"])
    #expect(light.category[2] == "#7d66ff")
    #expect(light.category.count == 8 && dark.category.count == 8)
    #expect(Set(light.category).count == 8 && Set(dark.category).count == 8)
    #expect(light.mark == light.category[0] && dark.mark == dark.category[0])
    // Lemon Yellow is not drawn on a light background.
    #expect(!light.category.contains("#fff100"))
    // What Vega draws with is untouched: the default theme is Vega's.
    #expect(ChartTheme.vega.mark == "#4c78a8" && ChartTheme.vega.category == ColorScheme.discrete("tableau10")!)
}

@Test func everyChartColourHasThreeToOneAgainstItsBackground() {
    for (colors, surfaces) in [(ChartTheme.duckdbLightCategories, ["#ffffff", "#f6f6f6"]), (ChartTheme.duckdbDarkCategories, ["#1e1e1e", "#353535"])] {
        for color in colors { for surface in surfaces {
            #expect(contrast(color, surface) >= 3, "\(color) on \(surface): \(contrast(color, surface))")
        } }
    }
    // The brand's own blue and orange do not have it on white, which is why the light list darkens them.
    #expect(contrast("#2eafff", "#ffffff") < 3 && contrast("#ff6900", "#ffffff") < 3)
}

@Test func theChartColoursStayApartForTheColourBlind() {
    for colors in [ChartTheme.duckdbLightCategories, ChartTheme.duckdbDarkCategories] {
        for kind in ["protanopia", "deuteranopia", "tritanopia"] {
            // 6 is the least that is told apart, 8 the aim; the one pair under 8 is the brand's blue and slate blue on light.
            #expect(leastDistance(colors, seenWith: kind) >= 7, "\(kind): \(leastDistance(colors, seenWith: kind))")
            let others = colors.filter { $0 != "#7d66ff" }
            #expect(leastDistance(others, seenWith: kind) >= 8, "\(kind) without slate blue: \(leastDistance(others, seenWith: kind))")
        }
        #expect(leastDistance(colors, seenWith: nil) >= 15)
    }
    // Why slate blue is not the website's lighter one on dark: it is Maya Blue to the red-green colour-blind.
    #expect(distance("#2eafff", "#a899ff", seenWith: "deuteranopia") < 4)
    // And what was there before: Vega's ten have pairs nobody red-green colour-blind tells apart.
    #expect(leastDistance(Array(ColorScheme.discrete("tableau10")!.prefix(8)), seenWith: "deuteranopia") < 3)
}

@Test func aChartWithoutColoursOfItsOwnIsDrawnWithTheThemes() throws {
    let spec = #"{"data": {"values": [{"k": "a", "v": 3}, {"k": "b", "v": 5}]}, "mark": "bar", "encoding": {"x": {"field": "k", "type": "nominal"}, "y": {"field": "v", "type": "quantitative"}, "color": {"field": "k", "type": "nominal"}}}"#
    var options = ChartOptions()
    options.theme = .duckdb(dark: false)
    let svg = SceneSVG(geometry: SceneGeometry(measurer: options.measurer)).text(try Chart.compile(json: spec, options: options))
    #expect(svg.contains("#0996e1") && svg.contains("#ef6303") && !svg.contains("#4c78a8"))
    // A scheme the spec names is the spec's.
    let named = spec.replacingOccurrences(of: #""color": {"field": "k", "type": "nominal"}"#, with: #""color": {"field": "k", "type": "nominal", "scale": {"scheme": "tableau10"}}"#)
    let own = SceneSVG(geometry: SceneGeometry(measurer: options.measurer)).text(try Chart.compile(json: named, options: options))
    #expect(own.contains("#4c78a8") && !own.contains("#0996e1"))
}

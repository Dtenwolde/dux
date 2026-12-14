// DuckDB's colours for the data of a chart that names none: the colour of a single-colour mark
// and the colours of categories, for a light and for a dark background.
//
// From DuckDB's design manual (https://duckdb.org/design/manual/): the secondary colours are
// the ones "for feature differentiation, status indicators, data visualization, and interface
// elements": Maya Blue #2eafff, Hot Orange #ff6900 and Medium Slate Blue, for which the manual
// gives no number; the website's style sheet has it as #7d66ff (its third "infographics
// category", after the blue and the orange, which is the order here). Lemon Yellow #fff100 is
// the primary colour; it cannot be read on white and is a category colour on dark only.
//
// The rules the lists below were made to (Tests/VegaLiteTests/ChartPaletteTests.swift holds
// them to it):
//
// - Every colour has a contrast of 3:1 or more against what a chart is drawn on: white (a
//   picture that is copied or saved) down to #f6f6f6 (a light window is #f6f6f6 to #fbfbfb
//   there), and #1e1e1e (a saved dark picture) up to #353535 (a dark window is #232323 to
//   #282828).
// - On dark, the first three are the brand's colours as they are. On light, Maya Blue and Hot
//   Orange have 2.4:1 and 2.9:1 against white; they are darkened, hue kept, by no more than
//   the 3:1 takes on the darkest of those backgrounds (#0996e1, #ef6303). On dark the website
//   draws Slate Blue lighter (#a899ff); that is not taken, because to people with red-green
//   colour blindness it is the same as Maya Blue.
// - Eight colours, the further five in the same families on light and dark: yellow (an ochre
//   on light), green, magenta, a second blue (deep on light, cyan on dark), red. Any two of
//   them stay apart for people who are colour-blind: seen with protanopia, deuteranopia and
//   tritanopia, each simulated two ways (Machado, Oliveira and Fernandes 2009 at full
//   severity; Brettel, Viénot and Mollon 1997), the distance in OKLab times 100 is 8 or more,
//   where 8 is the usual aim and 6 the least that is told apart. One pair is below the aim:
//   the brand's own Maya Blue and Slate Blue on light, 7.7 and 6.9 for deuteranopia. That is
//   why the colours differ in lightness more than in hue, and why some of them are deep.
// - More than eight categories start again at the first, as Vega's own ten do.
//
// Colours for amounts (the scales of quantitative and ordinal fields: "blues", and
// "yellowgreenblue" for heatmaps) stay Vega's: they are built to be even to the eye and to
// survive colour blindness, a blue scale already is the brand's blue family, and the manual
// has no scale of its own to take instead.
import Foundation

extension ChartTheme {
    /// Maya Blue, Hot Orange, Slate Blue, then ochre, green, plum, deep blue, red.
    public static let duckdbLightCategories = ["#0996e1", "#ef6303", "#7d66ff", "#785c00", "#014c04", "#7b1061", "#085b97", "#b3485f"]
    /// Maya Blue, Hot Orange, Slate Blue, Lemon Yellow, then green, magenta, cyan, rose.
    public static let duckdbDarkCategories = ["#2eafff", "#ff6900", "#7d66ff", "#fff100", "#72df59", "#ca4bb5", "#4cfcef", "#fd99a9"]

    /// Vega's furniture with DuckDB's colours for the data, for a light or a dark background.
    /// A single-colour mark has the first colour, Maya Blue.
    public static func duckdb(dark: Bool) -> ChartTheme {
        let colors = dark ? duckdbDarkCategories : duckdbLightCategories
        return ChartTheme(mark: colors[0], category: colors)
    }
}

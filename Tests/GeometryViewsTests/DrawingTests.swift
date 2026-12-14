// What is drawn: the sketch of a cell as pixels, and the map panel without a window (the
// colours of both appearances, the plane for what is not longitude and latitude, the words
// for VoiceOver, the gestures as far as they are arithmetic).
import AppKit
import Foundation
import Testing
import Geometry
@testable import GeometryViews

/// The colour of one pixel of a picture, as red, green, blue and alpha between 0 and 1.
@MainActor func pixel(_ rep: NSBitmapImageRep, _ x: Int, _ y: Int) -> (r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat) {
    guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { return (0, 0, 0, 0) }
    return (c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent)
}

@MainActor func inked(_ rep: NSBitmapImageRep) -> Int {
    var count = 0
    for y in 0..<rep.pixelsHigh {
        for x in 0..<rep.pixelsWide where pixel(rep, x, y).a > 0.2 { count += 1 }
    }
    return count
}

@MainActor @Suite struct TheSketchAsPixels {
    @Test func anAreaIsFilledALineIsThinAPointIsADot() throws {
        let square = try WKTReader.read("POLYGON ((0 0, 10 0, 10 10, 0 10, 0 0), (3 3, 7 3, 7 7, 3 7, 3 3))")
        let area = try #require(GeometrySketchRenderer.image(GeometrySketch.make(square, width: 60, height: 60), color: .systemBlue, scale: 1))
        // Inside the ring a tint, in the hole nothing, on the outline the full colour.
        #expect(pixel(area, 10, 30).a > 0.1 && pixel(area, 10, 30).a < 0.6)
        #expect(pixel(area, 30, 30).a == 0)
        #expect(pixel(area, 30, 3).a > 0.5 || pixel(area, 30, 2).a > 0.5)
        #expect(pixel(area, 1, 1).a == 0)

        let line = try #require(GeometrySketchRenderer.image(GeometrySketch.make(try WKTReader.read("LINESTRING (0 0, 10 10)"), width: 60, height: 60), color: .systemBlue, scale: 1))
        #expect(pixel(line, 30, 30).a > 0.5 && pixel(line, 15, 15).a == 0)
        #expect(inked(line) < 400)

        let point = try #require(GeometrySketchRenderer.image(GeometrySketch.make(try WKTReader.read("POINT (4.9 52.37)"), width: 40, height: 18), color: .systemBlue, scale: 1))
        #expect(pixel(point, 20, 9).a > 0.9)
        #expect(inked(point) > 8 && inked(point) < 60)
    }

    @Test func aCellGetsASketchALabelAndWordsOrTheReasonWhyNot() throws {
        let column = try #require(GeometryColumn.detect(typeName: "GEOMETRY('OGC:CRS84')", samples: []))
        let value = GeometrySample.bytes(WKBWriter.write(try WKTReader.read("POLYGON ((4 52, 5 52, 5 53, 4 52))")))
        let content = try #require(GeometryCellContent.make(value, column: column, width: 40, height: 18))
        #expect(content.label == "POLYGON · 4 points" && content.sketch?.polygons.count == 1 && content.placement == .world)
        #expect(content.spoken.hasPrefix("Polygon with 4 points"))
        #expect(GeometryCellContent.make(.null, column: column, width: 40, height: 18) == nil)
        let broken = try #require(GeometryCellContent.make(.bytes(Data([1, 3, 0, 0, 0, 9])), column: column, width: 40, height: 18))
        #expect(broken.sketch == nil && broken.label == "Cannot draw: the value ends too early")
    }
}

@MainActor @Suite struct TheMapPanel {
    /// A map small enough to make in a test: one country and a name.
    static func smallMap() throws -> WorldMap {
        var source = MapSource()
        source.features.append(MapSourceFeature(layer: .land, rings: [[GeoPoint(-20, 10), GeoPoint(-20, 30), GeoPoint(20, 30), GeoPoint(20, 10), GeoPoint(-20, 10)]]))
        source.labels = [MapLabel(kind: .country, level: 0, position: GeoPoint(0, 20), name: "Somewhere")]
        var writer = MapFileWriter()
        writer.levels = [0, 2, 4]
        return try WorldMap(data: writer.write(source).data)
    }

    static func close(_ a: (r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat), _ color: NSColor) -> Bool {
        guard let c = color.usingColorSpace(.deviceRGB) else { return false }
        return abs(a.r - c.redComponent) < 0.04 && abs(a.g - c.greenComponent) < 0.04 && abs(a.b - c.blueComponent) < 0.04
    }

    @Test func landWaterAndTheGeometryInBothAppearances() throws {
        let view = MapPanelView(frame: NSRect(x: 0, y: 0, width: 400, height: 300), map: try TheMapPanel.smallMap())
        view.renderer.showsLabels = false
        view.renderer.showsGraticule = false
        // A square inside the country; the view fits it with a margin, so land is around it.
        view.show([MapPanelItem(geometry: try WKTReader.read("POLYGON ((-4 16, 4 16, 4 24, -4 24, -4 16))"))])
        for dark in [false, true] {
            let rep = try #require(view.picture(dark: dark))
            let theme = GeometryTheme.standard(dark: dark)
            let scale = rep.pixelsWide / 400
            // Left of the square, at its height: land. In the middle: the shape's tint over land.
            #expect(TheMapPanel.close(pixel(rep, 20 * scale, 150 * scale), theme.land), "dark \(dark)")
            let middle = pixel(rep, 200 * scale, 150 * scale)
            #expect(!TheMapPanel.close(middle, theme.land) && !TheMapPanel.close(middle, theme.water))
        }
        // Far out, the sea is there too.
        view.setViewport(view.viewport.zoomed(by: 0.05))
        let rep = try #require(view.picture(dark: false))
        let scale = rep.pixelsWide / 400
        let sea = view.viewport.view(of: GeoPoint(-60, 20))
        #expect(TheMapPanel.close(pixel(rep, Int(sea.x) * scale, Int(sea.y) * scale), GeometryTheme.standard(dark: false).water))
        #expect(view.renderer.drawnTiles > 0)
    }

    @Test func whatIsNotLongitudeAndLatitudeGetsAPlaneAndANote() throws {
        let view = MapPanelView(frame: NSRect(x: 0, y: 0, width: 400, height: 300), map: try TheMapPanel.smallMap())
        let metres = try WKTReader.read("POLYGON ((117400 485100, 127200 485100, 127200 491900, 117400 491900, 117400 485100))")
        view.show([MapPanelItem(geometry: metres)])
        #expect(view.renderer.projection == .plane)
        #expect(view.renderer.note == "The coordinates are not longitude and latitude (outside ±180 and ±90): shown without a map.")
        let rep = try #require(view.picture(dark: false))
        let scale = rep.pixelsWide / 400
        #expect(TheMapPanel.close(pixel(rep, 6 * scale, 200 * scale), GeometryTheme.standard(dark: false).plane))
        #expect(view.renderer.drawnTiles == 0)

        // Numbers that could be degrees, with a system that says they are not.
        view.show([MapPanelItem(geometry: try WKTReader.read("POINT (10 20)"))], crs: "EPSG:28992")
        #expect(view.renderer.note == "The coordinate system (EPSG:28992) is not longitude and latitude: shown without a map.")
        // And with one that says they are, or none.
        view.show([MapPanelItem(geometry: try WKTReader.read("POINT (10 20)"))], crs: "OGC:CRS84")
        #expect(view.renderer.projection == .mercator && view.renderer.note == nil)
    }

    @Test func theViewFitsZoomsAndMoves() throws {
        let view = MapPanelView(frame: NSRect(x: 0, y: 0, width: 400, height: 300), map: nil)
        view.show([MapPanelItem(geometry: try WKTReader.read("LINESTRING (4 52, 6 53)"))])
        let fitted = view.viewport
        let a = fitted.view(of: GeoPoint(4, 52)), b = fitted.view(of: GeoPoint(6, 53))
        #expect(a.x >= 47.9 && b.x <= 352.1 && b.y >= 35.9 && a.y <= 264.1)
        view.zoomIn(nil)
        #expect(view.viewport.scale == fitted.scale * 2)
        view.zoomOut(nil)
        view.zoomOut(nil)
        #expect(view.viewport.scale == fitted.scale / 2)
        view.zoomToFit(nil)
        #expect(view.viewport == fitted)
        // A view that shows the fit keeps showing it when it is resized; one that was moved keeps its place.
        view.setFrameSize(NSSize(width: 800, height: 600))
        #expect(abs(view.viewport.scale - fitted.scale * 2) < 1e-6)
        view.setViewport(view.viewport.panned(byX: 100, y: 0))
        let moved = view.viewport
        view.setFrameSize(NSSize(width: 400, height: 300))
        #expect(view.viewport.scale == moved.scale && view.viewport.centerU == moved.centerU)
        // Without a map file the panel still draws.
        #expect(view.picture(dark: true) != nil)
    }

    @Test func whatVoiceOverHears() throws {
        let view = MapPanelView(frame: NSRect(x: 0, y: 0, width: 400, height: 300), map: nil)
        #expect(view.accessibilityRole() == .image)
        #expect(view.accessibilityLabel() == "Map without a geometry")
        view.show([MapPanelItem(geometry: try WKTReader.read("POINT (4.9 52.37)"), title: "g")])
        #expect(view.accessibilityLabel() == "g: Point at 52.37° N, 4.90° E, shown on a map of the world")
        let value = try #require(view.accessibilityValue() as? String)
        #expect(value.hasPrefix("Centred on 52.37") && value.contains(" km is "))
        view.show([MapPanelItem(geometry: try WKTReader.read("POINT (4.9 52.37)")), MapPanelItem(geometry: try WKTReader.read("POINT (13.4 52.5)")),
                   MapPanelItem(geometry: try WKTReader.read("LINESTRING (4.9 52.37, 13.4 52.5)"))])
        #expect(view.accessibilityLabel() == "3 geometries: 1 line, 2 points, from 52.37° N, 4.90° E to 52.50° N, 13.40° E, shown on a map of the world")
        #expect(view.accessibilityCustomActions()?.map(\.name) == ["Zoom In", "Zoom Out", "Zoom to Fit"])
        view.show([MapPanelItem(geometry: try WKTReader.read("POINT (121000 487000)"))])
        #expect(view.accessibilityLabel()?.hasSuffix("shown without a map.") == true)
    }

    @Test func theColoursAreThoseOfTheCharts() {
        let light = GeometryTheme.standard(dark: false), dark = GeometryTheme.standard(dark: true)
        #expect(!light.isDark && dark.isDark && light.shapes.count >= 6 && light.shapes.count == dark.shapes.count)
        #expect(light.shape(0) != dark.shape(0) && light.shape(light.shapes.count) == light.shape(0) && light.shape(-1) == light.shape(light.shapes.count - 1))
        #expect(light.land != light.water && dark.land != dark.water)
    }

    @Test func theMapFileIsFoundWhereItIsSaidToBe() {
        #expect(WorldMapFile.url(environment: ["DUCKDB_APP_MAP_FILE": "/somewhere/else.duxmap"])?.path == "/somewhere/else.duxmap")
    }
}

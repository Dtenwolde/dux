// What DuckDB itself gives for a GEOMETRY, and that the app's reader takes it: the type is
// part of DuckDB proper (no extension is loaded here), `ST_AsWKB` gives ISO WKB, and the
// coordinate system is a parameter of the type.
import Foundation
import Testing
import Geometry
@testable import DuckDBEngine

@Suite struct GeometryValuesOfDuckDB {
    /// The first row of a statement, as text.
    static func row(_ session: any Session, _ sql: String) async throws -> [String?] {
        let outcome = await session.run(sql, onProgress: nil)
        guard case .result(let handle) = outcome.status else {
            if case .failed(let error) = outcome.status { throw error }
            return []
        }
        let page = try await handle.page(offset: 0, count: 1, structured: false, textLimit: nil)
        guard page.rowCount > 0 else { return [] }
        return (0..<page.columnCount).map { page.text(row: 0, column: $0) }
    }

    @Test func aGeometryComesOutAsWellKnownBinaryThatTheReaderTakes() async throws {
        let scratch = try Scratch()
        let session = try await scratch.open().newSession()
        let cases = [
            "POINT (4.9 52.37)",
            "LINESTRING (4.9 52.37, 4.48 51.92, 4.3 52.08)",
            "POLYGON ((0 0, 10 0, 10 10, 0 10, 0 0), (3 3, 7 3, 7 7, 3 7, 3 3))",
            "MULTIPOLYGON (((177 -18, 180 -18, 180 -16, 177 -16, 177 -18)), ((-180 -18, -178 -18, -178 -16, -180 -16, -180 -18)))",
            "GEOMETRYCOLLECTION (POINT (1 2), LINESTRING (1 2, 3 4))",
            "POINT Z (1 2 3)",
            "POLYGON EMPTY",
        ]
        for wkt in cases {
            let row = try await GeometryValuesOfDuckDB.row(session, "SELECT hex(ST_AsWKB(g)), g::VARCHAR, typeof(g) FROM (SELECT '\(wkt)'::GEOMETRY AS g)")
            let hex = try #require(row[0]), text = try #require(row[1])
            #expect(row[2] == "GEOMETRY")
            let bytes = try #require(GeometrySniffer.bytes(ofHex: hex))
            #expect(GeometrySniffer.looksLikeWKB(Data(bytes)), "\(wkt)")
            let fromBinary = try WKBReader.read(bytes)
            // DuckDB's own text of the value reads to the same geometry.
            #expect(GeometrySniffer.looksLikeWKT(text), "\(text)")
            let fromText = try WKTReader.read(text)
            #expect(fromBinary.kind == fromText.kind && fromBinary.pointCount == fromText.pointCount && fromBinary.bounds == fromText.bounds, "\(wkt)")
            #expect(fromBinary.points == fromText.points && fromBinary.lines == fromText.lines && fromBinary.polygons == fromText.polygons, "\(wkt)")
        }
    }

    @Test func theCoordinateSystemIsInTheTypesName() async throws {
        let scratch = try Scratch()
        let session = try await scratch.open().newSession()
        var row = try await GeometryValuesOfDuckDB.row(session, "SELECT typeof(g), ST_CRS(g) FROM (SELECT 'POINT (4.9 52.37)'::GEOMETRY('OGC:CRS84') AS g)")
        #expect(row == ["GEOMETRY('OGC:CRS84')", "OGC:CRS84"])
        let named = try #require(row[0])
        #expect(GeometryColumn.crs(inTypeName: named) == "OGC:CRS84")
        #expect(GeometryColumn.detect(typeName: named, samples: [])?.crs == "OGC:CRS84")

        // A system DuckDB does not know by its code is given in full, and comes back in full.
        row = try await GeometryValuesOfDuckDB.row(session, """
            SELECT typeof(g) FROM (SELECT ST_SetCRS('POINT (121000 487000)'::GEOMETRY,
                '{"type": "ProjectedCRS", "name": "Amersfoort / RD New", "id": {"authority": "EPSG", "code": 28992}}') AS g)
            """)
        let full = try #require(row[0])
        let crs = try #require(GeometryColumn.crs(inTypeName: full))
        #expect(CoordinateSystemKind(crs: crs) == .other(name: "EPSG:28992"))
        #expect(GeometryPlacement.decide(crs: crs, srid: nil, bounds: GeoBounds(GeoPoint(5, 50))) != .world)

        // Without the spatial extension the bare code of a projected system is refused.
        let outcome = await session.run("SELECT 'POINT (1 2)'::GEOMETRY('EPSG:28992')", onProgress: nil)
        guard case .failed(let error) = outcome.status else {
            Issue.record("EPSG:28992 was taken without the spatial extension")
            return
        }
        #expect(error.message.contains("coordinate system"), "\(error.message)")
    }

    @Test func theEngineNamesTheColumnWithoutItsSystem() async throws {
        // What the result grid has today: the type's bare name, and DuckDB's text of the value.
        // (When this changes, the grid can take the system from the column instead of asking.)
        let scratch = try Scratch()
        let session = try await scratch.open().newSession()
        let outcome = await session.run("SELECT 'POINT (4.9 52.37)'::GEOMETRY('OGC:CRS84') AS g", onProgress: nil)
        guard case .result(let handle) = outcome.status else { Issue.record("no result"); return }
        #expect(handle.columns[0].typeName == "GEOMETRY")
        let page = try await handle.page(offset: 0, count: 1, structured: false, textLimit: nil)
        #expect(page.text(row: 0, column: 0) == "POINT (4.9 52.37)")
    }
}

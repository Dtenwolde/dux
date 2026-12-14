// The core of DUX for Windows without its window: the commands the window sends, and the events and the state it
// gets back, against the real engine. One core for all of them, as a process has one; so they run one after another.
#if os(Windows)
import Foundation
import Testing
@testable import DuxCore

nonisolated(unsafe) private var events: [[String: Any]] = []

@MainActor
private enum Fixture {
    static var core: Core?
    static let folder = FileManager.default.temporaryDirectory.appendingPathComponent("dux-core-tests-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)

    static func started() throws -> Core {
        if let core { return core }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let made = try Core(arguments: [], callback: { text in
            guard let text, let object = try? JSONSerialization.jsonObject(with: Data(String(cString: text).utf8)) as? [String: Any] else { return }
            events.append(object)
        })
        core = made
        return made
    }

    /// Waits (letting the main actor do its work) until the state, or an event, is as wanted.
    static func wait(_ what: String, seconds: Double = 30, until done: () -> Bool) async throws {
        let end = Date().addingTimeInterval(seconds)
        while !done() {
            if Date() > end { Issue.record("waited \(seconds) s for: \(what)"); return }
            try await Task.sleep(nanoseconds: 20_000_000)
            core?.flush()
        }
    }

    static func sql(_ core: Core) -> [String: Any] { core.state()["sql"] as? [String: Any] ?? [:] }

    static func run(_ core: Core, _ text: String) async throws {
        _ = core.call(["cmd": "setText", "text": text])
        _ = core.call(["cmd": "run"])
        try await wait("the run of \(text)") { (sql(core)["running"] as? Bool) == false && (sql(core)["body"] as? String) != "running" && (sql(core)["status"] as? String ?? "").hasPrefix("Run") }
    }
}

@MainActor
@Suite(.serialized)
struct CoreTests {
    /// Lists, structs and maps (and what is nested in them) come to the grid as the text DuckDB writes for them:
    /// one cell each, not taken apart.
    @Test func nestedValuesArriveAsText() async throws {
        let core = try Fixture.started()
        try await Fixture.wait("the database to open") { (core.state()["phase"] as? String) == "open" }
        try await Fixture.run(core, "SELECT [1, 2, 3] AS list, {'a': 1, 'b': ['x', NULL]} AS struct, MAP {'k': [{'n': 1}]} AS map, [[1, 2], [3]] AS deep, NULL::INTEGER[] AS none, union_value(num := 2) AS choice, range(2000) AS long;")
        let sql = Fixture.sql(core)
        #expect(sql["body"] as? String == "grid")
        let result = try #require(sql["result"] as? [String: Any])
        #expect(result["rowCount"] as? Int == 1)
        #expect((result["columns"] as? [[String: Any]])?.compactMap { $0["name"] as? String } == ["list", "struct", "map", "deep", "none", "choice", "long"])
        let key = try #require(result["key"] as? String)
        events.removeAll()
        _ = core.call(["cmd": "rows", "target": "sql", "key": key, "offset": 0, "count": 10])
        try await Fixture.wait("the rows") { events.contains { $0["event"] as? String == "rows" } }
        let page = try #require(events.first { $0["event"] as? String == "rows" })
        let row = try #require((page["rows"] as? [[Any]])?.first)
        #expect(row.count == 7)
        #expect(row[0] as? String == "[1, 2, 3]")
        #expect(row[1] as? String == "{'a': 1, 'b': [x, NULL]}")
        #expect(row[2] as? String == "{k=[{'n': 1}]}")
        #expect(row[3] as? String == "[[1, 2], [3]]")
        #expect(row[4] is NSNull)
        #expect(row[5] as? String == "2")
        #expect((row[6] as? String)?.hasPrefix("[0, 1, 2, ") == true)
    }

    @Test func aStatementRunsAndItsRowsArrive() async throws {
        let core = try Fixture.started()
        try await Fixture.wait("the database to open") { (core.state()["phase"] as? String) == "open" }
        try await Fixture.run(core, "SELECT i AS n, 'row ' || i AS name FROM range(1000) t(i);")
        let sql = Fixture.sql(core)
        #expect(sql["body"] as? String == "grid")
        let result = try #require(sql["result"] as? [String: Any])
        #expect(result["rowCount"] as? Int == 1000)
        #expect((result["columns"] as? [[String: Any]])?.compactMap { $0["name"] as? String } == ["n", "name"])
        let key = try #require(result["key"] as? String)
        events.removeAll()
        _ = core.call(["cmd": "rows", "target": "sql", "key": key, "offset": 400, "count": 3])
        try await Fixture.wait("the rows") { events.contains { $0["event"] as? String == "rows" } }
        let page = try #require(events.first { $0["event"] as? String == "rows" })
        #expect(page["offset"] as? Int == 400)
        #expect((page["rows"] as? [[Any]])?.map { $0.map { "\($0)" } } == [["400", "row 400"], ["401", "row 401"], ["402", "row 402"]])
    }

    @Test func aMistakeIsSaidWithItsKind() async throws {
        let core = try Fixture.started()
        try await Fixture.run(core, "SELECT * FROM no_such_table;")
        let sql = Fixture.sql(core)
        #expect(sql["body"] as? String == "error")
        #expect(sql["errorTitle"] as? String == "Catalog Error")
        #expect((sql["message"] as? String ?? "").contains("no_such_table"))
    }

    @Test func aResultIsDrawnAsAChart() async throws {
        let core = try Fixture.started()
        try await Fixture.run(core, "SELECT * FROM (VALUES ('a', 3), ('b', 5), ('c', 2)) t(letter, amount);")
        for dark in [false, true] {
            events.removeAll()
            _ = core.call(["cmd": "chart", "target": "sql", "width": 600, "height": 300, "scale": 1.5, "dark": dark])
            try await Fixture.wait("the chart") { events.contains { $0["event"] as? String == "chart" } }
            let chart = try #require(events.first { $0["event"] as? String == "chart" })
            let file = try #require(chart["file"] as? String, "\(chart["note"] ?? "")")
            let picture = try Data(contentsOf: URL(fileURLWithPath: file))
            #expect(picture.prefix(8) == Data([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]))
            #expect((chart["summary"] as? String ?? "").contains("bar, x = letter, y = amount, 3 marks"))
            #expect((chart["width"] as? Double ?? 0) <= 600)
        }
        // One row of one number: no chart, and that is said.
        try await Fixture.run(core, "SELECT 42 AS answer;")
        events.removeAll()
        _ = core.call(["cmd": "chart", "target": "sql", "width": 600, "height": 300, "scale": 1, "dark": false])
        try await Fixture.wait("the note") { events.contains { $0["event"] as? String == "chart" } }
        #expect((events.first { $0["event"] as? String == "chart" }?["note"] as? String ?? "").hasPrefix("There is no chart for this result"))
    }

    @Test func aDataFileOpensInATabOfItsOwnAndIsRun() async throws {
        let core = try Fixture.started()
        let file = Fixture.folder.appendingPathComponent("towns.csv")
        try "town,people\nDelft,104000\nGouda,74000\n".write(to: file, atomically: true, encoding: .utf8)
        let before = (core.state()["tabs"] as? [[String: Any]])?.count ?? 0
        _ = core.call(["cmd": "open", "paths": [file.path]])
        try await Fixture.wait("the file's tab") { ((core.state()["tabs"] as? [[String: Any]])?.count ?? 0) == before + 1 && (Fixture.sql(core)["body"] as? String) == "grid" }
        let state = core.state()
        #expect((state["tabs"] as? [[String: Any]])?.last?["title"] as? String == "towns.csv")
        #expect((state["text"] as? String ?? "").hasPrefix("FROM '"))
        #expect((Fixture.sql(core)["result"] as? [String: Any])?["rowCount"] as? Int == 2)
        // Tabs: a new one is selected, and closing it gives the one before back.
        _ = core.call(["cmd": "newTab"])
        #expect((core.state()["tabs"] as? [[String: Any]])?.count == before + 2)
        _ = core.call(["cmd": "closeTab"])
        #expect((core.state()["tabs"] as? [[String: Any]])?.count == before + 1)
    }
}
#endif

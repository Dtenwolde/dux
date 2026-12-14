import DuckDBEngine
import Foundation

/// A line below an expanded cell. Formatting is deferred until the line scrolls into view.
public struct InlineNestedLine {
    fileprivate let node: NestedNode
    public var id: ObjectIdentifier { ObjectIdentifier(node) }
    public let depth: Int
    fileprivate var summary: String?
    public var isExpanded: Bool { summary != nil }
    public var label: [NestedRun] { node.label }
    public var preview: [NestedRun] {
        if let container = summary ?? node.collapsedContainer { return [NestedRun(container, .more)] }
        return node.isNote ? [] : node.preview
    }
    public var text: [NestedRun] {
        guard !node.isNote, !label.isEmpty else { return label + preview }
        if label.count == 1, label[0].role == .more {
            return [NestedRun("[\(label[0].text)]  ", .more)] + preview
        }
        return label + [NestedRun(": ", .punctuation)] + preview
    }
    public var hasChildren: Bool { node.isContainer }
}

/// What is expanded in the cells of one result. It is remembered by the row of the result (`ResultPage.rowID`),
/// not by the place a row has on screen: the same result in another order (`show`) keeps it with its rows.
/// Every column of a result row shares the space needed by its tallest open cell.
@MainActor public final class InlineNestedGrid {
    private final class Expansion {
        var lines: [InlineNestedLine] = []
        var header: String?
        var load: Task<Void, Never>?
        deinit { load?.cancel() }
    }

    private var handle: ResultHandle
    /// By the row of the result, then by column.
    private var cells: [Int: [Int: Expansion]] = [:]
    /// Called with the cell that changed, as it lies in the handle; with `nil` when the place is not known
    /// (a value that arrived after the order changed): then any row on screen may have changed.
    public var onChange: ((GridCell?) -> Void)?
    /// Which row of the result the row at a place of the handle is; `nil` while that is not known (its page
    /// is not there). A handle in the result's own order needs none.
    public var rowID: (Int) -> Int? = { $0 }

    public init(handle: ResultHandle) { self.handle = handle }

    /// The same result through another handle (sorted): what is expanded stays with its rows.
    public func show(_ handle: ResultHandle) { self.handle = handle }

    private func expansion(_ cell: GridCell) -> Expansion? {
        guard !cells.isEmpty, let id = rowID(cell.row) else { return nil }
        return cells[id]?[cell.column]
    }

    public func isExpanded(_ cell: GridCell) -> Bool { expansion(cell) != nil }
    public func lines(_ cell: GridCell) -> [InlineNestedLine] { expansion(cell)?.lines ?? [] }
    private var lineCounts: [Int: Int] = [:]
    public private(set) var extraLineCount = 0

    public func lineCount(row: Int) -> Int {
        guard !lineCounts.isEmpty, let id = rowID(row) else { return 0 }
        return lineCounts[id] ?? 0
    }
    public func header(_ cell: GridCell) -> String? { expansion(cell)?.header }

    public func toggleRoot(_ cell: GridCell, value: NestedValue, isPartial: Bool) {
        guard let id = rowID(cell.row) else { return }
        if isExpanded(cell) {
            cells[id]?.removeValue(forKey: cell.column)
            if cells[id]?.isEmpty == true { cells.removeValue(forKey: id) }
            changed(id, at: cell)
            return
        }
        guard handle.columns.indices.contains(cell.column), (0..<handle.rowCount).contains(cell.row) else { return }
        let column = handle.columns[cell.column]
        let expansion = Expansion()
        expansion.header = column.shortTypeName
        cells[id, default: [:]][cell.column] = expansion
        if isPartial {
            expansion.lines = [Self.message("Loading…")]
            expansion.load = Task { [weak self, weak expansion, handle] in
                let whole = try? await handle.inspectedCell(row: cell.row, column: cell.column)
                guard !Task.isCancelled, let self, let expansion, cells[id]?[cell.column] === expansion else { return }
                if let whole { Self.open(whole, column: column, in: expansion) }
                else { expansion.lines = [Self.message("Could not read this value")] }
                changed(id, at: self.handle === handle ? cell : nil)
            }
        } else {
            Self.open(value, column: column, in: expansion)
        }
        changed(id, at: cell)
    }

    private static func open(_ value: NestedValue, column: ResultColumn, in expansion: Expansion) {
        let root = NestedNode(label: [], value: value, path: SQLText.quoted(column.name), childLimit: NestedOutline.childLimit)
        let children = root.children(folding: false)
        if children.isEmpty {
            // A VARIANT can hold a scalar or an empty container.
            expansion.lines = [InlineNestedLine(node: root, depth: 0)]
        } else {
            expansion.header = root.summary(children: children)
            expansion.lines = children.map { InlineNestedLine(node: $0, depth: 0) }
        }
    }

    private static func message(_ text: String) -> InlineNestedLine {
        InlineNestedLine(node: NestedNode(label: [NestedRun(text, .more)], value: .truncated, path: "", childLimit: 0, isNote: true), depth: 0)
    }

    public func toggleChild(_ cell: GridCell, at index: Int) {
        guard let id = rowID(cell.row), let expansion = cells[id]?[cell.column], expansion.lines.indices.contains(index) else { return }
        let line = expansion.lines[index]
        guard line.hasChildren else { return }
        let start = index + 1
        if line.isExpanded {
            var end = start
            while end < expansion.lines.count, expansion.lines[end].depth > line.depth { end += 1 }
            expansion.lines.removeSubrange(start..<end)
            expansion.lines[index].summary = nil
        } else {
            let children = line.node.children(folding: false)
            expansion.lines[index].summary = line.node.summary(children: children)
            expansion.lines.insert(contentsOf: children.map { InlineNestedLine(node: $0, depth: line.depth + 1) }, at: start)
        }
        changed(id, at: cell)
    }

    private func changed(_ id: Int, at cell: GridCell?) {
        let lines = cells[id]?.values.lazy.map { $0.lines.count }.max() ?? 0
        extraLineCount += lines - (lineCounts[id] ?? 0)
        lineCounts[id] = lines == 0 ? nil : lines
        onChange?(cell)
    }
}

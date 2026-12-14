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

/// Expansion belongs to one result handle. Every column of a result row shares the space needed by its tallest open cell.
@MainActor public final class InlineNestedGrid {
    private final class Expansion {
        var lines: [InlineNestedLine] = []
        var header: String?
        var load: Task<Void, Never>?
        deinit { load?.cancel() }
    }

    private let handle: ResultHandle
    private var cells: [Int: [Int: Expansion]] = [:]
    public var onChange: ((GridCell) -> Void)?

    public init(handle: ResultHandle) { self.handle = handle }

    public func isExpanded(_ cell: GridCell) -> Bool { cells[cell.row]?[cell.column] != nil }
    public func lines(_ cell: GridCell) -> [InlineNestedLine] { cells[cell.row]?[cell.column]?.lines ?? [] }
    private var lineCounts: [Int: Int] = [:]
    public private(set) var extraLineCount = 0

    public func lineCount(row: Int) -> Int { lineCounts[row] ?? 0 }
    public func header(_ cell: GridCell) -> String? { cells[cell.row]?[cell.column]?.header }

    public func toggleRoot(_ cell: GridCell, value: NestedValue, isPartial: Bool) {
        if isExpanded(cell) {
            cells[cell.row]?.removeValue(forKey: cell.column)
            if cells[cell.row]?.isEmpty == true { cells.removeValue(forKey: cell.row) }
            changed(cell)
            return
        }
        guard handle.columns.indices.contains(cell.column), (0..<handle.rowCount).contains(cell.row) else { return }
        let column = handle.columns[cell.column]
        let expansion = Expansion()
        expansion.header = column.shortTypeName
        cells[cell.row, default: [:]][cell.column] = expansion
        if isPartial {
            expansion.lines = [Self.message("Loading…")]
            expansion.load = Task { [weak self, weak expansion, handle] in
                let whole = try? await handle.inspectedCell(row: cell.row, column: cell.column)
                guard !Task.isCancelled, let self, let expansion, cells[cell.row]?[cell.column] === expansion else { return }
                if let whole { Self.open(whole, column: column, in: expansion) }
                else { expansion.lines = [Self.message("Could not read this value")] }
                changed(cell)
            }
        } else {
            Self.open(value, column: column, in: expansion)
        }
        changed(cell)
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
        guard let expansion = cells[cell.row]?[cell.column], expansion.lines.indices.contains(index) else { return }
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
        changed(cell)
    }

    private func changed(_ cell: GridCell) {
        let lines = cells[cell.row]?.values.lazy.map { $0.lines.count }.max() ?? 0
        extraLineCount += lines - lineCount(row: cell.row)
        lineCounts[cell.row] = lines == 0 ? nil : lines
        onChange?(cell)
    }
}

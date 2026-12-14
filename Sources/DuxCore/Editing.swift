// The SQL editor's side of the core: what the window's text control cannot know by itself. For every query tab
// one `EditorSession` (Workbench), which has the Mac editor's rules: the colours of the tokens on screen, what
// Return, Tab and a bracket do, when a statement is formatted, which statements Run runs, which were run, and
// where an error is. The window says what was typed and where the cursor is; the answers are changes for it to
// make in its control (`edit`: start, length, text, and the selection afterwards; all in UTF-16 units, which
// are the control's own).
#if os(Windows)
import DuckDBEngine
import Foundation
import Workbench

@MainActor
final class Editing {
    private var sessions: [UUID: EditorSession] = [:]
    private let settings = WorkbenchSettings(store: Preferences.store)
    private let store = Preferences.store
    /// What the last command of the editor's has to say (a statement that was not formatted); until the next edit.
    var note: String?

    static let fontSizes = 9...32
    static let defaultFontSize = 14
    var fontSize: Int {
        get { store.object(forKey: "TerminalFontSize") == nil ? Editing.defaultFontSize : min(max(store.integer(forKey: "TerminalFontSize"), Editing.fontSizes.lowerBound), Editing.fontSizes.upperBound) }
        set { if newValue == Editing.defaultFontSize { store.removeObject(forKey: "TerminalFontSize") } else { store.set(min(max(newValue, Editing.fontSizes.lowerBound), Editing.fontSizes.upperBound), forKey: "TerminalFontSize") } }
    }

    func session(of tab: QueryTabModel, syntax: any SQLSyntax) -> EditorSession {
        let session: EditorSession
        if let known = sessions[tab.id] { session = known } else {
            session = EditorSession(text: tab.text, syntax: syntax)
            sessions[tab.id] = session
        }
        // (The text was set behind the editor: a file opened into the tab.)
        if session.text != tab.text { session.load(tab.text) }
        session.autoFormat = settings.autoFormat
        session.formatOnPaste = settings.formatOnPaste
        session.formatOptions = settings.formatOptions
        session.autoClosePairs = settings.autoClosePairs
        return session
    }

    func forget(except tabs: [QueryTabModel]) {
        let ids = Set(tabs.map(\.id))
        sessions = sessions.filter { ids.contains($0.key) }
    }

    func executed(_ tab: QueryTabModel, _ statement: StatementSpan, _ succeeded: Bool) {
        sessions[tab.id]?.noteExecuted([statement], succeeded: succeeded)
    }

    /// A run began or ended: the mark of the last error goes, or the new one comes.
    func tabChanged(_ tab: QueryTabModel) {
        guard let session = sessions[tab.id] else { return }
        let was = running.contains(tab.id)
        if tab.isRunning, !was {
            running.insert(tab.id)
            session.showRunError(nil, in: nil)
            note = nil
        } else if !tab.isRunning, was {
            running.remove(tab.id)
            if let last = tab.runs.last, case .failed(let error) = last.outcome { session.showRunError(error, in: last.statement) }
        }
    }
    private var running = Set<UUID>()

    func state(hasFormatter: Bool) -> [String: Any] {
        ["autoFormat": settings.autoFormat.rawValue, "formatOnPaste": settings.formatOnPaste, "autoClose": settings.autoClosePairs,
         "fontSize": fontSize, "defaultFontSize": Editing.defaultFontSize, "canFormat": hasFormatter,
         "editorHeight": store.object(forKey: "WindowsEditorHeight") == nil ? 240 : max(60, store.integer(forKey: "WindowsEditorHeight"))]
    }

    func set(_ command: [String: Any]) {
        if let mode = (command["autoFormat"] as? String).flatMap(AutoFormatMode.init(rawValue:)) { settings.autoFormat = mode }
        if let value = (command["formatOnPaste"] as? NSNumber)?.boolValue { settings.formatOnPaste = value }
        if let value = (command["autoClose"] as? NSNumber)?.boolValue { settings.autoClosePairs = value }
        if let value = (command["fontSize"] as? NSNumber)?.intValue { fontSize = value }
        // (How high the window's editor was left: the bar between it and the result.)
        if let value = (command["editorHeight"] as? NSNumber)?.intValue { store.set(max(60, value), forKey: "WindowsEditorHeight") }
    }
}

extension Core {
    private static func json(_ edit: TextEdit?) -> [String: Any] {
        guard let edit else { return [:] }
        return ["edit": ["start": edit.range.location, "length": edit.range.length, "text": edit.replacement,
                         "selStart": edit.selection.location, "selLength": edit.selection.length] as [String: Any]]
    }

    private static func lines(_ text: String) -> String {
        text.contains("\r") ? text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n") : text
    }

    /// The colours of the editor in light and in dark: the design manual's, as the Mac app has them.
    static func palette(dark: Bool) -> [String: Any] {
        let palette = EditorPalette.palette(dark: dark)
        return ["background": EditorPalette.hex(palette.background), "foreground": EditorPalette.hex(palette.foreground), "error": EditorPalette.hex(palette.error),
                "roles": SyntaxRole.allCases.map { EditorPalette.hex(palette.color(of: $0)) }]
    }

    /// The editor's commands; `nil`: not one of them.
    func editorCall(_ name: String, _ command: [String: Any]) -> [String: Any]? {
        func number(_ key: String) -> Int { (command[key] as? NSNumber)?.intValue ?? 0 }
        func flag(_ key: String) -> Bool { (command[key] as? NSNumber)?.boolValue ?? false }
        func text(_ key: String) -> String { command[key] as? String ?? "" }
        if name == "editorPalette" { return Core.palette(dark: flag("dark")) }
        if name == "editorSet" {
            editing.set(command)
            changed()
            return [:]
        }
        guard ["edit", "caret", "editorKey", "pair", "format", "runScope", "cancel", "editorView", "statementStart"].contains(name) else { return nil }
        guard let tab = model.selectedTab else { return [:] }
        let session = editing.session(of: tab, syntax: engine.syntax)
        func clamped(_ start: Int, _ length: Int) -> NSRange {
            let location = max(0, min(start, session.length))
            return NSRange(location: location, length: max(0, min(length, session.length - location)))
        }
        let selection = clamped(number("start"), number("length"))
        switch name {
        case "edit":
            // (One letter in a long text comes as what replaced which characters; `size` says how long the text is then.)
            let part = command["inserted"] != nil
            if part, session.length - number("removed") + (Core.lines(text("inserted")) as NSString).length != number("size") { return ["resend": true] }
            var origin = EditorSession.Origin.person
            switch text("origin") {
            case "typed": origin = .typed(text("typed"))
            case "deleted": origin = .deleted
            case "command": origin = .command
            case "formatter": origin = .formatter
            case "undone": origin = .undone
            default: break
            }
            editing.note = nil
            let length = part ? number("size") : (Core.lines(text("text")) as NSString).length
            let place = NSRange(location: max(0, min(number("start"), length)), length: 0)
            let chosen = NSRange(location: place.location, length: min(number("length"), length - place.location))
            let after: TextEdit?
            if part {
                let range = NSRange(location: max(0, min(number("at"), session.length)), length: max(0, number("removed")))
                guard range.location + range.length <= session.length else { return ["resend": true] }
                after = session.edited(replacing: range, with: Core.lines(text("inserted")), selection: chosen, origin: origin)
            } else {
                after = session.edited(Core.lines(text("text")), selection: chosen, origin: origin)
            }
            tab.text = session.text
            tab.selection = place.location..<place.location
            return Core.json(after)
        case "caret":
            tab.selection = selection.location..<(selection.location + selection.length)
            return Core.json(session.cursorMoved(to: selection))
        case "editorKey":
            guard let key = EditorSession.Key(rawValue: text("key")) else { return [:] }
            return Core.json(session.key(key, selection: selection))
        case "pair":
            return Core.json(session.pair(typed: text("typed"), selection: selection))
        case "format":
            let result = session.format(flag("all") ? .all : .selectionOrStatement, selection: selection)
            editing.note = result.note
            changed()
            var answer = Core.json(result.edit)
            answer["found"] = result.found
            if let note = result.note { answer["note"] = note }
            return answer
        case "runScope":
            guard !tab.isRunning else { return ["count": 0, "running": true] }
            let statements = session.statements(for: text("scope") == "all" ? .all : .statementOrSelection, selection: selection)
            if !statements.isEmpty { tab.run(statements) }
            changed()
            return ["count": statements.count]
        case "cancel":
            if tab.isRunning { tab.cancelRun() }
            changed()
            return [:]
        case "statementStart":
            guard let place = session.statementStart(from: selection.location, forward: flag("forward")) else { return [:] }
            return ["at": place]
        case "editorView":
            let view = session.view(of: clamped(number("from"), number("count")), selection: selection)
            var answer: [String: Any] = [:]
            var runs: [Int] = []
            runs.reserveCapacity(view.runs.count * 3)
            for run in view.runs { runs.append(run.range.location); runs.append(run.range.length); runs.append(Int(run.role.rawValue)) }
            answer["runs"] = runs
            answer["marks"] = view.marks.flatMap { [$0.location, $0.isDone ? 1 : 0] }
            if let error = view.error {
                answer["error"] = ["start": error.range.location, "length": error.range.length, "message": error.message, "beside": error.beside] as [String: Any]
            }
            if let statement = view.statement { answer["statement"] = [statement.location, statement.length] }
            if let pair = view.brackets { answer["brackets"] = [pair.0.location, pair.1.location] }
            return answer
        default:
            return nil
        }
    }
}
#endif

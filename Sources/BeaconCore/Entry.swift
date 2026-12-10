/// One thing Beacon can list: an app, or something that isn't one.
public enum Entry: Hashable, Sendable {
    case app(AppItem)
    case command(id: String, name: String)
    case script(Script)
    /// The result of a calculation.
    case result(String)
    /// The question before a script runs.
    case confirm(Script)
    /// A line that a script printed.
    case line(index: Int, text: String)

    public var name: String {
        switch self {
        case .app(let app): app.name
        case .command(_, let name): name
        case .script(let script): script.name
        case .result(let text): text
        case .confirm(let script): "Run \(script.name)?"
        case .line(_, let text): text
        }
    }

    /// Stays the same from launch to launch: usage is remembered under it.
    public var id: String {
        switch self {
        case .app(let app): app.path
        case .command(let id, _): id
        case .script(let script): "beacon-script:" + script.id
        case .result: "beacon-result:"
        case .confirm(let script): "beacon-confirm:" + script.id
        case .line(let index, _): "beacon-line:\(index)"
        }
    }

    /// The label at the right of the row.
    public var kind: String {
        switch self {
        case .app: "Application"
        case .command: "Command"
        case .script, .confirm: "Script"
        case .result: "Result"
        case .line: ""
        }
    }

    /// Every label there is, to know how much room they need.
    public static let kinds = ["Application", "Command", "Script", "Result"]

    public var app: AppItem? { if case .app(let app) = self { app } else { nil } }
    public var isApp: Bool { app != nil }
}

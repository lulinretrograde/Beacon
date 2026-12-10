/// One thing Beacon can list: an app, or something that isn't one.
public enum Entry: Hashable, Sendable {
    case app(AppItem)
    case command(id: String, name: String)

    public var name: String {
        switch self {
        case .app(let app): app.name
        case .command(_, let name): name
        }
    }

    /// Stays the same from launch to launch: usage is remembered under it.
    public var id: String {
        switch self {
        case .app(let app): app.path
        case .command(let id, _): id
        }
    }

    /// The label at the right of the row.
    public var kind: String {
        switch self {
        case .app: "Application"
        case .command: "Command"
        }
    }

    /// Every label there is, to know how much room they need.
    public static let kinds = ["Application", "Command"]

    public var app: AppItem? { if case .app(let app) = self { app } else { nil } }
    public var isApp: Bool { app != nil }
}

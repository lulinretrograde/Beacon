import AppKit
import BeaconCore

extension Script {
    /// Whether something is still to be typed, confirmed or shown in Beacon's window.
    var needsPanel: Bool { argument != nil || confirm || output == .show }
}

/// Runs the commands from `[scripts]`: asks for text or a confirmation first, and delivers what they print.
@MainActor
final class ScriptLauncher {
    var config: Config
    /// Runs when a script is started, not yet while it asks for text.
    var onStart: ((Script) -> Void)?
    private let panel: LauncherPanel
    private let runner = ScriptRunner()
    private let hud = DictationHUD()
    /// The script a list in the panel is asking about.
    private var asking: (id: String, mode: PanelMode)?

    init(panel: LauncherPanel, config: Config) {
        self.panel = panel
        self.config = config
    }

    /// The script as the config has it now; it may have changed while its text was typed.
    func script(_ id: String) -> Script? { config.scripts.first { $0.id == id } }

    /// Reads the PATH again before the next script.
    func reload() { Task { await runner.forgetPath() } }

    /// Closes the question about a script that is no longer in the config.
    func configChanged() {
        if let asking, panel.isShowing(asking.mode), script(asking.id) == nil { panel.pop() }
    }

    func launch(_ script: Script) {
        if script.argument != nil { ask(script, ArgumentMode(script.id, self)) } else { confirm(script.id, argument: "") }
    }

    private func ask(_ script: Script, _ mode: PanelMode) {
        asking = (script.id, mode)
        panel.push(mode)
    }

    fileprivate func confirm(_ id: String, argument: String) {
        guard let script = script(id) else { return panel.pop() }
        if script.confirm { ask(script, ConfirmMode(id, argument: argument, self)) } else { start(id, argument: argument) }
    }

    fileprivate func start(_ id: String, argument: String) {
        guard let script = script(id) else { return panel.pop() }
        onStart?(script)
        let list = script.output == .show ? OutputMode(script.name) : nil
        if let list { panel.push(list) }
        Task {
            do {
                let output = try await runner.run(script.run, argument: argument, timeout: script.timeout)
                if let list {
                    list.lines = output.isEmpty ? [] : output.components(separatedBy: .newlines)
                    if panel.isShowing(list) { panel.reload(keepSelection: false) }
                } else if !output.isEmpty {
                    // A quick script may be done before the app in front has the keyboard back.
                    if script.output == .insert { try await Task.sleep(for: .milliseconds(100)) }
                    deliver(output, script)
                }
            } catch {
                if let list, panel.isShowing(list) { panel.pop() }
                SpellPanel.alert("\(script.name) failed", error.localizedDescription, look: SpellLook(config, isError: true))
            }
        }
    }

    private func deliver(_ output: String, _ script: Script) {
        switch script.output {
        case .none, .show: break
        case .copy: TextInserter.copy(output)
        case .insert:
            if panel.isKeyWindow {
                panel.insert(output)
            } else if !TextInserter.insert(output) {
                hud.show("Copied, press ⌘V. To have it typed for you, open Beacon and run \"Allow Pasting\"",
                         at: .pointer, config: config, hideAfter: 6)
            }
        }
    }
}

/// Asks for the text that becomes `$1`.
@MainActor
private final class ArgumentMode: PanelMode {
    private let id: String
    private unowned let launcher: ScriptLauncher
    private var script: Script? { launcher.script(id) }

    init(_ id: String, _ launcher: ScriptLauncher) {
        self.id = id
        self.launcher = launcher
    }

    var placeholder: String { script?.argument ?? "" }
    let launchLabel = "Run"
    let canReveal = false
    func results(for query: String) -> [Entry] {
        query.allSatisfy(\.isWhitespace) ? [] : script.map { [.script($0)] } ?? []
    }
    func footer(query: String, found: Int) -> String { script?.name ?? "" }
    func closes(for entry: Entry) -> Bool { script.map { !$0.confirm && $0.output != .show } ?? false }
    func run(_ entry: Entry, query: String) { launcher.confirm(id, argument: query) }
}

/// One row that has to be chosen before the script runs.
@MainActor
private final class ConfirmMode: PanelMode {
    private let id: String
    private let argument: String
    private unowned let launcher: ScriptLauncher
    private var script: Script? { launcher.script(id) }

    init(_ id: String, argument: String, _ launcher: ScriptLauncher) {
        self.id = id
        self.argument = argument
        self.launcher = launcher
    }

    let placeholder = "are you sure?"
    let launchLabel = "Run"
    let canReveal = false
    func results(for query: String) -> [Entry] { script.map { [.confirm($0)] } ?? [] }
    func footer(query: String, found: Int) -> String { argument }
    func closes(for entry: Entry) -> Bool { script.map { $0.output != .show } ?? false }
    func run(_ entry: Entry, query: String) { launcher.start(id, argument: argument) }
}

/// The lines a script printed. Typing filters them, return copies one.
@MainActor
private final class OutputMode: PanelMode {
    private let name: String
    /// nil while the script runs.
    var lines: [String]?

    init(_ name: String) { self.name = name }

    var placeholder: String { "search \(name)" }
    let launchLabel = "Copy"
    let canReveal = false
    func results(for query: String) -> [Entry] {
        let query = query.trimmingCharacters(in: .whitespaces)
        return (lines ?? []).enumerated().compactMap { i, line in
            query.isEmpty || line.range(of: query, options: .caseInsensitive) != nil ? .line(index: i, text: line) : nil
        }
    }
    func footer(query: String, found: Int) -> String {
        guard let lines else { return "\(name) is running…" }
        if lines.isEmpty { return "\(name) printed nothing" }
        return query.isEmpty ? (lines.count == 1 ? "1 line" : "\(lines.count) lines") : "\(found) found"
    }
    func closes(for entry: Entry) -> Bool { true }
    func run(_ entry: Entry, query: String) { if case .line(_, let text) = entry { TextInserter.copy(text) } }
}

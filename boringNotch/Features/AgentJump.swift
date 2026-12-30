//
//  AgentJump.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  Leads from an agent in the notch to where it runs. The module writes down
//  the apps its hook runs under; the exact tab is only shown through what the
//  app offers for it. What is not known is said, not guessed.
//

import AppKit
import Combine

/// Where a session runs, as its module wrote it down. Nothing in it is trusted:
/// it names things to look for, never something to run.
struct AgentOrigin: Equatable, Sendable {
    enum Tab: Equatable, Sendable {
        /// Terminal device, such as `ttys003`.
        case device(String)
        case iTerm(String)
        case orca(String)

        /// The only app that can show it.
        var bundleIdentifier: String {
            switch self {
            case .device: "com.apple.Terminal"
            case .iTerm: "com.googlecode.iterm2"
            case .orca: "com.stablyai.orca"
            }
        }

        /// `<kind>:<value>`; nil for anything unexpected.
        init?(_ text: String) {
            let parts = text.split(separator: ":", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { return nil }
            let value = parts[1]
            func matches(_ pattern: String) -> Bool { value.range(of: "^(?:\(pattern))$", options: .regularExpression) != nil }
            switch parts[0] {
            case "tty" where matches("ttys[0-9]{1,5}"): self = .device(value)
            case "iterm" where matches("w[0-9]+t[0-9]+p[0-9]+:[0-9A-Fa-f-]{36}"): self = .iTerm(value)
            case "orca" where matches("[A-Za-z0-9_][A-Za-z0-9_-]{0,99}"): self = .orca(value)
            default: return nil
            }
        }
    }

    /// Paths of app bundles and bundle identifiers, the nearest one first.
    let apps: [String]
    let tab: Tab?
    let folder: String?

    init(apps: [String], tab: Tab? = nil, folder: String? = nil) {
        self.apps = Array(apps.prefix(6))
        self.tab = tab
        self.folder = folder.flatMap { $0.hasPrefix("/") && !$0.contains("\0") ? $0 : nil }
    }
}

/// What the jump needs from the system. Replaced by tests.
@MainActor
protocol AgentJumpSystem {
    /// A running app that has windows, by bundle path or identifier.
    func runningApp(_ reference: String) -> AgentJumpApp?
    func activate(_ app: AgentJumpApp) async -> Bool
    func show(_ tab: AgentOrigin.Tab, in app: AgentJumpApp) async -> AgentJump.TabResult
    func showFolder(_ path: String) async -> Bool
}

struct AgentJumpApp: Equatable {
    let bundleIdentifier: String
    let name: String
    let url: URL
}

@MainActor
final class AgentJump: ObservableObject {
    enum TabResult { case shown, notFound, notAllowed }

    enum Outcome: Equatable {
        case tab
        case app(String)
        /// The person does not let Kinti control that app.
        case notAllowed(String)
        case folder
        case unknown

        /// nil when there is nothing to explain.
        var message: String? {
            switch self {
            case .tab: nil
            case .app(let name): String(localized: "\(name) is in front. It does not say which tab this is in.", comment: "The placeholder is the name of an app")
            case .notAllowed(let name): String(localized: "To show the tab, allow Kinti to control \(name) in System Settings, Privacy, Automation.", comment: "The placeholder is the name of an app")
            case .folder: String(localized: "Its app is not open or not known. This is its folder.")
            case .unknown: String(localized: "Where it runs is not known.")
            }
        }
    }

    static let shared = AgentJump(system: LiveAgentJumpSystem())
    static let messageDuration: Duration = .seconds(7)

    /// What to say about the last jump, for a moment.
    @Published private(set) var message: String?

    private let system: any AgentJumpSystem
    private var messageTask: Task<Void, Never>?

    init(system: any AgentJumpSystem) { self.system = system }

    @discardableResult
    func go(to activity: AgentActivity) async -> Outcome {
        let outcome = await jump(to: activity.origin)
        say(outcome.message)
        return outcome
    }

    private func jump(to origin: AgentOrigin?) async -> Outcome {
        guard let origin else { return .unknown }
        // The nearest one with windows: helpers and command line tools that
        // come as an app are not where anybody works.
        if let app = origin.apps.lazy.compactMap({ self.system.runningApp($0) }).first, await system.activate(app) {
            guard let tab = origin.tab, tab.bundleIdentifier == app.bundleIdentifier else { return .app(app.name) }
            switch await system.show(tab, in: app) {
            case .shown: return .tab
            case .notFound: return .app(app.name)
            case .notAllowed: return .notAllowed(app.name)
            }
        }
        if let folder = origin.folder, await system.showFolder(folder) { return .folder }
        return .unknown
    }

    private func say(_ text: String?) {
        messageTask?.cancel()
        message = text
        guard let text else { return }
        NotchAnnouncement.post(text)
        messageTask = Task { [weak self] in
            try? await Task.sleep(for: Self.messageDuration)
            guard !Task.isCancelled else { return }
            self?.message = nil
        }
    }
}

// MARK: - System

@MainActor
struct LiveAgentJumpSystem: AgentJumpSystem {
    func runningApp(_ reference: String) -> AgentJumpApp? {
        let path = reference.hasPrefix("/") ? URL(fileURLWithPath: reference).resolvingSymlinksInPath().path : nil
        return NSWorkspace.shared.runningApplications.lazy
            .filter { $0.activationPolicy == .regular && !$0.isTerminated }
            .first { app in
                if let path { return app.bundleURL?.resolvingSymlinksInPath().path == path }
                return app.bundleIdentifier == reference
            }
            .flatMap { app in
                guard let identifier = app.bundleIdentifier, let url = app.bundleURL else { return nil }
                return AgentJumpApp(bundleIdentifier: identifier, name: app.localizedName ?? url.deletingPathExtension().lastPathComponent, url: url)
            }
    }

    /// Kinti is never the active app, and macOS ignores `activate` from one
    /// that is not. Opening an app that runs brings it to the front.
    func activate(_ app: AgentJumpApp) async -> Bool {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.addsToRecentItems = false
        return (try? await NSWorkspace.shared.openApplication(at: app.url, configuration: configuration)) != nil
    }

    func show(_ tab: AgentOrigin.Tab, in app: AgentJumpApp) async -> AgentJump.TabResult {
        switch tab {
        case .device(let device): return await showTerminalTab(device)
        case .iTerm(let session):
            // Documented by iTerm2; versions before 3.5 open a window instead.
            guard let version = Bundle(url: app.url)?.infoDictionary?["CFBundleShortVersionString"] as? String,
                  version.compare("3.5", options: .numeric) != .orderedAscending,
                  let url = Self.revealURL(session: session) else { return .notFound }
            return NSWorkspace.shared.open(url) ? .shown : .notFound
        case .orca(let handle):
            return await XPCHelperClient.shared.showOrcaTerminal(handle) ? .shown : .notFound
        }
    }

    nonisolated static func revealURL(session: String) -> URL? {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-")
        return session.addingPercentEncoding(withAllowedCharacters: allowed).flatMap { URL(string: "iterm2:reveal?sessionid=\($0)") }
    }

    func showFolder(_ path: String) async -> Bool { await XPCHelperClient.shared.showFolder(path) }

    /// macOS asks for permission the first time this runs, and only then.
    private func showTerminalTab(_ device: String) async -> AgentJump.TabResult {
        do {
            let found = try await AppleScriptHelper.execute(Self.terminalScript(device: device))
            return found?.booleanValue == true ? .shown : .notFound
        } catch {
            let code = (error as NSError).userInfo[NSAppleScript.errorNumber] as? Int
            return code == Int(errAEEventNotPermitted) ? .notAllowed : .notFound
        }
    }

    /// - Parameter device: Already checked to be `ttys` and digits.
    nonisolated static func terminalScript(device: String) -> String {
        """
        tell application "Terminal"
            repeat with candidate in windows
                try
                    repeat with entry in tabs of candidate
                        if tty of entry is "/dev/\(device)" then
                            set selected of entry to true
                            set miniaturized of candidate to false
                            set index of candidate to 1
                            return true
                        end if
                    end repeat
                end try
            end repeat
            return false
        end tell
        """
    }
}

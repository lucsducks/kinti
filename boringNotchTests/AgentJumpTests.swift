//
//  AgentJumpTests.swift
//  boringNotchTests
//
//  Going back to where an agent runs. Nothing is opened here: the system is
//  replaced by one that only takes notes.
//

import XCTest
@testable import boringNotch

@MainActor
final class AgentJumpTests: XCTestCase {
    private final class System: AgentJumpSystem {
        var running: [String: AgentJumpApp] = [:]
        var tabResult = AgentJump.TabResult.shown
        var hasFolder = true
        var log: [String] = []

        func runningApp(_ reference: String) -> AgentJumpApp? { running[reference] }
        func activate(_ app: AgentJumpApp) async -> Bool { log.append("activate \(app.name)"); return true }
        func show(_ tab: AgentOrigin.Tab, in app: AgentJumpApp) async -> AgentJump.TabResult { log.append("tab \(app.name)"); return tabResult }
        func showFolder(_ path: String) async -> Bool { log.append("folder \(path)"); return hasFolder }
    }

    private let terminal = AgentJumpApp(bundleIdentifier: "com.apple.Terminal", name: "Terminal", url: URL(fileURLWithPath: "/T.app"))
    private let editor = AgentJumpApp(bundleIdentifier: "com.example.editor", name: "Editor", url: URL(fileURLWithPath: "/E.app"))

    private func activity(_ origin: AgentOrigin?) -> AgentActivity {
        AgentActivity(id: "a", source: "codex", project: "demo", state: .waiting, updatedAt: .now, origin: origin)
    }

    private func go(_ origin: AgentOrigin?, _ system: System) async -> (AgentJump.Outcome, String?) {
        let jump = AgentJump(system: system)
        let outcome = await jump.go(to: activity(origin))
        return (outcome, jump.message)
    }

    func testShowsTheTabWhenItsAppCan() async {
        let system = System()
        system.running = ["/T.app": terminal]
        let (outcome, message) = await go(AgentOrigin(apps: ["/T.app"], tab: .device("ttys003"), folder: "/p"), system)
        XCTAssertEqual(outcome, .tab)
        XCTAssertNil(message)
        XCTAssertEqual(system.log, ["activate Terminal", "tab Terminal"])
    }

    func testSaysSoWhenOnlyTheAppIsKnown() async {
        let system = System()
        system.running = ["/E.app": editor, "/T.app": terminal]
        // The tab belongs to Terminal, but the session runs in the editor.
        var (outcome, message) = await go(AgentOrigin(apps: ["/E.app", "/T.app"], tab: .device("ttys003")), system)
        XCTAssertEqual(outcome, .app("Editor"))
        XCTAssertNotNil(message)
        XCTAssertEqual(system.log, ["activate Editor"])

        system.tabResult = .notFound
        (outcome, message) = await go(AgentOrigin(apps: ["/T.app"], tab: .device("ttys003")), system)
        XCTAssertEqual(outcome, .app("Terminal"))
        system.tabResult = .notAllowed
        (outcome, message) = await go(AgentOrigin(apps: ["/T.app"], tab: .device("ttys003")), system)
        XCTAssertEqual(outcome, .notAllowed("Terminal"))
        XCTAssertNotNil(message)
    }

    func testSkipsWhatHasNoWindowsAndFallsBackToTheFolder() async {
        let system = System()
        system.running = ["com.apple.Terminal": terminal]
        var (outcome, message) = await go(AgentOrigin(apps: ["/helper.app", "com.apple.Terminal"], tab: .device("ttys1")), system)
        XCTAssertEqual(outcome, .tab)
        system.running = [:]
        system.log = []
        (outcome, message) = await go(AgentOrigin(apps: ["/T.app"], folder: "/p"), system)
        XCTAssertEqual(outcome, .folder)
        XCTAssertNotNil(message)
        XCTAssertEqual(system.log, ["folder /p"])
        system.hasFolder = false
        (outcome, _) = await go(AgentOrigin(apps: [], folder: "/gone"), system)
        XCTAssertEqual(outcome, .unknown)
        (outcome, message) = await go(nil, system)
        XCTAssertEqual(outcome, .unknown)
        XCTAssertNotNil(message)
    }

    func testOnlyWellFormedTabsAreAccepted() {
        XCTAssertEqual(AgentOrigin.Tab("tty:ttys012"), .device("ttys012"))
        XCTAssertEqual(AgentOrigin.Tab("orca:term_a-1"), .orca("term_a-1"))
        let session = "w0t1p0:0F2C1A34-1111-2222-3333-444455556666"
        XCTAssertEqual(AgentOrigin.Tab("iterm:" + session), .iTerm(session))
        for text in ["", "tty:", "tty:ttys1\" then do shell script \"x", "tty:console", "orca:--help", "orca:a b", "iterm:x", "other:1", "tty:ttys1\n"] {
            XCTAssertNil(AgentOrigin.Tab(text), text)
        }
        XCTAssertNil(AgentOrigin(apps: [], folder: "relative").folder)
        XCTAssertEqual(
            LiveAgentJumpSystem.revealURL(session: session)?.absoluteString,
            "iterm2:reveal?sessionid=w0t1p0%3A0F2C1A34-1111-2222-3333-444455556666"
        )
    }

    func testRecordsCarryTheOriginAndWorkWithoutIt() throws {
        let with = #"{"v":1,"source":"codex","project":"p","state":"done","updatedAt":1,"origin":{"apps":["/T.app"],"tab":"tty:ttys3","folder":"/x/p"}}"#
        let without = #"{"v":1,"source":"codex","project":"p","state":"done","updatedAt":1}"#
        let origin = AgentActivityFeed.parse(Data(with.utf8), id: "a")?.origin
        XCTAssertEqual(origin, AgentOrigin(apps: ["/T.app"], tab: .device("ttys3"), folder: "/x/p"))
        let plain = try XCTUnwrap(AgentActivityFeed.parse(Data(without.utf8), id: "a"))
        XCTAssertNil(plain.origin)
    }

    /// Compiled, not run: running it would ask to control Terminal.
    func testTheTerminalScriptIsValid() throws {
        let script = try XCTUnwrap(NSAppleScript(source: LiveAgentJumpSystem.terminalScript(device: "ttys003")))
        var error: NSDictionary?
        XCTAssertTrue(script.compileAndReturnError(&error), "\(error ?? [:])")
    }
}

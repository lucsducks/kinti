//
//  ProviderRenderingTests.swift
//  boringNotchTests
//
//  Draws the page and the notch with made-up providers, without opening a
//  window on screen. TEST_RUNNER_KINTI_SNAPSHOTS=1 keeps the pictures.
//

import Defaults
import SwiftUI
import XCTest
@testable import boringNotch

@MainActor
final class ProviderRenderingTests: XCTestCase {
    private var restore: [() -> Void] = []

    private func set<T>(_ key: Defaults.Key<T>, _ value: T) {
        let previous = Defaults[key]
        restore.append { Defaults[key] = previous }
        Defaults[key] = value
    }

    override func setUp() async throws {
        MusicManager.shared.destroy()
        let coordinator = BoringViewCoordinator.shared
        let firstLaunch = coordinator.firstLaunch
        restore.append {
            coordinator.firstLaunch = firstLaunch
            coordinator.currentView = .home
            AgentActivityFeedMonitor.shared.apply([])
            AgentActivityFeedMonitor.shared.dismissNotice()
        }
        coordinator.firstLaunch = false
        coordinator.helloAnimationRunning = false
        set(.agentActivityFeedEnabled, true)
        set(.agentNoticesEnabled, false)
        set(.boringShelf, true)
        set(.systemStatsEnabled, true)
        set(.showCalendar, false)
        set(.compactMode, false)
        set(.enableShadow, false)
        set(.lightingEffect, false)
        set(.agentLimitsVisible, true)
        set(.agentProviderOrder, [])
        set(.agentPinnedLimit, nil)
        set(.agentProviderPreferences, [:])
        set(.showMicrophoneButton, false)
    }

    override func tearDown() async throws {
        restore.reversed().forEach { $0() }
        restore = []
    }

    private static let sources = [
        "claude", "codex", "gemini", "copilot", "openrouter", "cursor", "factory", "zai", "kiro", "brand-new",
    ]

    private func items(_ count: Int) -> [FeedItem] {
        let states: [AgentActivityState] = [.running, .waiting, .done, .running, .error]
        var items: [FeedItem] = []
        for (index, source) in Self.sources.prefix(count).enumerated() {
            if source == "openrouter" {
                items.append(.balance(BalanceReading(
                    id: "limits-openrouter-balance", source: source, label: "Credits", remaining: 12.4, unit: "USD", updatedAt: .now
                )))
                continue
            }
            let age: TimeInterval = source == "copilot" ? 3 * 86_400 : 240
            for (offset, label) in ["Session", "Weekly"].enumerated() {
                items.append(.quota(QuotaReading(
                    id: "limits-\(source)-\(label)", source: source, label: label,
                    usedPercent: Double((index * 23 + offset * 31 + 18) % 97),
                    resetsAt: Date(timeIntervalSinceNow: offset == 0 ? 7_500 : 300_000), updatedAt: Date(timeIntervalSinceNow: -age)
                )))
            }
            if index < 6 {
                items.append(.activity(AgentActivity(
                    id: "\(source)-1", source: source, project: ["tienda-web", "app-notas", "api-pagos", "panel", "x", "sitio"][index],
                    state: states[index % states.count], updatedAt: Date(timeIntervalSinceNow: -Double(index + 1) * 130)
                )))
            }
        }
        return items
    }

    private func showEverything() {
        Defaults[.agentProviderPreferences] = Dictionary(
            uniqueKeysWithValues: Self.sources.map { ($0, AgentProviderPreference(limit: true)) }
        )
    }

    @discardableResult
    private func draw(_ name: String, _ view: some View, size: CGSize, background: NSColor, scheme: NSAppearance.Name = .darkAqua) async throws -> NSBitmapImageRep {
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: scheme)
        window.backgroundColor = background
        window.contentView = host
        for _ in 0..<2 {
            host.layoutSubtreeIfNeeded()
            try? await Task.sleep(for: .milliseconds(300))
        }
        host.layoutSubtreeIfNeeded()
        let rep = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        rep.size = size
        host.cacheDisplay(in: host.bounds, to: rep)
        window.contentView = nil
        guard ProcessInfo.processInfo.environment["KINTI_SNAPSHOTS"] != nil else { return rep }
        let picture = NSImage(size: size, flipped: false) { rect in
            background.setFill()
            rect.fill()
            rep.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
            return true
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("kinti-snapshots", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let tiff = try XCTUnwrap(picture.tiffRepresentation), png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
        try XCTUnwrap(png).write(to: folder.appendingPathComponent("\(name).png"))
        return rep
    }

    private func drawNotch(_ name: String, open: Bool = true, microphone: MicrophoneMute? = nil) async throws -> NSBitmapImageRep {
        let model = BoringViewModel(camera: CameraModel())
        model.hideOnClosed = false
        if open { XCTAssertTrue(model.open()) }
        model.closedNotchSize = CGSize(width: 189, height: 33)
        let view = ContentView().microphoneIndicator(microphone ?? .shared).environmentObject(model)
        return try await draw(name, view, size: windowSize, background: NSColor(red: 0.4, green: 0.48, blue: 0.56, alpha: 1))
    }

    func testAgentsTabWithOneFourAndTenProviders() async throws {
        showEverything()
        BoringViewCoordinator.shared.currentView = .agents
        for count in [1, 4, 10] {
            AgentActivityFeedMonitor.shared.apply(items(count))
            _ = try await drawNotch("agentes-\(count)")
        }
        // The whole list, which scrolls in the notch.
        let monitor = AgentActivityFeedMonitor.shared
        let list = AgentLimitsList(quotas: monitor.quotas, balances: monitor.balances, now: .now).padding(12)
        try await draw("limites-10", list, size: CGSize(width: 239, height: 620), background: .black)
        set(.agentLimitsVisible, false)
        monitor.apply(items(4))
        XCTAssertTrue(monitor.quotas.isEmpty)
        _ = try await drawNotch("agentes-sin-limites")
    }

    func testHome() async throws {
        showEverything()
        BoringViewCoordinator.shared.currentView = .home
        AgentActivityFeedMonitor.shared.apply(items(4))
        _ = try await drawNotch("inicio")
        Defaults[.agentPinnedLimit] = "limits-claude-Session"
        AgentActivityFeedMonitor.shared.apply(items(4))
        XCTAssertEqual(AgentActivityFeedMonitor.shared.homeQuota?.id, "limits-claude-Session")
    }

    func testMutedMicrophone() async throws {
        final class Silent: InputDevices {
            var onChange: (() -> Void)?
            var muted = false
            var defaultDevice: String? { "test" }
            func start() {}
            func exists(_ device: String) -> Bool { true }
            func isMuted(_ device: String) -> Bool? { muted }
            func setMuted(_ muted: Bool, _ device: String) -> Bool { self.muted = muted; return true }
            func level(of device: String) -> Double? { nil }
            func setLevel(_ level: Double, _ device: String) -> Bool { false }
        }
        let microphone = MicrophoneMute(devices: Silent(), load: { [:] }, save: { _ in })
        microphone.start()
        let before = try await drawNotch("microfono-activo", open: false, microphone: microphone)
        microphone.toggle()
        let after = try await drawNotch("microfono-silenciado", open: false, microphone: microphone)
        let x = before.pixelsWide / 2 + 20, y = 2 * (33 + 10)
        XCTAssertEqual(before.colorAt(x: x, y: y)?.alphaComponent ?? 0, 0, accuracy: 0.01)
        XCTAssertGreaterThan(after.colorAt(x: x, y: y)?.redComponent ?? 0, 0.8)
        let buttons = HStack { MicrophoneButton(microphone: microphone) }.padding()
        try await draw("microfono-boton", buttons, size: CGSize(width: 70, height: 60), background: .black)
    }

    func testWhatToShowPage() async throws {
        Defaults[.agentProviderPreferences] = ["gemini": AgentProviderPreference(limit: true), "copilot": AgentProviderPreference(limit: true, notices: false)]
        AgentActivityFeedMonitor.shared.apply(items(4))
        let bar = [("codex", true), ("claude", true), ("gemini", true), ("copilot", true), ("openrouter", true), ("mistral", false)]
            .map { CodexBarProvider(id: $0.0, name: AgentProviderCatalog.name(for: $0.0), isOn: $0.1) }
        let size = CGSize(width: 560, height: 1_620)
        try await draw("que-mostrar", WhatToShowSettingsView(codexBar: bar), size: size, background: .windowBackgroundColor)
        try await draw("que-mostrar-claro", WhatToShowSettingsView(codexBar: bar), size: size, background: .white, scheme: .aqua)
    }
}

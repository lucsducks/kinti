//
//  NotchRenderingTests.swift
//  boringNotchTests
//
//  Draws the whole notch offscreen with made-up data. Checks that it is as
//  wide as the area that reacts to the pointer is meant to be.
//
//  With KINTI_SNAPSHOTS set (TEST_RUNNER_KINTI_SNAPSHOTS=1 for xcodebuild) it
//  also writes PNG files to the app's temporary folder, to look at the result
//  without opening the app.
//

import AppKit
import Defaults
import Metal
import QuartzCore
import SwiftUI
import XCTest

@testable import boringNotch

@MainActor
final class NotchRenderingTests: XCTestCase {
    /// A 14-inch display unless a test says otherwise.
    private var notch = CGSize(width: 189, height: 33)
    private var restore: [() -> Void] = []

    private func set<T>(_ key: Defaults.Key<T>, _ value: T) {
        let previous = Defaults[key]
        restore.append { Defaults[key] = previous }
        Defaults[key] = value
    }

    override func setUp() async throws {
        let coordinator = BoringViewCoordinator.shared
        let firstLaunch = coordinator.firstLaunch
        restore.append {
            coordinator.firstLaunch = firstLaunch
            coordinator.currentView = .home
            AgentActivityFeedMonitor.shared.apply([])
            AgentActivityFeedMonitor.shared.dismissNotice()
        }
        // Whatever plays on this Mac must not get into the pictures.
        MusicManager.shared.destroy()
        coordinator.firstLaunch = false
        coordinator.helloAnimationRunning = false
        set(.agentActivityFeedEnabled, true)
        set(.agentNoticesEnabled, true)
        set(.agentApprovalsEnabled, true)
        set(.agentQuotaWarningPercent, 80)
        set(.boringShelf, true)
        set(.systemStatsEnabled, true)
        set(.showCalendar, true)
        set(.hidePlayerWhenAppClosed, false)
        set(.compactMode, false)
        set(.enableShadow, false)
        // Drawing offscreen leaves the blur out, and with it the point of this.
        set(.lightingEffect, false)
        AgentActivityFeedMonitor.shared.apply([])
    }

    override func tearDown() async throws {
        restore.reversed().forEach { $0() }
        restore = []
    }

    // MARK: - Data

    private func activity(_ project: String, _ state: AgentActivityState, minutes: Double, source: String = "claude-code") -> FeedItem {
        .activity(AgentActivity(
            id: "\(source)-\(project)", source: source, project: project, state: state,
            updatedAt: Date(timeIntervalSinceNow: -minutes * 60 - 1)
        ))
    }

    private func quota(_ source: String, _ label: String, _ used: Double, hours: Double) -> FeedItem {
        .quota(QuotaReading(
            id: "\(source)-\(label)", source: source, label: label, usedPercent: used,
            resetsAt: Date(timeIntervalSinceNow: hours * 3_600 + 60), updatedAt: .now
        ))
    }

    // Codex only reports finished turns.
    private var agents: [FeedItem] {
        [
            activity("tienda-web", .waiting, minutes: 2),
            activity("app-notas", .running, minutes: 4),
            activity("wt-registro", .done, minutes: 5, source: "codex"),
            activity("api-pagos#12", .error, minutes: 8, source: "github"),
            activity("panel-ventas", .running, minutes: 74)
        ]
    }

    private var quotas: [FeedItem] {
        [quota("claude", "Session", 41, hours: 2), quota("claude", "Weekly", 64, hours: 70), quota("codex", "Weekly", 72, hours: 120)]
    }

    private func playMusic() {
        let music = MusicManager.shared
        music.songTitle = "Vuelo corto"
        music.artistName = "Los Colibríes"
        music.songDuration = 212
        music.elapsedTime = 80
        music.isPlayerIdle = false
        music.isPlaying = true
        music.playbackRate = 0
        music.usingAppIconForArtwork = true
        music.avgColor = .systemPink
        music.albumArt = NSImage(size: NSSize(width: 200, height: 200), flipped: false) { rect in
            NSGradient(colors: [.systemOrange, .systemPink, .systemIndigo])?.draw(in: rect, angle: -60)
            return true
        }
    }

    private func stopMusic() {
        MusicManager.shared.isPlaying = false
        MusicManager.shared.isPlayerIdle = true
        MusicManager.shared.songTitle = ""
        MusicManager.shared.artistName = ""
    }

    private var events: [EventModel] {
        let calendar = CalendarModel(id: "c", account: "a", title: "Trabajo", color: .systemTeal, isSubscribed: false, isReminder: false)
        func event(_ title: String, in minutes: Double) -> EventModel {
            EventModel(
                id: title, start: Date(timeIntervalSinceNow: minutes * 60 + 5), end: Date(timeIntervalSinceNow: minutes * 60 + 3_605),
                title: title, location: nil, notes: nil, url: nil, isAllDay: false, type: .event(.accepted), calendar: calendar,
                participants: [], timeZone: nil, hasRecurrenceRules: false, priority: nil, meetingLink: nil
            )
        }
        return [event("Reunión de equipo", in: 40), event("Revisar propuesta", in: 130)]
    }

    // MARK: - Drawing

    private func makeModel(open: Bool) -> BoringViewModel {
        let model = BoringViewModel(camera: CameraModel())
        model.hideOnClosed = false
        if open { XCTAssertTrue(model.open()) }
        model.closedNotchSize = notch
        return model
    }

    /// Lets tasks and layout settle, without waiting for the user interface.
    private func settle(_ view: NSView, for duration: Duration = .milliseconds(350)) async {
        view.layoutSubtreeIfNeeded()
        try? await Task.sleep(for: duration)
        view.layoutSubtreeIfNeeded()
    }

    @discardableResult
    private func draw(_ name: String, open: Bool, events: [EventModel] = [], overlay: AnyView? = nil) async throws -> NSBitmapImageRep {
        let host = NSHostingView(rootView: ContentView().overlay(alignment: .top) { overlay }.environmentObject(makeModel(open: open)))
        // Never ordered in. Without a window, scroll views do not lay out.
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: windowSize), styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = .clear
        window.isOpaque = false
        host.wantsLayer = true
        window.contentView = host
        await settle(host)
        if open {
            // The calendar reads the real, here empty one when it appears.
            CalendarManager.shared.events = events
            await settle(host)
        }

        let rep = try await composite(host)
        try save(rep, as: name)
        window.contentView = nil
        return rep
    }

    /// Draws the layers the way they get on screen. `cacheDisplay` loses the
    /// tint of symbols, and some symbols altogether.
    private func composite(_ host: NSView) async throws -> NSBitmapImageRep {
        let width = Int(host.bounds.width) * 2, height = Int(host.bounds.height) * 2
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        #if arch(arm64)
        descriptor.storageMode = .shared
        #else
        descriptor.storageMode = .managed
        #endif
        let texture = try XCTUnwrap(device.makeTexture(descriptor: descriptor))
        let layer = try XCTUnwrap(host.layer)
        let root = CALayer()
        root.frame = CGRect(x: 0, y: 0, width: width, height: height)
        layer.removeFromSuperlayer()
        root.addSublayer(layer)
        layer.anchorPoint = .zero
        // Upside down, for textures start at the top.
        layer.position = CGPoint(x: 0, y: height)
        layer.transform = CATransform3DMakeScale(2, -2, 1)
        let queue = try XCTUnwrap(device.makeCommandQueue())
        let renderer = CARenderer(mtlTexture: texture, options: [kCARendererMetalCommandQueue: queue])
        renderer.layer = root
        renderer.bounds = root.frame
        CATransaction.flush()
        renderer.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil)
        renderer.addUpdate(renderer.bounds)
        renderer.render()
        renderer.endFrame()
        let buffer = try XCTUnwrap(queue.makeCommandBuffer())
        #if !arch(arm64)
        let blit = try XCTUnwrap(buffer.makeBlitCommandEncoder())
        blit.synchronize(resource: texture)
        blit.endEncoding()
        #endif
        buffer.commit()
        await buffer.completed()

        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        texture.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        let image = try XCTUnwrap(CGContext(
            data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        )?.makeImage())
        return NSBitmapImageRep(cgImage: image)
    }

    /// On a backdrop, so that the black shape can be told from the outside.
    private func save(_ rep: NSBitmapImageRep, as name: String) throws {
        guard ProcessInfo.processInfo.environment["KINTI_SNAPSHOTS"] != nil else { return }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("kinti-snapshots", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let picture = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: rep.pixelsWide, pixelsHigh: rep.pixelsHigh, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        )
        guard let picture, let context = NSGraphicsContext(bitmapImageRep: picture) else { return XCTFail("no picture") }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        let bounds = NSRect(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh)
        NSGradient(starting: NSColor(red: 0.49, green: 0.53, blue: 0.53, alpha: 1), ending: NSColor(red: 0.34, green: 0.44, blue: 0.6, alpha: 1))?
            .draw(in: bounds, angle: 0)
        rep.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
        NSGraphicsContext.restoreGraphicsState()
        try XCTUnwrap(picture.representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent("\(name).png"))
    }

    /// Width of what is drawn in a row of pixels, in points.
    private func drawnWidth(_ rep: NSBitmapImageRep, y: Int) -> CGFloat {
        let opaque = (0..<rep.pixelsWide).filter { (rep.colorAt(x: $0, y: y)?.alphaComponent ?? 0) > 0.5 }
        guard let first = opaque.first, let last = opaque.last else { return 0 }
        return CGFloat(last - first + 1) / 2
    }

    /// Width of the whole shape. Its upper corners curve outwards, so it is
    /// measured below them.
    private func shapeWidth(_ rep: NSBitmapImageRep, open: Bool = false) -> CGFloat {
        let corner = open ? cornerRadiusInsets.opened.top : cornerRadiusInsets.closed.top * notch.height / 38
        return drawnWidth(rep, y: open ? 60 : Int(corner) * 2 + 4) + 2 * corner
    }

    // MARK: - Closed

    func testClosedPillIsAsWideAsPlanned() async throws {
        stopMusic()
        let monitor = AgentActivityFeedMonitor.shared
        monitor.apply([activity("wt-registro", .done, minutes: 0)])
        monitor.dismissNotice()
        let single = try await draw("cerrado", open: false)
        XCTAssertEqual(shapeWidth(single), 257, accuracy: 2)

        monitor.apply([activity("tienda-web", .waiting, minutes: 1), activity("app-notas", .waiting, minutes: 3)])
        monitor.dismissNotice()
        let several = try await draw("varios", open: false)
        XCTAssertEqual(shapeWidth(several), 257, accuracy: 2)

        monitor.apply([quota("codex", "Weekly", 86, hours: 30)])
        monitor.dismissNotice()
        let limit = try await draw("limite", open: false)
        XCTAssertEqual(shapeWidth(limit), 257, accuracy: 2)
    }

    /// Displays without a notch, scaled ones, and menu bars of other heights.
    func testClosedPillAndNoticeFitOtherDisplays() async throws {
        stopMusic()
        let monitor = AgentActivityFeedMonitor.shared
        for size in [CGSize(width: 185, height: 15), CGSize(width: 185, height: 24), CGSize(width: 185, height: 30),
                     CGSize(width: 209, height: 38), CGSize(width: 260, height: 43)] {
            notch = size
            let name = "\(Int(size.width))x\(Int(size.height))"
            monitor.apply([activity(name, .running, minutes: 1)])
            monitor.dismissNotice()
            monitor.apply([activity(name, .done, minutes: 0)])
            let shown = try await shownNotice()
            let notice = try XCTUnwrap(shown)
            let pillWidth = size.width + 68
            let withNotice = try await draw("pantalla-\(name)-aviso", open: false)
            XCTAssertEqual(
                shapeWidth(withNotice), AgentNoticeMetrics.width(for: AgentNoticeText(notice), pillWidth: pillWidth), accuracy: 2, name
            )
            monitor.dismissNotice()
            let closed = try await draw("pantalla-\(name)", open: false)
            XCTAssertEqual(shapeWidth(closed), pillWidth, accuracy: 2, name)
            XCTAssertEqual(drawnWidth(closed, y: Int(size.height) * 2 + 4), 0, name)
        }
    }

    func testNoticeIsAsWideAsPlanned() async throws {
        stopMusic()
        let monitor = AgentActivityFeedMonitor.shared
        monitor.apply([activity("wt-registro", .running, minutes: 1)])
        monitor.apply([activity("wt-registro", .done, minutes: 0)])
        let shown = try await shownNotice()
        let notice = try XCTUnwrap(shown)
        let expected = AgentNoticeMetrics.width(for: AgentNoticeText(notice), pillWidth: 257)
        let rep = try await draw("aviso", open: false)
        XCTAssertEqual(shapeWidth(rep), expected, accuracy: 2)
        // The row is there, and nothing is drawn below it.
        XCTAssertGreaterThan(drawnWidth(rep, y: 2 * 50), 200)
        XCTAssertEqual(drawnWidth(rep, y: 2 * (33 + 32 + 4)), 0)

        monitor.apply([
            activity("wt-registro", .done, minutes: 0), activity("panel-ventas", .waiting, minutes: 0),
            activity("kinti-mejoras-original", .done, minutes: 0, source: "codex")
        ])
        try await draw("aviso-agrupado", open: false)
    }

    private func shownNotice() async throws -> AgentNotice? {
        for _ in 0..<20 where AgentActivityFeedMonitor.shared.notice == nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        return AgentActivityFeedMonitor.shared.notice
    }

    // MARK: - Cards

    func testMeetingNoticeIsAsLargeAsPlanned() async throws {
        stopMusic()
        let link = MeetingLink(url: try XCTUnwrap(URL(string: "https://meet.google.com/abc-defg-hij")), provider: .googleMeet)
        let event = EventModel(
            id: "junta", start: Date(timeIntervalSinceNow: 119), end: Date(timeIntervalSinceNow: 3_600), title: "Revisión semanal del equipo",
            location: nil, notes: nil, url: nil, isAllDay: false, type: .event(.accepted),
            calendar: CalendarModel(id: "c", account: "a", title: "Trabajo", color: .systemTeal, isSubscribed: false, isReminder: false),
            participants: [], timeZone: nil, hasRecurrenceRules: false, priority: nil, meetingLink: link
        )
        let notice = MeetingNotice(event, link: link)
        MeetingNotifier.shared.present(notice)
        restore.append { MeetingNotifier.shared.present(nil) }
        for size in [notch, CGSize(width: 185, height: 24)] {
            notch = size
            let rep = try await draw(size.height == 24 ? "reunion-sin-notch" : "reunion", open: false)
            let planned = NotchCard.meeting(notice).size(closedHeight: size.height)
            XCTAssertEqual(drawnWidth(rep, y: 2 * 20) + 2 * NotchCard.radii.top, planned.width, accuracy: 2)
            XCTAssertGreaterThan(drawnWidth(rep, y: 2 * Int(planned.height) - 8), 200)
            XCTAssertEqual(drawnWidth(rep, y: 2 * Int(planned.height) + 4), 0)
        }
    }

    func testCountdownDraws() async throws {
        stopMusic()
        set(.countdownSound, false)
        set(.secondActivityBubble, true)
        let center = CountdownCenter.shared
        center.cancelAll()
        restore.append { center.cancelAll() }

        let timer = center.add(.timer, end: Date(timeIntervalSinceNow: 14 * 60 + 38))
        let alone = try await draw("temporizador", open: false)
        XCTAssertEqual(shapeWidth(alone), 189 - 4 + 2 * timer.pillSideWidth, accuracy: 2)

        AgentActivityFeedMonitor.shared.apply([activity("tienda-web", .waiting, minutes: 1)])
        AgentActivityFeedMonitor.shared.dismissNotice()
        let bubble = try await draw("burbuja", open: false)
        let gap = NotchBubbleMetrics.gap
        XCTAssertEqual(rightEdge(bubble), (windowSize.width + 257) / 2 + gap + timer.bubbleWidth, accuracy: 2)
        AgentActivityFeedMonitor.shared.apply([])
        playMusic()
        try await draw("burbuja-musica", open: false)
        stopMusic()

        BoringViewCoordinator.shared.currentView = .timer
        center.add(.alarm, title: nil, end: Date(timeIntervalSinceNow: 5_400))
        center.add(.reminder, title: "Llamar al contador", end: Date(timeIntervalSinceNow: 3_100))
        try await draw("temporizadores", open: true)
        center.cancelAll()
        try await draw("temporizadores-vacio", open: true)
        BoringViewCoordinator.shared.currentView = .home

        center.add(.timer, end: Date(timeIntervalSinceNow: -1))
        let over = try await draw("temporizador-terminado", open: false)
        XCTAssertEqual(drawnWidth(over, y: 2 * 20) + 2 * NotchCard.radii.top, 400, accuracy: 2)
        center.cancelAll()
        center.add(.reminder, title: "Llamar al contador", end: Date(timeIntervalSinceNow: -12 * 60))
        try await draw("temporizador-tarde", open: false)
    }

    func testNotesDraw() async throws {
        stopMusic()
        let store = NotesStore.shared
        store.load()
        store.notes.forEach { store.delete($0.id) }
        restore.append { store.notes.forEach { store.delete($0.id) } }
        store.undoDelete()
        store.notes.forEach { store.delete($0.id) }
        BoringViewCoordinator.shared.currentView = .notes
        for text in ["Preguntar por el horario del local", "Ideas para el nombre: Brisa, Nube, Marea", "Clave del wifi: pedirla en recepción",
                     "Llevar el cargador y los audífonos al viaje, y no olvidar el pasaporte ni las llaves de la casa", "Comprar café"] {
            XCTAssertTrue(store.add(text))
        }
        try await draw("notas", open: true)
        store.delete(store.notes[0].id)
        try await draw("notas-borrada", open: true)
        store.notes.forEach { store.delete($0.id) }
        try await draw("notas-vacia", open: true)
        BoringViewCoordinator.shared.currentView = .home

        let controller = QuickNoteController.shared
        restore.append { controller.text = ""; controller.cancel() }
        for (name, text) in [("nota-rapida-vacia", ""), ("nota-rapida", "alarma a las 3:30 pm"), ("nota-rapida-temporizador", "temporizador 10 min"),
                             ("nota-rapida-texto", "Preguntar por el horario del local antes del viernes, y si abren también los feriados")] {
            controller.begin()
            controller.text = text
            let field = QuickNoteController.panelFrame(on: CGRect(origin: .zero, size: windowSize), closedHeight: notch.height)
            let rep = try await draw(name, open: false, overlay: AnyView(
                QuickNoteField(controller: controller).frame(width: field.width, height: field.height).padding(.top, notch.height)
            ))
            XCTAssertEqual(drawnWidth(rep, y: 2 * 20) + 2 * NotchCard.radii.top, 460, accuracy: 2)
            controller.text = ""
            controller.cancel()
        }
    }

    func testClipboardDraws() async throws {
        stopMusic()
        let clipboard = ClipboardManager.shared, pasteboard = NSPasteboard(name: .init("com.lucsducks.kinti.tests"))
        set(.clipboardEnabled, true)
        clipboard.update(isOn: true, isLocked: false)
        restore.append { clipboard.update(isOn: false, isLocked: false); pasteboard.releaseGlobally() }
        clipboard.isShown = true
        BoringViewCoordinator.shared.currentView = .notes
        try await draw("portapapeles-vacio", open: true)
        for text in ["Av. Los Pinos 245, piso 3", "npm run build -- --watch", "Hola, Ana:\nte paso el resumen de la reunión.\nSaludos",
                     "https://ejemplo.com/pedidos/1042", "Pedido 1042"] {
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
            clipboard.check()
        }
        XCTAssertEqual(clipboard.items.count, 5)
        try await draw("notas-portapapeles", open: true)
    }

    func testScreenshotOnTheShelfDraws() async throws {
        stopMusic()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let shelf = ShelfStateViewModel.shared, before = shelf.items
        restore.append {
            for item in shelf.items where !before.contains(item) { shelf.remove(item) }
            try? FileManager.default.removeItem(at: folder)
        }
        for (index, color) in [NSColor.systemTeal, .systemIndigo].enumerated() {
            let picture = NSImage(size: CGSize(width: 640, height: 400), flipped: false) { rect in
                NSGradient(starting: color, ending: .white)?.draw(in: rect, angle: 60)
                NSColor.white.setFill()
                NSBezierPath(roundedRect: rect.insetBy(dx: 90, dy: 70), xRadius: 16, yRadius: 16).fill()
                return true
            }
            let png = try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(picture.tiffRepresentation))?.representation(using: .png, properties: [:]))
            let url = folder.appendingPathComponent("Captura de pantalla \(index + 1).png")
            try png.write(to: url)
            shelf.add([ShelfItem(kind: .file(bookmark: try Bookmark(url: url).data))])
        }
        BoringViewCoordinator.shared.currentView = .shelf
        try await draw("bandeja-captura", open: true)
    }

    func testHeadphonesDraw() async throws {
        stopMusic()
        let battery = HeadphoneBattery.shared
        restore.append { battery.stop() }
        for (name, device, levels) in [
            ("audifonos", "AirPods Pro de Ana", ["Left": 82, "Right": 78, "Case": 54]), ("audifonos-poca", "Audífonos", ["Main": 9]),
        ] {
            battery.show(try XCTUnwrap(HeadphoneNotice(name: device, levels: levels)))
            let rep = try await draw(name, open: false)
            // As much on the left as on the right.
            let row = (0..<rep.pixelsWide).filter { (rep.colorAt(x: $0, y: 30)?.alphaComponent ?? 0) > 0.5 }
            let first = try XCTUnwrap(row.first), last = try XCTUnwrap(row.last)
            XCTAssertEqual(first, rep.pixelsWide - 1 - last, accuracy: 4)
            XCTAssertGreaterThan(CGFloat(last - first) / 2, notch.width + 2 * HeadphoneNoticeView.sideWidth - 2)
        }
    }

    /// In points from the left of the picture.
    private func rightEdge(_ rep: NSBitmapImageRep) -> CGFloat {
        let last = (0..<rep.pixelsWide).last { (rep.colorAt(x: $0, y: Int(notch.height))?.alphaComponent ?? 0) > 0.5 }
        return CGFloat((last ?? -1) + 1) / 2
    }

    // MARK: - Open

    func testOpenNotchDraws() async throws {
        let monitor = AgentActivityFeedMonitor.shared
        monitor.apply(agents + quotas)
        playMusic()
        BoringViewCoordinator.shared.currentView = .home
        let home = try await draw("inicio", open: true, events: events)
        XCTAssertEqual(shapeWidth(home, open: true), openNotchSize.width, accuracy: 2)

        set(.showCalendar, false)
        try await draw("inicio-sin-calendario", open: true)
        set(.showCalendar, true)

        monitor.apply([])
        try await draw("inicio-sin-agentes", open: true, events: events)
        monitor.apply(quotas)
        stopMusic()
        try await draw("inicio-sin-actividad", open: true)

        monitor.apply(agents + quotas)
        // The controller is gone, so the music app counts as closed.
        set(.hidePlayerWhenAppClosed, true)
        try await draw("inicio-sin-musica", open: true, events: events)
        set(.showCalendar, false)
        try await draw("inicio-solo-agentes", open: true)

        BoringViewCoordinator.shared.currentView = .agents
        try await draw("agentes", open: true)
        monitor.apply([])
        try await draw("agentes-vacio", open: true)

        BoringViewCoordinator.shared.currentView = .shelf
        try await draw("bandeja-vacia", open: true)
        BoringViewCoordinator.shared.currentView = .stats
        try await draw("sistema", open: true)
        set(.systemStatsEnabled, false)
        try await draw("sin-pestana-sistema", open: true)
        BoringViewCoordinator.shared.currentView = .home
        playMusic()
        set(.hidePlayerWhenAppClosed, false)
        set(.compactMode, true)
        try await draw("compacto", open: true)
    }

    func testPermissionDraws() async throws {
        stopMusic()
        let monitor = AgentActivityFeedMonitor.shared
        func request(_ summary: String) -> FeedItem {
            .approval(ApprovalRequest(
                id: summary.filter(\.isLetter), source: "claude-code", project: "tienda-web", summary: summary,
                expiresAt: Date(timeIntervalSinceNow: 48.5), updatedAt: .now
            ))
        }
        monitor.apply([request("Bash: npm test")])
        try await draw("permiso", open: true)
        monitor.apply([request("Bash: find . -name '*.log' -mtime +7 -not -path './node_modules/*' -print | sort -r"), request("Bash: ls")])
        try await draw("permiso-largo", open: true)
        monitor.dismissNotice()
        let closed = try await draw("permiso-cerrado", open: false)
        XCTAssertEqual(shapeWidth(closed), 257, accuracy: 2)
    }
}

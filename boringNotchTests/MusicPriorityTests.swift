//
//  MusicPriorityTests.swift
//  boringNotchTests
//
//  Made-up apps play one after the other. No real player is touched.
//

import Combine
import Defaults
import XCTest

@testable import boringNotch

private let spotify = MediaAppBundleID.spotify
private let browser = "com.example.browser"

private func playing(
    _ app: String, _ title: String, duration: Double = 200, isPlaying: Bool = true, artwork: String? = nil, at date: Date
) -> PlaybackState {
    PlaybackState(
        bundleIdentifier: app, isPlaying: isPlaying, title: title, artist: app == spotify ? "Los Colibríes" : "", currentTime: 10,
        duration: duration, lastUpdated: date, artwork: artwork.map { Data($0.utf8) }
    )
}

final class MusicPriorityRuleTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private var priority = MusicPriority()

    override func setUp() { priority = MusicPriority() }

    private func system(_ app: String, _ title: String, _ second: Double, duration: Double = 200, isPlaying: Bool = true) {
        priority.systemChanged(playing(app, title, duration: duration, isPlaying: isPlaying, at: start + second), now: start + second)
    }

    private func shown(_ second: Double) -> MusicPriority.Source { priority.choose(now: start + second).source }

    func testAVideoDoesNotTakeThePlaceOfASong() {
        system(spotify, "Vuelo corto", 0)
        XCTAssertEqual(shown(0), .system)
        system(browser, "Video", 10, duration: 5)
        XCTAssertEqual(priority.choose(now: start + 10), .init(source: .music), "nothing to wait for")
        system(browser, "Video", 15, duration: 5, isPlaying: false)
        XCTAssertEqual(shown(15), .music)
        // Not even a long one.
        system(browser, "Película", 20, duration: 6_000)
        XCTAssertEqual(shown(3_000), .music)
        system(spotify, "Otra canción", 3_010)
        XCTAssertEqual(shown(3_010), .system)
    }

    func testStatusesOneAfterTheOtherNeverShow() {
        system(spotify, "Vuelo corto", 0, isPlaying: false)
        for (index, duration) in [5.0, 15, 30, 60, 0, 0, 0].enumerated() {
            let second = 10 + Double(index) * 6
            // Those without a known length count from the start, each of them.
            system(browser, duration == 0 ? "Estado \(index)" : "WhatsApp", second, duration: duration)
            for later in [0.0, 3, 5.9] { XCTAssertEqual(shown(second + later), .music, "\(index)") }
        }
        system(browser, "WhatsApp", 60, duration: 80)
        XCTAssertEqual(shown(139), .music, "too short, however long it has been playing")
    }

    func testWithTheMusicPausedAVideoShowsAfterAWhile() {
        system(spotify, "Vuelo corto", 0, isPlaying: false)
        system(browser, "Clase", 100, duration: 3_600)
        XCTAssertEqual(priority.choose(now: start + 100), .init(source: .music, nextLook: start + 108))
        XCTAssertEqual(shown(107.9), .music)
        XCTAssertEqual(shown(108), .system)
        // The next one follows at once.
        system(browser, "Clase 2", 200, duration: 3_600)
        XCTAssertEqual(shown(200), .system)
        // A break is no end.
        system(browser, "Clase 2", 300, duration: 3_600, isPlaying: false)
        XCTAssertEqual(priority.choose(now: start + 300), .init(source: .system, nextLook: start + 310))
        system(browser, "Clase 2", 305, duration: 3_600)
        XCTAssertEqual(shown(400), .system)
        system(browser, "Clase 2", 500, duration: 3_600, isPlaying: false)
        XCTAssertEqual(shown(509), .system)
        XCTAssertEqual(shown(510), .music)
        XCTAssertEqual(priority.music?.title, "Vuelo corto")
        // Once it is over at once.
        system(browser, "Clase 3", 600, duration: 3_600)
        XCTAssertEqual(shown(608), .system)
        priority.systemChanged(PlaybackState(bundleIdentifier: ""), now: start + 700)
        XCTAssertEqual(shown(700), .music)
    }

    func testPausingTheMusicWhileAVideoPlays() {
        system(spotify, "Vuelo corto", 0)
        system(browser, "Clase", 10, duration: 3_600)
        XCTAssertEqual(shown(60), .music)
        priority.musicChanged(playing(spotify, "Vuelo corto", isPlaying: false, at: start + 100), now: start + 100)
        XCTAssertEqual(priority.choose(now: start + 100), .init(source: .music, nextLook: start + 108), "between two songs it is not")
        XCTAssertEqual(shown(108), .system)
        priority.musicChanged(playing(spotify, "Vuelo corto", at: start + 120), now: start + 120)
        XCTAssertEqual(shown(120), .music)
    }

    func testOnlyABrowserIsAsAlways() {
        for (second, isPlaying) in [(0.0, true), (1, false), (2, true)] {
            system(browser, "Video", second, duration: 20, isPlaying: isPlaying)
            XCTAssertEqual(priority.choose(now: start + second), .init(source: .system))
        }
    }

    func testTheMusicAppIsClosed() {
        system(spotify, "Vuelo corto", 0)
        system(browser, "Clase", 10, duration: 3_600)
        XCTAssertEqual(shown(20), .music)
        priority.musicAppClosed(now: start + 30)
        XCTAssertEqual(priority.music?.isPlaying, false)
        XCTAssertEqual(priority.music?.currentTime, 40)
        XCTAssertEqual(shown(37), .music)
        XCTAssertEqual(shown(38), .system)
        system(browser, "Clase", 50, duration: 3_600, isPlaying: false)
        XCTAssertEqual(shown(60), .music, "its last state")

        // On its own it leaves nothing, as before.
        setUp()
        system(spotify, "Vuelo corto", 0)
        priority.musicAppClosed(now: start + 5)
        priority.systemChanged(PlaybackState(bundleIdentifier: ""), now: start + 5)
        XCTAssertEqual(shown(5), .system)
    }

    func testIgnoredAppsAndSwitchedOff() {
        priority.ignoredApps = [browser]
        system(browser, "Video", 0)
        XCTAssertNil(priority.system, "also without a music app")
        system(spotify, "Vuelo corto", 5, isPlaying: false)
        system(browser, "Clase", 10, duration: 3_600)
        XCTAssertEqual(shown(100), .music)

        setUp()
        priority.isOn = false
        system(spotify, "Vuelo corto", 0)
        system(browser, "Video", 1)
        XCTAssertEqual(shown(1), .system)
    }
}

@MainActor
private final class FakePlayer: NowPlayingRuntimeControlling {
    let states: CurrentValueSubject<PlaybackState, Never>
    var commands: [String] = []
    let runtimeFailures = AsyncStream<Void> { $0.finish() }
    var playbackStatePublisher: AnyPublisher<PlaybackState, Never> { states.eraseToAnyPublisher() }
    let supportsVolumeControl = true, supportsFavorite = false

    init(_ app: String) { states = .init(PlaybackState(bundleIdentifier: app)) }

    func setFavorite(_: Bool) async { commands.append("favorite") }
    func play() async { commands.append("play") }
    func pause() async { commands.append("pause") }
    func seek(to _: Double) async { commands.append("seek") }
    func nextTrack() async { commands.append("next") }
    func previousTrack() async { commands.append("previous") }
    func togglePlay() async { commands.append("toggle") }
    func toggleShuffle() async { commands.append("shuffle") }
    func toggleRepeat() async { commands.append("repeat") }
    func setVolume(_: Double) async { commands.append("volume") }
    func isActive() -> Bool { true }
    func updatePlaybackInfo() async { commands.append("update") }
    func startRuntimeStream() {}
    func stopRuntimeStream() {}
}

@MainActor
final class MusicPriorityControllerTests: XCTestCase {
    private var now = Date(timeIntervalSince1970: 1_800_000_000)
    private let stream = FakePlayer(MediaAppBundleID.appleMusic), app = FakePlayer(spotify)
    private let announcements = PassthroughSubject<MusicAppAnnouncement, Never>(), closed = PassthroughSubject<String, Never>()
    private var isAllowed = true
    private var asked = 0, linked = 0
    private var titles: [String] = []
    private var sleeps: [CheckedContinuation<Void, Never>] = []
    private var cancellable: AnyCancellable?
    private var restore: [() -> Void] = []

    override func setUp() async throws {
        let isOn = Defaults[.prefersMusicApp], ignored = Defaults[.ignoredMediaApps]
        restore = [{ Defaults[.prefersMusicApp] = isOn; Defaults[.ignoredMediaApps] = ignored }]
        Defaults[.prefersMusicApp] = true
        Defaults[.ignoredMediaApps] = []
    }

    override func tearDown() async throws {
        sleeps.forEach { $0.resume() }
        sleeps = []
        restore.forEach { $0() }
    }

    private func makeController() -> MusicPriorityController {
        let controller = MusicPriorityController(
            stream: stream,
            access: MusicAppAccess(
                isAllowed: { [unowned self] _ in asked += 1; return isAllowed },
                controller: { [unowned self] _ in linked += 1; return app }, isOpen: { _ in true }
            ),
            announcements: announcements.eraseToAnyPublisher(), closedApps: closed.eraseToAnyPublisher(), now: { [unowned self] in now },
            sleep: { [unowned self] _ in await withCheckedContinuation { self.sleeps.append($0) } }
        )
        cancellable = controller.playbackStatePublisher.filter { $0.lastUpdated != .distantPast }
            .sink { [unowned self] in if titles.last != $0.title { titles.append($0.title) } }
        return controller
    }

    private func settle() async { try? await Task.sleep(for: .milliseconds(60)) }

    private func report(_ title: String, _ from: String, duration: Double = 200, isPlaying: Bool = true, artwork: String? = nil) async {
        stream.states.send(playing(from, title, duration: duration, isPlaying: isPlaying, artwork: artwork, at: now))
        await settle()
    }

    /// Time goes by, and whoever waited for it wakes up.
    private func pass(_ seconds: Double) async {
        await settle()
        now += seconds
        let waiting = sleeps
        sleeps = []
        waiting.forEach { $0.resume() }
        await settle()
    }

    func testTheControlsStayWithTheMusicApp() async {
        let controller = makeController()
        await report("Vuelo corto", spotify, artwork: "a")
        await controller.nextTrack()
        XCTAssertEqual(stream.commands, ["next"])
        XCTAssertEqual(asked, 0, "macOS does it without a permission")

        await report("Video", browser, duration: 5)
        XCTAssertEqual(asked, 1)
        XCTAssertEqual(linked, 1)
        for _ in 0..<3 { await report("Estado", browser, duration: 15) }
        XCTAssertEqual(asked, 1, "once is enough")
        await controller.togglePlay()
        await controller.seek(to: 3)
        XCTAssertEqual(app.commands, ["toggle", "seek"])
        XCTAssertEqual(stream.commands, ["next"])

        // The same song with another cover is not a new one, a new song is.
        app.states.send(playing(spotify, "Vuelo corto", artwork: "b", at: now))
        await settle()
        XCTAssertEqual(controller.playbackState.artwork, Data("a".utf8))
        app.states.send(playing(spotify, "Marea", artwork: "c", at: now))
        await settle()
        XCTAssertEqual(controller.playbackState.artwork, Data("c".utf8))

        // Back again: macOS reports the music, and the link is not needed.
        await report("Marea", spotify)
        XCTAssertEqual(controller.playbackState.artwork, Data("c".utf8), "no flicker while its cover comes")
        await controller.pause()
        XCTAssertEqual(stream.commands, ["next", "pause"])
        XCTAssertEqual(titles, ["Vuelo corto", "Marea"], "nothing else was ever shown")
    }

    func testPausedMusicAndALongVideo() async {
        let controller = makeController()
        await report("Vuelo corto", spotify, isPlaying: false)
        await report("Clase", browser, duration: 3_600)
        XCTAssertEqual(controller.playbackState.title, "Vuelo corto")
        XCTAssertEqual(asked, 0, "nothing was asked for")
        await pass(8)
        XCTAssertEqual(controller.playbackState.title, "Clase")
        await controller.togglePlay()
        XCTAssertEqual(stream.commands, ["toggle"])
        await report("Clase", browser, duration: 3_600, isPlaying: false)
        XCTAssertEqual(controller.playbackState.title, "Clase")
        await pass(10)
        XCTAssertEqual(controller.playbackState.title, "Vuelo corto")
        XCTAssertFalse(controller.playbackState.isPlaying)
        await controller.play()
        XCTAssertEqual(app.commands, ["play"], "not the video")
        XCTAssertEqual(titles, ["Vuelo corto", "Clase", "Vuelo corto"])
    }

    func testRefusingItIsAsBefore() async {
        isAllowed = false
        let controller = makeController()
        await report("Vuelo corto", spotify)
        await report("Video", browser)
        XCTAssertEqual(controller.playbackState.title, "Video")
        await controller.togglePlay()
        XCTAssertEqual(stream.commands, ["toggle"])
        await report("Video 2", browser)
        XCTAssertEqual(controller.playbackState.title, "Video 2")
        XCTAssertEqual(asked, 1)
        await report("Vuelo corto", spotify)
        XCTAssertEqual(controller.playbackState.title, "Vuelo corto")
        XCTAssertEqual(linked, 0)
    }

    func testClosingTheMusicApp() async {
        let controller = makeController()
        await report("Vuelo corto", spotify)
        await report("Clase", browser, duration: 3_600)
        closed.send("com.example.other")
        XCTAssertTrue(controller.playbackState.isPlaying)
        closed.send(spotify)
        XCTAssertEqual(controller.playbackState.title, "Vuelo corto")
        XCTAssertFalse(controller.playbackState.isPlaying)
        await pass(8)
        XCTAssertEqual(controller.playbackState.title, "Clase")
    }

    func testMusicThatPlayedBeforeKintiWasOpened() async {
        let controller = makeController()
        await report("Clase", browser, duration: 3_600)
        XCTAssertEqual(controller.playbackState.title, "Clase")
        announcements.send(.init(bundleIdentifier: spotify, isPlaying: true))
        await settle()
        app.states.send(playing(spotify, "Vuelo corto", at: now))
        await settle()
        XCTAssertEqual(controller.playbackState.title, "Vuelo corto")
    }

    func testOnlyABrowserAndTheSettings() async {
        let controller = makeController()
        await report("Video", browser, duration: 20)
        await report("Video 2", browser, duration: 20)
        XCTAssertEqual(titles, ["Video", "Video 2"])
        XCTAssertEqual(asked, 0)
        Defaults[.ignoredMediaApps] = [browser]
        await settle()
        XCTAssertEqual(controller.playbackState.title, "")
        Defaults[.ignoredMediaApps] = []
        await settle()
        XCTAssertEqual(controller.playbackState.title, "Video 2")

        await report("Vuelo corto", spotify)
        await report("Video 3", browser)
        XCTAssertEqual(controller.playbackState.title, "Vuelo corto")
        Defaults[.prefersMusicApp] = false
        await settle()
        XCTAssertEqual(controller.playbackState.title, "Video 3")
    }
}

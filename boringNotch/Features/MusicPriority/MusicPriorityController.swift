//
//  MusicPriorityController.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  «Now Playing» that does not lose the music app to a browser. As long as
//  macOS reports the music app this only passes things on. When another app
//  comes up, the music app is followed with the controller Kinti already has
//  for it, which listens to its notifications and never polls.
//

import AppKit
import Combine
import Defaults

/// What the music apps announce by themselves, whoever listens. Needs no permission.
struct MusicAppAnnouncement {
    let bundleIdentifier: String
    /// nil when it was not said.
    var isPlaying: Bool?

    @MainActor
    static func all() -> AnyPublisher<MusicAppAnnouncement, Never> {
        func from(_ app: String, _ name: String) -> AnyPublisher<MusicAppAnnouncement, Never> {
            DistributedNotificationCenter.default().publisher(for: .init(name))
                .map { .init(bundleIdentifier: app, isPlaying: ($0.userInfo?["Player State"] as? String).map { $0 == "Playing" }) }
                .receive(on: DispatchQueue.main)
                .eraseToAnyPublisher()
        }
        return from(MediaAppBundleID.spotify, "com.spotify.client.PlaybackStateChanged")
            .merge(with: from(MediaAppBundleID.appleMusic, "com.apple.Music.playerInfo"))
            .eraseToAnyPublisher()
    }
}

/// The way to the music apps. Tests put made-up ones in its place.
@MainActor
struct MusicAppAccess {
    /// Asks for the permission if macOS has not yet, and says whether there is one.
    var isAllowed: (_ app: String) async -> Bool
    var controller: (_ app: String) -> (any MediaControllerProtocol)?
    var isOpen: (_ app: String) -> Bool

    static let real = MusicAppAccess(
        isAllowed: { app in
            // Tests must not reach for the real apps.
            guard !AppRuntime.isHostingUnitTests else { return false }
            // The YouTube Music app has a server of its own instead.
            guard app != MediaAppBundleID.youTubeMusic else { return true }
            return await Task.detached {
                let target = NSAppleEventDescriptor(bundleIdentifier: app)
                guard let descriptor = target.aeDesc else { return false }
                let status = AEDeterminePermissionToAutomateTarget(descriptor, typeWildCard, typeWildCard, true)
                // An app that is closed is opened by the first command, and macOS asks then.
                return status == noErr || status == OSStatus(procNotFound)
            }.value
        },
        controller: { app in
            switch app {
            case MediaAppBundleID.spotify: SpotifyController()
            case MediaAppBundleID.appleMusic: AppleMusicController()
            case MediaAppBundleID.youTubeMusic: YouTubeMusicController()
            default: nil
            }
        },
        isOpen: { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty }
    )
}

@MainActor
final class MusicPriorityController: NowPlayingRuntimeControlling {
    @Published private(set) var playbackState = PlaybackState(bundleIdentifier: MediaAppBundleID.appleMusic)
    var playbackStatePublisher: AnyPublisher<PlaybackState, Never> { $playbackState.eraseToAnyPublisher() }

    private let stream: any NowPlayingRuntimeControlling
    private let access: MusicAppAccess
    private let now: () -> Date
    private let sleep: (TimeInterval) async -> Void
    private var priority = MusicPriority()
    private var source = MusicPriority.Source.system

    /// Follows the music app while macOS reports another one.
    private var link: (app: String, controller: any MediaControllerProtocol)?
    private var linkUpdates: AnyCancellable?
    private var linking: (app: String, task: Task<Bool, Never>)?
    /// The same song has other covers and names in other places. Changing to those would look
    /// like a new one.
    private var kept: PlaybackState?
    private var lookTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()

    init(
        stream: any NowPlayingRuntimeControlling, access: MusicAppAccess? = nil,
        announcements: AnyPublisher<MusicAppAnnouncement, Never>? = nil,
        closedApps: AnyPublisher<String, Never>? = nil, now: @escaping () -> Date = { .now },
        sleep: @escaping (TimeInterval) async -> Void = { try? await Task.sleep(for: .seconds($0)) }
    ) {
        self.stream = stream
        self.access = access ?? .real
        self.now = now
        self.sleep = sleep
        stream.playbackStatePublisher
            .sink { [weak self] in self?.streamChanged($0) }
            .store(in: &cancellables)
        (announcements ?? MusicAppAnnouncement.all())
            .sink { [weak self] in self?.announced($0) }
            .store(in: &cancellables)
        (closedApps ?? NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)
            .compactMap { ($0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier }
            .receive(on: DispatchQueue.main)
            .eraseToAnyPublisher())
            .sink { [weak self] in self?.closed($0) }
            .store(in: &cancellables)
        Defaults.publisher(keys: .prefersMusicApp, .ignoredMediaApps)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in MainActor.assumeIsolated { self?.readSettings() } }
            .store(in: &cancellables)
        readSettings()
    }

    deinit {
        lookTask?.cancel()
        linking?.task.cancel()
    }

    // MARK: - What happens

    private func readSettings() {
        priority.isOn = Defaults[.prefersMusicApp]
        priority.ignoredApps = Set(Defaults[.ignoredMediaApps])
        streamChanged(lastStreamState)
    }

    private var lastStreamState = PlaybackState(bundleIdentifier: "")

    private func streamChanged(_ state: PlaybackState) {
        lastStreamState = state
        guard state.lastUpdated != .distantPast else { return }
        let app = state.bundleIdentifier
        var state = state
        if MusicPriority.musicApps.contains(app) {
            priority.refused.remove(app)
            if priority.isInterrupted || link != nil { kept = priority.music }
            state = withKeptCover(state)
            unlink()
        }
        priority.systemChanged(state, now: now())
        look()
    }

    private func linkChanged(_ state: PlaybackState) {
        guard state.lastUpdated != .distantPast, let app = link?.app, app == state.bundleIdentifier else { return }
        var state = withKeptCover(state)
        // What the controllers say when there is no song to be read.
        if ["", "Unknown", "Not Playing"].contains(state.title) {
            guard var last = priority.music, last.bundleIdentifier == app else { return }
            last.isPlaying = false
            state = last
        }
        priority.musicChanged(state, now: now())
        look()
    }

    private func announced(_ announcement: MusicAppAnnouncement) {
        let app = announcement.bundleIdentifier
        // macOS or the link tell more.
        guard priority.isOn, !priority.ignoredApps.contains(app), priority.system?.bundleIdentifier != app, link?.app != app,
              priority.system != nil else { return }
        if var music = priority.music, music.bundleIdentifier == app {
            guard let isPlaying = announcement.isPlaying, isPlaying != music.isPlaying else { return }
            music.isPlaying = isPlaying
            music.lastUpdated = now()
            priority.musicChanged(music, now: now())
            look()
        } else if announcement.isPlaying == true, priority.music?.isPlaying != true, !priority.refused.contains(app) {
            // It was playing before Kinti was there to see it.
            startLink(app)
        }
    }

    private func closed(_ app: String) {
        guard priority.music?.bundleIdentifier == app else { return }
        unlink()
        priority.musicAppClosed(now: now())
        look()
    }

    private func withKeptCover(_ state: PlaybackState) -> PlaybackState {
        guard let last = kept, last.artwork != nil, last.bundleIdentifier == state.bundleIdentifier, last.title == state.title else {
            kept = nil
            return state
        }
        var state = state
        (state.artwork, state.artist, state.album) = (last.artwork, last.artist, last.album)
        return state
    }

    // MARK: - What to show

    private func look() {
        lookTask?.cancel()
        lookTask = nil
        let choice = priority.choose(now: now())
        source = choice.source
        let state = switch choice.source {
        case .music: priority.music
        case .system: priority.system ?? PlaybackState(bundleIdentifier: "", lastUpdated: now())
        }
        if let state, state != playbackState || state.lastUpdated != playbackState.lastUpdated { playbackState = state }
        if choice.source == .music, priority.isInterrupted, let music = priority.music, music.isPlaying, link == nil {
            startLink(music.bundleIdentifier)
        }
        if let date = choice.nextLook {
            lookTask = Task { [weak self, now, sleep] in
                await sleep(max(0, date.timeIntervalSince(now())))
                guard !Task.isCancelled else { return }
                self?.look()
            }
        }
    }

    // MARK: - The music app itself

    private func startLink(_ app: String) {
        guard linking?.app != app, link?.app != app else { return }
        _ = linkTask(app)
    }

    private func linkTask(_ app: String) -> Task<Bool, Never> {
        if let linking, linking.app == app { return linking.task }
        linking?.task.cancel()
        let task = Task { [weak self, access] in
            let isAllowed = await access.isAllowed(app)
            guard let self, !Task.isCancelled else { return false }
            self.linking = nil
            // macOS may be back at the music by now.
            guard self.priority.system?.bundleIdentifier != app else { return isAllowed }
            guard isAllowed, let controller = access.controller(app) else {
                self.priority.refused.insert(app)
                self.look()
                return false
            }
            self.kept = self.priority.music?.bundleIdentifier == app ? self.priority.music : nil
            self.link = (app, controller)
            self.linkUpdates = controller.playbackStatePublisher
                // Published before it is set.
                .receive(on: DispatchQueue.main)
                .sink { [weak self] state in MainActor.assumeIsolated { self?.linkChanged(state) } }
            return true
        }
        linking = (app, task)
        return task
    }

    private func unlink() {
        linking?.task.cancel()
        linking = nil
        linkUpdates = nil
        link = nil
    }

    // MARK: - Controls

    /// The controls act on what is shown, not on what macOS would choose.
    private func act(_ action: (any MediaControllerProtocol) async -> Void) async {
        guard source == .music, let app = priority.music?.bundleIdentifier, priority.system?.bundleIdentifier != app else {
            await action(stream)
            return
        }
        if link?.app != app, !(await linkTask(app).value) { return }
        guard let controller = link?.controller else { return }
        await action(controller)
    }

    func play() async { await act { await $0.play() } }
    func pause() async { await act { await $0.pause() } }
    func togglePlay() async { await act { await $0.togglePlay() } }
    func nextTrack() async { await act { await $0.nextTrack() } }
    func previousTrack() async { await act { await $0.previousTrack() } }
    func seek(to time: Double) async { await act { await $0.seek(to: time) } }
    func toggleShuffle() async { await act { await $0.toggleShuffle() } }
    func toggleRepeat() async { await act { await $0.toggleRepeat() } }
    func setVolume(_ level: Double) async { await act { await $0.setVolume(level) } }
    func setFavorite(_ favorite: Bool) async { await act { await $0.setFavorite(favorite) } }

    func updatePlaybackInfo() async {
        if source == .music, let link { await link.controller.updatePlaybackInfo() } else { await stream.updatePlaybackInfo() }
    }

    var supportsVolumeControl: Bool {
        source == .music && link != nil ? link?.controller.supportsVolumeControl == true : stream.supportsVolumeControl
    }

    var supportsFavorite: Bool {
        source == .music && link != nil ? link?.controller.supportsFavorite == true : stream.supportsFavorite
    }

    func isActive() -> Bool {
        source == .music ? playbackState.isPlaying || access.isOpen(playbackState.bundleIdentifier) : stream.isActive()
    }

    // MARK: - Stream

    var runtimeFailures: AsyncStream<Void> { stream.runtimeFailures }
    func startRuntimeStream() { stream.startRuntimeStream() }

    func stopRuntimeStream() {
        lookTask?.cancel()
        unlink()
        cancellables = []
        stream.stopRuntimeStream()
    }
}

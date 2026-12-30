//
//  MusicPriority.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  Whose song it is when several apps play. macOS only tells about the last
//  one that started, so a short video in the browser would take the place of
//  the music. Nothing here waits or asks: it is given what happens and says
//  what to show, and when to look again.
//

import Foundation

struct MusicPriority {
    enum Source: Equatable {
        /// Whatever macOS reports.
        case system
        /// The music app, even while macOS reports another one.
        case music
    }

    struct Choice: Equatable {
        let source: Source
        /// When it may change without anything happening.
        var nextLook: Date?
    }

    /// Another app must play for this long before it is shown.
    static let patience: TimeInterval = 8
    /// What is known to be shorter never is: voice messages, statuses, clips.
    static let shortest: TimeInterval = 90
    /// A video that was paused stays for this long.
    static let farewell: TimeInterval = 10

    static let musicApps: Set<String> = [MediaAppBundleID.spotify, MediaAppBundleID.appleMusic, MediaAppBundleID.youTubeMusic]

    var isOn = true
    var ignoredApps: Set<String> = []
    /// Music apps that Kinti may not control. They have no priority.
    var refused: Set<String> = []

    /// What macOS reports, without the ignored apps.
    private(set) var system: PlaybackState?
    /// The last known state of the music app.
    private(set) var music: PlaybackState?
    private(set) var isMusicAppOpen = false

    private var item = ""
    private var playingSince: Date?
    private var otherStopped: Date?
    private var musicStopped = Date.distantPast
    /// The app that played long enough.
    private var accepted: String?
    private var wasInterrupted = false

    // MARK: - What happens

    mutating func systemChanged(_ state: PlaybackState, now: Date) {
        let app = state.bundleIdentifier
        guard !app.isEmpty, !ignoredApps.contains(app) else {
            system = nil
            playingSince = nil
            return
        }
        system = state
        guard !Self.musicApps.contains(app) else {
            isMusicAppOpen = true
            setMusic(state, now: now)
            accepted = nil
            playingSince = nil
            wasInterrupted = false
            return
        }
        wasInterrupted = true
        let current = [app, state.title, state.artist, "\(Int(state.duration))"].joined(separator: "\n")
        if state.isPlaying {
            // One status after the other is not a long video.
            if playingSince == nil || current != item { playingSince = now }
            otherStopped = nil
        } else {
            if playingSince != nil || otherStopped == nil { otherStopped = now }
            playingSince = nil
        }
        item = current
    }

    mutating func musicChanged(_ state: PlaybackState, now: Date) {
        guard !ignoredApps.contains(state.bundleIdentifier) else { return }
        isMusicAppOpen = true
        setMusic(state, now: now)
    }

    mutating func musicAppClosed(now: Date) {
        isMusicAppOpen = false
        guard var last = music else { return }
        if last.isPlaying {
            last.currentTime += now.timeIntervalSince(last.lastUpdated) * last.playbackRate
            if last.duration > 0 { last.currentTime = min(last.currentTime, last.duration) }
            last.lastUpdated = now
            last.isPlaying = false
        }
        wasInterrupted = false
        setMusic(last, now: now)
    }

    private mutating func setMusic(_ state: PlaybackState, now: Date) {
        if music?.isPlaying == true, !state.isPlaying { musicStopped = now }
        music = state
    }

    // MARK: - What to show

    /// Whether another app has the controls of macOS while the music goes on.
    var isInterrupted: Bool {
        guard let music, let system else { return false }
        return system.bundleIdentifier != music.bundleIdentifier
    }

    mutating func choose(now: Date) -> Choice {
        guard isOn, let music, !refused.contains(music.bundleIdentifier), !ignoredApps.contains(music.bundleIdentifier) else {
            return Choice(source: .system)
        }
        guard let system else {
            // An app that was simply closed leaves nothing behind, as always.
            return Choice(source: isMusicAppOpen || wasInterrupted ? .music : .system)
        }
        let app = system.bundleIdentifier
        if app == music.bundleIdentifier { return Choice(source: .system) }
        if music.isPlaying {
            accepted = nil
            return Choice(source: .music)
        }
        if accepted == app {
            if system.isPlaying { return Choice(source: .system) }
            let end = (otherStopped ?? now) + Self.farewell
            if now < end { return Choice(source: .system, nextLook: end) }
            accepted = nil
            return Choice(source: .music)
        }
        accepted = nil
        guard let playingSince, !(system.duration > 0 && system.duration < Self.shortest) else { return Choice(source: .music) }
        let ready = max(playingSince, musicStopped) + Self.patience
        if now < ready { return Choice(source: .music, nextLook: ready) }
        accepted = app
        return Choice(source: .system)
    }
}

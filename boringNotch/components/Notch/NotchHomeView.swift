//
//  NotchHomeView.swift
//  boringNotch
//
//  Created by Hugo Persson on 2024-08-18.
//  Modified by Harsh Vardhan Goswami & Richard Kunkli & Mustafa Ramadan
//

import Combine
import Defaults
import SwiftUI

// MARK: - Home

/// The song in large, or what comes next while there is none, and one line
/// with what is pending.
struct NotchHomeView: View {
    @EnvironmentObject var vm: BoringViewModel
    @ObservedObject private var musicManager = MusicManager.shared
    @ObservedObject private var agenda = DayAgenda.shared
    @ObservedObject private var agentFeed = AgentActivityFeedMonitor.shared
    @ObservedObject private var coordinator = BoringViewCoordinator.shared
    let horizontalMediaGestureFeedback: CGFloat
    @Binding var isHoveringMusicArea: Bool
    @Default(.hidePlayerWhenAppClosed) private var hidePlayerWhenAppClosed
    @Default(.showCalendar) private var showsCalendar
    @Default(.showMirror) private var hasMirror
    @Default(.agentActivityFeedEnabled) private var hasAgents

    /// A song that is paused stays. It is what one goes on with.
    static func showsPlayer(title: String, hidesWhenClosed: Bool, isAppClosed: Bool) -> Bool {
        !title.isEmpty && !(hidesWhenClosed && isAppClosed)
    }

    private var showsPlayer: Bool {
        Self.showsPlayer(title: musicManager.songTitle, hidesWhenClosed: hidePlayerWhenAppClosed, isAppClosed: vm.isMusicAppClosed)
    }

    var body: some View {
        Group {
            if hasMirror, vm.camera.cameraAvailable, vm.camera.isSessionRunning {
                CameraPreviewView(camera: vm.camera)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .notchEntrance()
            } else {
                AgentClock { now in
                    let next = showsCalendar && !coordinator.isScreenLocked ? agenda.next : nil
                    let pending = HomePending(
                        waiting: hasAgents ? agentFeed.attentionActivities : [], next: showsPlayer ? next : nil, now: now
                    )
                    VStack(spacing: 0) {
                        if showsPlayer {
                            HomePlayer(horizontalMediaGestureFeedback: horizontalMediaGestureFeedback)
                                .contentShape(Rectangle())
                                .onHover { isHoveringMusicArea = $0 }
                                .onDisappear { isHoveringMusicArea = false }
                                .frame(maxHeight: .infinity)
                                .notchEntrance()
                        } else {
                            HomeQuiet(next: next, hasCalendar: showsCalendar, now: now)
                                .frame(maxHeight: .infinity)
                                .notchEntrance()
                        }
                        if !pending.isEmpty {
                            HomePendingLine(pending: pending)
                                .notchEntrance(step: 1)
                        }
                    }
                }
            }
        }
        .task { await agenda.refresh() }
    }
}

/// What the line at the end of Home says. Empty, there is no line.
struct HomePending: Equatable {
    let waiting: [AgentActivity]
    let event: EventModel?
    let agents: String?
    let meeting: String?

    var isEmpty: Bool { agents == nil && meeting == nil }

    init(waiting: [AgentActivity], next: EventModel?, now: Date, calendar: Calendar = .current) {
        self.waiting = waiting
        agents = switch waiting.count {
        case 0: nil
        case 1: String(localized: "\(waiting[0].project) waits for you", comment: "The placeholder is a project a coding agent works in")
        default: String(localized: "\(waiting.count) agents are waiting for you")
        }
        // Tomorrow is not pending yet.
        event = next.flatMap { calendar.isDate($0.start, inSameDayAs: now) ? $0 : nil }
        meeting = event.map { "\($0.title) · \($0.start.formatted(date: .omitted, time: .shortened))" }
    }
}

private struct HomePendingLine: View {
    let pending: HomePending

    var body: some View {
        SectionFooter {
            if let agents = pending.agents {
                HomePendingItem(help: "Go to where it runs", action: goToAgent) {
                    HStack(spacing: 7) {
                        AgentStateDot(state: .waiting)
                        Text(verbatim: agents).foregroundStyle(.white)
                    }
                }
            }
            if let meeting = pending.meeting {
                HomePendingItem(help: "Show the day", action: { show(.today) }) {
                    Text(verbatim: meeting)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: pending.agents == nil ? .leading : .trailing)
                }
            }
        }
    }

    private func goToAgent() {
        guard pending.waiting.count == 1, pending.waiting[0].origin != nil else {
            show(.agents)
            return
        }
        Task {
            if await AgentJump.shared.go(to: pending.waiting[0]) != .tab { show(.agents) }
        }
    }

    private func show(_ section: NotchViews) {
        withAnimation(NotchMotion.change) { BoringViewCoordinator.shared.currentView = section }
    }
}

private struct HomePendingItem<Label: View>: View {
    let help: LocalizedStringKey
    let action: () -> Void
    @ViewBuilder let label: Label
    @State private var isHovering = false

    var body: some View {
        label
            .opacity(isHovering ? 0.75 : 1)
            .contentShape(Rectangle())
            .onTapGesture(perform: action)
            .onHover { isHovering = $0 }
            .help(help)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, action)
    }
}

/// No music: the day, and what is next in it.
private struct HomeQuiet: View {
    let next: EventModel?
    let hasCalendar: Bool
    let now: Date

    var body: some View {
        HStack(spacing: 16) {
            VStack(spacing: -1) {
                Text(verbatim: now.formatted(.dateTime.weekday(.abbreviated)))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(AgentStyle.secondaryText)
                Text(verbatim: now.formatted(.dateTime.day()))
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: HomePlayer.coverSize, height: HomePlayer.coverSize)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: HomePlayer.coverRadius))
            .accessibilityElement(children: .combine)

            VStack(alignment: .leading, spacing: 2) {
                if let next {
                    Text(verbatim: next.title)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(verbatim: time(of: next))
                        .font(.system(size: 13).monospacedDigit())
                        .foregroundStyle(AgentStyle.secondaryText)
                } else {
                    Text(hasCalendar ? "Nothing else today" : "All quiet")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                    Text("Nothing playing")
                        .font(.system(size: 13))
                        .foregroundStyle(AgentStyle.secondaryText)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            if let next { JoinButton(event: next) }
        }
    }

    private func time(of event: EventModel) -> String {
        Calendar.current.isDate(event.start, inSameDayAs: now) ? DayAgenda.time(of: event, now: now) : Countdown.time(event.start, now: now)
    }
}

/// The cover, the song and its controls.
private struct HomePlayer: View {
    static let coverSize: CGFloat = 82
    static let coverRadius: CGFloat = 14

    @EnvironmentObject private var vm: BoringViewModel
    @ObservedObject private var musicManager = MusicManager.shared
    let horizontalMediaGestureFeedback: CGFloat
    @State private var sliderValue: Double = 0
    @State private var dragging = false
    @State private var lastDragged: Date = .distantPast
    @State private var isOverBar = false
    @Default(.musicControlSlots) private var slotConfig
    @Default(.musicControlSlotLimit) private var slotLimit
    @Default(.showRemainingTime) private var showRemainingTime
    @Default(.enableLyrics) private var showsLyrics
    @Default(.playerColorTinting) private var isTinted
    @Default(.sliderColor) private var sliderColor
    @Default(.showMediaSourceAppIcon) private var showsAppIcon
    @Default(.lightingEffect) private var hasGlow

    private var slots: [MusicControlButton] {
        let limit = min(max(slotLimit, MusicControlButton.minSlotCount), MusicControlButton.maxSlotCount)
        return slotConfig.prefix(limit).filter { $0 != .none }
    }

    var body: some View {
        HStack(spacing: 16) {
            cover
            VStack(alignment: .leading, spacing: 0) {
                GeometryReader { geometry in
                    VStack(alignment: .leading, spacing: 1) {
                        MarqueeText(
                            musicManager.songTitle, font: .system(size: 17, weight: .semibold), nsFont: .title2, color: .white,
                            frameWidth: geometry.size.width
                        )
                        secondLine(width: geometry.size.width)
                    }
                }
                .frame(height: 40)
                HStack(spacing: slots.count > 4 ? 4 : 9) {
                    ForEach(Array(slots.enumerated()), id: \.offset) { _, slot in
                        MusicControlSlotButton(slot: slot, horizontalMediaGestureFeedback: horizontalMediaGestureFeedback, isSmall: true)
                    }
                    bar.padding(.leading, 9)
                }
                .padding(.leading, -5)
                .frame(height: 32)
                .padding(.top, 6)
            }
        }
        .buttonStyle(.plain)
    }

    private var cover: some View {
        Button { musicManager.openMusicApp() } label: {
            Image(nsImage: musicManager.albumArt)
                .interpolation(.high)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: Self.coverSize, height: Self.coverSize)
                .clipShape(RoundedRectangle(cornerRadius: Self.coverRadius))
                .overlay(alignment: .bottomTrailing) {
                    if showsAppIcon, !musicManager.usingAppIconForArtwork {
                        appIcon(for: musicManager.bundleIdentifier ?? MediaAppBundleID.appleMusic)
                            .resizable().scaledToFit()
                            .frame(width: 22, height: 22)
                            .offset(x: 5, y: 5)
                    }
                }
        }
        .background {
            if hasGlow, musicManager.isPlaying {
                Image(nsImage: musicManager.albumArt)
                    .resizable().scaledToFit()
                    .blur(radius: 26)
                    .opacity(0.5)
            }
        }
        .opacity(musicManager.isPlaying ? 1 : 0.55)
        .animation(NotchMotion.quick, value: musicManager.isPlaying)
        .help("Open the music app")
        .accessibilityLabel("Open the music app")
    }

    /// The artist, the line being sung, or the times while the pointer is on the bar.
    @ViewBuilder
    private func secondLine(width: CGFloat) -> some View {
        let color: Color = isTinted ? Color(nsColor: musicManager.avgColor).ensureMinimumBrightness(factor: 0.6) : AgentStyle.secondaryText
        if isOverBar || dragging {
            let end = showRemainingTime ? "-" + Self.clock(musicManager.songDuration - sliderValue) : Self.clock(musicManager.songDuration)
            Text(verbatim: "\(Self.clock(sliderValue)) / \(end)")
                .font(.system(size: 13).monospacedDigit())
                .foregroundStyle(color)
        } else if showsLyrics, musicManager.isPlaying {
            PlayedLyricLine(width: width)
        } else {
            MarqueeText(musicManager.artistName, font: .system(size: 13), nsFont: .body, color: color, frameWidth: width)
        }
    }

    private var bar: some View {
        MusicPlaybackTimeline(interval: 1) { date in
            CustomSlider(
                value: $sliderValue,
                range: 0...max(musicManager.songDuration, 0),
                color: barColor,
                dragging: $dragging,
                lastDragged: $lastDragged,
                onValueChange: { MusicManager.shared.seek(to: $0) }
            )
            .onChange(of: date, initial: true) {
                guard !dragging, musicManager.timestampDate.timeIntervalSince(lastDragged) > -1 else { return }
                sliderValue = musicManager.estimatedPlaybackPosition(at: date)
            }
        }
        .frame(height: 16)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onHover { isOverBar = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Position in the song")
        .accessibilityValue(Text(verbatim: Self.clock(sliderValue)))
        .accessibilityAdjustableAction { direction in
            MusicManager.shared.skip(seconds: direction == .increment ? 15 : -15)
        }
    }

    private var barColor: Color {
        switch sliderColor {
        case .albumArt: Color(nsColor: musicManager.avgColor).ensureMinimumBrightness(factor: 0.8)
        case .accent: .effectiveAccent
        default: .white
        }
    }

    private static func clock(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "--:--" }
        let whole = max(0, Int(seconds))
        return whole >= 3_600
            ? String(format: "%d:%02d:%02d", whole / 3_600, whole / 60 % 60, whole % 60)
            : String(format: "%d:%02d", whole / 60, whole % 60)
    }
}

/// The line that is being sung.
private struct PlayedLyricLine: View {
    @ObservedObject private var musicManager = MusicManager.shared
    @ObservedObject private var lyrics = LyricsService.shared
    let width: CGFloat

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.25)) { timeline in
            let position = musicManager.estimatedPlaybackPosition(at: timeline.date)
            let shown = line(at: position)
            // Persian needs a font of its own.
            let isPersian = shown.text.unicodeScalars.contains { (0x0600...0x06FF).contains($0.value) }
            TimedLyricText(
                shown.text,
                font: isPersian ? .custom("Vazirmatn-Regular", size: 13) : .system(size: 13),
                nsFont: .body,
                color: AgentStyle.secondaryText,
                displayDuration: shown.duration,
                animationID: shown.start,
                frameWidth: width
            )
            .lineLimit(1)
        }
    }

    private func line(at position: Double) -> (text: String, duration: Double?, start: Double?) {
        if lyrics.isFetchingLyrics { return (String(localized: "Loading lyrics…"), nil, nil) }
        if !lyrics.syncedLyrics.isEmpty {
            let context = lyrics.lyricLineContext(at: position)
            return (context.text, context.endTime.map { max($0 - position, 0) }, context.startTime)
        }
        let plain = musicManager.currentLyrics.trimmingCharacters(in: .whitespacesAndNewlines)
        // Without lyrics it is the artist, as always.
        return (plain.isEmpty ? musicManager.artistName : plain.replacingOccurrences(of: "\n", with: " "), nil, nil)
    }
}

// MARK: - Controls

/// A single transport button, shared by the standard and compact layouts so
/// both render the exact same controls — sizing, glyphs, swipe-to-skip
/// bounce — and can't drift apart.
struct MusicControlSlotButton: View {
    @ObservedObject var musicManager = MusicManager.shared
    let slot: MusicControlButton
    let horizontalMediaGestureFeedback: CGFloat
    /// In one row with the progress.
    var isSmall = false

    var body: some View {
        Group {
            switch slot {
            case .shuffle:
                HoverButton(icon: "shuffle", iconColor: Self.tint(isOn: musicManager.isShuffled), scale: .medium) {
                    MusicManager.shared.toggleShuffle()
                }
            case .previous:
                HoverButton(icon: "backward.fill", scale: .medium) {
                    MusicManager.shared.previousTrack()
                }
                .scaleEffect(horizontalMediaGestureFeedback > 0 ? 1.12 : 1)
                .animation(NotchMotion.touch, value: horizontalMediaGestureFeedback)
            case .playPause:
                HoverButton(icon: musicManager.isPlaying ? "pause.fill" : "play.fill", scale: .large) {
                    MusicManager.shared.togglePlay()
                }
            case .next:
                HoverButton(icon: "forward.fill", scale: .medium) {
                    MusicManager.shared.nextTrack()
                }
                .scaleEffect(horizontalMediaGestureFeedback < 0 ? 1.12 : 1)
                .animation(NotchMotion.touch, value: horizontalMediaGestureFeedback)
            case .repeatMode:
                HoverButton(icon: repeatIcon, iconColor: repeatIconColor, scale: .medium) {
                    MusicManager.shared.toggleRepeat()
                }
            case .mediaOutput:
                MediaOutputSlotButton()
            case .volume:
                VolumeControlView()
            case .favorite:
                FavoriteControlButton()
            case .goBackward:
                HoverButton(icon: "gobackward.15", scale: .medium) {
                    MusicManager.shared.skip(seconds: -15)
                }
            case .goForward:
                HoverButton(icon: "goforward.15", scale: .medium) {
                    MusicManager.shared.skip(seconds: 15)
                }
            case .none:
                Color.clear.frame(height: 1)
            }
        }
        .environment(\.hoverButtonIsSmall, isSmall)
        .help(slot.actionLabel(isPlaying: musicManager.isPlaying, isFavorite: musicManager.isFavoriteTrack))
        .accessibilityLabel(slot.actionLabel(isPlaying: musicManager.isPlaying, isFavorite: musicManager.isFavoriteTrack))
        .accessibilityHidden(slot == .none)
    }

    private var repeatIcon: String {
        switch musicManager.repeatMode {
        case .off:
            return "repeat"
        case .all:
            return "repeat"
        case .one:
            return "repeat.1"
        }
    }

    private var repeatIconColor: Color { Self.tint(isOn: musicManager.repeatMode != .off) }

    /// White when it is on, which needs no color to be told apart.
    static func tint(isOn: Bool) -> Color { isOn ? .white : .white.opacity(0.45) }
}

struct MusicPlaybackTimeline<Content: View>: View {
    var interval = musicPlaybackTickInterval
    @ViewBuilder let content: (Date) -> Content

    var body: some View {
        // A nil interval means the display refresh rate, not paused.
        TimelineView(.animation(minimumInterval: interval)) { context in
            content(context.date)
        }
    }
}

private let musicPlaybackTickInterval: TimeInterval = 0.2

struct FavoriteControlButton: View {
    @ObservedObject var musicManager = MusicManager.shared

    var body: some View {
        HoverButton(icon: iconName, iconColor: iconColor, scale: .medium) {
            MusicManager.shared.toggleFavoriteTrack()
        }
        .disabled(!musicManager.canFavoriteTrack)
        .opacity(musicManager.canFavoriteTrack ? 1 : 0.35)
    }

    private var iconName: String {
        musicManager.isFavoriteTrack ? "heart.fill" : "heart"
    }

    private var iconColor: Color {
        MusicControlSlotButton.tint(isOn: musicManager.isFavoriteTrack)
    }
}

/// Audio-output slot for a control row. Shows where audio is going and
/// switches it, via a popover device picker. Both layouts use this through
/// MusicControlSlotButton.
struct MediaOutputSlotButton: View {
    @EnvironmentObject private var vm: BoringViewModel
    @ObservedObject private var routeManager = AudioRouteManager.shared
    @State private var showingPicker = false
    @State private var isHoveringButton = false
    @State private var isHoveringPopover = false
    @State private var hideTask: Task<Void, Never>?

    var body: some View {
        HoverButton(icon: routeSymbol, scale: .medium) {
            // Enumerate on open rather than polling: devices come and go
            // (AirPods connecting, a display waking) and a list built at
            // launch would be stale by the time anyone opened it.
            if routeManager.devices.isEmpty {
                // A popover sizes its window once, at presentation. Opening
                // on the empty placeholder would size it to that and
                // truncate names that arrive a moment later.
                routeManager.refreshDevices { showingPicker = true }
            } else {
                routeManager.refreshDevices()
                showingPicker.toggle()
            }
        }
        .onHover { hovering in
            isHoveringButton = hovering
            if hovering {
                hideTask?.cancel()
                hideTask = nil
            } else {
                scheduleHideIfNeeded()
            }
        }
        .popover(isPresented: $showingPicker, arrowEdge: .bottom) {
            AudioOutputPicker(routeManager: routeManager) {
                showingPicker = false
            }
            .onHover { hovering in
                isHoveringPopover = hovering
                if hovering {
                    hideTask?.cancel()
                    hideTask = nil
                } else {
                    scheduleHideIfNeeded()
                }
            }
        }
        .onChange(of: showingPicker) { _, isShowing in
            vm.isPopoverActive = isShowing
        }
        .onDisappear {
            hideTask?.cancel()
            hideTask = nil
            vm.isPopoverActive = false
        }
    }

    /// Prefer the live device's own icon; fall back to the resolver's
    /// classification before the first enumeration has run.
    private var routeSymbol: String {
        routeManager.activeDevice?.iconName ?? AudioOutputRouteResolver.shared.outputRouteSymbol()
    }

    private func scheduleHideIfNeeded() {
        if isHoveringButton || isHoveringPopover { return }
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            await MainActor.run { withAnimation { showingPicker = false } }
        }
    }
}

// Internal so the compact layout's slot row can share the padding rule.
extension Array where Element == MusicControlButton {
    func padded(to length: Int, filler: MusicControlButton) -> [MusicControlButton] {
        if count >= length { return self }
        return self + Array(repeating: filler, count: length - count)
    }
}

// MARK: - Volume Control View

struct VolumeControlView: View {
    @ObservedObject var musicManager = MusicManager.shared
    @State private var volumeSliderValue: Double = 0.5
    @State private var dragging: Bool = false
    @State private var showVolumeSlider: Bool = false
    @State private var lastVolumeUpdateTime: Date = Date.distantPast
    private let volumeUpdateThrottle: TimeInterval = 0.1

    var body: some View {
        HStack(spacing: 4) {
            Button(action: {
                if musicManager.volumeControlSupported {
                    withAnimation(.easeInOut(duration: 0.12)) {
                        showVolumeSlider.toggle()
                    }
                }
            }) {
                Image(systemName: volumeIcon)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(musicManager.volumeControlSupported ? .white : .gray)
            }
            .buttonStyle(PlainButtonStyle())
            .disabled(!musicManager.volumeControlSupported)
            .frame(width: 24)
            .help(MusicControlButton.volume.label)
            .accessibilityLabel(MusicControlButton.volume.label)

            if showVolumeSlider && musicManager.volumeControlSupported {
                CustomSlider(
                    value: $volumeSliderValue,
                    range: 0.0...1.0,
                    color: .white,
                    dragging: $dragging,
                    lastDragged: .constant(Date.distantPast),
                    onValueChange: { newValue in
                        MusicManager.shared.setVolume(to: newValue)
                    },
                    onDragChange: { newValue in
                        let now = Date()
                        if now.timeIntervalSince(lastVolumeUpdateTime) > volumeUpdateThrottle {
                            MusicManager.shared.setVolume(to: newValue)
                            lastVolumeUpdateTime = now
                        }
                    }
                )
                .frame(width: 48, height: 8)
                .accessibilityLabel(MusicControlButton.volume.label)
                .transition(.scale.combined(with: .opacity))
            }
        }
        .clipped()
        .onReceive(musicManager.$volume) { volume in
            if !dragging {
                volumeSliderValue = volume
            }
        }
        .onReceive(musicManager.$volumeControlSupported) { supported in
            if !supported {
                withAnimation(.easeInOut(duration: 0.2)) {
                    showVolumeSlider = false
                }
            }
        }
        .onChange(of: showVolumeSlider) { _, isShowing in
            if isShowing {
                // Sync volume from app when slider appears
                Task {
                    await MusicManager.shared.syncVolumeFromActiveApp()
                }
            }
        }
        .onDisappear {
            // volumeUpdateTask?.cancel() // No longer needed
        }
    }

    /// Level-reactive speaker waves (v2.7.3 behavior). The route-device
    /// glyphs (AirPods, headphones, …) that replaced these belong to the
    /// media-output button beside this slot — duplicating them here made
    /// volume and output indistinguishable and static while dragging.
    private var volumeIcon: String {
        if !musicManager.volumeControlSupported {
            return "speaker.slash"
        } else if volumeSliderValue == 0 {
            return "speaker.slash.fill"
        } else if volumeSliderValue < 0.33 {
            return "speaker.1.fill"
        } else if volumeSliderValue < 0.66 {
            return "speaker.2.fill"
        } else {
            return "speaker.3.fill"
        }
    }
}

struct MusicSliderView: View {
    @Binding var sliderValue: Double
    @Binding var duration: Double
    @Binding var lastDragged: Date
    var color: NSColor
    @Binding var dragging: Bool
    let currentDate: Date
    let timestampDate: Date
    let elapsedTime: Double
    let playbackRate: Double
    let isPlaying: Bool
    var onValueChange: (Double) -> Void

    // Ported from Atoll (GPL-3.0, itself a boring.notch fork) so the
    // trailing timestamp can count down instead of showing the duration.
    var trailingLabel: TrailingLabel = .duration

    enum TrailingLabel {
        case duration
        /// Counts down: "-2:56".
        case remaining
    }

    var body: some View {
        VStack {
            sliderCore
                .frame(height: sliderFrameHeight, alignment: .center)

            HStack {
                Text(timeString(from: sliderValue))
                Spacer()
                Text(trailingTimeText)
            }
            .fontWeight(.medium)
            .foregroundColor(timeLabelColor)
            .font(.caption)
        }
        .onChange(of: currentDate) {
           guard !dragging, timestampDate.timeIntervalSince(lastDragged) > -1 else { return }
            sliderValue = MusicManager.shared.estimatedPlaybackPosition(at: currentDate)
        }
    }

    private var sliderCore: some View {
        CustomSlider(
            value: $sliderValue,
            range: 0...duration,
            color: Defaults[.sliderColor] == SliderColorEnum.albumArt
                ? Color(nsColor: color).ensureMinimumBrightness(factor: 0.8)
                : Defaults[.sliderColor] == SliderColorEnum.accent ? .effectiveAccent : .white,
            dragging: $dragging,
            lastDragged: $lastDragged,
            onValueChange: onValueChange
        )
    }

    private var timeLabelColor: Color {
        Defaults[.playerColorTinting]
            ? Color(nsColor: color).ensureMinimumBrightness(factor: 0.6) : .gray
    }

    private var trailingTimeText: String {
        switch trailingLabel {
        case .duration:
            return timeString(from: duration)
        case .remaining:
            return "-" + timeString(from: max(duration - sliderValue, 0))
        }
    }

    private var sliderFrameHeight: CGFloat {
        10
    }

    func timeString(from seconds: Double) -> String {
        guard seconds.isFinite else { return "--:--" }
        let totalMinutes = Int(seconds) / 60
        let remainingSeconds = Int(seconds) % 60
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60

        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, remainingSeconds)
        } else {
            return String(format: "%d:%02d", minutes, remainingSeconds)
        }
    }
}

struct CustomSlider: View {
    @Binding var value: Double
    var range: ClosedRange<Double>
    var color: Color = .white
    @Binding var dragging: Bool
    @Binding var lastDragged: Date
    var onValueChange: ((Double) -> Void)?
    var onDragChange: ((Double) -> Void)?

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = CGFloat(dragging ? 8 : 4)
            let rangeSpan = range.upperBound - range.lowerBound

            let progress = rangeSpan == .zero ? 0 : (value - range.lowerBound) / rangeSpan
            let filledTrackWidth = min(max(progress, 0), 1) * width

            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(.gray.opacity(0.3))
                    .frame(height: height)

                Rectangle()
                    .fill(color)
                    .frame(width: filledTrackWidth, height: height)
            }
            .cornerRadius(height / 2)
            .frame(height: max(10, geometry.size.height))
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        withAnimation {
                            dragging = true
                        }
                        let newValue = range.lowerBound + Double(gesture.location.x / width) * rangeSpan
                        value = min(max(newValue, range.lowerBound), range.upperBound)
                        onDragChange?(value)
                    }
                    .onEnded { _ in
                        onValueChange?(value)
                        dragging = false
                        lastDragged = Date()
                    }
            )
            .animation(NotchMotion.interactive, value: dragging)
        }
    }
}

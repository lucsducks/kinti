//
//  ContentView.swift
//  boringNotchApp
//
//  Created by Harsh Vardhan Goswami  on 02/08/24
//  Modified by Richard Kunkli on 24/08/2024.
//

import AVFoundation
import Combine
import Defaults
import KeyboardShortcuts
import SwiftUI
import SwiftUIIntrospect

@MainActor
struct ContentView: View {
    @EnvironmentObject var vm: BoringViewModel
    @ObservedObject var coordinator = BoringViewCoordinator.shared
    @ObservedObject var musicManager = MusicManager.shared
    @ObservedObject var batteryModel = BatteryStatusViewModel.shared
    @ObservedObject var brightnessManager = BrightnessManager.shared
    @ObservedObject var volumeManager = VolumeManager.shared
    @ObservedObject var notificationManager = SystemNotificationManager.shared
    @ObservedObject var agentFeed = AgentActivityFeedMonitor.shared
    /// Which entry of the closed-notch activity stack is on top.
    @State private var activityIndex: Int = 0
    @State private var hoverTask: Task<Void, Never>?
    @State private var isHovering: Bool = false
    @State private var hasLyricsBelowNotch = false
    @State private var anyDropDebounceTask: Task<Void, Never>?

    @State private var gestureProgress: CGFloat = .zero
    @State private var horizontalMediaGestureTriggered = false
    @State private var horizontalMediaGestureFeedback: CGFloat = .zero
    @State private var isHoveringMusicArea = false

    @State private var haptics: Bool = false
    @ObservedObject private var meetings = MeetingNotifier.shared
    @ObservedObject private var countdowns = CountdownCenter.shared
    @ObservedObject private var notes = NotesStore.shared
    @ObservedObject private var clipboard = ClipboardManager.shared
    @ObservedObject private var quickNote = QuickNoteController.shared
    @ObservedObject private var headphones = HeadphoneBattery.shared
    @State private var agentRowsVersion = 0
    @State private var lastBubbleItem: LiveActivityItem?

    @ObservedObject private var shelfState = ShelfStateViewModel.shared
    @Default(.secondActivityBubble) private var showsSecondActivity
    @ObservedObject var notchAvoidance = NotchAvoidanceController.shared

    @Default(.showNotHumanFace) var showNotHumanFace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// What the closed notch takes, padding included. nil until it was laid out.
    @State private var closedSize: CGSize?
    @State private var compactContentHeight: CGFloat = 130
    /// The shape as it is drawn, or on its way to. Follows `targetMetrics`.
    @State private var surface: NotchMetrics?
    /// Where the notch was before it got smaller under the pointer.
    @State private var formerNotchRect: CGRect?

    private var animationSpring: Animation { NotchMotion.interactive }

    private let extendedHoverPadding: CGFloat = 30
    private let zeroHeightHoverPadding: CGFloat = 10
    /// Space reserved for the title (left of the cutout) and artist (right).
    private let inlineMusicPeekLabelWidth: CGFloat = 110
    private let nowPlayingFallbackNoticeWidth: CGFloat = 330
    /// Matches the popovers' dismiss delay; long enough to reach a control
    /// inside the panel without closing under the pointer.
    private let hoverExitDelayMilliseconds = 350

    // MARK: - Corner Radius Scaling
    private var cornerRadiusScaleFactor: CGFloat? {
        guard Defaults[.cornerRadiusScaling] else { return nil }
        let effectiveHeight = displayClosedNotchHeight
        guard effectiveHeight > 0 else { return nil }
        return effectiveHeight / 38.0
    }

    /// Compact mode gets a rounder opened shape (35 vs 19) — at its smaller
    /// size the standard radius reads square rather than pill-like.
    private var openedInsets: (top: CGFloat, bottom: CGFloat) {
        Defaults[.compactMode] ? compactCornerRadiusInsets.opened : cornerRadiusInsets.opened
    }

    private var closedCornerRadii: (top: CGFloat, bottom: CGFloat) {
        let closed = cornerRadiusInsets.closed
        guard displayClosedNotchHeight > 0 else { return (0, 0) }
        let scale = cornerRadiusScaleFactor ?? 1
        // A notice or a row of lyrics makes it a panel, which looks better rounder.
        let isTall = (closedSize?.height ?? 0) > displayClosedNotchHeight + 12
        return (max(0, closed.top * scale), isTall ? max(18, closed.bottom * scale) : max(0, closed.bottom * scale))
    }

    // MARK: - Shape

    /// What the open notch shows.
    private enum OpenContent: Equatable {
        case approval(ApprovalRequest)
        case notification(SystemNotification)
        case compact
        case tab(NotchViews)
    }

    private var openContent: OpenContent {
        // An open notch with a live notification is showing that; the usual
        // tabs can wait until it's dismissed.
        if let request = pendingApproval { return .approval(request) }
        if let notification = notificationManager.activeNotification { return .notification(notification) }
        // Player only, no tab switching. The exception is a file drag, so the
        // drop has somewhere to land.
        if Defaults[.compactMode], !vm.shelfOpenedByDrag, coordinator.currentView != .timer { return .compact }
        return .tab(coordinator.currentView)
    }

    /// Compact mode drops the tab bar along with the tabs it switches between.
    private var showsHeader: Bool {
        if case .tab = openContent { return !Defaults[.compactMode] }
        return false
    }

    /// What came down on its own, if anything.
    private var card: NotchCard? {
        guard !coordinator.helloAnimationRunning else { return nil }
        // Someone is writing.
        if let session = quickNote.session, session.screenUUID == vm.screenUUID { return .quickNote }
        // Asked for, so it comes whatever else is there, in full screen too.
        if let ringing = countdowns.ringing.first { return .ringing(ringing) }
        // Someone who opened the notch is looking for something else, and the
        // meeting is in the Home tab as well.
        if let notice = meetings.current, vm.notchState == .closed, !coordinator.isScreenLocked,
           !(vm.hideOnClosed && Defaults[.hideNotchOption] == .always) {
            return .meeting(notice)
        }
        return nil
    }

    private func section(_ tab: NotchViews) -> NotchSizing.Section {
        switch tab {
        case .home: .home
        case .agents: .agents(activities: agentFeed.board.activities.count, limits: agentFeed.quotas.count)
        case .shelf: .shelf(isEmpty: shelfState.isEmpty)
        case .notes: .notes(count: coordinator.isScreenLocked ? 0 : clipboard.isShown ? clipboard.items.count : notes.notes.count)
        case .stats: .stats
        case .timer: .timer(rows: countdowns.countdowns.count)
        }
    }

    private var openSize: CGSize {
        switch openContent {
        case .approval(let request):
            CGSize(width: ApprovalExpandedView.width + openedPadding, height: ApprovalExpandedView.height(for: request, closedHeight: displayClosedNotchHeight))
        case .notification:
            CGSize(width: NotificationExpandedView.width + openedPadding, height: 132)
        case .compact:
            CGSize(
                width: CompactHomeView.width + openedPadding,
                height: displayClosedNotchHeight + compactContentHeight + openNotchContentPadding
            )
        case .tab(let tab):
            CGSize(width: openNotchSize.width, height: NotchSizing.openHeight(section(tab), closedHeight: displayClosedNotchHeight))
        }
    }

    private var openedPadding: CGFloat { 2 * (openedInsets.top + openNotchContentPadding) }

    private var bubbleMetrics: NotchBubbleMetrics {
        var width: CGFloat = 64
        if case .countdown(let countdown) = lastBubbleItem { width = countdown.bubbleWidth }
        return NotchBubbleMetrics(width: width, notchHeight: displayClosedNotchHeight)
    }

    /// The second activity, if it may be shown now.
    private var bubbleItem: LiveActivityItem? {
        guard card == nil, vm.notchState == .closed, isBubblePossible, !vm.hideOnClosed, !isNotchHeightZero, !isNotchNarrow,
              visibleNotice == nil, revealedSide != .right, case .activities(let items) = closedNotchContent,
              let second = NotchBubble.second(in: items, selected: min(max(activityIndex, 0), items.count - 1))
        else { return nil }
        return second
    }

    /// Where the shape is to go.
    private var targetMetrics: NotchMetrics {
        if let card {
            let size = card.size(closedHeight: displayClosedNotchHeight)
            return NotchMetrics(width: size.width, height: size.height, topRadius: NotchCard.radii.top, bottomRadius: NotchCard.radii.bottom)
        }
        if vm.notchState == .open {
            let size = openSize
            return NotchMetrics(width: size.width, height: size.height, topRadius: openedInsets.top, bottomRadius: openedInsets.bottom)
        }
        let size = closedSize ?? CGSize(width: vm.closedNotchSize.width, height: displayClosedNotchHeight)
        let radii = closedCornerRadii
        return NotchMetrics(
            width: size.width, height: size.height, topRadius: radii.top, bottomRadius: radii.bottom,
            bubble: bubbleItem == nil ? 0 : 1
        )
    }

    private func moveShape(to target: NotchMetrics) {
        guard let current = surface, closedSize != nil || vm.notchState == .open || card != nil else {
            surface = target
            return
        }
        guard current != target else { return }
        if vm.notchState == .open, target.height < current.height {
            formerNotchRect = notchRectOnScreen(current)
        }
        withAnimation(NotchMotion.shape(growing: target.area >= current.area, reduceMotion: reduceMotion)) {
            surface = target
        }
    }

    private func notchRectOnScreen(_ metrics: NotchMetrics) -> CGRect? {
        getScreenFrame(vm.screenUUID).map {
            CGRect(x: $0.midX - metrics.width / 2, y: $0.maxY - metrics.height, width: metrics.width, height: metrics.height)
        }
    }

    /// The side that's drawn back to the hardware's notch, for the pointer comes in from there.
    private var revealedSide: NotchSide? {
        // What's only there for a moment isn't taken away, nor is a request waiting for an answer.
        guard
            vm.notchState == .closed, card == nil, pendingApproval == nil, !coordinator.helloAnimationRunning,
            !coordinator.expandingView.show, !coordinator.shouldShowSneakPeek(on: vm.screenUUID), headphones.notice == nil
        else {
            return nil
        }
        return notchAvoidance.revealedSide(screenUUID: vm.screenUUID)
    }

    private func recordClosedWidth() {
        guard NotchAvoidanceController.isSupported, vm.notchState == .closed, !isNotchNarrow, let closedSize else { return }
        Task { @MainActor in
            notchAvoidance.updateClosedWidth(closedSize.width, screenUUID: vm.screenUUID)
        }
    }

    /// Whether a live activity has to make way for menu bar items beside the notch.
    private var isNotchNarrow: Bool {
        // An approval blocks an agent until answered, so it stays visible.
        pendingApproval == nil && notchAvoidance.isNarrow(screenUUID: vm.screenUUID)
    }

    private var closedHorizontalPadding: CGFloat {
        isNotchNarrow ? cornerRadiusInsets.closed.top : cornerRadiusInsets.closed.bottom
    }

    /// How wide the closed notch is without a live activity. `closedNotchSize` is 4 points wider
    /// than the hardware's notch, which a narrow one isn't to exceed.
    private var emptyNotchWidth: CGFloat {
        isNotchNarrow
            ? vm.closedNotchSize.width - 4 - 2 * closedHorizontalPadding
            : vm.closedNotchSize.width - 20
    }

    /// Closed-notch activities, newest first. A notification sits in front of
    /// music, so an incoming message takes over the display; when it expires
    /// it drops out of this list on its own and music comes back — no
    /// explicit "restore previous activity" bookkeeping needed.
    private var liveActivities: [LiveActivityItem] {
        var items: [LiveActivityItem] = []

        // An approval blocks an agent until answered, so it goes first.
        if let request = pendingApproval {
            items.append(.approval(request, pending: agentFeed.pendingApprovals.count))
        }

        if let notification = notificationManager.activeNotification {
            items.append(.notification(notification))
        }

        // Agents waiting for you come before music.
        items.append(contentsOf: LiveActivityItem.agents(agentFeed.attentionActivities))

        // Where the bubble has no room, the time left goes before what is only
        // nice to know. Otherwise it is last, and the bubble picks it up.
        let countdown = countdowns.present.map(LiveActivityItem.countdown)
        if let countdown, !isBubblePossible { items.append(countdown) }

        if let quota = agentFeed.alertQuota, quota.usedPercent >= Defaults[.agentQuotaWarningPercent] {
            items.append(.quota(quota))
        }

        let musicIsShowing = (!coordinator.expandingView.show || coordinator.expandingView.type == .music)
            && (musicManager.isPlaying || !musicManager.isPlayerIdle)
            && coordinator.musicLiveActivityEnabled
        // The inline song-change peek is drawn inside the music pill, so it
        // has to bring the pill with it even when the persistent live
        // activity is turned off — otherwise the peek never appears.
        if musicIsShowing || showingInlineMusicPeek {
            items.append(.music)
        }
        if let countdown, isBubblePossible { items.append(countdown) }

        return items
    }

    /// Whether the bubble has a place beside the notch, whatever it would show.
    private var isBubblePossible: Bool {
        showsSecondActivity && notchAvoidance.hasRoom(
            for: NotchOutline.bubbleSpan(notchWidth: closedSize?.width ?? 0, bubble: bubbleMetrics), screenUUID: vm.screenUUID
        )
    }

    /// The approval to show, when approvals are turned on.
    private var pendingApproval: ApprovalRequest? {
        guard Defaults[.agentApprovalsEnabled] else { return nil }
        return agentFeed.pendingApprovals.first
    }

    /// What to announce under the closed notch now. Gives way to everything
    /// that uses the same place for a moment, and stays away wherever live
    /// activities do: in full screen, and while menu bar items need the room.
    private var visibleNotice: AgentNotice? {
        guard vm.notchState == .closed, !vm.hideOnClosed, !isNotchHeightZero, !isNotchNarrow,
              !coordinator.helloAnimationRunning, !coordinator.expandingView.show,
              !coordinator.shouldShowSneakPeek(on: vm.screenUUID), !nowPlayingFallbackNoticeActive, headphones.notice == nil
        else { return nil }
        return agentFeed.notice
    }

    private func noticeWidth(_ notice: AgentNotice) -> CGFloat {
        AgentNoticeMetrics.width(
            for: AgentNoticeText(notice),
            pillWidth: AgentPillMetrics(closedNotchWidth: vm.closedNotchSize.width).totalWidth
        )
    }

    /// On top of the stack.
    private var selectedActivity: LiveActivityItem? {
        guard case .activities(let items) = closedNotchContent, !isNotchNarrow else { return nil }
        return items[min(max(activityIndex, 0), items.count - 1)]
    }

    private enum ClosedNotchContent: Equatable {
        case hello
        case nowPlayingFallback
        case batteryStatus
        case headphones(HeadphoneNotice)
        case osd(SneakContentType)
        case activities([LiveActivityItem])
        case face
        case idle
    }

    private var closedNotchContent: ClosedNotchContent {
        if coordinator.helloAnimationRunning { return .hello }
        if nowPlayingFallbackNoticeActive { return .nowPlayingFallback }
        if coordinator.expandingView.show,
           coordinator.expandingView.type == .battery,
           Defaults[.showPowerStatusNotifications] {
            return .batteryStatus
        }
        if coordinator.shouldShowSneakPeek(on: vm.screenUUID) {
            return .osd(coordinator.sneakPeekState(for: vm.screenUUID).type)
        }
        if let notice = headphones.notice, !vm.hideOnClosed, !isNotchHeightZero { return .headphones(notice) }
        if !liveActivities.isEmpty, !vm.hideOnClosed {
            return .activities(liveActivities)
        }
        if !coordinator.expandingView.show,
           !musicManager.isPlaying,
           musicManager.isPlayerIdle,
           Defaults[.showNotHumanFace],
           !vm.hideOnClosed {
            return .face
        }
        return .idle
    }

    private var shouldDisplayNowPlayingFallbackNotice: Bool {
        vm.notchState == .closed && nowPlayingFallbackNoticeActive
    }

    private var nowPlayingFallbackNoticeActive: Bool {
        guard musicManager.nowPlayingNotice != nil else { return false }

        let selectedScreen = NSScreen.screen(withUUID: coordinator.selectedScreenUUID)
        let targetScreenUUID = selectedScreen?.displayUUID ?? NSScreen.main?.displayUUID
        let currentScreen = vm.screenUUID.flatMap { NSScreen.screen(withUUID: $0) }
        let isConnected = vm.screenUUID == nil || currentScreen != nil
        let isTargetDisplay = vm.screenUUID == nil || vm.screenUUID == targetScreenUUID

        return isConnected
            && isTargetDisplay
            && !isNotchHeightZero
    }

    // If the closed notch height is 0 (any display/setting), display a 10pt nearly-invisible notch
    // instead of fully hiding it. This preserves layout while avoiding visual artifacts.
    private var isNotchHeightZero: Bool { vm.effectiveClosedNotchHeight == 0 }

    private var displayClosedNotchHeight: CGFloat { isNotchHeightZero ? 10 : vm.effectiveClosedNotchHeight }

    var body: some View {
        @Bindable var dropInteraction = vm.dropInteraction

        // Calculate scale based on gesture progress only
        let gestureScale: CGFloat = {
            guard gestureProgress != 0 else { return 1.0 }
            let scaleFactor = 1.0 + gestureProgress * 0.01
            return max(0.6, scaleFactor)
        }()

        notch
            .overlay(alignment: .top) {
                // Below a notice it would take clicks meant for the window there.
                if vm.chinHeight > 0, visibleNotice == nil, let closedSize {
                    Rectangle()
                        .fill(Color.black.opacity(0.01))
                        .frame(width: closedSize.width, height: vm.chinHeight)
                        .offset(y: closedSize.height)
                }
            }
            .frame(maxWidth: windowSize.width, maxHeight: windowSize.height, alignment: .top)
            .ignoresSafeArea(.all)
            .compositingGroup()
            .scaleEffect(
                x: gestureScale,
                y: gestureScale,
                anchor: .top
            )
            .animation(NotchMotion.change, value: gestureProgress)
            .background(dragDetector)
            .preferredColorScheme(.dark)
            .environmentObject(vm)
            .onChange(of: dropInteraction.anyDropZoneTargeting) { _, isTargeted in
                anyDropDebounceTask?.cancel()

                if isTargeted {
                    if Defaults[.boringShelf] && vm.notchState == .closed {
                        if doOpen() {
                            coordinator.currentView = .shelf
                            vm.shelfOpenedByDrag = true
                        }
                    }
                    return
                }

                anyDropDebounceTask = Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(500))
                    guard !Task.isCancelled else { return }

                    if dropInteraction.dropEvent {
                        dropInteraction.dropEvent = false
                        return
                    }

                    dropInteraction.dropEvent = false
                    if !SharingStateManager.shared.preventNotchClose {
                        vm.close()
                    }
                }
            }
    }

    /// The shape with everything on it, and what it does when pointed at.
    private var notch: some View {
        let target = targetMetrics
        return layers
            .modifier(NotchSurface(
                metrics: surface ?? target,
                bubbleMetrics: bubbleMetrics,
                canvas: windowSize,
                extents: notchAvoidance.notchExtents(screenUUID: vm.screenUUID),
                revealed: revealedSide,
                hasShadow: (vm.notchState == .open || isHovering || card != nil) && Defaults[.enableShadow],
                isInvisible: isNotchHeightZero && vm.notchState == .closed && card == nil,
                onHover: { handleHover($0) },
                bubble: { bubble }
            ))
            .onChange(of: target, initial: true) { _, target in moveShape(to: target) }
            .onTapGesture {
                if let card {
                    // Next to the button: the meeting is in the Home tab.
                    if case .meeting = card {
                        meetings.dismiss()
                        openNotch(on: .home)
                    }
                } else if vm.notchState == .closed && !shouldDisplayNowPlayingFallbackNotice {
                    if let activity = noticedActivity {
                        goBack(to: activity)
                        return
                    }
                    // Whoever clicks a notice wants to see the agents.
                    let tab: NotchViews? = if visibleNotice != nil {
                        .agents
                    } else if case .countdown = selectedActivity {
                        .timer
                    } else {
                        nil
                    }
                    openNotch(on: tab)
                }
            }
            .conditionalModifier(Defaults[.enableGestures] && !shouldDisplayNowPlayingFallbackNotice) { view in
                view
                    .panGesture(direction: .down) { translation, phase in
                        handleDownGesture(translation: translation, phase: phase)
                    }
            }
            .conditionalModifier(Defaults[.closeGestureEnabled] && Defaults[.enableGestures] && !shouldDisplayNowPlayingFallbackNotice) { view in
                view
                    .panGesture(direction: .up) { translation, phase in
                        handleUpGesture(translation: translation, phase: phase)
                    }
            }
            .conditionalModifier(Defaults[.enableHorizontalMediaGestures] && Defaults[.enableGestures] && !shouldDisplayNowPlayingFallbackNotice) { view in
                view
                    .panGesture(direction: .left) { translation, phase in
                        handleNextTrackGesture(translation: translation, phase: phase)
                    }
                    .panGesture(direction: .right) { translation, phase in
                        handlePreviousTrackGesture(translation: translation, phase: phase)
                    }
            }
            .onReceive(NotificationCenter.default.publisher(for: .sharingDidFinish)) { _ in
                scheduleCloseIfNotHovering(overNotch: vm)
            }
            // A new notification always takes the front of the stack,
            // even if the user had swiped away to music.
            .onChange(of: notificationManager.activeNotification?.id) { _, newID in
                if newID != nil { activityIndex = 0 }
            }
            .onChange(of: vm.notchState) { _, state in
                if state == .open { agentFeed.dismissNotice() }
                recordClosedWidth()
            }
            .onChange(of: pendingApproval?.id) { _, newID in
                if newID != nil { activityIndex = 0 }
            }
            // Activities disappear on their own (a notification
            // expires, music stops). Keep the selection in range so
            // the stack falls back to whatever is left instead of
            // pointing past the end.
            .onChange(of: liveActivities.count) { _, count in
                if activityIndex >= count { activityIndex = max(count - 1, 0) }
            }
            .onChange(of: card?.id) { _, id in
                // It may have covered an open notch the pointer has left since.
                if id == nil { scheduleCloseIfNotHovering(overNotch: vm) }
            }
            .onChange(of: vm.isPopoverActive) { _, _ in
                scheduleCloseIfNotHovering(overNotch: vm)
            }
            .onChange(of: bubbleItem, initial: true) { _, item in
                // Kept while the bubble goes back in, so that it does not go blank first.
                if let item { lastBubbleItem = item }
            }
            .sensoryFeedback(.alignment, trigger: haptics)
            .contextMenu {
                Button("Settings") {
                    DispatchQueue.main.async {
                        SettingsWindowController.shared.showWindow()
                    }
                }
                .keyboardShortcut(KeyEquivalent(","), modifiers: .command)
            }
    }

    @ViewBuilder
    private var bubble: some View {
        if let item = bubbleItem ?? lastBubbleItem {
            NotchBubbleView(item: item)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onTapGesture {
                    if case .countdown = item { openNotch(on: .timer) } else { openNotch(on: .agents) }
                }
        }
    }

    /// The agent a notice is about, if it is about one and says where that runs.
    private var noticedActivity: AgentActivity? {
        guard let notice = visibleNotice, notice.events.count == 1 else { return nil }
        return agentFeed.board.activities.first { $0.id == notice.events[0].recordID && $0.origin != nil }
    }

    private func goBack(to activity: AgentActivity) {
        agentFeed.dismissNotice()
        Task {
            // The Agents tab says what could not be done.
            if await AgentJump.shared.go(to: activity) != .tab { openNotch(on: .agents) }
        }
    }

    /// - Parameter tab: Where to go. Compact mode has no tabs.
    private func openNotch(on tab: NotchViews?) {
        if doOpen(), let tab, !Defaults[.compactMode] || tab == .timer { coordinator.currentView = tab }
    }
}

// MARK: - Layers

extension ContentView {
    /// What is on the shape. Each layer is as large as it will be in the end,
    /// so nothing is squeezed while the shape is on its way.
    private var layers: some View {
        @Bindable var dropInteraction = vm.dropInteraction

        return ZStack(alignment: .top) {
            if let card {
                NotchCardView(card: card)
                    .padding(.top, displayClosedNotchHeight)
                    .frame(width: card.size(closedHeight: displayClosedNotchHeight).width)
                    .id(card.id)
                    .notchExit()
            } else if vm.notchState == .open {
                openLayer
                    .notchExit()
            } else {
                closedLayer
                    .padding(.horizontal, closedHorizontalPadding)
                    .fixedSize()
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
                        closedSize = size
                        recordClosedWidth()
                    }
                    .environment(\.notchIsGrowing, false)
                    .animation(NotchMotion.shape(growing: visibleNotice != nil, reduceMotion: reduceMotion), value: visibleNotice)
                    .notchExit()
            }
        }
        .onDrop(of: [.fileURL, .url, .utf8PlainText, .plainText, .data], delegate: GeneralDropTargetDelegate(isTargeted: $dropInteraction.generalDropTargeting))
    }

    private var openLayer: some View {
        let size = openSize
        return VStack(spacing: 0) {
            if showsHeader {
                BoringHeader()
                    .frame(height: NotchSizing.headerHeight(closedHeight: displayClosedNotchHeight))
                    .padding(.horizontal, NotchSizing.headerPadding)
                    .padding(.bottom, NotchSizing.headerSpacing)
                    .notchEntrance()
            } else {
                Color.clear
                    .frame(height: displayClosedNotchHeight)
            }
            ZStack(alignment: .top) {
                openSection
            }
            .padding(.horizontal, openedInsets.top + openNotchContentPadding)
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .opacity(gestureProgress != 0 ? 1.0 - min(abs(gestureProgress) * 0.1, 0.3) : 1.0)
    }

    @ViewBuilder
    private var openSection: some View {
        let content = openContent
        switch content {
        case .approval(let request):
            ApprovalExpandedView(request: request)
                .frame(height: openSize.height - displayClosedNotchHeight - openNotchContentPadding)
                .id(request.id)
                .notchEntrance()
                .notchExit()
        case .notification(let notification):
            NotificationExpandedView(notification: notification)
                .frame(width: NotificationExpandedView.width)
                .id(notification.id)
                .notchEntrance()
                .notchExit()
        case .compact:
            CompactHomeView(horizontalMediaGestureFeedback: horizontalMediaGestureFeedback)
                .frame(width: CompactHomeView.width)
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { compactContentHeight = $0 }
                .onHover { hovering in
                    isHoveringMusicArea = hovering
                }
                .onDisappear {
                    isHoveringMusicArea = false
                }
                .notchEntrance()
                .notchExit()
        case .tab(let tab):
            tabContent(tab)
                .frame(height: NotchSizing.contentHeight(section(tab), closedHeight: displayClosedNotchHeight))
                .id(tab)
                .notchExit()
        }
    }

    @ViewBuilder
    private func tabContent(_ tab: NotchViews) -> some View {
        switch tab {
        case .home:
            NotchHomeView(
                horizontalMediaGestureFeedback: horizontalMediaGestureFeedback,
                isHoveringMusicArea: $isHoveringMusicArea
            )
        case .agents:
            AgentsTabView()
                .onReceive(agentFeed.board.objectWillChange) { _ in
                    // The height follows the number of rows, but only here.
                    Task { @MainActor in agentRowsVersion += 1 }
                }
        case .shelf:
            ShelfView(dropInteraction: vm.dropInteraction)
                .notchEntrance()
        case .notes:
            NotesTabView()
        case .stats:
            SystemStatsView()
                .notchEntrance()
        case .timer:
            TimerPanel()
        }
    }

    @ViewBuilder
    private var closedLayer: some View {
        switch closedNotchContent {
        case .hello:
            HelloAnimation(onFinish: {
                vm.closeHello()
            })
            .frame(width: getClosedNotchSize().width, height: 80)
            .padding(.top, 40)
            .notchExit()
        case .nowPlayingFallback:
            if let notice = musicManager.nowPlayingNotice {
                nowPlayingFallbackNotice(notice)
                    .notchEntrance()
                    .notchExit()
            }
        case .batteryStatus:
            PowerStatusNotice(notchWidth: vm.closedNotchSize.width, height: displayClosedNotchHeight)
                .notchEntrance()
                .notchExit()
        case .headphones(let notice):
            HeadphoneNoticeView(notice: notice, notchWidth: vm.closedNotchSize.width, height: displayClosedNotchHeight)
                .notchEntrance()
                .notchExit()
        case .osd(let type) where type != .music && type != .battery && Defaults[.inlineOSD]:
            InlineOSD(
                type: coordinator.binding(for: vm.screenUUID).type,
                value: coordinator.binding(for: vm.screenUUID).value,
                icon: coordinator.binding(for: vm.screenUUID).icon,
                accent: coordinator.binding(for: vm.screenUUID).accent,
                hoverAnimation: $isHovering,
                gestureProgress: $gestureProgress
            )
            .notchEntrance()
            .notchExit()
        case .osd, .activities, .face, .idle:
            VStack(alignment: .leading, spacing: 0) {
                closedRow
                sneakPeekRow
            }
            .agentNotice(visibleNotice, width: visibleNotice.map(noticeWidth) ?? 0)
            .notchExit()
        }
    }

    /// The row beside the hardware's notch.
    @ViewBuilder
    private var closedRow: some View {
        if showsActivities {
            LiveActivityStack(items: liveActivities, index: $activityIndex) { item in
                switch item {
                case .notification(let notification):
                    NotificationLiveActivity(notification: notification)
                case .agent, .waitingAgents, .approval, .quota:
                    if let pill = item.agentPill {
                        AgentLiveActivity(content: pill)
                    }
                case .countdown(let countdown):
                    CountdownLiveActivity(countdown: countdown)
                case .music:
                    MusicLiveActivity()
                        .frame(alignment: .center)
                        .closedNotchLyrics(isBelowNotch: $hasLyricsBelowNotch, isHidden: visibleNotice != nil)
                }
            }
            .notchEntrance()
            .notchExit()
        } else if showsFace {
            BoringFaceAnimation()
                .notchEntrance()
                .notchExit()
        } else if !vm.hasNotch {
            // idle notch height is halved on non notch display
            Color.clear.frame(width: vm.closedNotchSize.width - 20, height: 11)
        } else {
            Color.clear.frame(width: emptyNotchWidth, height: displayClosedNotchHeight)
        }
    }

    private var showsActivities: Bool {
        !liveActivities.isEmpty && !vm.hideOnClosed && !isNotchNarrow
    }

    private var showsFace: Bool {
        !coordinator.expandingView.show && !musicManager.isPlaying && musicManager.isPlayerIdle
            && Defaults[.showNotHumanFace] && !vm.hideOnClosed && !isNotchNarrow
    }

    /// Volume and the like, or the song, for a moment.
    @ViewBuilder
    private var sneakPeekRow: some View {
        if coordinator.shouldShowSneakPeek(on: vm.screenUUID) {
            let state = coordinator.sneakPeekState(for: vm.screenUUID)
            if state.type == .music {
                if !vm.hideOnClosed && Defaults[.sneakPeekStyles] == .standard {
                    HStack(alignment: .center) {
                        Image(systemName: "music.note")
                        GeometryReader { geo in
                            MarqueeText(musicManager.songTitle + " - " + musicManager.artistName, color: Defaults[.playerColorTinting] ? Color(nsColor: musicManager.avgColor).ensureMinimumBrightness(factor: 0.6) : .gray, delayDuration: 1.0, frameWidth: geo.size.width)
                        }
                    }
                    .foregroundStyle(.gray)
                    .padding(.bottom, 10)
                    .notchEntrance()
                    .notchExit()
                }
            } else if state.type != .battery && !Defaults[.inlineOSD] {
                SystemEventIndicatorModifier(
                    eventType: coordinator.binding(for: vm.screenUUID).type,
                    value: coordinator.binding(for: vm.screenUUID).value,
                    icon: coordinator.binding(for: vm.screenUUID).icon,
                    accent: coordinator.binding(for: vm.screenUUID).accent,
                    sendEventBack: { newVal in
                        switch coordinator.sneakPeekState(for: vm.screenUUID).type {
                        case .volume:
                            VolumeManager.shared.setAbsolute(Float32(newVal))
                        case .brightness:
                            BrightnessManager.shared.setAbsolute(value: Float32(newVal))
                        default:
                            break
                        }
                    }
                )
                .padding(.bottom, 10)
                .padding(.leading, 4)
                .padding(.trailing, 8)
                .notchEntrance()
                .notchExit()
            }
        }
    }

    @ViewBuilder
    private func nowPlayingFallbackNotice(_ notice: NowPlayingFallbackNotice) -> some View {
        HStack(spacing: 11) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.orange)
                .frame(width: 24, height: 24)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(notice.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)

                Text(notice.subtitle)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.62))
            }
            .lineLimit(2)

            Spacer(minLength: 5)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .frame(width: nowPlayingFallbackNoticeWidth)
        .frame(minHeight: 58)
        .accessibilityElement(children: .combine)
        .onAppear {
            if musicManager.markNowPlayingNoticePresented(notice.id) {
                announceNowPlayingFallbackNotice(notice)
            }
        }
    }

    private func announceNowPlayingFallbackNotice(_ notice: NowPlayingFallbackNotice) {
        let announcement = "\(String(localized: notice.title)). \(String(localized: notice.subtitle))."
        NSAccessibility.post(
            element: NSApplication.shared,
            notification: .announcementRequested,
            userInfo: [
                .announcement: announcement,
                .priority: NSAccessibilityPriorityLevel.high.rawValue
            ]
        )
    }

    @ViewBuilder
    func BoringFaceAnimation() -> some View {
        HStack {
            Rectangle()
                .fill(.black)
                .frame(width: vm.closedNotchSize.width + 20)
            let faceScale = min(1.0, displayClosedNotchHeight / 30.0)
            AnimatedFace(height: 24.0 * faceScale, width: 30.0 * faceScale)
        }.frame(
            height: displayClosedNotchHeight,
            alignment: .center
        )
    }

    /// True while the song-change peek is expanding the closed pill inline.
    private var showingInlineMusicPeek: Bool {
        coordinator.expandingView.show
            && coordinator.expandingView.type == .music
            && Defaults[.sneakPeekStyles] == .inline
    }

    /// Width of the black centre section of the closed music pill.
    ///
    /// Derived from the real notch width rather than the previous hard-coded
    /// 380. That constant assumed a particular notch size: the title sits
    /// left of the cutout and the artist right of it, separated by a spacer
    /// as wide as the notch itself, so on a wider notch there was no room
    /// left for the artist and the labels collided. Sizing from
    /// closedNotchSize keeps a fixed label budget either side whatever the
    /// hardware is, and keeps liveActivityEdgeMargin in play so content
    /// clears the bezel — the inline path had dropped it entirely.
    private var musicActivityCenterWidth: CGFloat {
        let margin = vm.closedNotchSize.width - 4 + (2 * liveActivityEdgeMargin)
        guard showingInlineMusicPeek else { return margin }
        return margin + (2 * inlineMusicPeekLabelWidth)
    }

    @ViewBuilder
    func MusicLiveActivity() -> some View {
        HStack(spacing: 0) {
            // Closed-mode album art: scale padding and corner radius according to cornerRadiusScaleFactor
            let baseArtSize = displayClosedNotchHeight - 12
            let scaledArtSize: CGFloat = {
                if let scale = cornerRadiusScaleFactor {
                    return displayClosedNotchHeight - 12 * scale
                }
                return baseArtSize
            }()
            // The art's top/bottom gap to the pill; the leading offset below
            // trims the row's edge slack down to this same inset.
            let artVerticalInset = (displayClosedNotchHeight - scaledArtSize) / 2

            let closedCornerRadius: CGFloat = {
                let base = MusicPlayerImageSizes.cornerRadiusInset.closed
                if let scale = cornerRadiusScaleFactor {
                    return max(0, base * scale)
                }
                return base
            }()

            Image(nsImage: musicManager.albumArt)
                .resizable().scaledToFit()
                .clipShape(
                    RoundedRectangle(
                        cornerRadius: closedCornerRadius)
                )
                .frame(
                    width: scaledArtSize,
                    height: scaledArtSize
                )
                .offset(x: artVerticalInset - liveActivityEdgeMargin)

            Rectangle()
                .fill(.black)
                .overlay(
                    // .center, not .top: the album art beside this is
                    // vertically centered, so top-aligned labels sat visibly
                    // high against it.
                    HStack(alignment: .center) {
                        if coordinator.expandingView.show
                            && coordinator.expandingView.type == .music {
                            MarqueeText(
                                musicManager.songTitle,
                                color: Defaults[.coloredSpectrogram]
                                    ? Color(nsColor: musicManager.avgColor) : Color.gray,
                                delayDuration: 0.4,
                                frameWidth: inlineMusicPeekLabelWidth
                            )
                            .opacity(
                                (coordinator.expandingView.show
                                    && Defaults[.sneakPeekStyles] == .inline)
                                    ? 1 : 0
                            )
                            Spacer(minLength: vm.closedNotchSize.width)
                            // Song Artist
                            Text(musicManager.artistName)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .frame(width: inlineMusicPeekLabelWidth, alignment: .trailing)
                                .foregroundStyle(
                                    Defaults[.coloredSpectrogram]
                                        ? Color(nsColor: musicManager.avgColor)
                                        : Color.gray
                                )
                                .opacity(
                                    (coordinator.expandingView.show
                                        && coordinator.expandingView.type == .music
                                        && Defaults[.sneakPeekStyles] == .inline)
                                        ? 1 : 0
                                )
                        }
                    }
                    .padding(.horizontal, 8)
                )
                .frame(width: musicActivityCenterWidth)

            HStack {
                MusicVisualizer(
                    isPlaying: musicManager.isPlaying,
                    tintColor: Defaults[.coloredSpectrogram]
                    ? Color(nsColor: musicManager.avgColor).ensureMinimumBrightness(factor: 0.5)
                    : Color.gray
                )
                .frame(width: 18, height: 12)
            }
            .frame(
                width: max(
                    0,
                    displayClosedNotchHeight - 12
                        + gestureProgress / 2
                ),
                height: max(
                    0,
                    displayClosedNotchHeight - 12
                ),
                alignment: .center
            )
        }
        .frame(
            height: displayClosedNotchHeight,
            alignment: .center
        )
    }

    @ViewBuilder
    var dragDetector: some View {
        @Bindable var dropInteraction = vm.dropInteraction

        if Defaults[.boringShelf] && vm.notchState == .closed && !shouldDisplayNowPlayingFallbackNotice {
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        .onDrop(of: [.fileURL, .url, .utf8PlainText, .plainText, .data], isTargeted: $dropInteraction.dragDetectorTargeting) { providers in
            dropInteraction.dropEvent = true
            ShelfStateViewModel.shared.load(providers)
            return true
        }
        } else {
            EmptyView()
        }
    }
}

// MARK: - Gesture & Hover Handling

extension ContentView {
    @discardableResult
    private func doOpen() -> Bool {
        vm.open()
    }

    // MARK: - Hover Management

    /// Closes the open notch after the hover grace period unless a popover
    /// still owns the pointer.
    private func scheduleCloseIfNotHovering(overNotch notchViewModel: BoringViewModel) {
        guard notchViewModel.notchState == .open,
              !isHovering,
              !notchViewModel.isPopoverActive else { return }
        hoverTask?.cancel()
        hoverTask = Task {
            try? await Task.sleep(for: .milliseconds(hoverExitDelayMilliseconds))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                if self.vm.notchState == .open,
                   !self.isHovering,
                   !self.vm.isPopoverActive,
                   !SharingStateManager.shared.preventNotchClose {
                    self.vm.close()
                }
            }
        }
    }

    /// A few points beside it are as good, for whoever aims at the edge.
    private func isOnClosedNotch(_ point: CGPoint) -> Bool {
        guard vm.notchState == .closed, let rect = notchRectOnScreen(targetMetrics) else { return true }
        // At the very top the pointer is on the edge of the display, not inside.
        return rect.insetBy(dx: -4, dy: -4).contains(point)
    }

    private var isPointerBelowNotch: Bool {
        guard let screenFrame = getScreenFrame(vm.screenUUID) else { return false }
        return NSEvent.mouseLocation.y < screenFrame.maxY - displayClosedNotchHeight
    }

    private func handleHover(_ hovering: Bool) {
        if coordinator.firstLaunch { return }
        hoverTask?.cancel()

        if hovering, isRevealingForPointer() {
            // It's for what's behind the notch that the pointer is here, unless it moves on to
            // the hardware's.
            hoverTask = Task {
                while isRevealingForPointer() {
                    try? await Task.sleep(for: .milliseconds(30))
                    guard !Task.isCancelled else { return }
                }
                if notchAvoidance.isPointerOnNotch(screenUUID: vm.screenUUID) {
                    handleHover(true)
                }
            }
            return
        }

        if hovering {
            formerNotchRect = nil
            withAnimation(animationSpring) {
                isHovering = true
            }

            // Freeze the dismiss countdown the moment the pointer arrives,
            // not when the notch finishes opening. Opening waits out
            // minimumHoverDuration plus an animation, and a notification
            // near the end of its life would expire during that — so it
            // vanished exactly as the notch opened around it.
            if notificationManager.activeNotification != nil {
                notificationManager.holdActive()
            }

            if card != nil {
                meetings.hold()
                return
            }

            if vm.notchState == .closed && Defaults[.enableHaptics] {
                haptics.toggle()
            }

            guard vm.notchState == .closed,
                  !shouldDisplayNowPlayingFallbackNotice,
                  !coordinator.shouldShowSneakPeek(on: vm.screenUUID),
                  Defaults[.openNotchOnHover] else { return }

            hoverTask = Task {
                try? await Task.sleep(for: .seconds(Defaults[.minimumHoverDuration]))
                // On its way to the menu bar the pointer only passes by.
                // While the notch folds it may still be under the pointer, and gone a moment later.
                guard await PointerIntent.rests(where: isOnClosedNotch) else { return }
                // Lyrics and notices cover the top of other windows. Pointing there is no reason to
                // open the notch.
                var wasBelowNotch = false
                while !Task.isCancelled, hasLyricsBelowNotch || visibleNotice != nil, isPointerBelowNotch {
                    wasBelowNotch = true
                    try? await Task.sleep(for: .milliseconds(100))
                }
                // The row may have gone from under the pointer before that was reported.
                guard !Task.isCancelled, !(wasBelowNotch && isPointerBelowNotch) else { return }

                await MainActor.run {
                    guard self.vm.notchState == .closed,
                          self.isHovering, self.card == nil,
                          !self.shouldDisplayNowPlayingFallbackNotice,
                          !self.coordinator.shouldShowSneakPeek(on: self.vm.screenUUID) else { return }

                    self.doOpen()
                }
            }
        } else {
            hoverTask = Task {
                try? await Task.sleep(for: .milliseconds(hoverExitDelayMilliseconds))
                // A shorter tab may leave the pointer outside without it having moved.
                while !Task.isCancelled, let rect = formerNotchRect, vm.notchState == .open,
                      rect.contains(NSEvent.mouseLocation) {
                    try? await Task.sleep(for: .milliseconds(100))
                }
                guard !Task.isCancelled else { return }
                formerNotchRect = nil

                await MainActor.run {
                    withAnimation(animationSpring) {
                        self.isHovering = false
                    }

                    self.meetings.resume()
                    // Pointer left — let the notification age out again.
                    self.notificationManager.resumeDismiss()

                    if self.vm.notchState == .open,
                       !self.vm.isPopoverActive,
                       !SharingStateManager.shared.preventNotchClose {
                        self.vm.close()
                    }
                }
            }
        }
    }

    private func isRevealingForPointer() -> Bool {
        notchAvoidance.followPointer()
        return revealedSide != nil
    }

    // MARK: - Gesture Handling

    private func handleDownGesture(translation: CGFloat, phase: NSEvent.Phase) {
        guard vm.notchState == .closed, card == nil else { return }

        if phase == .ended {
            withAnimation(animationSpring) { gestureProgress = .zero }
            return
        }

        // Scrolling reports the whole window; it has to begin on the notch.
        guard gestureProgress != .zero || isOnClosedNotch(PointerIntent.location()) else { return }

        withAnimation(animationSpring) {
            gestureProgress = (translation / Defaults[.gestureSensitivity]) * 20
        }

        if translation > Defaults[.gestureSensitivity] {
            if Defaults[.enableHaptics] {
                haptics.toggle()
            }
            withAnimation(animationSpring) {
                gestureProgress = .zero
            }
            doOpen()
        }
    }

    private func handleUpGesture(translation: CGFloat, phase: NSEvent.Phase) {
        if case .meeting = card {
            if translation > Defaults[.gestureSensitivity] / 4 { meetings.dismiss() }
            return
        }
        guard vm.notchState == .open && !vm.isHoveringCalendar else { return }

        withAnimation(animationSpring) {
            gestureProgress = (translation / Defaults[.gestureSensitivity]) * -20
        }

        if phase == .ended {
            withAnimation(animationSpring) {
                gestureProgress = .zero
            }
        }

        if translation > Defaults[.gestureSensitivity] {
            withAnimation(animationSpring) {
                isHovering = false
            }
            if !SharingStateManager.shared.preventNotchClose {
                gestureProgress = .zero
                vm.close()
            }

            if Defaults[.enableHaptics] {
                haptics.toggle()
            }
        }
    }

    private func handleNextTrackGesture(translation: CGFloat, phase: NSEvent.Phase) {
        handleHorizontalMediaGesture(translation: translation, phase: phase, feedback: -1) {
            musicManager.nextTrack()
        }
    }

    private func handlePreviousTrackGesture(translation: CGFloat, phase: NSEvent.Phase) {
        handleHorizontalMediaGesture(translation: translation, phase: phase, feedback: 1) {
            musicManager.previousTrack()
        }
    }

    private func handleHorizontalMediaGesture(
        translation: CGFloat,
        phase: NSEvent.Phase,
        feedback: CGFloat,
        action: () -> Void
    ) {
        guard isHorizontalMediaGestureContext else {
            resetHorizontalMediaGesture()
            return
        }
        guard phase != .ended else {
            resetHorizontalMediaGesture()
            return
        }
        guard !horizontalMediaGestureTriggered else { return }
        guard translation > Defaults[.gestureSensitivity] else { return }

        horizontalMediaGestureTriggered = true
        triggerHorizontalMediaFeedback(feedback)
        action()

        if Defaults[.enableHaptics] {
            haptics.toggle()
        }
    }

    private func resetHorizontalMediaGesture() {
        horizontalMediaGestureTriggered = false
    }

    private func triggerHorizontalMediaFeedback(_ feedback: CGFloat) {
        withAnimation(NotchMotion.touch) {
            horizontalMediaGestureFeedback = feedback
            if vm.notchState == .closed {
                gestureProgress = 2
            }
        }

        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(140))
            withAnimation(animationSpring) {
                horizontalMediaGestureFeedback = .zero
                if vm.notchState == .closed {
                    gestureProgress = .zero
                }
            }
        }
    }

    private var isHorizontalMediaGestureContext: Bool {
        switch vm.notchState {
        case .closed:
            guard !vm.hideOnClosed else { return false }

            if coordinator.shouldShowSneakPeek(on: vm.screenUUID) {
                return coordinator.sneakPeekState(for: vm.screenUUID).type == .music
            }

            guard !coordinator.expandingView.show || coordinator.expandingView.type == .music else {
                return false
            }

            return coordinator.musicLiveActivityEnabled && (musicManager.isPlaying || !musicManager.isPlayerIdle)

        case .open:
            if Defaults[.compactMode] {
                return !musicManager.isPlayerIdle && isHoveringMusicArea
            }
            return coordinator.currentView == .home && !musicManager.isPlayerIdle && isHoveringMusicArea
        }
    }
}

struct FullScreenDropDelegate: DropDelegate {
    @Binding var isTargeted: Bool
    let onDrop: () -> Void

    func dropEntered(info _: DropInfo) {
        isTargeted = true
    }

    func dropExited(info _: DropInfo) {
        isTargeted = false
    }

    func performDrop(info _: DropInfo) -> Bool {
        isTargeted = false
        onDrop()
        return true
    }
}

struct GeneralDropTargetDelegate: DropDelegate {
    @Binding var isTargeted: Bool

    func dropEntered(info: DropInfo) {
        isTargeted = true
    }

    func dropExited(info: DropInfo) {
        isTargeted = false
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        return DropProposal(operation: .cancel)
    }

    func performDrop(info: DropInfo) -> Bool {
        return false
    }
}

#Preview {
    let vm = BoringViewModel(camera: CameraModel())
    vm.open()
    return ContentView()
        .environmentObject(vm)
        .frame(width: vm.notchSize.width, height: vm.notchSize.height)
}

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
    @ObservedObject private var quickNote = QuickNoteController.shared
    @ObservedObject private var headphones = HeadphoneBattery.shared
    @ObservedObject private var notices = NoticeQueue.shared
    @ObservedObject private var microphone = MicrophoneMute.shared

    @ObservedObject private var shelfState = ShelfStateViewModel.shared
    @Default(.agentActivityFeedEnabled) private var agentsEnabled
    @Default(.showCalendar) private var calendarEnabled
    @Default(.boringShelf) private var shelfEnabled
    @Default(.quickNotesEnabled) private var notesEnabled
    @Default(.timersEnabled) private var timersEnabled
    @Default(.systemStatsEnabled) private var statsEnabled
    @Default(.settingsIconInNotch) private var hasSettingsButton
    @Default(.showMicrophoneButton) private var hasMicrophoneButton
    @Default(.coloredSpectrogram) private var hasColoredBars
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

    /// The section with its name on top. Compact mode has none.
    private var openedSection: NotchViews? {
        if case .tab(let tab) = openContent, !Defaults[.compactMode] { return tab }
        return nil
    }

    /// What is in the bar below the open notch.
    private var barItems: [SectionBarItem] {
        guard openedSection != nil else { return [] }
        let hasTabs = ((!shelfState.isEmpty || coordinator.alwaysShowTabs) && shelfEnabled)
            || statsEnabled || agentsEnabled || notesEnabled || calendarEnabled || timersEnabled
        return SectionBarItem.items(
            tabs: hasTabs ? visibleTabs(
                agentsEnabled: agentsEnabled, calendarEnabled: calendarEnabled, shelfEnabled: shelfEnabled,
                notesEnabled: notesEnabled, timersEnabled: timersEnabled, statsEnabled: statsEnabled
            ) : [],
            // While muted there is always a way back.
            hasMicrophone: microphone.isMuted || (hasMicrophoneButton && microphone.isAvailable),
            hasSettings: hasSettingsButton
        )
    }

    /// Nothing as soon as the notch is to close, so that the bar does not hold the pointer.
    private var barSize: CGSize {
        vm.notchState == .open && card == nil ? SectionBarMetrics.size(buttons: barItems.count) : .zero
    }

    /// What came down on its own, if anything.
    private var card: NotchCard? {
        guard !coordinator.helloAnimationRunning else { return nil }
        // Someone is writing.
        if let session = quickNote.session, session.screenUUID == vm.screenUUID {
            // The open notch has a place for it.
            return session.isInline && vm.notchState == .open ? nil : .quickNote
        }
        // Asked for, so it comes whatever else is there, in full screen too.
        if let ringing = countdowns.ringing.first { return .ringing(ringing) }
        // Someone who opened the notch is looking for something else, and the
        // meeting is in there as well.
        if let notice = meetings.current, vm.notchState == .closed, !coordinator.isScreenLocked,
           !(vm.hideOnClosed && Defaults[.hideNotchOption] == .always) {
            return .meeting(notice)
        }
        return nil
    }

    private var openSize: CGSize {
        switch openContent {
        case .approval:
            NotchSizing.openSize(.agents, closedNotchWidth: vm.closedNotchSize.width)
        case .notification:
            CGSize(width: NotificationExpandedView.width + openedPadding, height: 132)
        case .compact:
            CGSize(
                width: CompactHomeView.width + openedPadding,
                height: displayClosedNotchHeight + compactContentHeight + openNotchContentPadding
            )
        case .tab(let tab):
            NotchSizing.openSize(tab, closedNotchWidth: vm.closedNotchSize.width)
        }
    }

    private var openedPadding: CGFloat { 2 * (openedInsets.top + openNotchContentPadding) }

    /// The closed notch grows a little under the pointer, before it opens.
    static let hoverGrowth = CGSize(width: 12, height: 4)

    private var growsUnderPointer: Bool {
        isHovering && vm.notchState == .closed && !isNotchHeightZero && !isNotchNarrow && !vm.hideOnClosed && revealedSide == nil
            && !coordinator.isInterruptShowing && !nowPlayingFallbackNoticeActive
    }

    /// Where the shape is to go.
    private var targetMetrics: NotchMetrics {
        if let card {
            let size = card.size(closedHeight: displayClosedNotchHeight)
            return NotchMetrics(width: size.width, height: size.height, topRadius: NotchCard.radii.top, bottomRadius: NotchCard.radii.bottom)
        }
        if vm.notchState == .open {
            let size = openSize
            return NotchMetrics(
                width: size.width, height: size.height, topRadius: openedInsets.top, bottomRadius: openedInsets.bottom,
                bar: barSize.width > 0 ? 1 : 0
            )
        }
        let size = closedSize ?? CGSize(width: vm.closedNotchSize.width, height: displayClosedNotchHeight)
        let radii = closedCornerRadii
        let growth = growsUnderPointer ? Self.hoverGrowth : .zero
        return NotchMetrics(
            width: size.width + growth.width, height: size.height + growth.height, topRadius: radii.top, bottomRadius: radii.bottom
        )
    }

    private func moveShape(to target: NotchMetrics) {
        guard let current = surface, closedSize != nil || vm.notchState == .open || card != nil else {
            surface = target
            return
        }
        guard current != target else { return }
        if vm.notchState == .open, target.height < current.height || target.width < current.width {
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
            !coordinator.shouldShowSneakPeek(on: vm.screenUUID), notices.current == nil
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

    /// What stays beside the closed notch, if anything. See `ClosedActivity`.
    private var activity: ClosedActivity? {
        guard !vm.hideOnClosed else { return nil }
        return ClosedActivity.first(
            approvals: Defaults[.agentApprovalsEnabled] ? agentFeed.pendingApprovals : [],
            waiting: agentFeed.attentionActivities,
            meeting: meetings.upcoming,
            countdown: countdowns.present,
            working: agentFeed.workingActivities,
            hasMusic: coordinator.musicLiveActivityEnabled && (musicManager.isPlaying || !musicManager.isPlayerIdle)
        )
    }

    /// The light along the edge of the closed notch.
    private var contour: ContourStyle? {
        guard vm.notchState == .closed, card == nil, !isNotchHeightZero, !isNotchNarrow, !coordinator.helloAnimationRunning,
              !nowPlayingFallbackNoticeActive, let activity
        else { return nil }
        return activity.contour ?? musicManager.contour
    }

    /// The approval to show, when approvals are turned on.
    private var pendingApproval: ApprovalRequest? {
        guard Defaults[.agentApprovalsEnabled] else { return nil }
        return agentFeed.pendingApprovals.first
    }

    /// Whose turn it is under the closed notch. Gives way to everything that
    /// uses the same place for a moment, and stays away wherever live
    /// activities do: in full screen, and while menu bar items need the room.
    private var visibleNotice: ClosedNotice? {
        guard vm.notchState == .closed, !vm.hideOnClosed, !isNotchHeightZero, !isNotchNarrow,
              !coordinator.helloAnimationRunning, !coordinator.shouldShowSneakPeek(on: vm.screenUUID), !nowPlayingFallbackNoticeActive
        else { return nil }
        return notices.current
    }

    /// The two that take a row below the notch.
    private var agentNotice: AgentNotice? { visibleNotice == .agents ? agentFeed.notice : nil }
    private var showsSong: Bool { visibleNotice == .song && !musicManager.songTitle.isEmpty }
    private var hasNoticeRow: Bool { agentNotice != nil || showsSong }

    private func noticeWidth(_ notice: AgentNotice) -> CGFloat {
        AgentNoticeMetrics.width(
            for: AgentNoticeText(notice),
            pillWidth: AgentPillMetrics(closedNotchWidth: vm.closedNotchSize.width).totalWidth
        )
    }

    private enum ClosedNotchContent: Equatable {
        case hello
        case nowPlayingFallback
        case osd(SneakContentType)
        case power
        case headphones(HeadphoneNotice)
        case app(SystemNotification)
        /// An activity, the face or nothing, with a notice below or without.
        case row
    }

    private var closedNotchContent: ClosedNotchContent {
        if coordinator.helloAnimationRunning { return .hello }
        if nowPlayingFallbackNoticeActive { return .nowPlayingFallback }
        if coordinator.shouldShowSneakPeek(on: vm.screenUUID) {
            return .osd(coordinator.sneakPeekState(for: vm.screenUUID).type)
        }
        switch visibleNotice {
        case .power: return .power
        case .headphones: if let notice = headphones.notice { return .headphones(notice) }
        case .app: if let notification = notificationManager.activeNotification { return .app(notification) }
        case .agents, .song, nil: break
        }
        return .row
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
                if vm.chinHeight > 0, !hasNoticeRow, let closedSize {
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
                barSize: barSize,
                canvas: windowSize,
                extents: notchAvoidance.notchExtents(screenUUID: vm.screenUUID),
                revealed: revealedSide,
                hasShadow: (vm.notchState == .open || isHovering || card != nil) && Defaults[.enableShadow],
                isInvisible: isNotchHeightZero && vm.notchState == .closed && card == nil,
                contour: contour,
                isContourThick: isHovering,
                onHover: { handleHover($0) },
                bar: { SectionBar(items: barItems) }
            ))
            .onChange(of: target, initial: true) { _, target in moveShape(to: target) }
            .onTapGesture {
                if let card {
                    // Next to the button: the meeting is in the open notch.
                    if case .meeting = card {
                        meetings.dismiss()
                        openNotch(on: calendarEnabled ? .today : .home)
                    }
                } else if vm.notchState == .closed && !shouldDisplayNowPlayingFallbackNotice {
                    if let activity = noticedActivity {
                        goBack(to: activity)
                    } else {
                        openNotch(on: clickedSection)
                    }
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
            .onChange(of: vm.notchState) { _, state in
                if state == .open { agentFeed.dismissNotice() } else { quickNote.cancelInline() }
                recordClosedWidth()
            }
            .onChange(of: card?.id) { _, id in
                // It may have covered an open notch the pointer has left since.
                if id == nil { scheduleCloseIfNotHovering(overNotch: vm) }
            }
            .onChange(of: vm.isPopoverActive) { _, _ in
                scheduleCloseIfNotHovering(overNotch: vm)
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

    /// Where a click on the closed notch leads: to what it shows.
    private var clickedSection: NotchViews? {
        if agentNotice != nil { return .agents }
        return switch activity {
        case .waiting, .working: .agents
        case .meeting: calendarEnabled ? .today : .home
        case .countdown: notesEnabled ? .notes : .timer
        case .approval, .music, nil: nil
        }
    }

    /// The agent a notice is about, if it is about one and says where that runs.
    private var noticedActivity: AgentActivity? {
        guard let notice = agentNotice, notice.events.count == 1 else { return nil }
        return agentFeed.board.activities.first { $0.id == notice.events[0].recordID && $0.origin != nil }
    }

    private func goBack(to activity: AgentActivity) {
        agentFeed.dismissNotice()
        Task {
            // The Agents section says what could not be done.
            if await AgentJump.shared.go(to: activity) != .tab { openNotch(on: .agents) }
        }
    }

    /// - Parameter tab: Where to go. Compact mode has no sections.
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
                    .animation(NotchMotion.quick, value: activity?.id)
                    .notchExit()
            }
        }
        .onDrop(of: [.fileURL, .url, .utf8PlainText, .plainText, .data], delegate: GeneralDropTargetDelegate(isTargeted: $dropInteraction.generalDropTargeting))
    }

    private var openLayer: some View {
        let size = openSize
        return VStack(spacing: 0) {
            // Also there when empty: nothing goes behind the hardware's notch.
            ZStack {
                if let openedSection {
                    SectionHeader(section: openedSection)
                        .notchEntrance()
                } else if pendingApproval != nil {
                    ApprovalHeader()
                        .notchEntrance()
                }
            }
            .padding(.horizontal, cornerRadiusInsets.opened.top + NotchSizing.sidePadding)
            .frame(maxWidth: .infinity)
            .frame(height: hasTallHeader ? NotchSizing.headerHeight(closedHeight: displayClosedNotchHeight) : displayClosedNotchHeight)
            ZStack(alignment: .top) {
                openContentView
            }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .opacity(gestureProgress != 0 ? 1.0 - min(abs(gestureProgress) * 0.1, 0.3) : 1.0)
    }

    private var hasTallHeader: Bool { openedSection != nil || pendingApproval != nil }

    @ViewBuilder
    private var openContentView: some View {
        let content = openContent
        switch content {
        case .approval(let request):
            ApprovalExpandedView(request: request)
                .frame(
                    width: NotchSizing.contentWidth(.agents, closedNotchWidth: vm.closedNotchSize.width),
                    height: NotchSizing.contentHeight(closedHeight: displayClosedNotchHeight)
                )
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
                .frame(
                    width: NotchSizing.contentWidth(tab, closedNotchWidth: vm.closedNotchSize.width),
                    height: NotchSizing.contentHeight(closedHeight: displayClosedNotchHeight)
                )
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
            AgentsTabView(height: NotchSizing.contentHeight(closedHeight: displayClosedNotchHeight))
        case .today:
            TodaySection()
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
        case .power:
            PowerStatusNotice(notchWidth: vm.closedNotchSize.width, height: displayClosedNotchHeight)
                .notchEntrance()
                .notchExit()
        case .headphones(let notice):
            HeadphoneNoticeView(notice: notice, notchWidth: vm.closedNotchSize.width, height: displayClosedNotchHeight)
                .notchEntrance()
                .notchExit()
        case .app(let notification):
            NotificationLiveActivity(notification: notification, count: notificationManager.burst)
                .notchEntrance()
                .notchExit()
        case .osd(let type) where type != .battery && Defaults[.inlineOSD]:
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
        case .osd:
            VStack(alignment: .leading, spacing: 0) {
                closedRow
                osdRow
            }
            .notchExit()
        case .row:
            closedRow
                .agentNotice(agentNotice, width: agentNotice.map(noticeWidth) ?? 0)
                .songNotice(isShown: showsSong)
                .notchExit()
        }
    }

    /// The row beside the hardware's notch.
    @ViewBuilder
    private var closedRow: some View {
        if let activity, !isNotchNarrow {
            Group {
                switch activity {
                case .approval(let request, let pending):
                    AgentLiveActivity(content: AgentPillContent(request, pending: pending))
                case .waiting(let agents):
                    AgentLiveActivity(content: AgentPillContent(waiting: agents))
                case .meeting(let meeting):
                    MeetingLiveActivity(meeting: meeting)
                case .countdown(let countdown):
                    CountdownLiveActivity(countdown: countdown)
                case .working(let agents):
                    AgentLiveActivity(content: AgentPillContent(working: agents))
                case .music:
                    MusicLiveActivity()
                        .closedNotchLyrics(isBelowNotch: $hasLyricsBelowNotch, isHidden: hasNoticeRow)
                }
            }
            // One thing takes the place of the other.
            .id(activity.id)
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

    private var showsFace: Bool {
        !musicManager.isPlaying && musicManager.isPlayerIdle && Defaults[.showNotHumanFace] && !vm.hideOnClosed && !isNotchNarrow
    }

    /// Volume and the like, for a moment.
    @ViewBuilder
    private var osdRow: some View {
        if coordinator.shouldShowSneakPeek(on: vm.screenUUID) {
            let state = coordinator.sneakPeekState(for: vm.screenUUID)
            if state.type != .battery, !Defaults[.inlineOSD] {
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

    /// The cover on one side and the bars on the other.
    private func MusicLiveActivity() -> some View {
        let inset = 12 * (cornerRadiusScaleFactor ?? 1)
        let coverSize = max(0, displayClosedNotchHeight - inset)
        return MusicPill(height: displayClosedNotchHeight) {
            Image(nsImage: musicManager.albumArt)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: coverSize, height: coverSize)
                .clipShape(RoundedRectangle(cornerRadius: 5 * (cornerRadiusScaleFactor ?? 1)))
        } bars: {
            MusicVisualizer(
                isPlaying: musicManager.isPlaying,
                tintColor: hasColoredBars ? Color(nsColor: musicManager.avgColor).ensureMinimumBrightness(factor: 0.5) : .gray
            )
            .frame(width: 18, height: 12)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(musicManager.songTitle), \(musicManager.artistName)"))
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
            // The panel to write in covers the notch: when it goes the pointer
            // may be on the notch without having moved.
            while !Task.isCancelled, isPointerOnOpenNotch {
                try? await Task.sleep(for: .milliseconds(100))
            }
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

    private var isPointerOnOpenNotch: Bool {
        guard vm.notchState == .open, let rect = notchRectOnScreen(targetMetrics) else { return false }
        return rect.insetBy(dx: 0, dy: -1).contains(PointerIntent.location())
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
                while !Task.isCancelled, hasLyricsBelowNotch || hasNoticeRow, isPointerBelowNotch {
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

            guard !coordinator.shouldShowSneakPeek(on: vm.screenUUID) else { return false }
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

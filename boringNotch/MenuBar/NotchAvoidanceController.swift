//
//  NotchAvoidanceController.swift
//  boringNotch
//
//  Keeps the notch, which is drawn wider than it is for live activities, off the menu bar items
//  that macOS 27 folds away beside it, and uncovers what it's drawn over when the pointer comes in
//  from there. See `NotchAvoidance` for the rules.
//
//  It only works while its setting is on and Accessibility is granted. Otherwise the notch is
//  drawn as usual, and nothing is read or followed. It never asks for the permission by itself.
//

import AppKit
import Combine
import Defaults
import OSLog
import SwiftUI

/// Where the controller learns what is in the menu bar.
@MainActor
protocol MenuBarSource {
    /// Whether the Accessibility permission is granted. Must not prompt for it.
    func isAuthorized() async -> Bool
    /// What is drawn beside the notch, by screen UUID, for the screens the notch is drawn on.
    func readSurroundings() async -> [String: NotchSurroundings]
}

@MainActor
final class NotchAvoidanceController: ObservableObject {
    static let shared = NotchAvoidanceController(source: HelperMenuBarSource())

    /// macOS folds menu bar items away beside the notch since version 27.
    static var isSupported: Bool {
        if #available(macOS 27.0, *) {
            return true
        }
        return false
    }

    private enum Pause {
        /// While the bar may be moving, after a click in it or a change of application.
        static let busy = Duration.milliseconds(300)
        static let idle = Duration.seconds(4)
        /// Granting the permission is announced, so this is only a fallback.
        static let unauthorized = Duration.seconds(30)
    }

    /// The screens whose notch is drawn no wider than it is.
    @Published private var narrowScreens = Set<String>()

    /// The side each screen's notch uncovers.
    @Published private var revealedSides = [String: NotchSide]()

    private let logger = os.Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "NotchAvoidance")
    private let source: any MenuBarSource

    @Published private var surroundings = [String: NotchSurroundings]()
    private var avoidances = [String: NotchAvoidance]()
    private var measuredWidths = [String: CGFloat]()
    private var pointers = [String: NotchPointer]()

    /// Until when a side stays uncovered after the pointer has left it.
    private var revealedUntil = [String: Date]()

    private var settingCancellable: AnyCancellable?
    private var pollTask: Task<Void, Never>?
    private var pollPause: Task<Void, Never>?
    private var pointerTask: Task<Void, Never>?
    private var clickMonitor: Any?
    private var cancellables = Set<AnyCancellable>()

    /// While this lies in the future, the bar may be moving, and is looked at more often.
    private var busyUntil = Date.distantPast

    init(source: any MenuBarSource) {
        self.source = source
    }

    var isRunning: Bool { pollTask != nil }
    var isFollowingPointer: Bool { pointerTask != nil }

    func isNarrow(screenUUID: String?) -> Bool {
        screenUUID.map(narrowScreens.contains) ?? false
    }

    /// The side on which the closed notch is drawn back to the hardware's.
    func revealedSide(screenUUID: String?) -> NotchSide? {
        screenUUID.flatMap { revealedSides[$0] }
    }

    func notchExtents(screenUUID: String?) -> NotchExtents {
        guard let bar = screenUUID.flatMap({ surroundings[$0] }) else {
            return NotchExtents()
        }
        return NotchExtents(left: bar.center - bar.notch.minX, right: bar.notch.maxX - bar.center)
    }

    /// Whether the bubble may be put beside the notch. Unlike the notch itself it never covers menu
    /// bar items, not even until the pointer comes. Without anything known about the bar, because
    /// the setting is off or the display has no notch, it goes where it wants.
    /// - Parameter reach: From the middle of the display.
    func hasRoom(for reach: ClosedRange<CGFloat>, screenUUID: String?) -> Bool {
        guard let bar = screenUUID.flatMap({ surroundings[$0] }) else { return true }
        return NotchAvoidance.isFree(.init(minX: bar.center + reach.lowerBound, maxX: bar.center + reach.upperBound), in: bar)
    }

    func isPointerOnNotch(screenUUID: String?) -> Bool {
        screenUUID.flatMap { pointers[$0]?.isOnNotch } ?? false
    }

    /// Keep the actual closed layout width, including its padding. A narrow layout must not
    /// replace it, because we still need the original width to decide when it can return.
    func updateClosedWidth(_ width: CGFloat, screenUUID: String?) {
        guard let uuid = screenUUID, width.isFinite, width > 0, !isNarrow(screenUUID: uuid),
              abs((measuredWidths[uuid] ?? 0) - width) > 0.5 else { return }
        measuredWidths[uuid] = width
        apply()
    }

    // MARK: Lifecycle

    /// Runs whenever the setting is on, from now until `stopFollowingSetting()`.
    func followSetting() {
        guard Self.isSupported, settingCancellable == nil else { return }
        settingCancellable = Defaults.publisher(.avoidMenuBarItems)
            .map(\.newValue)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isOn in
                MainActor.assumeIsolated {
                    if isOn { self?.run() } else { self?.stop() }
                }
            }
    }

    func stopFollowingSetting() {
        settingCancellable = nil
        stop()
    }

    func run() {
        guard !isRunning else { return }

        // A click in the menu bar is what folds and unfolds the items.
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
            let location = NSEvent.mouseLocation
            guard NSScreen.screens.contains(where: { $0.frame.contains(location) && $0.frame.maxY - location.y <= $0.menuBarHeight }) else {
                return
            }
            MainActor.assumeIsolated {
                self?.lookMoreOften()
            }
        }

        Publishers.MergeMany(
            // Another application has other menus.
            NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification),
            // Another resolution has the notch, and everything beside it, somewhere else.
            NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification),
            NotificationCenter.default.publisher(for: .selectedScreenChanged),
            NotificationCenter.default.publisher(for: .accessibilityAuthorizationChanged)
        )
        .receive(on: DispatchQueue.main)
        .sink { [weak self] _ in
            MainActor.assumeIsolated {
                self?.lookMoreOften()
            }
        }
        .store(in: &cancellables)

        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let pause = await self?.refresh(), !Task.isCancelled else { return }
                await self?.pausePolling(for: pause)
            }
        }
    }

    func stop() {
        pollTask?.cancel()
        pollTask = nil
        pollPause?.cancel()
        pollPause = nil
        cancellables.removeAll()
        if let clickMonitor {
            NSEvent.removeMonitor(clickMonitor)
        }
        clickMonitor = nil
        busyUntil = .distantPast
        surroundings = [:]
        apply()
    }

    private func lookMoreOften() {
        busyUntil = Date(timeIntervalSinceNow: 2)
        // Only a long pause is worth cutting short.
        pollPause?.cancel()
    }

    private func pausePolling(for duration: Duration) async {
        let pause = Task { () -> Void in try? await Task.sleep(for: duration) }
        if duration > Pause.busy { pollPause = pause }
        await withTaskCancellationHandler {
            await pause.value
        } onCancel: {
            pause.cancel()
        }
        // A cancelled poll may have been replaced already; the pause is the new one's then.
        if !Task.isCancelled { pollPause = nil }
    }

    // MARK: Reading

    /// - Returns: How long to wait before looking again.
    private func refresh() async -> Duration {
        let isAuthorized = await source.isAuthorized()
        let new = isAuthorized ? await source.readSurroundings() : [:]
        guard !Task.isCancelled else { return Pause.idle }
        if new != surroundings {
            surroundings = new
            apply()
        }
        guard isAuthorized else { return Pause.unauthorized }
        return busyUntil > .now ? Pause.busy : Pause.idle
    }

    // MARK: Pointer

    /// The pointer only matters while there is something to uncover.
    private func updatePointerTask() {
        let needsPointer = avoidances.values.contains { $0.isNarrow || !$0.coveredSides.isEmpty }
        guard needsPointer != isFollowingPointer else { return }
        pointerTask?.cancel()
        pointerTask = nil
        guard needsPointer else { return }
        pointerTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let isNear = self?.followPointer() else { return }
                try? await Task.sleep(for: .milliseconds(isNear ? 30 : 150))
            }
        }
    }

    /// Uncovers the side that the pointer comes in from.
    ///
    /// - Returns: Whether the pointer is close enough to a menu bar to be followed closely.
    @discardableResult
    func followPointer() -> Bool {
        let location = NSEvent.mouseLocation
        var isNear = false
        for (uuid, avoidance) in avoidances {
            guard let screen = NSScreen.screen(withUUID: uuid), let bar = surroundings[uuid] else {
                continue
            }
            // The topmost position of the pointer is the edge itself.
            let depth = screen.frame.maxY - location.y
            let isOnScreen = location.x >= screen.frame.minX && location.x <= screen.frame.maxX && depth >= 0
            isNear = isNear || (isOnScreen && depth < 150)
            pointers[uuid, default: NotchPointer()].move(
                toX: location.x - screen.frame.minX,
                isInBar: isOnScreen && depth < screen.menuBarHeight,
                notch: bar.notch,
                wide: NotchAvoidance.wideSpan(bar, wideWidth: wideWidth(on: uuid)),
                coveredSides: avoidance.coveredSides,
                isNarrow: avoidance.isNarrow
            )
        }
        var new = [String: NotchSide]()
        for (uuid, pointer) in pointers where avoidances[uuid] != nil {
            if let side = pointer.revealedSide {
                new[uuid] = side
                revealedUntil[uuid] = Date(timeIntervalSinceNow: 0.4)
            } else if let side = revealedSides[uuid], !pointer.isOnNotch, let until = revealedUntil[uuid], until > .now {
                // Not at once, for the pointer may only have slipped off.
                new[uuid] = side
            }
        }
        if revealedSides != new {
            revealedSides = new
        }
        return isNear
    }

    // MARK: Applying

    /// How wide the closed notch would like to be, as `ContentView` last drew it.
    private func wideWidth(on screenUUID: String) -> CGFloat {
        measuredWidths[screenUUID] ?? getClosedNotchSize(screenUUID: screenUUID).width
    }

    private func apply() {
        var new = [String: NotchAvoidance]()
        for (uuid, bar) in surroundings {
            new[uuid] = NotchAvoidance.resolve(bar, wideWidth: wideWidth(on: uuid))
        }
        if avoidances != new {
            avoidances = new
            logger.debug("Notch avoidance: \(String(describing: new), privacy: .public)")
        }
        pointers = pointers.filter { new[$0.key] != nil }
        let narrow = Set(new.filter(\.value.isNarrow).keys)
        if narrowScreens != narrow {
            narrowScreens = narrow
        }
        updatePointerTask()
        followPointer()
    }
}

/// Reads the menu bar through the helper, which has the Accessibility permission.
private struct HelperMenuBarSource: MenuBarSource {
    func isAuthorized() async -> Bool {
        await XPCHelperClient.shared.isAccessibilityAuthorized()
    }

    func readSurroundings() async -> [String: NotchSurroundings] {
        let menuOwner = NSWorkspace.shared.menuBarOwningApplication?.processIdentifier ?? 0
        var result = [String: NotchSurroundings]()
        for screen in NSScreen.screens {
            guard
                let uuid = screen.displayUUID, isNotchDrawn(on: uuid), let notch = screen.notchSpan,
                let bar = await XPCHelperClient.shared.readMenuBar(on: screen.displayBounds, menuOwner: menuOwner)
            else {
                continue
            }
            result[uuid] = NotchSurroundings(
                center: screen.frame.width / 2,
                notch: notch,
                overflow: bar.overflow,
                items: bar.items,
                menus: bar.menus
            )
        }
        return result
    }

    private func isNotchDrawn(on screenUUID: String) -> Bool {
        Defaults[.displayMode] == .allDisplays || BoringViewCoordinator.shared.selectedScreenUUID == screenUUID
    }
}

private extension NSScreen {
    /// The display's bounds, with the origin at the top left of the main one.
    var displayBounds: CGRect {
        let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        return CGDisplayBounds(CGDirectDisplayID(number?.uint32Value ?? 0))
    }

    /// The span the hardware's notch covers, relative to the screen's left edge. A screen without
    /// a notch has none, and neither has one whose resolution keeps it below the notch.
    var notchSpan: NotchSurroundings.Span? {
        guard
            safeAreaInsets.top > 0,
            let left = auxiliaryTopLeftArea,
            let right = auxiliaryTopRightArea,
            right.minX > left.maxX
        else {
            return nil
        }
        return .init(minX: left.maxX - frame.minX, maxX: right.minX - frame.minX)
    }

    var menuBarHeight: CGFloat {
        max(safeAreaInsets.top, frame.maxY - visibleFrame.maxY)
    }
}

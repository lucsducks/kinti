//
//  AppInstance.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//

import AppKit
import Combine

/// Whether this copy of the app may show itself. Two of them would draw two
/// notches and two icons, and race on the same files. Restarting, the bundle
/// migration and the updater open the new copy before the old one quits, so a
/// newcomer first waits, without anything to be seen.
@MainActor
final class AppInstance: ObservableObject {
    enum Role: Equatable {
        /// Another copy may still be there.
        case undecided
        case only
        case duplicate
        /// Only here to run unit tests.
        case testHost
    }

    struct Copy: Equatable {
        let pid: pid_t
        let launchDate: Date?

        /// The one that was there first stays, so that two that start together
        /// do not both give way. Without dates the other one counts as first.
        func isBefore(_ copy: Copy) -> Bool {
            guard let launchDate, let other = copy.launchDate else { return true }
            return launchDate == other ? pid < copy.pid : launchDate < other
        }
    }

    static let shared = AppInstance(isTestHost: AppRuntime.isHostingUnitTests)

    @Published private(set) var role: Role
    /// How long to wait for an older copy to quit.
    private let gracePeriod: Duration
    private let own: Copy
    private let others: () -> [Copy]

    init(
        isTestHost: Bool, gracePeriod: Duration = .seconds(10),
        own: Copy = Copy(pid: ProcessInfo.processInfo.processIdentifier, launchDate: NSRunningApplication.current.launchDate),
        others: @escaping () -> [Copy] = AppInstance.runningCopies
    ) {
        role = isTestHost ? .testHost : .undecided
        self.gracePeriod = gracePeriod
        self.own = own
        self.others = others
    }

    /// The one this copy has to give way to.
    private var predecessor: Copy? { others().first { $0.pid != own.pid && $0.isBefore(own) } }

    /// - Parameter isWanted: What the user has set.
    func showsMenuBarIcon(isWanted: Bool) -> Bool { role == .only && isWanted }

    /// At once when there is no other copy.
    /// - Parameter completion: Not called for a test host.
    func decide(completion: @escaping (Role) -> Void) {
        guard role == .undecided else { return }
        guard predecessor != nil else {
            role = .only
            completion(role)
            return
        }
        Task {
            let deadline = ContinuousClock.now.advanced(by: gracePeriod)
            while predecessor != nil, ContinuousClock.now < deadline {
                try? await Task.sleep(for: .milliseconds(200))
            }
            role = predecessor == nil ? .only : .duplicate
            completion(role)
        }
    }

    /// - Returns: Whether this is the only copy, once that is known.
    func isOnlyOnceDecided() async -> Bool {
        for await role in $role.values where role != .undecided { return role == .only }
        return false
    }

    private static func runningCopies() -> [Copy] {
        guard let bundleIdentifier = Bundle.main.bundleIdentifier else { return [] }
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
            .filter { !$0.isTerminated }
            .map { Copy(pid: $0.processIdentifier, launchDate: $0.launchDate) }
    }
}

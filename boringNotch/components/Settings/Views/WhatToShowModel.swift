//
//  WhatToShowModel.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  Which agents and providers the "What to Show" page lists, and where.
//

import Defaults
import Foundation

/// A provider as CodexBar describes it: `<id> TAB <name> TAB on|off`.
struct CodexBarProvider: Equatable, Sendable {
    let id: String
    let name: String
    let isOn: Bool

    static func parse(_ output: String) -> [CodexBarProvider] {
        output.split(separator: "\n").compactMap { line in
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard fields.count == 3, !fields[0].isEmpty, fields[2] == "on" || fields[2] == "off" else { return nil }
            return CodexBarProvider(id: String(fields[0]).lowercased(), name: String(fields[1]), isOn: fields[2] == "on")
        }
    }
}

struct AgentProviderRow: Identifiable, Equatable {
    enum Status: Equatable {
        case limitUpdated(Date)
        case limitIsOld(Date)
        case activityOnly
        case moduleAvailable
        case waitingForCodexBar
        case notSetUp
    }

    let id: String
    let name: String
    /// Whether there is any way to know these about it.
    let canShowActivity: Bool
    let canShowLimit: Bool
    let status: Status
}

struct AgentProviderListing: Equatable {
    /// On this Mac, on in CodexBar, already reporting, or already configured.
    var found: [AgentProviderRow] = []
    var others: [AgentProviderRow] = []

    struct Module: Equatable {
        let id: String
        let isInstalled: Bool
        /// Its agent is on this Mac.
        let isUsable: Bool
    }

    init(
        reported: [AgentReportedSource], modules: [Module], codexBar: [CodexBarProvider],
        visibility: AgentVisibility, now: Date
    ) {
        func canonical(_ id: String) -> String { AgentProviderCatalog.canonicalID(for: id) }
        let reports = Dictionary(reported.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let modulesByID = Dictionary(modules.map { (canonical($0.id), $0) }, uniquingKeysWith: { first, _ in first })
        let bar = Dictionary(codexBar.map { (canonical($0.id), $0) }, uniquingKeysWith: { first, _ in first })

        let foundIDs = Set(reports.keys)
            .union(modulesByID.filter { $0.value.isInstalled || $0.value.isUsable }.keys)
            .union(bar.filter(\.value.isOn).keys)
            .union(visibility.preferences.keys)
            .union(visibility.order)
        let allIDs = foundIDs.union(modulesByID.keys).union(bar.keys).union(AgentProviderCatalog.names.keys)

        func row(_ id: String) -> AgentProviderRow {
            let report = reports[id], module = modulesByID[id], provider = bar[id]
            let status: AgentProviderRow.Status
            if let date = report?.limitUpdatedAt {
                let isOld = now.timeIntervalSince(date) > AgentActivityFeed.freshLimitAge
                status = isOld ? .limitIsOld(date) : .limitUpdated(date)
            } else if provider?.isOn == true {
                status = .waitingForCodexBar
            } else if report?.hasActivity == true || module?.isInstalled == true {
                status = .activityOnly
            } else if module?.isUsable == true {
                status = .moduleAvailable
            } else {
                status = .notSetUp
            }
            // The catalog's names are CodexBar's; its answer helps with new ones.
            let name = AgentProviderCatalog.isKnown(id) ? AgentProviderCatalog.name(for: id) : provider?.name
            return AgentProviderRow(
                id: id, name: name ?? AgentProviderCatalog.name(for: id),
                canShowActivity: module != nil || report?.hasActivity == true,
                canShowLimit: provider != nil || report?.hasLimit == true
                    || (codexBar.isEmpty && !AgentProviderCatalog.withoutLimits.contains(id)),
                status: status
            )
        }
        func byName(_ rows: [AgentProviderRow]) -> [AgentProviderRow] {
            rows.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
        found = visibility.sorted(byName(foundIDs.map(row)), by: \.id)
        others = byName(allIDs.subtracting(foundIDs).map(row))
            .filter { $0.canShowActivity || $0.canShowLimit }
    }

    func matching(_ search: String) -> [AgentProviderRow] {
        (found + others).filter {
            AgentProviderCatalog.matches($0.id, search: search) || $0.name.localizedCaseInsensitiveContains(search)
        }
    }

    /// The order after moving one row up (-1) or down (+1).
    static func order(_ ids: [String], moving id: String, by offset: Int) -> [String] {
        guard let index = ids.firstIndex(of: id), ids.indices.contains(index + offset) else { return ids }
        var result = ids
        result.swapAt(index, index + offset)
        return result
    }
}

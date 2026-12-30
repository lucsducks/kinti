//
//  AgentLimitsList.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  Plan limits and balances in the Agents tab. A few are drawn with room; many
//  are grouped by provider. Old numbers are dimmed and say how old they are.
//

import SwiftUI

/// Who a row is about: a system symbol for the ones the app has always had,
/// initials for everyone else.
struct AgentProviderMark: View {
    let source: String
    var size: CGFloat = 16

    var body: some View {
        Group {
            if let symbol = AgentStyle.ownSymbol(for: source) {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.7, weight: .semibold))
            } else {
                Text(verbatim: AgentProviderCatalog.initials(for: source))
                    .font(.system(size: size * 0.48, weight: .bold, design: .rounded))
                    .frame(width: size, height: size)
                    .background(.primary.opacity(0.16), in: RoundedRectangle(cornerRadius: size * 0.28))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct AgentLimitsList: View {
    /// Above this many the rows are grouped by provider.
    static let maximumRoomyRows = 6
    /// Above this many each provider takes one line until it is clicked.
    static let maximumOpenProviders = 2

    let quotas: [QuotaReading]
    let balances: [BalanceReading]
    let now: Date
    @State private var opened: Set<String> = []

    struct ProviderGroup: Identifiable, Equatable {
        let id: String
        var quotas: [QuotaReading] = []
        var balances: [BalanceReading] = []

        /// The limit closest to running out; a number that is not old goes first.
        func tightest(now: Date) -> QuotaReading? {
            let fresh = quotas.filter { !AgentActivityFeed.isStale($0, now: now) }
            return (fresh.isEmpty ? quotas : fresh).max { $0.usedPercent < $1.usedPercent }
        }
    }

    /// Providers in the order they first appear.
    static func groups(_ quotas: [QuotaReading], _ balances: [BalanceReading]) -> [ProviderGroup] {
        var groups: [ProviderGroup] = []
        func index(for source: String) -> Int {
            let id = AgentProviderCatalog.canonicalID(for: source)
            if let index = groups.firstIndex(where: { $0.id == id }) { return index }
            groups.append(ProviderGroup(id: id))
            return groups.count - 1
        }
        for quota in quotas { groups[index(for: quota.source)].quotas.append(quota) }
        for balance in balances { groups[index(for: balance.source)].balances.append(balance) }
        return groups
    }

    private var isRoomy: Bool { quotas.count + balances.count <= Self.maximumRoomyRows }

    var body: some View {
        VStack(alignment: .leading, spacing: isRoomy ? 10 : 9) {
            if isRoomy {
                ForEach(quotas) { roomyRow($0) }
                ForEach(balances) { roomyRow($0) }
            } else {
                let groups = Self.groups(quotas, balances)
                ForEach(groups) { group in
                    if groups.count <= Self.maximumOpenProviders {
                        self.group(group)
                    } else {
                        foldable(group)
                    }
                }
            }
            if let latest = (quotas.map(\.updatedAt) + balances.map(\.updatedAt)).max(),
               now.timeIntervalSince(latest) <= AgentActivityFeed.freshLimitAge {
                Text(AgentStyle.updated(latest, now: now))
                    .font(.system(size: 10))
                    .foregroundStyle(AgentStyle.secondaryText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Few

    private func roomyRow(_ quota: QuotaReading) -> some View {
        let isStale = AgentActivityFeed.isStale(quota, now: now)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 0) {
                Text(verbatim: "\(AgentActivity.displayName(for: quota.source)) · \(AgentStyle.localizedLabel(quota.label))")
                    .foregroundStyle(.white)
                Spacer(minLength: 4)
                Text(AgentStyle.percent(quota.usedPercent))
                    .fontWeight(.semibold)
                    .foregroundStyle(.white)
                trailing(quota)
                    .frame(width: 50, alignment: .trailing)
            }
            .font(.system(size: 11.5).monospacedDigit())
            AgentQuotaBar(usedPercent: quota.usedPercent, isStale: isStale)
        }
        .lineLimit(1)
        .modifier(LimitDescription(text: AgentStyle.details(of: quota, now: now)))
    }

    private func roomyRow(_ balance: BalanceReading) -> some View {
        HStack(spacing: 4) {
            Text(verbatim: "\(AgentActivity.displayName(for: balance.source)) · \(AgentStyle.localizedLabel(balance.label))")
                .foregroundStyle(.white)
            Spacer(minLength: 4)
            Text(AgentStyle.amount(balance))
                .fontWeight(.semibold)
                .foregroundStyle(.white)
            if AgentActivityFeed.isStale(balance, now: now) { StaleAge(date: balance.updatedAt, now: now) }
        }
        .font(.system(size: 11.5).monospacedDigit())
        .lineLimit(1)
        .modifier(LimitDescription(text: AgentStyle.details(of: balance, now: now)))
    }

    /// Time to the reset, or how old the number is.
    @ViewBuilder
    private func trailing(_ quota: QuotaReading) -> some View {
        if AgentActivityFeed.isStale(quota, now: now) {
            StaleAge(date: quota.updatedAt, now: now)
        } else {
            Text(quota.resetsAt.map { AgentStyle.span($0.timeIntervalSince(now)) } ?? "–")
                .foregroundStyle(AgentStyle.secondaryText)
        }
    }

    // MARK: Many

    private func foldable(_ group: ProviderGroup) -> some View {
        let isOpen = opened.contains(group.id)
        return Button {
            if isOpen { opened.remove(group.id) } else { opened.insert(group.id) }
        } label: {
            Group {
                if isOpen { self.group(group) } else { line(group) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(description(of: group))
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(description(of: group))
    }

    private func description(of group: ProviderGroup) -> String {
        (group.quotas.map { AgentStyle.details(of: $0, now: now) } + group.balances.map { AgentStyle.details(of: $0, now: now) })
            .joined(separator: "\n")
    }

    private func line(_ group: ProviderGroup) -> some View {
        HStack(spacing: 6) {
            AgentProviderMark(source: group.id, size: 14)
            Text(AgentActivity.displayName(for: group.id))
                .fontWeight(.medium)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let quota = group.tightest(now: now) {
                AgentQuotaBar(usedPercent: quota.usedPercent, isStale: AgentActivityFeed.isStale(quota, now: now))
                    .frame(width: 34)
                Text(AgentStyle.percent(quota.usedPercent))
                    .foregroundStyle(.white)
                    .frame(width: 36, alignment: .trailing)
                trailing(quota)
                    .frame(width: 40, alignment: .trailing)
            } else if let balance = group.balances.first {
                Text(AgentStyle.amount(balance))
                    .foregroundStyle(.white)
                if AgentActivityFeed.isStale(balance, now: now) { StaleAge(date: balance.updatedAt, now: now) }
            }
        }
        .foregroundStyle(.white)
        .font(.system(size: 11).monospacedDigit())
        .lineLimit(1)
        .frame(minHeight: 15)
    }

    private func group(_ group: ProviderGroup) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                AgentProviderMark(source: group.id, size: 14)
                Text(AgentActivity.displayName(for: group.id))
                    .font(.system(size: 11.5, weight: .medium))
            }
            .foregroundStyle(.white)
            ForEach(group.quotas) { quota in
                HStack(spacing: 6) {
                    Text(AgentStyle.localizedLabel(quota.label))
                        .foregroundStyle(AgentStyle.secondaryText)
                        .frame(width: 58, alignment: .leading)
                    AgentQuotaBar(usedPercent: quota.usedPercent, isStale: AgentActivityFeed.isStale(quota, now: now))
                    Text(AgentStyle.percent(quota.usedPercent))
                        .foregroundStyle(.white)
                        .frame(width: 36, alignment: .trailing)
                    trailing(quota)
                        .frame(width: 40, alignment: .trailing)
                }
                .modifier(LimitDescription(text: AgentStyle.details(of: quota, now: now)))
            }
            ForEach(group.balances) { balance in
                HStack(spacing: 6) {
                    Text(AgentStyle.localizedLabel(balance.label))
                        .foregroundStyle(AgentStyle.secondaryText)
                    Spacer(minLength: 4)
                    Text(AgentStyle.amount(balance))
                        .foregroundStyle(.white)
                    if AgentActivityFeed.isStale(balance, now: now) { StaleAge(date: balance.updatedAt, now: now) }
                }
                .modifier(LimitDescription(text: AgentStyle.details(of: balance, now: now)))
            }
        }
        .font(.system(size: 11).monospacedDigit())
        .lineLimit(1)
    }
}

private struct StaleAge: View {
    let date: Date
    let now: Date

    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 8, weight: .semibold))
            Text(AgentStyle.span(now.timeIntervalSince(date)))
        }
        .foregroundStyle(AgentStyle.secondaryText)
    }
}

private struct LimitDescription: ViewModifier {
    let text: String

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .help(text)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text)
    }
}

struct AgentQuotaBar: View {
    let usedPercent: Double
    var isStale = false

    var body: some View {
        GeometryReader { geometry in
            Capsule()
                .fill(.white.opacity(0.16))
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(isStale ? Color.white.opacity(0.4) : usedPercent < 90 ? .white.opacity(0.85) : AgentTint.waiting.color)
                        .frame(width: geometry.size.width * min(max(usedPercent / 100, 0), 1))
                }
                .clipShape(Capsule())
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }
}

// MARK: - Wording

extension AgentStyle {
    /// Symbols the app already used; nil when the provider only has initials.
    static func ownSymbol(for source: String) -> String? {
        let symbol = symbol(for: source)
        return symbol == "cpu" ? nil : symbol
    }

    static func updated(_ date: Date, now: Date) -> String {
        if now.timeIntervalSince(date) < 60 { return String(localized: "Updated just now") }
        return String(localized: "Updated \(span(now.timeIntervalSince(date))) ago", comment: "The placeholder is a length of time such as 5 min")
    }

    static func details(of quota: QuotaReading, now: Date) -> String {
        if let resetsAt = quota.resetsAt, resetsAt <= now {
            let used = String(localized: "\(AgentActivity.displayName(for: quota.source)) · \(localizedLabel(quota.label)): \(Int(quota.usedPercent.rounded()))% used")
            return [used, String(localized: "Reset due, waiting for new data"), updated(quota.updatedAt, now: now)].joined(separator: ". ")
        }
        return [sentence(for: quota), updated(quota.updatedAt, now: now)].joined(separator: ". ")
    }

    static func details(of balance: BalanceReading, now: Date) -> String {
        let name = AgentActivity.displayName(for: balance.source)
        return [
            String(localized: "\(name) · \(localizedLabel(balance.label)): \(amount(balance)) left"),
            updated(balance.updatedAt, now: now),
        ].joined(separator: ". ")
    }

    /// Money for currency codes, otherwise the number and its unit. Never a share.
    static func amount(_ balance: BalanceReading) -> String {
        let unit = balance.unit
        if unit.count == 3, unit.allSatisfy({ $0.isASCII && $0.isUppercase }) {
            return balance.remaining.formatted(.currency(code: unit))
        }
        let number = balance.remaining.formatted(.number.precision(.fractionLength(0...2)))
        if unit.isEmpty { return number }
        if unit.lowercased() == "credits" { return String(localized: "\(number) credits", comment: "An amount of credits left") }
        return "\(number) \(unit)"
    }
}

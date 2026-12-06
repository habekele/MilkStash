// StashService.swift

import Foundation
import SwiftData

/// Pure business logic — no UI dependencies.
struct StashService {

    // MARK: - Aggregates

    static func totalOz(bags: [MilkBag]) -> Double {
        bags.filter { $0.status == .inStash }.map(\.totalVolumeOz).reduce(0, +)
    }

    /// Total individual milk bags across all Ziplocks in stash
    static func totalMilkBagCount(bags: [MilkBag]) -> Int {
        bags.filter { $0.status == .inStash }.map(\.milkBagCount).reduce(0, +)
    }

    /// Number of Ziplock bags in stash
    static func ziplockCount(bags: [MilkBag]) -> Int {
        bags.filter { $0.status == .inStash }.count
    }

    static func daysWorth(totalOz: Double, dailyOz: Double = 25.0) -> Double {
        guard dailyOz > 0 else { return 0 }
        return totalOz / dailyOz
    }

    /// The oz/day that "days of stash" divides by — the single definition
    /// shared by Home and the widget so they never show different numbers.
    /// Once the goal has been reached and there's real usage, observed
    /// consumption (matching the Journey drawdown card); before then, the
    /// planned daily intake from Settings.
    static func daysOfStashRate(settings: AppSettings?, events: [UsageEvent], asOf: Date = Date()) -> Double {
        let planned = settings?.effectiveDailyOzGoal ?? 25.0
        guard settings?.goalEverReached == true else { return planned }
        let observed = consumptionRate(events: events, over: 14, asOf: asOf)
        return observed > 0.01 ? observed : planned
    }

    // MARK: - Build & drawdown rates

    /// Milk bags pulled from each Brick by `.used` events, keyed by Brick id.
    /// Only events at or after `since` are decoded: a Brick frozen inside a
    /// window can't have been used before the window began, so callers pass
    /// the window start and skip decoding the rest of history.
    static func usedBagsByBrick(events: [UsageEvent], since: Date = .distantPast) -> [UUID: Int] {
        var used: [UUID: Int] = [:]
        for event in events where event.timestamp >= since && event.kind == .used {
            for line in event.lines {
                used[line.bagId, default: 0] += line.milkBags
            }
        }
        return used
    }

    /// Volume a Brick held when it was frozen. Using milk decrements
    /// `milkBagCount`, so `totalVolumeOz` is only what's *left*; this adds back
    /// the bags logged as used from it. Discards don't decrement the count, so
    /// they need no adjustment.
    static func frozenOz(of bag: MilkBag, usedBags: [UUID: Int]) -> Double {
        Double(bag.milkBagCount + (usedBags[bag.id] ?? 0)) * bag.volumePerBagOz
    }

    /// Average oz/day *frozen* over the trailing `days` window, counting each
    /// Brick at the volume it was frozen with — not what's left after use.
    /// Pass all bags regardless of status: a bag counts as "built" the day it
    /// was frozen, even if later used or discarded.
    ///
    /// With nothing frozen in the window this returns 0, which is what the
    /// drawdown math needs (a parent who has stopped pumping isn't freezing).
    /// `fallbackToLifetime` instead returns the lifetime average (span floored
    /// at 30 days); only the building-mode goal ETA uses it, so a short pause
    /// doesn't blank the estimate.
    static func buildRate(
        bags: [MilkBag],
        events: [UsageEvent],
        over days: Int = 14,
        asOf: Date = Date(),
        fallbackToLifetime: Bool = false
    ) -> Double {
        guard days > 0 else { return 0 }
        let cal = Calendar.current
        let cutoff = cal.date(byAdding: .day, value: -days, to: asOf) ?? asOf
        let recent = bags.filter { $0.freezeDate >= cutoff }
        if !recent.isEmpty {
            let used = usedBagsByBrick(events: events, since: cutoff)
            let recentOz = recent.map { frozenOz(of: $0, usedBags: used) }.reduce(0, +)
            return recentOz / Double(days)
        }

        guard fallbackToLifetime else { return 0 }
        // Everything ever frozen = what's left in every Brick + everything ever
        // used. Summing event totals avoids decoding all of history, and keeps
        // milk used from Bricks that were later deleted.
        let usedEvents = events.filter { $0.kind == .used }
        guard let start = (bags.map(\.freezeDate) + usedEvents.map(\.timestamp)).min() else { return 0 }
        let span = max(cal.dateComponents([.day], from: start, to: asOf).day ?? 30, 30)
        let remainingOz = bags.map(\.totalVolumeOz).reduce(0, +)
        let usedOz = usedEvents.map(\.totalVolumeOz).reduce(0, +)
        return (remainingOz + usedOz) / Double(span)
    }

    /// Oz frozen on each of the last `days` calendar days, oldest first (the
    /// last element is today), at each Brick's as-frozen volume. Feeds the
    /// Journey tab's 14-day bar chart.
    static func dailyFrozenOz(bags: [MilkBag], events: [UsageEvent], days: Int = 14, asOf: Date = Date()) -> [Double] {
        guard days > 0 else { return [] }
        let cal = Calendar.current
        let today = cal.startOfDay(for: asOf)
        let start = cal.date(byAdding: .day, value: -(days - 1), to: today) ?? today
        let used = usedBagsByBrick(events: events, since: start)
        var result = Array(repeating: 0.0, count: days)
        for bag in bags {
            let diff = cal.dateComponents([.day], from: cal.startOfDay(for: bag.freezeDate), to: today).day ?? 0
            if diff >= 0 && diff < days {
                result[days - 1 - diff] += frozenOz(of: bag, usedBags: used)
            }
        }
        return result
    }

    /// Average oz/day *consumed* over the trailing `days` window. Counts `.used`
    /// events only — discards are loss, not feeding throughput, so they don't
    /// shorten the projected runway.
    static func consumptionRate(events: [UsageEvent], over days: Int = 14, asOf: Date = Date()) -> Double {
        guard days > 0 else { return 0 }
        let cal = Calendar.current
        let cutoff = cal.date(byAdding: .day, value: -days, to: asOf) ?? asOf
        let usedOz = events
            .filter { $0.kind == .used && $0.timestamp >= cutoff }
            .map(\.totalVolumeOz)
            .reduce(0, +)
        return usedOz / Double(days)
    }

    /// Net daily change in stash. Negative = draining, positive = still growing.
    static func netDailyRate(consumption: Double, build: Double) -> Double {
        build - consumption
    }

    /// Calendar days until the stash hits zero at the current net drain rate.
    /// Returns nil when not meaningfully draining (net >= ~0), so callers can
    /// show "holding steady" instead of an infinite countdown.
    static func daysOfStashRemaining(currentOz: Double, netDailyRate: Double) -> Int? {
        let drain = -netDailyRate
        guard drain > 0.01, currentOz > 0 else { return nil }
        return Int(ceil(currentOz / drain))
    }

    /// Projected date the stash empties at the current net drain rate, or nil if
    /// not draining.
    static func projectedDepletionDate(currentOz: Double, netDailyRate: Double, from: Date = Date()) -> Date? {
        guard let days = daysOfStashRemaining(currentOz: currentOz, netDailyRate: netDailyRate) else { return nil }
        return Calendar.current.date(byAdding: .day, value: days, to: from)
    }

    /// Whether observed behavior suggests the user has shifted into drawdown
    /// (using faster than freezing). Advisory only — the Journey tab uses this to
    /// *offer* a switch, never to override the user's explicit journeyMode.
    static func suggestsDrawdown(consumption: Double, build: Double) -> Bool {
        consumption > build && consumption > 0.01
    }

    // MARK: - Expiration

    static func expiringSoon(bags: [MilkBag], within days: Int) -> [MilkBag] {
        bags.filter { $0.status == .inStash && $0.isExpiringSoon(within: days) }
            .sorted { $0.expirationDate < $1.expirationDate }
    }

    // MARK: - FIFO Recommendation

    static func fifoRecommendation(
        neededOz: Double,
        bags: [MilkBag],
        includeExpired: Bool
    ) -> [FIFOItem] {
        let eligible = bags
            // volumePerBagOz > 0 also guards the ceil division below — a
            // partially-synced CloudKit record can arrive with the 0 default.
            .filter { $0.status == .inStash && $0.milkBagCount > 0 && $0.volumePerBagOz > 0 }
            .filter { includeExpired || !$0.isExpired }
            .sorted {
                if $0.freezeDate != $1.freezeDate { return $0.freezeDate < $1.freezeDate }
                return $0.expirationDate < $1.expirationDate
            }

        var remaining = neededOz
        var result: [FIFOItem] = []

        for ziplock in eligible {
            guard remaining > 0 else { break }
            // Bags must be thawed whole — round up to cover the remaining need
            let bagsNeeded = min(
                Int(ceil(remaining / ziplock.volumePerBagOz)),
                ziplock.milkBagCount
            )
            let takeOz = Double(bagsNeeded) * ziplock.volumePerBagOz
            result.append(FIFOItem(bag: ziplock, takeOz: takeOz, wholeMilkBags: bagsNeeded))
            remaining -= takeOz
        }

        return result
    }

    /// FIFO that pulls a target number of whole milk bags (rather than ounces).
    static func fifoRecommendationByBags(
        neededBags: Int,
        bags: [MilkBag],
        includeExpired: Bool
    ) -> [FIFOItem] {
        guard neededBags > 0 else { return [] }
        let eligible = bags
            .filter { $0.status == .inStash && $0.milkBagCount > 0 }
            .filter { includeExpired || !$0.isExpired }
            .sorted {
                if $0.freezeDate != $1.freezeDate { return $0.freezeDate < $1.freezeDate }
                return $0.expirationDate < $1.expirationDate
            }

        var remaining = neededBags
        var result: [FIFOItem] = []
        for ziplock in eligible {
            guard remaining > 0 else { break }
            let take = min(remaining, ziplock.milkBagCount)
            let takeOz = Double(take) * ziplock.volumePerBagOz
            result.append(FIFOItem(bag: ziplock, takeOz: takeOz, wholeMilkBags: take))
            remaining -= take
        }
        return result
    }

    /// Build a plan from a manual user selection of how many bags to pull
    /// from each ziplock, sorted by freeze date ascending.
    static func manualPlan(
        selections: [UUID: Int],
        bags: [MilkBag]
    ) -> [FIFOItem] {
        // Brick ids aren't guaranteed unique: Undo after a delete re-inserts the
        // same id, and CloudKit can briefly sync both records. Keep the first
        // rather than trapping, so a selection is charged to one record only.
        let lookup = Dictionary(bags.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var items: [FIFOItem] = []
        for (id, take) in selections where take > 0 {
            guard let bag = lookup[id] else { continue }
            let clamped = min(take, bag.milkBagCount)
            guard clamped > 0 else { continue }
            let takeOz = Double(clamped) * bag.volumePerBagOz
            items.append(FIFOItem(bag: bag, takeOz: takeOz, wholeMilkBags: clamped))
        }
        return items.sorted { $0.bag.freezeDate < $1.bag.freezeDate }
    }

    // MARK: - Ziplock Sequence Label

    static func sequenceLabel(for bag: MilkBag, in bags: [MilkBag]) -> String {
        let cal = Calendar.current
        let same = bags
            .filter { $0.status == .inStash }
            .filter { cal.isDate($0.freezeDate, inSameDayAs: bag.freezeDate) }
            .sorted { $0.id.uuidString < $1.id.uuidString }
        if same.count <= 1 { return "" }
        let idx = (same.firstIndex(where: { $0.id == bag.id }) ?? 0) + 1
        return "Brick \(idx) of \(same.count)"
    }

    // MARK: - Apply Use

    /// Returns the recorded event (nil for an empty plan) so callers can offer undo.
    @discardableResult
    static func applyUse(plan: [FIFOItem], unit: MilkUnit, context: ModelContext) throws -> UsageEvent? {
        guard !plan.isEmpty else { return nil }

        // Record the session before mutating bags so the snapshot reflects what
        // was actually pulled.
        let lines = plan.map { item in
            UsageLineSnapshot(
                bagId: item.bag.id,
                labelCode: item.bag.labelCode,
                freezeDate: item.bag.freezeDate,
                milkBags: item.wholeMilkBags,
                volumeOz: item.takeOz
            )
        }
        let event = UsageEvent(
            kind: .used,
            totalBags: plan.map(\.wholeMilkBags).reduce(0, +),
            totalVolumeOz: plan.map(\.takeOz).reduce(0, +),
            unit: unit,
            lines: lines
        )
        context.insert(event)

        for item in plan {
            item.bag.milkBagCount -= item.wholeMilkBags
            if item.bag.milkBagCount <= 0 {
                item.bag.milkBagCount = 0
                item.bag.status = .used
            }
        }
        try context.save()
        return event
    }

    /// Mark a Ziplock as discarded and log a matching history event.
    /// Returns the event so callers can offer undo (delete it + restore status).
    @discardableResult
    static func discard(bag: MilkBag, unit: MilkUnit, context: ModelContext) throws -> UsageEvent {
        let line = UsageLineSnapshot(
            bagId: bag.id,
            labelCode: bag.labelCode,
            freezeDate: bag.freezeDate,
            milkBags: bag.milkBagCount,
            volumeOz: bag.totalVolumeOz
        )
        let event = UsageEvent(
            kind: .discarded,
            totalBags: bag.milkBagCount,
            totalVolumeOz: bag.totalVolumeOz,
            unit: unit,
            lines: [line]
        )
        context.insert(event)
        bag.status = .discarded
        try context.save()
        return event
    }

    // MARK: - Status changes

    /// Whether Restore makes sense. A used-up Brick has no bags left to put
    /// back — its milk went to feeds that History rightly keeps.
    static func canRestore(_ bag: MilkBag) -> Bool {
        bag.status != .inStash && bag.milkBagCount > 0
    }

    /// Move a Brick to `newStatus` the way the dedicated actions do, so History
    /// stays in step with the stash. Restore and the Edit sheet's status picker
    /// both go through here:
    /// - leaving Discarded drops that Brick's discard entry (the discard didn't stand);
    /// - becoming Discarded logs a discard, like the swipe action;
    /// - becoming Used logs a use of every bag left, like Use Milk;
    /// - becoming In Stash from Used leaves History alone: those feeds happened.
    /// Callers must not put an empty Brick back in stash (see `canRestore`).
    /// Throws if the save fails; callers should `rollback()` the context.
    static func setStatus(_ newStatus: BagStatus, of bag: MilkBag, unit: MilkUnit, context: ModelContext) throws {
        guard newStatus != bag.status else { return }
        assert(newStatus != .inStash || bag.milkBagCount > 0, "Restoring an empty Brick — check canRestore")

        if bag.status == .discarded, let entry = latestDiscardEvent(for: bag, context: context) {
            context.delete(entry)
        }
        switch newStatus {
        case .discarded where bag.milkBagCount > 0:
            try discard(bag: bag, unit: unit, context: context)
        case .used where bag.milkBagCount > 0:
            let wholeBrick = FIFOItem(bag: bag, takeOz: bag.totalVolumeOz, wholeMilkBags: bag.milkBagCount)
            try applyUse(plan: [wholeBrick], unit: unit, context: context)
        default:
            // Back in stash, or an empty Brick changing label: nothing to log.
            bag.status = newStatus
            try context.save()
        }
    }

    /// The most recent discard entry for this Brick, if History still has one.
    static func latestDiscardEvent(for bag: MilkBag, context: ModelContext) -> UsageEvent? {
        let discarded = UsageKind.discarded.rawValue
        let descriptor = FetchDescriptor<UsageEvent>(
            predicate: #Predicate { $0.kindRaw == discarded },
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        let bagID = bag.id
        let entries = (try? context.fetch(descriptor)) ?? []
        return entries.first { $0.lines.contains { $0.bagId == bagID } }
    }

    // MARK: - History grouping

    /// Group usage events into day buckets (descending), each bucket's events
    /// also sorted newest-first.
    static func groupedByDay(_ events: [UsageEvent]) -> [(day: Date, events: [UsageEvent])] {
        let cal = Calendar.current
        let buckets = Dictionary(grouping: events) { cal.startOfDay(for: $0.timestamp) }
        return buckets
            .map { (day: $0.key, events: $0.value.sorted { $0.timestamp > $1.timestamp }) }
            .sorted { $0.day > $1.day }
    }

    // MARK: - Expiration date helper

    static func expirationDate(from freezeDate: Date, months: Int) -> Date {
        Calendar.current.date(byAdding: .month, value: months, to: freezeDate) ?? freezeDate
    }
}

// MARK: - FIFOItem

struct FIFOItem: Identifiable {
    let id = UUID()
    let bag: MilkBag
    let takeOz: Double
    let wholeMilkBags: Int

    var isWholeZiplock: Bool { wholeMilkBags >= bag.milkBagCount }

    func takeDescription(unit: MilkUnit) -> String {
        let bagStr = "\(wholeMilkBags) milk bag\(wholeMilkBags == 1 ? "" : "s")"
        return "\(bagStr) (\(UnitConversion.formatted(takeOz, in: unit)))"
    }
}

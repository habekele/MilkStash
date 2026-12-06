// StashWidgetBridge.swift
// Publishes a summary snapshot to the App Group and asks WidgetKit to
// re-render. Called only by StashSurfaces, which refreshes on backgrounding
// and after any store change (including CloudKit imports from other devices).

import Foundation
import WidgetKit

enum StashWidgetBridge {
    static let appGroupID = "group.Henok.MilkStash"
    static let snapshotKey = "stash_snapshot_v1"

    static func publish(bags: [MilkBag], events: [UsageEvent], settings: AppSettings?) {
        guard let defaults = UserDefaults(suiteName: appGroupID) else { return }

        let stash = bags.filter { $0.status == .inStash }
        let totalOz = stash.map(\.totalVolumeOz).reduce(0, +)
        let bagCount = stash.map(\.milkBagCount).reduce(0, +)
        // Same rule as Home's "about N days", so the two never disagree.
        let dailyOz = StashService.daysOfStashRate(settings: settings, events: events)

        var snapshot: [String: Any] = [
            "totalOz": totalOz,
            "bricks": stash.count,
            "bags": bagCount,
            "days": dailyOz > 0 ? totalOz / dailyOz : 0,
            "unitRaw": (settings?.preferredUnit ?? .oz).rawValue,
            "updatedAt": Date().timeIntervalSince1970,
        ]
        if let soonest = stash.filter({ $0.milkBagCount > 0 }).map(\.expirationDate).min() {
            snapshot["soonestExpiry"] = soonest.timeIntervalSince1970
        }
        defaults.set(snapshot, forKey: snapshotKey)

        WidgetCenter.shared.reloadAllTimelines()
    }
}

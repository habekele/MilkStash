// ExpiryNotifications.swift
// Local "use soon" reminders, rebuilt from the current stash by StashSurfaces
// on backgrounding and after any store change (including CloudKit imports
// from other devices).

import Foundation
import UserNotifications

enum ExpiryNotifications {
    private static let identifierPrefix = "expiry-"
    private static let askedKey = "expiry_notifications_asked_v1"

    /// Posted when the user taps an expiry notification — Home opens Use Milk.
    static let openUseMilk = Notification.Name("ffOpenUseMilk")

    /// Plain-data snapshot so scheduling can hop queues without touching
    /// models — including the pre-formatted date and amount, since the shared
    /// DateFormatter and UnitConversion are main-actor only.
    struct Item: Sendable {
        let id: UUID
        let bagCount: Int
        let amountText: String
        let expires: Date
        let expiresText: String
    }

    /// iOS caps pending local notifications at 64 per app; leave headroom and
    /// keep the soonest expiries, which are the ones that matter.
    private static let maxScheduled = 50

    /// Contextual ask: called right after the user saves their first Brick,
    /// when a reminder about that Brick is an obvious next benefit.
    static func requestAuthorizationIfNeeded() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: askedKey) else { return }
        defaults.set(true, forKey: askedKey)
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// Rebuild all pending expiry reminders from the current stash, with
    /// amounts in the user's preferred `unit`.
    /// Called on the main actor; everything crossing into the notification
    /// center's queues below is plain Sendable data.
    static func refresh(bags: [MilkBag], unit: MilkUnit) {
        let items = bags
            .filter { $0.status == .inStash && $0.milkBagCount > 0 }
            .sorted { $0.expirationDate < $1.expirationDate }
            .prefix(maxScheduled)
            .map {
                Item(id: $0.id,
                     bagCount: $0.milkBagCount,
                     amountText: UnitConversion.formatted($0.totalVolumeOz, in: unit, decimals: 0),
                     expires: $0.expirationDate,
                     expiresText: DateFormatter.freeze.string(from: $0.expirationDate))
            }
        let prefix = identifierPrefix

        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized
                    || settings.authorizationStatus == .provisional else { return }
            center.getPendingNotificationRequests { pending in
                let ours = pending.map(\.identifier).filter { $0.hasPrefix(prefix) }
                center.removePendingNotificationRequests(withIdentifiers: ours)
                schedule(Array(items), idPrefix: prefix, center: center)
            }
        }
    }

    private nonisolated static func schedule(_ items: [Item], idPrefix: String, center: UNUserNotificationCenter) {
        let cal = Calendar.current
        let now = Date()

        for item in items where item.expires > now {
            // A week's warning, or tomorrow morning if the milk is closer than that.
            var fireDay = cal.date(byAdding: .day, value: -7, to: item.expires) ?? item.expires
            if fireDay <= now {
                guard let tomorrow = cal.date(byAdding: .day, value: 1, to: now),
                      tomorrow < item.expires else { continue }
                fireDay = tomorrow
            }
            var comps = cal.dateComponents([.year, .month, .day], from: fireDay)
            comps.hour = 9

            let content = UNMutableNotificationContent()
            content.title = "Use this milk soon"
            let bags = "\(item.bagCount) bag\(item.bagCount == 1 ? "" : "s")"
            content.body = "\(bags) (\(item.amountText)) expire\(item.bagCount == 1 ? "s" : "") on \(item.expiresText) — oldest first."
            content.sound = .default
            content.userInfo = ["action": "useMilk"]

            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            center.add(UNNotificationRequest(
                identifier: idPrefix + item.id.uuidString,
                content: content,
                trigger: trigger
            ))
        }
    }
}

/// Routes notification taps into the app (Home tab → Use Milk sheet).
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationRouter()

    func attach() {
        UNUserNotificationCenter.current().delegate = self
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse) async {
        if response.notification.request.content.userInfo["action"] as? String == "useMilk" {
            await MainActor.run {
                NotificationCenter.default.post(name: ExpiryNotifications.openUseMilk, object: nil)
            }
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}

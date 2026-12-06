// StashSurfaces.swift
// Keeps what the system shows while the app is closed — expiry reminders and
// the widget — in step with the stash. Refreshes when the app backgrounds,
// and whenever the store changes underneath the app: a CloudKit import of an
// edit made on another device (so a Brick used there stops triggering
// reminders here), or a local save.

import Foundation
import CoreData
import SwiftData
import UIKit

@MainActor
final class StashSurfaces {
    private let container: ModelContainer
    private var storeObserver: NSObjectProtocol?
    private var pendingRefresh: Task<Void, Never>?
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid

    init(container: ModelContainer) {
        self.container = container
    }

    /// Listen for store changes. Each CloudKit import is written through the
    /// persistent store coordinator, which posts this notification; local
    /// saves post it too.
    func observeStoreChanges() {
        storeObserver = NotificationCenter.default.addObserver(
            forName: .NSPersistentStoreRemoteChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleRefresh() }
        }
    }

    /// Rebuild reminders and the widget snapshot now. Reads through a fresh
    /// context so values just imported from CloudKit aren't masked by the
    /// main context's not-yet-merged copies.
    func refreshNow() {
        pendingRefresh?.cancel()
        pendingRefresh = nil
        let context = ModelContext(container)
        let bags = (try? context.fetch(FetchDescriptor<MilkBag>())) ?? []
        let settings = (try? context.fetch(FetchDescriptor<AppSettings>()))?.first
        let events = (try? context.fetch(FetchDescriptor<UsageEvent>())) ?? []
        ExpiryNotifications.refresh(bags: bags, unit: settings?.preferredUnit ?? .oz)
        StashWidgetBridge.publish(bags: bags, events: events, settings: settings)
        endBackgroundTask()
    }

    /// Coalesce a burst of changes (an import can post several; "Save & add
    /// another" saves repeatedly) into one refresh a moment later. The
    /// background-task assertion keeps a CloudKit push wake-up alive long
    /// enough to finish.
    private func scheduleRefresh() {
        pendingRefresh?.cancel()
        if backgroundTask == .invalid {
            backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "StashSurfaces.refresh") { [weak self] in
                MainActor.assumeIsolated { self?.endBackgroundTask() }
            }
        }
        pendingRefresh = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.refreshNow()
        }
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }
}

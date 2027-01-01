//
//  MainView.swift
//  GrocerySync
//
//  Created by Codex on 1/5/26.
//

import SwiftUI
import UIKit

/// Owns the signed-in person's lists and keeps them syncing while the app is open.
struct MainView: View {
    @StateObject private var store: GroceryStore
    @Environment(\.scenePhase) private var scenePhase

    init(userId: UUID) {
        _store = StateObject(wrappedValue: GroceryStore(userId: userId))
    }

    var body: some View {
        GroupListView()
            .environmentObject(store)
            .task {
                PushNotifications.shared.start()
                await store.run()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    Task { await store.sync() }
                } else if phase == .background, store.waitingDelete != nil {
                    sendBeforeSuspending()
                }
            }
    }

    /// Asks iOS for a moment to send a delete. If that isn't enough, it's sent next time.
    private func sendBeforeSuspending() {
        var id = UIBackgroundTaskIdentifier.invalid
        func finish() {
            guard id != .invalid else { return }
            UIApplication.shared.endBackgroundTask(id)
            id = .invalid
        }
        id = UIApplication.shared.beginBackgroundTask { finish() }
        Task {
            await store.sendEverything()
            finish()
        }
    }
}

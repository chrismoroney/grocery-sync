//
//  MainView.swift
//  GrocerySync
//
//  Created by Codex on 1/5/26.
//

import SwiftUI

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
                }
            }
    }
}

//
//  RootView.swift
//  GrocerySync
//
//  Created by Codex on 1/5/26.
//

import SwiftUI

struct RootView: View {
    @StateObject private var session = SessionStore()

    var body: some View {
        Group {
            if let userId = session.userId {
                MainView(userId: userId)
                    .id(userId)
            } else if session.isReady {
                AuthView()
            } else {
                Color.marketSky.ignoresSafeArea()
            }
        }
        .environmentObject(session)
        .fontDesign(.rounded)
        .task { await session.run() }
    }
}

#Preview {
    RootView()
}

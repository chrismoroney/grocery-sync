//
//  RootView.swift
//  GrocerySync
//
//  Created by Codex on 1/5/26.
//

import SwiftUI
import FirebaseAuth

struct RootView: View {
    @StateObject private var session = SessionStore()

    var body: some View {
        Group {
            if let user = session.user {
                MainView(user: user)
                    .environmentObject(session)
            } else {
                AuthView()
                    .environmentObject(session)
            }
        }
    }
}

#Preview {
    RootView()
}

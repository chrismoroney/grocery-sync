//
//  MainView.swift
//  GrocerySync
//
//  Created by Codex on 1/5/26.
//

import SwiftUI
import FirebaseAuth

struct MainView: View {
    let user: User

    var body: some View {
        TabView {
            GroupListView(user: user)
                .tabItem {
                    Label("Groups", systemImage: "person.3")
                }

            InvitesView(user: user)
                .tabItem {
                    Label("Invites", systemImage: "envelope")
                }
        }
    }
}

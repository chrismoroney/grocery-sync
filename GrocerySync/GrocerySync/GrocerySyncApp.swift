//
//  GrocerySyncApp.swift
//  GrocerySync
//
//  Created by Chris Moroney on 1/5/26.
//

import SwiftUI
import FirebaseCore

@main
struct GrocerySyncApp: App {
    init() {
        FirebaseApp.configure()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}

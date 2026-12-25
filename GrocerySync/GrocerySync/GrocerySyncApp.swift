//
//  GrocerySyncApp.swift
//  GrocerySync
//
//  Created by Chris Moroney on 1/5/26.
//

import SwiftUI

@main
struct GrocerySyncApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}

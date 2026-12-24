//
//  Backend.swift
//  GrocerySync
//

import Foundation
import Supabase

/// The Supabase project the app talks to. The key is meant to ship in the app; the
/// database's own access rules (see supabase/migrations) decide who can see what.
enum Backend {
    static let client = SupabaseClient(
        supabaseURL: URL(string: "https://igdtvnadlqvxbvflmbuw.supabase.co")!,
        supabaseKey: "sb_publishable_aLOnoUFo4_JS6tEIcwUN3g_bZo-x6fn",
        options: SupabaseClientOptions(
            // Open straight to the saved list, even with no connection.
            auth: .init(emitLocalSessionAsInitialSession: true)
        )
    )
}
